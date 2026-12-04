defmodule Pyro.CSS.Sigil do
  @moduledoc """
  Defines the `~CSS` sigil.

  The sigil parses its content at compile time and returns the CST. It does
  not check tokens or selectors. Spark transformers and verifiers do that.

  Use `import Pyro.CSS.Sigil` to use the sigil.
  """

  alias Pyro.CSS.ParseError

  @doc """
  Parses CSS at compile time and returns the CST.

  The result is a `Pyro.CSS.CST.Stylesheet`. When the content has no rule
  block at all, for example `~CSS"--space(3)"`, the result is a
  `Pyro.CSS.CST.Value`. Positions in the CST are positions in the Elixir file.

  A syntax error is a `CompileError` with the CSS line and column. The sigil
  does not accept modifiers or interpolation.
  """
  defmacro sigil_CSS({:<<>>, meta, [source]}, modifiers) when is_binary(source) do
    caller = __CALLER__

    if modifiers != [] do
      raise CompileError,
        file: caller.file,
        line: meta[:line] || caller.line,
        description:
          "~CSS does not accept modifiers, but it got #{inspect(List.to_string(modifiers))}."
    end

    opts = position_opts(meta, caller)

    case Pyro.CSS.parse_stylesheet_or_value(source, opts) do
      {:ok, cst} ->
        Macro.escape(cst)

      {:error, %ParseError{} = error} ->
        raise CompileError,
          file: caller.file,
          line: error.line,
          description:
            "~CSS syntax error at line #{error.line}, column #{error.column}: #{error.message}"
    end
  end

  defmacro sigil_CSS({:<<>>, meta, _pieces}, _modifiers) do
    raise CompileError,
      file: __CALLER__.file,
      line: meta[:line] || __CALLER__.line,
      description: "~CSS does not accept interpolation."
  end

  # A heredoc starts on the line after the opening delimiter, and Elixir removes
  # `indentation` columns from each line. Other sigils start after `~CSS` and
  # the one-character delimiter.
  @doc false
  def position_opts(meta, caller) do
    line = meta[:line] || caller.line

    case meta[:indentation] do
      nil ->
        column = if meta[:column], do: meta[:column] + String.length("~CSS") + 1, else: 1
        [line: line, column: column, indentation: 0]

      indentation ->
        [line: line + 1, column: indentation + 1, indentation: indentation]
    end
  end
end
