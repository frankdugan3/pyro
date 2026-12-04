defmodule Pyro.Formatter.CSS do
  @moduledoc """
  Formats the content of `~CSS` sigils.

  The formatter parses the content with `Pyro.CSS` and prints the CST with
  fixed rules:

    * two spaces of indentation for each level
    * one declaration on each line, always with a `;`
    * one blank line between rules
    * one space after `:` and `,`, and around the combinators `>`, `+` and `~`
    * each comment stays with the node that follows it

  When the content has no line break, the output stays on one line, for
  example `~CSS":host { color: red; }"` or `~CSS"--space(3)"`. When the
  content does not parse, the formatter returns it unchanged.

  ## Options

    * `:sort_properties` - sorts the declarations of each rule into the order of
      `Pyro.Formatter.CSS.Order`. The default is `true`. The sort never changes
      the result of the CSS: properties of one family keep their source order,
      and the sort does not move a declaration across a nested rule.
    * `:migrate` - applies the migrations between Pyro major versions, as
      `mix format --migrate` does. There are no migrations yet, so this
      option has no effect.
  """

  @behaviour Pyro.Formatter.Kind

  alias Pyro.CSS.CST
  alias Pyro.CSS.CST.{AtRule, Block, Comment, Declaration, QualifiedRule, Stylesheet, Value}
  alias Pyro.Formatter.CSS.Order

  # Each migration is a function from CST to CST. `mix format --migrate` applies
  # them in order. Add a migration when the CSS Functions draft changes syntax.
  @migrations []

  @impl Pyro.Formatter.Kind
  def features, do: [sigils: [:CSS], extensions: []]

  @impl Pyro.Formatter.Kind
  def format(source, opts \\ []) when is_binary(source) do
    case Pyro.CSS.parse_stylesheet_or_value(source) do
      {:ok, cst} ->
        state = %{
          mode: if(String.contains?(source, "\n"), do: :lines, else: :inline),
          sort?: Keyword.get(opts, :sort_properties, true)
        }

        output = cst |> migrate(opts) |> print(state) |> IO.iodata_to_binary()

        if String.ends_with?(source, "\n") and output != "", do: output <> "\n", else: output

      {:error, _error} ->
        source
    end
  end

  defp migrate(cst, opts) do
    if opts[:migrate],
      do: Enum.reduce(@migrations, cst, fn migration, acc -> migration.(acc) end),
      else: cst
  end

  defp print(%Value{children: children}, _state), do: CST.value_to_string(children)

  defp print(%Stylesheet{children: children}, state),
    do: print_entries(entries(children, state), 0, state)

  # An entry is {leading_comments, node}. Comments at the end have node `nil`.
  defp entries(children, state) do
    {entries, pending} =
      Enum.reduce(children, {[], []}, fn
        %Comment{} = c, {acc, pending} -> {acc, [c | pending]}
        %Pyro.CSS.Token{}, acc -> acc
        node, {acc, pending} -> {[{Enum.reverse(pending), node} | acc], []}
      end)

    entries = Enum.reverse(entries)
    entries = if pending == [], do: entries, else: entries ++ [{Enum.reverse(pending), nil}]

    if state.sort?, do: sort(entries), else: entries
  end

  defp print_entries([], _depth, _state), do: []

  defp print_entries([first | rest], depth, state) do
    {acc, _prev} =
      Enum.reduce(rest, {[print_entry(first, depth, state)], first}, fn entry, {acc, prev} ->
        {[acc, separator(prev, entry, state), print_entry(entry, depth, state)], entry}
      end)

    acc
  end

  defp separator(_prev, _entry, %{mode: :inline}), do: " "

  defp separator({_, prev}, {_, next}, _state) do
    if statement?(prev) and statement?(next), do: "\n", else: "\n\n"
  end

  defp statement?(%Declaration{}), do: true
  defp statement?(%AtRule{block: nil}), do: true
  defp statement?(nil), do: true
  defp statement?(_), do: false

  defp print_entry({comments, node}, depth, state) do
    indent = indent(depth, state)
    comment_sep = if state.mode == :inline, do: " ", else: "\n"
    comments = Enum.map(comments, &[indent, comment(&1)])

    case node do
      nil ->
        Enum.intersperse(comments, comment_sep)

      node ->
        Enum.intersperse(comments ++ [[indent, print_node(node, depth, state)]], comment_sep)
    end
  end

  defp indent(_depth, %{mode: :inline}), do: ""
  defp indent(depth, _state), do: String.duplicate("  ", depth)

  defp comment(%Comment{text: text}), do: ["/*", text, "*/"]

  defp print_node(%Declaration{} = d, _depth, _state) do
    before = d.before_colon |> Enum.filter(&match?(%Comment{}, &1)) |> Enum.map(&comment/1)
    value = CST.value_to_string(d.value)
    value = if value == "", do: "", else: [" ", value]
    [d.raw, before, ":", value, important(d), ";"]
  end

  defp print_node(%QualifiedRule{prelude: prelude, block: block}, depth, state) do
    case CST.selector_to_string(prelude) do
      "" -> print_block(block, depth, state)
      selector -> [selector, " ", print_block(block, depth, state)]
    end
  end

  defp print_node(%AtRule{} = rule, depth, state) do
    prelude =
      case CST.value_to_string(rule.prelude) do
        "" -> ""
        prelude -> [" ", prelude]
      end

    tail = if rule.block, do: [" ", print_block(rule.block, depth, state)], else: ";"
    [rule.raw, prelude, tail]
  end

  defp important(%Declaration{important?: false}), do: ""

  defp important(%Declaration{important: tokens}) do
    if Enum.any?(tokens, &match?(%Comment{}, &1)) do
      [" ", CST.value_to_string(tokens)]
    else
      [" !", List.last(tokens).raw]
    end
  end

  defp print_block(%Block{children: children}, depth, state) do
    case entries(children, state) do
      [] ->
        "{}"

      entries when state.mode == :inline ->
        ["{ ", print_entries(entries, depth + 1, state), " }"]

      entries ->
        ["{\n", print_entries(entries, depth + 1, state), "\n", indent(depth, state), "}"]
    end
  end

  # Sorting. Only runs of adjacent declarations are sorted, so no declaration
  # moves across a nested rule or at-rule.
  defp sort(entries) do
    entries
    |> Enum.chunk_by(&match?({_, %Declaration{}}, &1))
    |> Enum.flat_map(fn
      [{_, %Declaration{}} | _] = run ->
        run |> split_barriers() |> Enum.flat_map(&merge_families/1)

      other ->
        other
    end)
  end

  # `all` sets every property, so nothing moves across it. It ends its segment,
  # and as an unknown property it also sorts last in that segment.
  defp split_barriers(run) do
    run
    |> Enum.chunk_while(
      [],
      fn {_, decl} = entry, acc ->
        if Order.family(decl.name) == :all,
          do: {:cont, Enum.reverse([entry | acc]), []},
          else: {:cont, [entry | acc]}
      end,
      fn acc -> {:cont, Enum.reverse(acc), []} end
    )
    |> Enum.reject(&(&1 == []))
  end

  # Each family keeps its source order. The merge takes the family head with the
  # smallest design order key, then the earliest source position.
  defp merge_families(run) do
    run
    |> Enum.with_index()
    |> Enum.group_by(fn {{_, decl}, _i} -> Order.family(decl.name) end)
    |> Map.values()
    |> merge([])
  end

  defp merge([], acc), do: Enum.reverse(acc)

  defp merge(queues, acc) do
    {[{entry, _i} | rest], q} =
      queues
      |> Enum.with_index()
      |> Enum.min_by(fn {[{{_, decl}, i} | _], _q} -> {Order.key(decl.name), i} end)

    queues = if rest == [], do: List.delete_at(queues, q), else: List.replace_at(queues, q, rest)
    merge(queues, [entry | acc])
  end
end
