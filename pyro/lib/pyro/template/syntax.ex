defmodule Pyro.Template.Syntax do
  @moduledoc """
  The behaviour of a custom directive syntax, and the building blocks for
  one.

  A directive of a template extension (`Pyro.Template.Extension`) that
  declares `syntax: MySyntax` is written with a quoted value, HTML's own
  attribute form, so lines and indentation are free:

      <div :keymap="
        PageDown -> page + 1  # Next {noun}
        PageUp   -> page - 1  # Previous {noun}
      ">

  Pyro splits the text into parts before it calls `c:parse/2`: text, and
  the `{...}` holes, each parsed as a Pyro expression at its exact place in
  the file (heredoc indentation included), so an error in a hole points at
  its character. A string inside the syntax uses the other quote
  (`where name == 'IPA'`, or `:read='..."IPA"...'`).

  Parsing is syntax only: the formatter and the highlighter run without
  an environment. Types come later, in the extension's `check`.

      defmodule MyApp.KeymapSyntax do
        use Pyro.Template.Syntax

        @impl true
        def parse(parts, ctx) do
          # parts: [{:text, "PageDown -> ", pos}, {:expr, %Pyro.Template.Expr{}, pos}, ...]
          {:ok, ...} # or {:error, "a key needs an action", pos}
        end

        @impl true
        def format(value, _opts), do: ["PageDown -> page + 1  # Next {noun}", ...]

        @impl true
        def highlight(text), do: [{0, 8, "constant"}, {9, 11, "operator"}, ...]
      end

  ## The parts

  Each part has a position, `%{offset: offset, line: line, column:
  column}`: the byte offset of its first character in the value's text
  (a hole's `{`), and that character's line and column in the file.

    * `{:text, text, pos}` - literal text;
    * `{:expr, %Pyro.Template.Expr{}, pos}` - a `{...}` hole.

  ## The context

  `ctx` of `c:parse/2` is `%{name: name, attr: attr, text: text, file:
  file, line: line, column: column, indentation: indentation, env: env}`:
  the directive's bare name (`:read`), its name as written, for errors
  (`":pm-read"`), the whole value's text, the position of its first
  character, and the `Macro.Env` of the template's module (nil in the
  formatter and the highlighter). `position/2` gives the file position of
  any offset in the text, `expr/3` parses a Pyro expression in place, for
  an expression that is not in braces (an action after `->`), and
  `module/2` expands an alias by the module's own `alias`es.
  """

  alias Pyro.Template.Expr

  @typedoc "The position of a part: its byte offset in the value, and its line and column in the file."
  @type pos :: %{offset: non_neg_integer(), line: pos_integer(), column: pos_integer()}

  @typedoc "A part of a value: literal text, or a `{...}` hole."
  @type part :: {:text, String.t(), pos()} | {:expr, Expr.t(), pos()}

  @doc """
  Parses the value from its parts. Returns `{:ok, value}`, which the
  directive's `value` holds, or `{:error, message, pos}` with the
  position of the error (`%{line: line, column: column}`, such as a
  part's `pos` or `position/2`).
  """
  @callback parse(parts :: [part()], ctx :: map()) ::
              {:ok, term()} | {:error, String.t(), %{line: pos_integer(), column: pos_integer()}}

  @doc """
  The value as text, one string for each line, for the formatter. It puts
  one line on the attribute's line (`:x="line"`) and several lines each
  on its own line, indented under the attribute. A hole is
  `hole/1`. `opts` are the formatter's options.
  """
  @callback format(value :: term(), opts :: keyword()) :: [String.t()]

  @doc """
  The highlight tokens of a value's text alone, `[{start_byte, end_byte,
  scope}]`, in order and without overlaps. Scopes are tree-sitter's names
  (`keyword`, `operator`, `variable`, `type`, `constant`, `string`,
  `number`, `comment`, `punctuation.delimiter`...), or `:elixir` for an
  expression that is parsed in place, which the highlighter colors as
  Elixir. Pyro adds the `{...}` holes itself. It never raises: a value
  that is being typed still highlights.
  """
  @callback highlight(text :: String.t()) :: [
              {non_neg_integer(), non_neg_integer(), String.t() | :elixir}
            ]

  defmacro __using__(_opts) do
    quote do
      @behaviour Pyro.Template.Syntax
      alias Pyro.Template.Syntax
    end
  end

  @doc """
  Splits a value's text into parts, parsing each `{...}` hole in place.
  Returns `{:ok, parts}` or `{:error, errors}`, each error `%{line:,
  column:, message:}`. `ctx` is that of `c:parse/2`.
  """
  def split(text, ctx) when is_binary(text) do
    {parts, errors} = split(text, 0, 0, ctx, [], [])

    case errors do
      [] -> {:ok, parts}
      errors -> {:error, Enum.reverse(errors)}
    end
  end

  defp split(text, from, i, ctx, parts, errors) when i >= byte_size(text) do
    {Enum.reverse(text_part(text, from, i, ctx, parts)), errors}
  end

  defp split(text, from, i, ctx, parts, errors) do
    case binary_part(text, i, 1) do
      "{" ->
        parts = text_part(text, from, i, ctx, parts)

        case hole_at(text, i, ctx) do
          {:ok, part, next} -> split(text, next, next, ctx, [part | parts], errors)
          {:error, error, next} -> split(text, next, next, ctx, parts, [error | errors])
          {:unclosed, error} -> {Enum.reverse(parts), [error | errors]}
        end

      _ ->
        split(text, from, i + 1, ctx, parts, errors)
    end
  end

  # The hole whose `{` is at `i`, parsed, and the offset after it. An empty
  # hole is an error at its `{`, as in the template.
  defp hole_at(text, i, ctx) do
    with {:ok, stop} <- close(text, i + 1, 0),
         source = binary_part(text, i + 1, stop - i - 1),
         {:ok, e} <- hole_expr(ctx, i, source) do
      {:ok, {:expr, e, pos(ctx, i)}, stop + 1}
    else
      :error ->
        {:unclosed, error_at(position(ctx, i), "This `{` has no matching `}`.")}

      {:error, message, at, stop} ->
        {:error, error_at(at, message), stop + 1}
    end
  end

  defp hole_expr(ctx, i, source) do
    stop = i + 1 + byte_size(source)

    if String.trim(source) == "" do
      {:error, "`{}` is empty. Put an expression in it, or remove it.", position(ctx, i), stop}
    else
      case expr(ctx, i + 1, source) do
        {:ok, e} -> {:ok, e}
        {:error, message, at} -> {:error, message, at, stop}
      end
    end
  end

  defp error_at(at, message), do: %{line: at.line, column: at.column, message: message}

  defp text_part(_text, i, i, _ctx, parts), do: parts

  defp text_part(text, from, i, ctx, parts),
    do: [{:text, binary_part(text, from, i - from), pos(ctx, from)} | parts]

  defp pos(ctx, offset), do: Map.put(position(ctx, offset), :offset, offset)

  # The offset of the `}` that closes a hole, outside strings.
  defp close(text, i, _depth) when i >= byte_size(text), do: :error

  defp close(text, i, depth) do
    case binary_part(text, i, 1) do
      "}" when depth == 0 -> {:ok, i}
      "}" -> close(text, i + 1, depth - 1)
      "{" -> close(text, i + 1, depth + 1)
      "\"" -> close(text, skip_string(text, i + 1), depth)
      _ -> close(text, i + 1, depth)
    end
  end

  defp skip_string(text, i) when i >= byte_size(text), do: i

  defp skip_string(text, i) do
    case binary_part(text, i, 1) do
      "\\" -> skip_string(text, i + 2)
      "\"" -> i + 1
      _ -> skip_string(text, i + 1)
    end
  end

  @doc """
  The byte ranges of the `{...}` holes of a text, `[{start, stop}]` with
  the braces. An unclosed hole runs to the end. For the highlighter: it
  parses nothing.
  """
  def holes(text) when is_binary(text), do: holes(text, 0, [])

  defp holes(text, i, acc) when i >= byte_size(text), do: Enum.reverse(acc)

  defp holes(text, i, acc) do
    case binary_part(text, i, 1) do
      "{" ->
        case close(text, i + 1, 0) do
          {:ok, stop} -> holes(text, stop + 1, [{i, stop + 1} | acc])
          :error -> Enum.reverse([{i, byte_size(text)} | acc])
        end

      _ ->
        holes(text, i + 1, acc)
    end
  end

  @doc """
  The position in the file (`%{line: line, column: column}`) of the
  character at byte `offset` of the value's text.
  """
  def position(ctx, offset) do
    prefix = binary_part(ctx.text, 0, min(offset, byte_size(ctx.text)))

    case String.split(prefix, "\n") do
      [one] ->
        %{line: ctx.line, column: ctx.column + String.length(one)}

      lines ->
        %{
          line: ctx.line + length(lines) - 1,
          column: ctx.indentation + String.length(List.last(lines)) + 1
        }
    end
  end

  @doc """
  Parses `source`, the text at byte `offset` of the value, as a Pyro
  expression in place: the expression and the errors have their positions
  in the file. Returns `{:ok, %Pyro.Template.Expr{}}` or `{:error,
  message, %{line: line, column: column}}`.
  """
  def expr(ctx, offset, source) do
    at = position(ctx, offset)

    if String.trim(source) == "" do
      {:error, "An expression is missing here.", at}
    else
      case Pyro.Template.Parser.expression(source,
             file: ctx[:file] || "nofile",
             line: at.line,
             column: at.column,
             indentation: ctx[:indentation] || 0
           ) do
        {:ok, e} -> {:ok, e}
        {:error, error} -> {:error, error.message, Map.take(error, [:line, :column])}
      end
    end
  end

  @doc """
  The module that an alias written in a value names (`["Batch"]`, or
  `["Production", "Batch"]`): expanded by the `alias`es of the template's
  module (`ctx.env`), as Elixir expands it there, which also counts the
  alias as used. Without an environment (the formatter), the segments as
  written (`Module.concat/1`).

      iex> Pyro.Template.Syntax.module(%{env: nil}, ["Acme", "Batch"])
      Acme.Batch
  """
  def module(ctx, segments) when is_list(segments) do
    atoms = Enum.map(segments, &if(is_atom(&1), do: &1, else: String.to_atom(&1)))

    case ctx[:env] do
      %Macro.Env{} = env -> Macro.expand({:__aliases__, [], atoms}, env)
      _ -> Module.concat(atoms)
    end
  end

  @doc """
  The byte offset where an expression that starts at `offset` ends: the
  first of `stops` (characters, such as `[?#, ?\\n]`) outside brackets
  and strings, or the end of the text. For an expression in place,
  such as an action before a `# help` comment.
  """
  def expr_end(text, offset, stops), do: expr_end(text, offset, stops, 0)

  defp expr_end(text, i, _stops, _depth) when i >= byte_size(text), do: byte_size(text)

  defp expr_end(text, i, stops, depth) do
    <<c>> = binary_part(text, i, 1)

    cond do
      depth == 0 and c in stops -> i
      c in [?(, ?[, ?{] -> expr_end(text, i + 1, stops, depth + 1)
      c in [?), ?], ?}] -> expr_end(text, i + 1, stops, max(depth - 1, 0))
      c == ?" -> expr_end(text, skip_string(text, i + 1), stops, depth)
      true -> expr_end(text, i + 1, stops, depth)
    end
  end

  @doc """
  An expression formatted by the Elixir formatter (`Code.format_string!/2`
  with `opts`, the formatter's), for `c:format/2`; its source as written
  when it does not format.
  """
  def format_expr(%Expr{source: source}, opts \\ []) do
    source
    |> Code.format_string!(Keyword.take(opts, [:line_length, :locals_without_parens]))
    |> IO.iodata_to_binary()
  rescue
    _ -> source
  end

  @doc "A hole, `{expr}`, its expression formatted (`format_expr/2`), for `c:format/2`."
  def hole(%Expr{} = e, opts \\ []), do: "{" <> format_expr(e, opts) <> "}"
end
