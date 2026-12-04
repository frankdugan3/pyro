defmodule Pyro.Studio.FakeAgent do
  @moduledoc """
  Stands in for the Studio page in tests, so no browser is needed.

  It registers with `Pyro.Studio.Capture` as an agent with capture on, and answers
  each request by uploading through `POST /capture/:id` on the endpoint, as the
  browser would. Screenshots of hover and active states are dark, others light,
  so diffs between states show. Each request goes to `:owner` as
  `{:capture_request, request}`.

  Options: `:owner` (default the caller), `:status` (default `"on"`), and `:mode`:
  `:answer` (default), `:error` (uploads a browser error) or `:silent` (never answers).
  """

  alias Pyro.Studio.Capture
  alias Pyro.Studio.Fixtures

  def start(opts \\ []) do
    owner = Keyword.get(opts, :owner, self())
    parent = self()

    pid =
      spawn(fn ->
        :ok = Capture.register_agent(self())

        :ok =
          Capture.update_agent(self(), Keyword.get(opts, :status, "on"), %{"method" => "fake"})

        send(parent, {:fake_agent_ready, self()})
        loop(owner, Keyword.get(opts, :mode, :answer))
      end)

    receive do
      {:fake_agent_ready, ^pid} ->
        ExUnit.Callbacks.on_exit(fn -> stop(pid) end)
        pid
    after
      1_000 -> raise "fake agent did not start"
    end
  end

  def stop(pid) do
    ref = Process.monitor(pid)
    Process.exit(pid, :kill)

    receive do
      {:DOWN, ^ref, _, _, _} -> :ok
    end

    # Let the capture server handle the DOWN message too.
    _ = Capture.agents()
    :ok
  end

  defp loop(owner, mode) do
    receive do
      {:pyro_capture_request, request} ->
        send(owner, {:capture_request, request})
        answer(request, mode)
        loop(owner, mode)
    end
  end

  defp answer(_request, :silent), do: :ok

  defp answer(request, :error),
    do: upload(request, Jason.encode!(%{error: ~s(part "nope" not found)}), "application/json")

  defp answer(%{"kind" => "snapshot"} = request, :answer) do
    snapshot = %{
      "tag" => request["tag"],
      "theme" => request["theme"],
      "shadow_html" => ~s(<button part="base"><slot></slot></button>),
      "parts" => %{"base" => [%{"tag" => "button", "styles" => %{"color" => "rgb(0, 0, 0)"}}]}
    }

    upload(request, Jason.encode!(%{snapshot: snapshot}), "application/json")
  end

  # Cells in the dark theme fail color-contrast; the others are clean.
  defp answer(%{"kind" => "a11y"} = request, :answer) do
    violations =
      if request["theme"] == "dark" do
        [
          %{
            "id" => "color-contrast",
            "impact" => "serious",
            "help" => "Elements must meet minimum color contrast ratio thresholds",
            "helpUrl" => "https://dequeuniversity.com/rules/axe/4.14/color-contrast",
            "node_count" => 12,
            "nodes" =>
              for n <- 1..12 do
                %{
                  "target" => [["pyro-button", "button"]],
                  "html" => ~s(<button part="base">#{String.duplicate("x", 400)}#{n}</button>),
                  "failureSummary" => "Fix any of the following: low contrast"
                }
              end
          }
        ]
      else
        []
      end

    audit = %{
      "axe_version" => "4.14.0",
      "counts" => %{"violations" => length(violations), "incomplete" => 0, "passes" => 20},
      "violations" => violations,
      "incomplete" => []
    }

    upload(request, Jason.encode!(%{a11y: audit}), "application/json")
  end

  defp answer(%{"kind" => "screenshot"} = request, :answer) do
    colour =
      if request["state"] in ["hover", "active"],
        do: [40, 40, 40, 255],
        else: [250, 250, 250, 255]

    meta = %{
      "crop" => "element",
      "dpr" => 2,
      "scale" => request["scale"],
      "console_errors" => []
    }

    upload(request, Fixtures.png(40, 20, colour), "image/png", meta)
  end

  @doc "Posts an upload to the endpoint like the browser does. Returns the conn."
  def upload(request, body, type, meta \\ nil) do
    conn =
      Phoenix.ConnTest.build_conn()
      |> Plug.Conn.put_req_header("content-type", type)
      |> Plug.Conn.put_req_header("x-pyro-capture-token", request["token"])

    conn =
      if meta,
        do:
          Plug.Conn.put_req_header(
            conn,
            "x-pyro-capture-meta",
            URI.encode(Jason.encode!(meta), &URI.char_unreserved?/1)
          ),
        else: conn

    Phoenix.ConnTest.dispatch(conn, Pyro.Studio.Web.Endpoint, :post, request["upload"], body)
  end
end
