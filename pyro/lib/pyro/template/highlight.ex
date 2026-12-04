defmodule Pyro.Template.Highlight do
  @moduledoc """
  The highlight tokens of a `~PYRO` template, for syntax highlighters.

  `tokens/1` lexes a template into byte ranges with a highlight scope, the
  names that tree-sitter highlight queries use (`tag`, `tag.attribute`,
  `tag.delimiter`, `string`, `comment`...), so a highlighter's themes color
  them. The Elixir inside each `{...}` is a `:elixir` range, for the
  highlighter to color as Elixir. Bytes in no range are plain text.

  It is a lexer, not the parser: it never fails, so a template that does not
  compile still highlights while it is being written.

  The value of a directive with a custom syntax (`Pyro.Template.Syntax`),
  Pyro's own `:keys` and `:shortcut` and those of `extensions: [...]`
  (`Pyro.Template.Extension`), is highlighted by its syntax's
  `highlight/1`, and its `{...}` holes are `:elixir` ranges, as in the rest
  of the template.
  """

  @typedoc "A byte range of the source with its scope, or Elixir to highlight."
  @type token :: {non_neg_integer(), non_neg_integer(), String.t() | :elixir}

  @doc """
  The tokens of `source`, in order and without overlaps.

      iex> Pyro.Template.Highlight.tokens(~s(<b :if={x}>hi</b>))
      [
        {0, 1, "tag.delimiter"},
        {1, 2, "tag"},
        {3, 6, "keyword.directive"},
        {6, 7, "operator"},
        {7, 8, "punctuation.special"},
        {8, 9, :elixir},
        {9, 10, "punctuation.special"},
        {10, 11, "tag.delimiter"},
        {13, 15, "tag.delimiter"},
        {15, 16, "tag"},
        {16, 17, "tag.delimiter"}
      ]

  """
  def tokens(source, opts \\ []) when is_binary(source) do
    tokens = source |> text(0, []) |> Enum.reverse()

    # Pyro's own directives with a syntax (`:keys`, `:shortcut`) are always known.
    syntax_values(tokens, source, Keyword.get(opts, :extensions, []), [])
  end

  # Directives with a custom syntax ---------------------------------------------------

  defp syntax_values(
         [{a, b, "keyword.directive"} = name, {_, _, "operator"} = eq, {s, e, "string"} | rest],
         src,
         extensions,
         acc
       ) do
    case syntax_of(binary_part(src, a, b - a), extensions) do
      nil ->
        syntax_values(rest, src, extensions, [{s, e, "string"}, eq, name | acc])

      syntax ->
        value = value_tokens(src, s, e, syntax)
        syntax_values(rest, src, extensions, Enum.reverse(value) ++ [eq, name | acc])
    end
  end

  defp syntax_values([token | rest], src, extensions, acc),
    do: syntax_values(rest, src, extensions, [token | acc])

  defp syntax_values([], _src, _extensions, acc), do: Enum.reverse(acc)

  defp syntax_of(":" <> name, extensions) do
    case Pyro.Template.Extension.lookup(extensions, name) do
      {_ext, %{syntax: syntax}} when syntax not in [:expr, :flag] -> syntax
      _ -> nil
    end
  rescue
    _ -> nil
  end

  defp syntax_of(_name, _extensions), do: nil

  # The quotes, the syntax's tokens shifted to the value, and the holes.
  defp value_tokens(src, s, e, syntax) do
    q = binary_part(src, s, 1)
    closed? = e - s >= 2 and binary_part(src, e - 1, 1) == q
    inner_stop = if closed?, do: e - 1, else: e
    text = binary_part(src, s + 1, inner_stop - s - 1)
    holes = Pyro.Template.Syntax.holes(text)

    hole_tokens =
      Enum.flat_map(holes, fn {a, b} ->
        closed_hole? = binary_part(text, b - 1, 1) == "}" and b - a >= 2
        inner_end = if closed_hole?, do: b - 1, else: b

        [{a, a + 1, "punctuation.special"}] ++
          if(inner_end > a + 1, do: [{a + 1, inner_end, :elixir}], else: []) ++
          if(closed_hole?, do: [{b - 1, b, "punctuation.special"}], else: [])
      end)

    inner =
      (syntax_tokens(syntax, text) |> outside(holes)) ++ hole_tokens

    inner =
      inner
      |> Enum.sort()
      |> Enum.reduce({[], 0}, fn {a, b, scope}, {acc, last} ->
        if a >= last, do: {[{a, b, scope} | acc], b}, else: {acc, last}
      end)
      |> elem(0)
      |> Enum.reverse()
      |> Enum.map(fn {a, b, scope} -> {a + s + 1, b + s + 1, scope} end)

    [{s, s + 1, "string"}] ++ inner ++ if(closed?, do: [{e - 1, e, "string"}], else: [])
  end

  # The syntax's tokens that are byte ranges of the text; none when it raises.
  defp syntax_tokens(syntax, text) do
    size = byte_size(text)

    for {a, b, scope} <- syntax.highlight(text),
        is_integer(a) and is_integer(b) and 0 <= a and a < b and b <= size,
        is_binary(scope) or scope == :elixir,
        do: {a, b, scope}
  rescue
    _ -> []
  end

  # The parts of tokens outside the holes.
  defp outside(tokens, holes) do
    Enum.flat_map(tokens, fn token -> Enum.reduce(holes, [token], &cut/2) end)
  end

  defp cut({ha, hb}, pieces) do
    for {a, b, scope} <- pieces,
        {x, y} <- [{a, min(b, ha)}, {max(a, hb), b}],
        x < y,
        do: {x, y, scope}
  end

  # Text --------------------------------------------------------------------------

  # Text between tags.
  defp text(src, i, acc) when i >= byte_size(src), do: acc

  defp text(src, i, acc) do
    case rest(src, i) do
      "<!--" <> _ ->
        stop = find(src, "-->", i + 4, 3)
        text(src, stop, [{i, stop, "comment"} | acc])

      "</:" <> _ ->
        close(src, i, 3, acc)

      "</" <> <<c, _::binary>> when c in ?a..?z or c in ?A..?Z or c == ?. ->
        close(src, i, 2, acc)

      "<:" <> _ ->
        open(src, i, 2, acc)

      "<" <> <<c, _::binary>> when c in ?a..?z or c in ?A..?Z or c == ?. ->
        open(src, i, 1, acc)

      "{" <> _ ->
        {i, acc} = expression(src, i, acc)
        text(src, i, acc)

      _ ->
        text(src, i + 1, acc)
    end
  end

  # `<name attrs...>` or `<name/>`, from the `<` (or `<:`) of `width` bytes.
  defp open(src, i, width, acc) do
    acc = [{i, i + width, "tag.delimiter"} | acc]
    {i, acc} = name(src, i + width, acc)
    attributes(src, i, acc)
  end

  defp close(src, i, width, acc) do
    acc = [{i, i + width, "tag.delimiter"} | acc]
    {i, acc} = name(src, i + width, acc)
    i = skip_space(src, i)

    case rest(src, i) do
      ">" <> _ -> text(src, i + 1, [{i, i + 1, "tag.delimiter"} | acc])
      _ -> text(src, i, acc)
    end
  end

  # A tag name: an HTML tag or slot (`tag`), or a component, whose module
  # segments are types and whose function is a function (`.icon`,
  # `Mod.icon`).
  defp name(src, i, acc) do
    stop = span(src, i, &name_char?/1)
    segments = src |> binary_part(i, stop - i) |> String.split(".")

    acc =
      case segments do
        [single] ->
          if component?(single), do: [{i, stop, "type"} | acc], else: tag_token(i, stop, acc)

        segments ->
          {_, acc} =
            segments
            |> Enum.with_index()
            |> Enum.reduce({i, acc}, fn {segment, index}, {at, acc} ->
              acc = if index > 0, do: [{at - 1, at, "punctuation.delimiter"} | acc], else: acc
              stop = at + byte_size(segment)
              scope = if component?(segment), do: "type", else: "function"
              acc = if segment == "", do: acc, else: [{at, stop, scope} | acc]
              {stop + 1, acc}
            end)

          acc
      end

    {stop, acc}
  end

  defp tag_token(i, i, acc), do: acc
  defp tag_token(i, stop, acc), do: [{i, stop, "tag"} | acc]

  defp component?(<<c, _::binary>>), do: c in ?A..?Z
  defp component?(_), do: false

  defp attributes(src, i, acc) do
    i = skip_space(src, i)

    case rest(src, i) do
      "" ->
        acc

      "/>" <> _ ->
        text(src, i + 2, [{i, i + 2, "tag.delimiter"} | acc])

      ">" <> _ ->
        text(src, i + 1, [{i, i + 1, "tag.delimiter"} | acc])

      "{" <> _ ->
        {i, acc} = expression(src, i, acc)
        attributes(src, i, acc)

      "<" <> _ ->
        # An unclosed tag; the next tag starts here.
        text(src, i, acc)

      _ ->
        stop = max(span(src, i, &attribute_char?/1), i + 1)
        scope = if binary_part(src, i, 1) == ":", do: "keyword.directive", else: "tag.attribute"
        acc = [{i, stop, scope} | acc]
        value(src, skip_space(src, stop), acc)
    end
  end

  defp value(src, i, acc) do
    case rest(src, i) do
      "=" <> _ ->
        acc = [{i, i + 1, "operator"} | acc]
        i = skip_space(src, i + 1)

        case rest(src, i) do
          <<q, _::binary>> when q in [?", ?'] ->
            stop = find(src, <<q>>, i + 1, 1)
            attributes(src, stop, [{i, stop, "string"} | acc])

          "{" <> _ ->
            {i, acc} = expression(src, i, acc)
            attributes(src, i, acc)

          _ ->
            stop = span(src, i, &attribute_char?/1)
            attributes(src, stop, tag_token_string(i, stop, acc))
        end

      _ ->
        attributes(src, i, acc)
    end
  end

  defp tag_token_string(i, i, acc), do: acc
  defp tag_token_string(i, stop, acc), do: [{i, stop, "string"} | acc]

  # `{...}`: the braces, and the Elixir between them. The closing brace is
  # the one that balances, outside strings and character literals.
  defp expression(src, i, acc) do
    acc = [{i, i + 1, "punctuation.special"} | acc]

    case balance(src, i + 1, 0) do
      {:closed, stop} ->
        acc = if stop > i + 1, do: [{i + 1, stop, :elixir} | acc], else: acc
        {stop + 1, [{stop, stop + 1, "punctuation.special"} | acc]}

      :open ->
        stop = byte_size(src)
        {stop, if(stop > i + 1, do: [{i + 1, stop, :elixir} | acc], else: acc)}
    end
  end

  defp balance(src, i, _depth) when i >= byte_size(src), do: :open

  defp balance(src, i, depth) do
    case rest(src, i) do
      "}" <> _ when depth == 0 -> {:closed, i}
      "}" <> _ -> balance(src, i + 1, depth - 1)
      "{" <> _ -> balance(src, i + 1, depth + 1)
      "?\\" <> <<_, _::binary>> -> balance(src, i + 3, depth)
      "?" <> <<_, _::binary>> -> balance(src, i + 2, depth)
      <<q, _::binary>> when q in [?", ?'] -> balance(src, skip_string(src, i + 1, q), depth)
      _ -> balance(src, i + 1, depth)
    end
  end

  defp skip_string(src, i, _q) when i >= byte_size(src), do: i

  defp skip_string(src, i, q) do
    case rest(src, i) do
      "\\" <> <<_, _::binary>> -> skip_string(src, i + 2, q)
      <<^q, _::binary>> -> i + 1
      _ -> skip_string(src, i + 1, q)
    end
  end

  defp rest(src, i) when i >= byte_size(src), do: ""
  defp rest(src, i), do: binary_part(src, i, byte_size(src) - i)

  # The end of `needle` after `from`, or the end of the source.
  defp find(src, needle, from, width) do
    case :binary.match(src, needle, scope: {from, byte_size(src) - from}) do
      {at, _} -> at + width
      :nomatch -> byte_size(src)
    end
  end

  defp span(src, i, fun) do
    case rest(src, i) do
      <<c, _::binary>> -> if fun.(c), do: span(src, i + 1, fun), else: i
      "" -> i
    end
  end

  defp skip_space(src, i), do: span(src, i, &(&1 in [?\s, ?\t, ?\n, ?\r]))

  defp name_char?(c), do: c in ?a..?z or c in ?A..?Z or c in ?0..?9 or c in [?_, ?-, ?., ?:]

  defp attribute_char?(c), do: c not in [?\s, ?\t, ?\n, ?\r, ?=, ?>, ?/, ?", ?', ?{, ?}, ?<]
end
