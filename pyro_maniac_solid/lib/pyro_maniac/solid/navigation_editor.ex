defmodule PyroManiac.Solid.NavigationEditor do
  @moduledoc """
  The server of the navigation editor of the Solid runtime (`NavigationEditor`
  of `pyro-maniac-solid`), a tool for development: it reads the tree of each
  navigation module of the application, and rewrites the source of the `nav`
  section for a move (`PyroManiac.Navigation.Editor`, which needs Igniter).

  - `GET /`: `{"navigations": [{"name", "nodes": [{"kind", "name", "label",
    "children"}]}]}`.
  - `POST /move` with `{"navigation", "from", "to", "position"}` (paths of
    names, `"before"`, `"after"` or `"into"`): writes the source, and answers
    `{"ok": true, "paths": [...]}`, or 422 with the error. The code reloader
    of the endpoint compiles the new source on the next request, so the
    client reads the tree again.

  Mount it only in development, in a pipeline with the session and the CSRF
  protection, and give the editor a route of the app:

      if Application.compile_env(:my_app, :dev_routes) do
        scope "/dev" do
          pipe_through :rpc
          forward "/navigation_editor", PyroManiac.Solid.NavigationEditor, otp_app: :my_app
        end
      end

  The order is in the source, as the removed LiveView editor wrote it: the
  same `item` and `group` nodes, in their new order (the comments before a
  node move with it).
  """
  @behaviour Plug

  import Plug.Conn

  alias PyroManiac.Navigation.Group
  alias PyroManiac.Navigation.Info
  alias PyroManiac.Solid.Json

  @editor PyroManiac.Navigation.Editor
  @positions %{"before" => :before, "after" => :after, "into" => :into}

  @impl Plug
  def init(opts) do
    %{
      otp_app:
        Keyword.get(opts, :otp_app) || PyroManiac.Solid.otp_app() ||
          raise(ArgumentError, "otp_app is required"),
      editor: Keyword.get(opts, :editor, @editor)
    }
  end

  @impl Plug
  def call(%Plug.Conn{method: "GET", path_info: []} = conn, %{otp_app: otp_app}) do
    json(conn, 200, %{"navigations" => Enum.map(PyroManiac.Solid.navigations(otp_app), &tree/1)})
  end

  def call(%Plug.Conn{method: "POST", path_info: ["move"]} = conn, opts) do
    conn = ensure_params(conn)

    case move(opts, conn.body_params) do
      {:ok, paths} -> json(conn, 200, %{"ok" => true, "paths" => paths})
      {:error, status, message} -> json(conn, status, %{"error" => message})
    end
  end

  def call(conn, _opts), do: json(conn, 404, %{"error" => "not found"})

  @doc """
  The tree of a navigation module: its `item` and `group` nodes, with their
  names and labels.
  """
  def tree(navigation) do
    %{
      "name" => Json.atom(navigation),
      "nodes" => Enum.map(Info.nav_tree(navigation), &tree_node/1)
    }
  end

  defp tree_node(%Group{} = group) do
    %{
      "kind" => "group",
      "name" => Atom.to_string(group.name),
      "label" => group.label,
      "children" => Enum.map(group.items, &tree_node/1)
    }
  end

  defp tree_node(item) do
    %{
      "kind" => "item",
      "name" => Atom.to_string(item.name),
      "label" => item.label || Atom.to_string(item.name),
      "children" => []
    }
  end

  defp move(%{otp_app: otp_app, editor: editor}, params) do
    with {:ok, navigation} <- navigation(otp_app, params["navigation"]),
         {:ok, position} <- Map.fetch(@positions, params["position"]) |> or_invalid("position"),
         {:ok, from} <- path(params["from"]),
         {:ok, to} <- path(params["to"]),
         :ok <- available(editor) do
      case editor.rewrite(navigation, from, to, position) do
        {:ok, paths} -> {:ok, paths}
        {:error, issues} -> {:error, 422, Enum.join(issues, "; ")}
      end
    end
  end

  defp navigation(otp_app, name) do
    case PyroManiac.Solid.find_navigation(otp_app, name) do
      nil -> {:error, 404, "no navigation #{inspect(name)}"}
      navigation -> {:ok, navigation}
    end
  end

  # The names of a path are atoms of the compiled navigation: an unknown
  # name is an error, and makes no atom.
  defp path(names) when is_list(names) and names != [] do
    if Enum.all?(names, &is_binary/1) do
      {:ok, Enum.map(names, &String.to_existing_atom/1)}
    else
      {:error, 400, "invalid path"}
    end
  rescue
    ArgumentError -> {:error, 422, "#{Enum.join(names, " › ")} is not in the navigation"}
  end

  defp path(_names), do: {:error, 400, "invalid path"}

  defp or_invalid({:ok, value}, _name), do: {:ok, value}
  defp or_invalid(:error, name), do: {:error, 400, "invalid #{name}"}

  defp available(editor) do
    # `PyroManiac.Navigation.Editor` exists only with Igniter.
    if Code.ensure_loaded?(editor) do
      :ok
    else
      {:error, 501, "the navigation editor needs Igniter (a dependency of development)"}
    end
  end

  defp ensure_params(%Plug.Conn{body_params: %Plug.Conn.Unfetched{}} = conn) do
    Plug.Parsers.call(
      conn,
      Plug.Parsers.init(parsers: [:json], json_decoder: Jason, pass: ["*/*"])
    )
  end

  defp ensure_params(conn), do: conn

  defp json(conn, status, data) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(data))
    |> halt()
  end
end
