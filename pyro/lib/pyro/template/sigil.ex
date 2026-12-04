defmodule Pyro.Template.Sigil do
  @moduledoc """
  Defines the `~PYRO` sigil, which `use Pyro.Component` imports.

  The sigil parses its content at compile time (`Pyro.Template.Parser`) and
  returns a `%Pyro.Template{}`. Positions in it are positions in the Elixir
  file. A syntax error is a DSL error (`template_syntax`) that lists every
  error of the template, each with its line and column. The types are
  checked later, against the props of the component (`Pyro.Template.Types`).

  The template may use the directives of the template extensions in the
  caller's `@pyro_template_extensions` attribute
  (`Pyro.Template.Extension`), which `use Pyro.Component,
  template_extensions: [...]` sets, and names the components of the
  libraries in `@pyro_libraries` by their short names (`libraries: [...]`,
  which an app sets, `Pyro.App`).
  """

  alias Pyro.Dsl.Error

  @doc "Parses a `~PYRO` template at compile time."
  defmacro sigil_PYRO({:<<>>, meta, [source]}, modifiers) when is_binary(source) do
    caller = __CALLER__

    if modifiers != [] do
      raise CompileError,
        file: caller.file,
        line: meta[:line] || caller.line,
        description: "~PYRO does not accept modifiers."
    end

    opts = position(meta, caller)

    open? = caller.module && Module.open?(caller.module)

    extensions =
      if open?,
        do: Module.get_attribute(caller.module, :pyro_template_extensions) || [],
        else: []

    libraries =
      if open?,
        do: Module.get_attribute(caller.module, :pyro_libraries) || [],
        else: []

    case Pyro.Template.Parser.parse(
           source,
           opts ++ [file: caller.file, env: caller, extensions: extensions, libraries: libraries]
         ) do
      {:ok, nodes} ->
        Macro.escape(%Pyro.Template{
          nodes: nodes,
          source: source,
          file: caller.file,
          line: opts[:line],
          column: opts[:column],
          indentation: opts[:indentation]
        })

      {:error, [first | _] = errors} ->
        Error.raise!(
          code: :template_syntax,
          module: caller.module,
          path: [:component, :template],
          location: Error.source_location(caller.file, first.line, first.column),
          why: why(errors)
        )
    end
  end

  defmacro sigil_PYRO({:<<>>, meta, _pieces}, _modifiers) do
    raise CompileError,
      file: __CALLER__.file,
      line: meta[:line] || __CALLER__.line,
      description: "~PYRO does not accept interpolation. Use `{expr}` inside the template."
  end

  defp why([one]), do: one.message

  defp why(errors) do
    "the template has #{length(errors)} errors:\n" <>
      Enum.map_join(errors, "\n", &"  * line #{&1.line}, column #{&1.column}: #{&1.message}")
  end

  # A heredoc starts on the line after the opening delimiter, and Elixir
  # removes `indentation` columns from each line. Other sigils start after
  # `~PYRO` and the one-character delimiter.
  @doc false
  def position(meta, caller) do
    line = meta[:line] || caller.line

    case meta[:indentation] do
      nil ->
        column = if meta[:column], do: meta[:column] + String.length("~PYRO") + 1, else: 1
        [line: line, column: column, indentation: 0]

      indentation ->
        [line: line + 1, column: indentation + 1, indentation: indentation]
    end
  end
end
