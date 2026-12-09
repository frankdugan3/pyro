defmodule Pyro.Studio.Directives do
  @moduledoc """
  The directives that a `~PYRO` template can write, with their docs, for
  the hover of the code tabs and the `list_directives` tool of the MCP
  server: Pyro's own (`Pyro.Template.directives/0`), and those of every
  template extension that the running app has loaded
  (`Pyro.Template.Extension`), as written with their prefix (`:pm-read`),
  with their handlers and functions (`pm_run(...)`, `pm_text(...)`).

  Each entry is `%{name:, kind:, doc:, on:, source:, see:}`: `kind` is
  `:directive`, `:handler` or `:function`; `source` is `"Pyro"` or the
  extension's module; `see` the module that documents it in full, or nil.
  """

  alias Pyro.Template.Extension

  @doc "Every directive, handler and function, Pyro's first."
  def all(extensions \\ extensions()) do
    core =
      for d <- core(),
          do: %{
            name: d.name,
            kind: :directive,
            doc: d.doc,
            on: d.on,
            example: d.example,
            source: "Pyro",
            see: "Pyro.Template"
          }

    core ++ Enum.flat_map(extensions, &of_extension/1)
  end

  defp core do
    if Code.ensure_loaded?(Pyro.Template) and function_exported?(Pyro.Template, :directives, 0),
      do: Pyro.Template.directives(),
      else: []
  end

  defp of_extension(ext) do
    directives =
      for spec <- Extension.specs(ext) do
        %{
          name: ":" <> spec.attr,
          kind: :directive,
          doc: spec.doc,
          on: Enum.map_join(List.wrap(spec.on), ", ", &on_text/1),
          example: nil,
          source: inspect(ext),
          see: spec.see && inspect(spec.see)
        }
      end

    handlers =
      for {name, opts} <- optional(ext, :handlers) do
        %{
          name: Extension.call_name(ext, name) <> "(...)",
          kind: :handler,
          doc: opts[:doc],
          on: "an `:on-<event>`",
          example: nil,
          source: inspect(ext),
          see: opts[:see] && inspect(opts[:see])
        }
      end

    functions =
      for module <- ext |> optional(:functions) |> Pyro.Expr.Functions.modules(),
          function = Pyro.Expr.Function.spec(module) do
        %{
          name: "#{function.name}(...)",
          kind: :function,
          doc: function.doc,
          on: "an expression",
          example: nil,
          source: inspect(ext),
          see: inspect(module)
        }
      end

    directives ++ handlers ++ functions
  rescue
    _ -> []
  end

  defp optional(ext, fun) do
    if function_exported?(ext, fun, 0), do: apply(ext, fun, []), else: []
  end

  defp on_text(:element), do: "an element"
  defp on_text(:component), do: "a component"
  defp on_text(:slot_entry), do: "a slot entry"
  defp on_text(other), do: to_string(other)

  @doc """
  The template extensions of the loaded applications: the modules that
  implement `Pyro.Template.Extension`, Pyro's own keys first. Found once
  per set of loaded applications, and kept.
  """
  def extensions do
    key = {__MODULE__, :extensions, length(Application.loaded_applications())}

    case :persistent_term.get(key, nil) do
      nil ->
        found = find_extensions()
        :persistent_term.put(key, found)
        found

      found ->
        found
    end
  end

  defp find_extensions do
    for {app, _, _} <- Application.loaded_applications(),
        {:ok, modules} <- [:application.get_key(app, :modules)],
        module <- modules,
        extension?(module),
        uniq: true do
      module
    end
    |> Enum.sort_by(&{Extension.prefix!(&1) != nil, inspect(&1)})
  end

  defp extension?(module) do
    behaviours =
      Code.ensure_loaded?(module) && function_exported?(module, :directives, 0) &&
        module.module_info(:attributes) |> Keyword.get_values(:behaviour) |> List.flatten()

    is_list(behaviours) and Pyro.Template.Extension in behaviours
  rescue
    _ -> false
  end

  @doc """
  The operators, the forms and the built-in functions of an expression,
  for the hover: `%{name:, kind:, doc:, on: nil, source: "Pyro", see:}`,
  with `kind` `:operator`, `:form` or `:function`. Not in `all/1` (the
  `list_directives` tool): they are the language, not directives.
  """
  def expressions do
    forms =
      if Code.ensure_loaded?(Pyro.Template) and function_exported?(Pyro.Template, :expressions, 0),
        do: Pyro.Template.expressions(),
        else: []

    functions =
      for {name, function} <- Pyro.Expr.Functions.builtins(),
          do: %{name: "#{name}(...)", kind: :function, doc: function.doc}

    for e <- forms ++ Enum.sort_by(functions, & &1.name),
        do: Map.merge(e, %{on: nil, source: "Pyro", see: "documentation/expr.cheatmd"})
  end

  @doc """
  The hover text of each name, by the name as the highlighter shows it
  (`":pm-read"`, `"pm_text"`, `"and"`, `"Enum.map"`): its doc, and where
  it goes.
  """
  def hovers(entries \\ all() ++ expressions()) do
    for e <- entries, into: %{} do
      key = e.name |> String.replace_suffix("(...)", "")

      text =
        Enum.join(
          Enum.reject([e.doc, e.on && "On #{e.on}.", e.see && "See #{e.see}."], &is_nil/1),
          "\n"
        )

      {key, text}
    end
  end

  @doc """
  Adds the hover text (`title`) to the directives, the functions and the
  operators of highlighted HTML (`Pyro.Studio.Highlight.Pyro.html/2`): the
  spans of the `keyword.directive` scope whose text has a doc, and the
  `function.call`, `keyword.operator`, `operator` and `keyword` spans of a
  template's expressions (marked `data-expr`, which this removes), not
  those of the Elixir around a sigil or of its CSS. A call
  on a module (`Enum.map`) takes the doc of the whole name, and an
  `:on-<event>` the doc of `:on-<event>`.
  """
  def annotate(html, hovers \\ hovers()) do
    Regex.replace(
      ~r/(<span class="l-module">([\w.]+)<\/span><span class="l-operator"(?: data-expr)?>\.<\/span>)?<span class="(l-keyword-directive|l-function-call|l-keyword-operator|l-operator|l-keyword)"( data-expr)?>([^<]+)<\/span>/,
      html,
      fn whole, module_spans, module, class, expr, name ->
        module_spans = String.replace(module_spans, " data-expr>", ">")
        plain = module_spans <> ~s(<span class="#{class}">#{name}</span>)

        key =
          cond do
            class == "l-keyword-directive" and String.starts_with?(name, ":on-") -> ":on-<event>"
            class == "l-keyword-directive" -> name
            expr == "" -> nil
            module_spans != "" -> module <> "." <> name
            true -> unescape(name)
          end

        case key && hovers[key] do
          nil -> if expr == "" and module_spans == "", do: whole, else: plain
          text -> ~s(#{module_spans}<span class="#{class}" title="#{escape(text)}">#{name}</span>)
        end
      end
    )
    |> String.replace(" data-expr>", ">")
  end

  defp unescape(text) do
    text
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&quot;", "\"")
    |> String.replace("&amp;", "&")
  end

  defp escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("\"", "&quot;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
  end
end
