defmodule Pyro.Studio.MCP.Server do
  @moduledoc """
  The Pyro Studio MCP server, an `Arbor.MCP.Server.Handler`.

  It serves streamable HTTP at `/mcp` on the Studio endpoint (an
  `Arbor.MCP.Server.Runtime` that the router mounts with
  `Arbor.MCP.HttpPlug`), and stdio through `mix pyro.mcp`. The tools and
  prompts are listed in `Pyro.Studio.MCP.Catalog` and run by
  `Pyro.Studio.MCP.Tools`. Each component's description and guide is a
  resource at `pyro://components/<name>`, and the design guidelines with the
  contrast report are at `pyro://design/guidelines`.

  Callbacks run concurrently, so a slow capture does not hold up other calls.
  The handler keeps no state.
  """

  use Arbor.MCP.Server.Handler

  alias Pyro.Studio.Library
  alias Pyro.Studio.MCP.{Catalog, Stats, Tools}

  @instructions """
  Pyro Studio previews and edits a Pyro component library.
  Start with list_components and get_component. Use snapshot before screenshot, and
  contact_sheet to see a whole matrix in one image. Use a11y_audit to run axe-core on a
  cell, or with all: true on every cell of a component. Edits go through edit_component or
  write_component, which return a diff and diagnostics.
  Captures are taken by the Studio page in the developer's browser. If a capture tool
  says capture is off, ask the developer to open Studio and click Enable capture.
  For an annotation, get_annotation returns its full context and image, and
  resolve_annotation or dismiss_annotation closes it.
  """

  @doc "The instructions that the server gives every client."
  def instructions, do: @instructions

  @impl true
  def handle_initialize(params, state) do
    Stats.initialized(params)

    {:ok,
     %{
       serverInfo: %{name: "pyro-studio", version: "0.1.0"},
       capabilities: %{tools: %{}, resources: %{}, prompts: %{}},
       instructions: @instructions
     }, state}
  end

  @impl true
  def handle_list_tools(_cursor, state) do
    tools =
      for t <- Catalog.tools(),
          do: %{name: t.name, description: t.description, inputSchema: t.input_schema}

    {:ok, tools, nil, state}
  end

  @impl true
  def handle_call_tool(name, arguments, state) do
    started = System.monotonic_time(:millisecond)

    result =
      case Catalog.tool(name) do
        nil -> error_result("Unknown tool: #{name}")
        tool -> tool_result(apply(Tools, tool.fun, [args(arguments)]))
      end

    ms = System.monotonic_time(:millisecond) - started
    Stats.called(name, not Map.get(result, :isError, false), ms)
    {:ok, result, state}
  end

  @impl true
  def handle_list_prompts(_cursor, state) do
    prompts =
      for p <- Catalog.prompts(),
          do: %{name: p.name, description: p.description, arguments: p.arguments}

    {:ok, prompts, nil, state}
  end

  @impl true
  def handle_get_prompt(name, arguments, state) do
    with %{} = prompt <- Catalog.prompt(name) || {:error, "Unknown prompt: #{name}"},
         {:ok, text} <- apply(Tools, prompt.fun, [args(arguments)]) do
      {:ok,
       %{
         description: prompt.title,
         messages: [%{role: "user", content: %{type: "text", text: text}}]
       }, state}
    else
      {:error, message} -> {:error, Tools.format_error(message), state}
    end
  end

  @impl true
  def handle_list_resources(_cursor, state), do: {:ok, resources(), nil, state}

  @impl true
  def handle_read_resource(uri, state) do
    case Tools.read_resource(uri) do
      {:ok, text} -> {:ok, %{uri: uri, mimeType: "text/markdown", text: text}, state}
      {:error, message} -> {:error, message, state}
    end
  end

  @doc "The documentation resources: the design guidelines and one per component."
  def resources do
    guidelines = %{
      uri: Tools.guidelines_uri(),
      name: "design-guidelines",
      title: "Design guidelines",
      description:
        "The guidance of every color role, theme, intent and concept, and the contrast ratio of every checked pair.",
      mimeType: "text/markdown"
    }

    components =
      for c <- Library.stories()["components"] do
        %{
          uri: Tools.resource_uri(c),
          name: c["name"],
          title: "<#{c["tag"]}>",
          description: c["description"],
          mimeType: "text/markdown"
        }
      end

    [guidelines | components]
  end

  @doc "A tool result from `{:ok, contents}` or `{:error, message}` of `Pyro.Studio.MCP.Tools`."
  def tool_result({:ok, contents}), do: %{content: Enum.map(contents, &content/1)}
  def tool_result({:error, message}), do: error_result(Tools.format_error(message))

  defp error_result(text), do: %{content: [%{type: "text", text: text}], isError: true}

  defp content({:text, text}), do: %{type: "text", text: text}
  defp content({:json, data}), do: %{type: "text", text: Jason.encode!(data, pretty: true)}

  defp content({:image, png}),
    do: %{type: "image", data: Base.encode64(png), mimeType: "image/png"}

  @doc "Tool arguments with atom keys, as `Pyro.Studio.MCP.Tools` takes them. Unknown keys are dropped."
  def args(params) when is_map(params) do
    for {k, v} <- params, key = key(k), key != nil, into: %{}, do: {key, v}
  end

  def args(_params), do: %{}

  defp key(k) when is_atom(k), do: k

  defp key(k) when is_binary(k) do
    String.to_existing_atom(k)
  rescue
    ArgumentError -> nil
  end
end
