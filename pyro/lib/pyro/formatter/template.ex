defmodule Pyro.Formatter.Template do
  @moduledoc """
  Formats the content of `~PYRO` sigils.

  It follows the rules of Phoenix's HEEx formatter
  (`Phoenix.LiveView.HTMLFormatter`), with its own parser
  (`Pyro.Template.Parser` in `format: true` mode), because `~PYRO` has
  Pyro's attributes and `<:slot>` outlets:

    * Block elements go on their own lines; inline elements (`span`, `a`,
      `button`, `kbd`, `<:slot>`, ...) stay on the line of the text around
      them, so no whitespace that renders is added or removed.
    * Attributes stay on one line when the tag fits, else each goes on its
      own line. Attributes that were each on their own line stay so.
      `:if` and `:else` come first; the others keep their order.
    * Expressions are formatted with the Elixir formatter, and
      `attr={"text"}` becomes `attr="text"`.
    * Intentional newlines stay, at most one blank line in a row; comments
      stay as written.
    * The value of a directive with a custom syntax (`:keymap="..."`,
      `Pyro.Template.Syntax`) is written by its syntax's `format/2`: one
      line in the attribute, several lines each on its own line, indented
      under it. The formatter knows the extensions of the
      `template_extensions:` option in `.formatter.exs`; the values of
      other directives, and those that do not parse, stay as written.
    * An element with `:no-format` stays as written, its tag and content,
      as one with `phx-no-format` does in HEEx.

  A template that does not parse is left unchanged.
  """

  @behaviour Pyro.Formatter.Kind

  import Inspect.Algebra, except: [format: 2]

  alias Pyro.Template.{Attr, Comment, Element, Expr, Parser, Text}

  @inline ~w(a abbr b bdi bdo br button cite code data del dfn em i img input ins kbd label
             mark meter output progress q s samp select small span strong sub sup svg textarea
             time u var wbr :slot)

  @order %{":if" => 1, ":else" => 1}

  @impl true
  def features, do: [sigils: [:PYRO], extensions: []]

  @impl true
  def format(source, opts \\ []) when is_binary(source) do
    case Parser.parse(source, format: true) do
      {:ok, nodes} ->
        width = Keyword.get(opts, :line_length, 98)

        out =
          nodes
          |> block(opts)
          |> group()
          |> Inspect.Algebra.format(width)
          |> IO.iodata_to_binary()
          |> String.split("\n")
          |> Enum.map_join("\n", &String.trim_trailing/1)
          |> String.trim()
          |> put_raw(nodes)

        if String.ends_with?(source, "\n"), do: out <> "\n", else: out

      {:error, _} ->
        source
    end
  end

  # Siblings ------------------------------------------------------------------------

  defp block([], _opts), do: empty()

  defp block([head | tail], opts) do
    {type, doc} = head |> doc(opts) |> unfit_block()

    tail
    |> Enum.reduce({head, type, doc}, fn next, {prev, prev_type, prev_doc} ->
      {next_type, next_doc} = next |> doc(opts) |> unfit_block()

      doc =
        cond do
          prev_type == :inline and next_type == :inline ->
            concat([
              prev_doc,
              if(next_doc == empty(), do: "", else: inline_break(prev, next)),
              next_doc
            ])

          prev_type == :newline and next_type == :inline ->
            concat([prev_doc, line(), next_doc])

          next_type == :newline ->
            if newlines(next) > 1,
              do: concat([prev_doc, nest(line(), :reset), next_doc]),
              else: concat([prev_doc, next_doc])

          ends_with_space?(prev) or starts_with_space?(next) ->
            concat([prev_doc, break(""), next_doc])

          text?(prev) or text?(next) or (tag?(prev) and tag?(next)) ->
            concat([prev_doc, next_doc])

          true ->
            concat([prev_doc, break(""), next_doc])
        end

      {next, next_type, doc}
    end)
    |> elem(2)
    |> group()
  end

  defp inline_break(prev, next) do
    cond do
      block_tag?(prev) and not tag?(next) -> break(" ")
      ends_with_space?(prev) or starts_with_space?(next) -> flex_break(" ")
      true -> ""
    end
  end

  defp unfit_block({:block, doc}), do: {:block, force_unfit(doc)}
  defp unfit_block(other), do: other

  defp text?(%Text{}), do: true
  defp text?(_), do: false
  defp tag?(%Element{}), do: true
  defp tag?(_), do: false
  defp block_tag?(%Element{tag: tag, self_closing: false}), do: not inline?(tag)
  defp block_tag?(_), do: false

  defp starts_with_space?(%Text{text: t}) when t != "", do: :binary.first(t) in ~c"\s\t\n"
  defp starts_with_space?(_), do: false
  defp ends_with_space?(%Text{text: t}) when t != "", do: :binary.last(t) in ~c"\s\t\n"
  defp ends_with_space?(_), do: false

  defp newlines(%Text{text: t}), do: t |> String.graphemes() |> Enum.count(&(&1 == "\n"))

  defp inline?(tag), do: tag in @inline

  # Nodes ---------------------------------------------------------------------------

  defp doc(%Text{text: text}, _opts) do
    cond do
      String.trim(text) == "" and String.contains?(text, "\n") -> {:newline, empty()}
      String.trim(text) == "" -> {:inline, empty()}
      true -> {:inline, text_doc(text)}
    end
  end

  defp doc(%Comment{text: text}, _opts), do: {:block, string(text)}

  defp doc(%Expr{} = e, opts), do: {:inline, group(concat(["{", expr_doc(e, opts), "}"]))}

  # `:no-format`: a placeholder, which `put_raw/2` replaces with the
  # element as written once the lines are trimmed.
  defp doc(%Element{raw: raw} = el, _opts) when is_binary(raw),
    do: {if(inline?(el.tag), do: :inline, else: :block), string(raw_token(el))}

  defp doc(%Element{self_closing: true} = el, opts),
    do: {:inline, group(concat(["<#{el.tag}", attrs(el.attrs, " ", opts), "/>"]))}

  defp doc(%Element{} = el, opts) do
    {children, forced} = trim(el.children)
    inline? = inline?(el.tag) and not forced
    open = concat(["<#{el.tag}", attrs(el.attrs, "", opts), ">"])

    inner =
      case children do
        [] -> empty()
        _ when inline? -> block(children, opts)
        _ -> nest(concat(break(""), block(children, opts)), 2)
      end

    inner = if forced, do: force_unfit(inner), else: inner
    doc = group(concat([open, inner, if(inline?, do: empty(), else: break("")), "</#{el.tag}>"]))

    if inline?, do: {:inline, doc}, else: {:block, doc}
  end

  defp raw_token(%Element{line: line, column: column}), do: "\u0001#{line}:#{column}\u0001"

  defp put_raw(out, nodes) do
    Pyro.Template.reduce(nodes, out, fn
      %Element{raw: raw} = el, out when is_binary(raw) -> String.replace(out, raw_token(el), raw)
      _node, out -> out
    end)
  end

  # Whitespace at the start and end of an element's content goes; a newline
  # there means that the author put the content on its own lines.
  defp trim(children) do
    {children, first} = drop_edge(children)
    {reversed, last} = children |> Enum.reverse() |> drop_edge()
    children = Enum.reverse(reversed)
    {children, children != [] and (first or last)}
  end

  defp drop_edge([%Text{text: t} | rest] = list) do
    if String.trim(t) == "", do: {rest, String.contains?(t, "\n")}, else: {list, false}
  end

  defp drop_edge(list), do: {list, false}

  # Text: each line trimmed, one blank line kept between paragraphs.
  defp text_doc(text) do
    lines =
      text
      |> String.split(["\r\n", "\n"])
      |> Enum.map(&String.trim/1)
      |> Enum.drop_while(&(&1 == ""))
      |> Enum.reverse()
      |> Enum.drop_while(&(&1 == ""))
      |> Enum.reverse()

    lines
    |> Enum.chunk_by(&(&1 == ""))
    |> Enum.map(fn
      ["" | _] -> :blank
      chunk -> chunk
    end)
    |> Enum.reduce(empty(), fn
      :blank, acc ->
        concat([acc, nest(line(), :reset)])

      chunk, acc ->
        chunk
        |> Enum.map(&string/1)
        |> Enum.intersperse(line())
        |> concat()
        |> then(&if(acc == empty(), do: &1, else: concat([acc, line(), &1])))
    end)
  end

  # Attributes ----------------------------------------------------------------------

  defp attrs([], on_break, _opts), do: on_break
  defp attrs([attr], on_break, opts), do: concat([" ", attr(attr, opts), on_break])

  defp attrs(list, on_break, opts) do
    doc =
      list
      |> Enum.sort_by(&Map.get(@order, &1.name, 2))
      |> Enum.reduce(empty(), &concat([&2, break(" "), attr(&1, opts)]))
      |> nest(2)
      |> concat(break(on_break))

    if distinct_lines?(list) or Enum.any?(list, &multiline?(&1, opts)),
      do: doc |> force_unfit() |> group(),
      else: group(doc)
  end

  defp multiline?(%Attr{} = attr, opts),
    do: match?({:lines, [_, _ | _]}, syntax_lines(attr, opts))

  defp distinct_lines?(list),
    do: list |> Enum.map(& &1.line) |> Enum.uniq() |> length() == length(list)

  defp attr(%Attr{name: name, value: true}, _opts), do: name

  defp attr(%Attr{name: name, value: {:string, value}} = attr, opts) do
    case syntax_lines(attr, opts) do
      {:lines, [one]} ->
        string_attr(name, one)

      {:lines, lines} ->
        q = quote_for(Enum.join(lines, "\n"))
        body = lines |> Enum.map(&concat(line(), &1)) |> concat() |> nest(2)
        concat(["#{name}=#{q}", body, line(), q])

      :raw ->
        string_attr(name, value)
    end
  end

  defp attr(%Attr{name: name, value: %Expr{} = e}, opts) do
    case quoted(e) do
      {{:__block__, _, [string]}, []} when is_binary(string) ->
        if String.contains?(string, "\""),
          do: group(concat(["#{name}={", expr_doc(e, opts), "}"])),
          else: ~s(#{name}="#{string}")

      _ ->
        group(concat(["#{name}={", expr_doc(e, opts), "}"]))
    end
  end

  # A value in the quote it does not hold: `'` when it holds `"`.
  defp string_attr(name, value), do: ~s(#{name}=#{quote_for(value)}#{value}#{quote_for(value)})
  defp quote_for(value), do: if(String.contains?(value, "\""), do: "'", else: "\"")

  # The lines of a directive's value in its custom syntax, or `:raw`.
  defp syntax_lines(%Attr{name: ":" <> dname, value: {:string, text}} = attr, opts) do
    with {_ext, %{syntax: syntax} = spec} when syntax not in [:expr, :flag] <-
           Pyro.Template.Extension.lookup(extensions(opts), dname),
         ctx = %{
           name: spec.name,
           attr: ":" <> dname,
           text: text,
           file: "nofile",
           line: attr.value_line || 1,
           column: attr.value_column || 1,
           indentation: 0,
           env: nil
         },
         {:ok, parts} <- Pyro.Template.Syntax.split(text, ctx),
         {:ok, value} <- syntax.parse(parts, ctx),
         [_ | _] = lines <- syntax.format(value, opts) do
      {:lines, lines}
    else
      _ -> :raw
    end
  rescue
    _ -> :raw
  end

  defp syntax_lines(_attr, _opts), do: :raw

  defp extensions(opts),
    do: opts |> Keyword.get(:template_extensions, []) |> Enum.filter(&Code.ensure_loaded?/1)

  # Expressions -------------------------------------------------------------------

  defp quoted(%Expr{source: source, line: line, column: column}) do
    Code.string_to_quoted_with_comments!(source,
      literal_encoder: &{:ok, {:__block__, &2, [&1]}},
      token_metadata: true,
      unescape: false,
      line: line || 1,
      column: column || 1
    )
  end

  defp expr_doc(%Expr{} = e, opts) do
    {ast, comments} = quoted(e)
    Code.quoted_to_algebra(ast, Keyword.merge(opts, escape: false, comments: comments))
  end
end
