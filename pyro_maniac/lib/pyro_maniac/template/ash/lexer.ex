defmodule PyroManiac.Template.Ash.Lexer do
  @moduledoc """
  The tokens of the directive syntaxes of `PyroManiac.Template.Ash`
  (`:pm-read`, `:pm-get`, `:pm-to`): a value's text, with its `{...}` holes as one
  token each (`Pyro.Template.Syntax.holes/1`).

  A token is `{type, text, start, stop}`, the byte range of the value's
  text. Types:

    * `:hole` - a `{...}` hole;
    * `:name` - `batch_number`, `late?`;
    * `:alias` - `Batch`, `Brewery`;
    * `:key` - `recipe:`, a keyword's key (`text` without the colon);
    * `:atom` - `:dumped` (`text` without the colon);
    * `:number` - `12`, `2.5`;
    * `:string` - `'IPA'` or `"IPA"` (`text` without the quotes);
    * `:sigil` - `~D[2026-12-01]` (`text` as written);
    * `:op` - `<-`, `==`, `!=`, `<=`, `>=`, `<`, `>`, `-`;
    * `:punct` - `(`, `)`, `[`, `]`, `,`, `.`;
    * `:error` - a character that no token starts with, or an unclosed
      string or sigil.

  It never raises: the highlighter lexes values that are being typed.

      iex> PyroManiac.Template.Ash.Lexer.lex("b <- Batch.late where x == :y")
      [
        {:name, "b", 0, 1},
        {:op, "<-", 2, 4},
        {:alias, "Batch", 5, 10},
        {:punct, ".", 10, 11},
        {:name, "late", 11, 15},
        {:name, "where", 16, 21},
        {:name, "x", 22, 23},
        {:op, "==", 24, 26},
        {:atom, "y", 27, 29}
      ]
  """

  alias Pyro.Template.Syntax

  @doc "The tokens of `text`, in order."
  def lex(text) when is_binary(text) do
    holes = Map.new(Syntax.holes(text))
    lex(text, 0, holes, [])
  end

  defp lex(text, i, _holes, acc) when i >= byte_size(text), do: Enum.reverse(acc)

  defp lex(text, i, holes, acc) do
    case Map.fetch(holes, i) do
      {:ok, stop} ->
        lex(text, stop, holes, [{:hole, binary_part(text, i, stop - i), i, stop} | acc])

      :error ->
        rest = binary_part(text, i, byte_size(text) - i)

        case token(rest) do
          {:space, len} ->
            lex(text, i + len, holes, acc)

          {type, value, len} ->
            lex(text, i + len, holes, [{type, value, i, i + len} | acc])
        end
    end
  end

  @ops ~w(<- == != <= >= < > -)
  @puncts ~w|( ) [ ] , .|

  # The tokens by pattern, in order. A pattern's value is its first
  # non-empty group, or the whole match (`number` keeps the whole).
  defp patterns do
    [
      {:space, ~r/^\s+/},
      {:key, ~r/^([a-z_][A-Za-z0-9_]*[?!]?):(?=\s|$|\{)/},
      {:name, ~r/^[a-z_][A-Za-z0-9_]*[?!]?/},
      {:alias, ~r/^[A-Z][A-Za-z0-9_]*/},
      {:atom, ~r/^:([A-Za-z_][A-Za-z0-9_]*[?!]?)/},
      {:number, ~r/^[0-9][0-9_]*(?:\.[0-9]+)?/},
      {:string, ~r/^'([^']*)'|^"([^"]*)"/},
      {:sigil, ~r/^~[A-Z]\[[^\]]*\]/}
    ]
  end

  defp token(rest) do
    case Enum.find_value(patterns(), &match(&1, rest)) do
      {:space, _value, len} -> {:space, len}
      nil -> other(rest)
      token -> token
    end
  end

  defp match({type, regex}, rest) do
    case Regex.run(regex, rest) do
      nil -> nil
      [whole] -> {type, whole, byte_size(whole)}
      [whole | groups] -> {type, Enum.find(groups, "", &(&1 != "")), byte_size(whole)}
    end
  end

  defp other(rest) do
    op = Enum.find(@ops, &String.starts_with?(rest, &1))
    punct = Enum.find(@puncts, &String.starts_with?(rest, &1))

    cond do
      op -> {:op, op, byte_size(op)}
      punct -> {:punct, punct, 1}
      String.starts_with?(rest, ["'", "\"", "~"]) -> {:error, rest, byte_size(rest)}
      true -> error_char(rest)
    end
  end

  defp error_char(<<c::utf8, _::binary>>), do: {:error, <<c::utf8>>, byte_size(<<c::utf8>>)}
  defp error_char(<<c, _::binary>>), do: {:error, <<c>>, 1}
end
