defmodule Pyro.Studio.MCP.ServerTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.FakeAgent
  alias Pyro.Studio.MCP.Server

  defp call(name, args) do
    {:ok, result, %{}} = Server.handle_call_tool(name, args, %{})
    result
  end

  test "lists every tool and both prompts" do
    {:ok, tools, nil, _} = Server.handle_list_tools(nil, %{})

    assert tools |> Enum.map(& &1.name) |> Enum.sort() ==
             Enum.sort(~w(accept_baseline compare contact_sheet design_tokens edit_component
                 get_component list_components list_directives screenshot snapshot validate
                 write_component get_annotation list_annotations resolve_annotation
                 dismiss_annotation scaffold_component spec_results run_tests a11y_audit))

    assert Enum.all?(tools, &match?(%{"type" => "object"}, &1.inputSchema))

    {:ok, prompts, nil, _} = Server.handle_list_prompts(nil, %{})
    assert prompts |> Enum.map(& &1.name) |> Enum.sort() == ~w(review_component ste_review)
  end

  test "a11y_audit replies with the audit as JSON text, with string keys from the client" do
    FakeAgent.start()

    assert %{content: [%{type: "text", text: text}]} =
             call("a11y_audit", %{"component" => "button", "all" => true})

    assert %{"cells_audited" => 3, "rules" => [%{"id" => "color-contrast"}]} = Jason.decode!(text)
  end

  test "tools reply with MCP content" do
    assert %{content: [%{type: "text"}, %{type: "text"}]} =
             call("get_component", %{"component" => "button"})

    FakeAgent.start()

    assert %{content: [%{type: "image", mimeType: "image/png", data: data} | _]} =
             call("screenshot", %{"component" => "button"})

    assert {:ok, _} = Base.decode64(data)

    assert %{isError: true} = call("get_component", %{"component" => "nope"})
    assert %{isError: true, content: [%{text: "Unknown tool: nope"}]} = call("nope", %{})
  end

  test "a capture tool without a Studio page is an MCP error that says what to do" do
    assert %{isError: true, content: [%{text: text}]} =
             call("snapshot", %{"component" => "button"})

    assert text =~ "click Enable capture"
  end

  test "lists the design guidelines and one resource per component, and reads them" do
    {:ok, resources, nil, _} = Server.handle_list_resources(nil, %{})

    assert resources |> Enum.map(& &1.uri) |> Enum.sort() == [
             "pyro://components/badge",
             "pyro://components/button",
             "pyro://design/guidelines"
           ]

    assert {:ok, %{text: "# <pyro-button>" <> _, mimeType: "text/markdown"}, _} =
             Server.handle_read_resource("pyro://components/button", %{})
  end

  test "review_component prompt" do
    assert {:ok, %{messages: [%{role: "user", content: %{text: text}}]}, _} =
             Server.handle_get_prompt("review_component", %{"component" => "button"}, %{})

    assert text =~ "pyro-button"
  end

  test "ste_review prompt" do
    assert {:ok, %{messages: [%{content: %{text: text}}]}, _} =
             Server.handle_get_prompt("ste_review", %{"component" => "button"}, %{})

    assert text =~ "Simplified Technical English"
  end

  test "streamable HTTP at /mcp answers initialize and tools/list", %{conn: conn} do
    init = %{
      jsonrpc: "2.0",
      id: 1,
      method: "initialize",
      params: %{
        protocolVersion: "2025-06-18",
        capabilities: %{},
        clientInfo: %{name: "test", version: "1"}
      }
    }

    conn =
      conn
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json, text/event-stream")
      |> post("/mcp", Jason.encode!(init))

    assert conn.status == 200
    assert body = decode_body(conn)
    assert body["result"]["serverInfo"]["name"] == "pyro-studio"
    [session] = get_resp_header(conn, "mcp-session-id")

    post = fn payload ->
      build_conn()
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json, text/event-stream")
      |> put_req_header("mcp-session-id", session)
      |> put_req_header("mcp-protocol-version", "2025-06-18")
      |> post("/mcp", Jason.encode!(payload))
    end

    post.(%{jsonrpc: "2.0", method: "notifications/initialized"})

    conn = post.(%{jsonrpc: "2.0", id: 2, method: "tools/list"})
    tools = decode_body(conn)["result"]["tools"] |> Enum.map(& &1["name"])
    assert "screenshot" in tools
    assert "edit_component" in tools

    conn =
      post.(%{
        jsonrpc: "2.0",
        id: 3,
        method: "tools/call",
        params: %{name: "list_components", arguments: %{}}
      })

    assert [%{"type" => "text", "text" => text}] = decode_body(conn)["result"]["content"]
    assert text =~ "pyro-button"

    # The stats count the client and the call (they are recorded async).
    stats =
      Enum.find_value(1..100, fn _ ->
        stats = Pyro.Studio.MCP.Stats.get()

        if stats.last && stats.last.tool == "list_components",
          do: stats,
          else: Process.sleep(10) && nil
      end)

    assert stats.up?
    assert %{name: "test", version: "1"} = hd(stats.clients)
    assert %{tool: "list_components", ok?: true} = stats.last
    assert stats.tools["list_components"] >= 1

    # A screenshot end to end: MCP call, capture request, fake browser upload, image reply.
    FakeAgent.start()

    conn =
      post.(%{
        jsonrpc: "2.0",
        id: 5,
        method: "tools/call",
        params: %{name: "screenshot", arguments: %{component: "button", state: "hover"}}
      })

    assert %{"content" => [%{"type" => "image", "data" => png64}, meta]} =
             decode_body(conn)["result"]

    assert {:ok, <<137, "PNG", _::binary>>} = Base.decode64(png64)
    assert %{"capture" => %{"crop" => "element"}} = Jason.decode!(meta["text"])

    conn = post.(%{jsonrpc: "2.0", id: 4, method: "resources/list"})
    uris = decode_body(conn)["result"]["resources"] |> Enum.map(& &1["uri"])
    assert "pyro://components/button" in uris
  end

  # Responses come as plain JSON or as one SSE event.
  defp decode_body(conn) do
    body = conn.resp_body

    case Jason.decode(body) do
      {:ok, map} ->
        map

      _ ->
        body
        |> String.split("\n")
        |> Enum.find_value(fn
          "data: " <> json -> Jason.decode!(json)
          _ -> nil
        end)
    end
  end
end
