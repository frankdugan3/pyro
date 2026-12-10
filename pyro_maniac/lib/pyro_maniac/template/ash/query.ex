defmodule PyroManiac.Template.Ash.Query do
  @moduledoc """
  A query of `:pm-read` or `:pm-get` (`PyroManiac.Template.Ash`), parsed from its
  clauses, one per line, in a fixed order:

      batches <- Batch.read
        where stage != :dumped and {f}
        sort {s}, -batch_number nils last
        page {pager}
        load recipe.name, quality_tests

    * the source: `name <- Resource.action(args)` (a read action of the
      resource, `Ash.Resource.Info.action/2`), or a relationship of
      a record, `name <- {b}.quality_tests`;
    * `where`: conditions on the resource's fields and paths, joined by
      `and`, `or` and `not`; a `{hole}` alone is a filter, ANDed in;
    * `sort`: holes, then fields, `-` for descending, `nils first` or
      `nils last`;
    * `page {pager}`, `page 25` or `limit 5`;
    * `load`: paths of fields to load besides those that the template
      reads, for what it cannot see (a value that runtime code reads), each
      `field` or a path through relationships and embedded records
      (`recipe.name`); a path that ends at a relationship or an embedded
      record loads all of its attributes.

  `:pm-get` takes the source, `where` and `load`.

  ## The tree

    * `source` - `%{type: :action, alias: ["Batch"], module: module,
      action: :read, args: [{key | nil, value}], at: pos}` (`module` is the
      alias expanded by the template module's `alias`es,
      `Pyro.Template.Syntax.module/2`) or `%{type: :relationship, subject:
      %Pyro.Template.Expr{}, relationship: :quality_tests, at: pos}`;
    * `where` - nil or a condition: `{:and, [c]}`, `{:or, [c]}`, `{:not,
      c}`, `{:cmp, op, path, value}` (`op` one of `:==`, `:!=`, `:<`,
      `:<=`, `:>`, `:>=`), `{:in, path, value, negated?}`, `{:call, fun,
      path, value | nil, pos}`, `{:filter, %Expr{}, pos}`, `{:truthy, path}`,
      `{:calc, path, [{argument, value}], pos}` (a calculation with arguments);
    * a path - `%{names: [atom], at: pos}`;
    * a value - `{:hole, %Expr{}, pos}`, `{:lit, kind, value, text, pos}`
      (`kind` one of `:atom`, `:integer`, `:float`, `:string`, `:date`,
      `:boolean`, `:nil`) or `{:list, [value], pos}`;
    * `sort` - `[{:hole, %Expr{}, pos} | {:field, path, :asc | :desc, nils}]`
      with `nils` `:first`, `:last` or nil;
    * `page` - nil, `{:hole, %Expr{}, pos}`, `{:size, n, pos}` or `{:limit,
      n, pos}`;
    * `load` - a list of paths.

  A `pos` is `%{line: line, column: column}` in the file.
  `PyroManiac.Template.Ash`'s `check` fills `resolved` with what it
  resolves (the resource, the action, the types).
  """

  alias Pyro.Template.Syntax
  alias PyroManiac.Template.Ash.Lexer

  defstruct [
    :kind,
    :name,
    :at,
    :source,
    :where,
    :resolved,
    :measure,
    sort: [],
    page: nil,
    load: []
  ]

  @functions ~w(is_nil contains string_starts_with string_ends_with has)
  @cmp %{"==" => :==, "!=" => :!=, "<" => :<, "<=" => :<=, ">" => :>, ">=" => :>=}
  @clauses ~w(where sort page limit load)

  @doc "The predicate functions of `where`."
  def functions, do: @functions

  # Parsing ---------------------------------------------------------------------

  @doc """
  Parses a query of `kind` (`:read` or `:get`) from the parts of
  `Pyro.Template.Syntax.parse/2`. Returns `{:ok, %Query{}}` or `{:error,
  message, pos}`.
  """
  def parse(parts, ctx, kind) do
    state = state(parts, ctx)
    {query, rest} = query(state.tokens, state, kind)

    case rest do
      [] -> {:ok, query}
      [t | _] -> fail("`#{text(t)}` is not a clause here. #{clause_help(kind)}", t)
    end
  catch
    {:syntax, message, offset} -> {:error, message, Syntax.position(ctx, offset)}
  end

  @measures ~w(count sum avg min max)

  @doc """
  Parses an aggregate of `:pm-aggregate` (`PyroManiac.Template.Ash.Grouped`): a
  measure, `of`, and a read's source and `where`:

      n <- count of Batch.late
      v <- sum volume_l of Batch.this_month where {f}

  The query has `kind: :read` and `measure: {kind, field | nil, pos}`.
  """
  def parse_aggregate(parts, ctx) do
    state = state(parts, ctx)

    {measure, tokens} =
      case state.tokens do
        [{:name, _, _, _} = n, {:op, "<-", _, _} = arrow | rest] ->
          {measure, rest} = measure(rest, state)
          {measure, [n, arrow | rest]}

        tokens ->
          {nil, tokens}
      end

    {query, rest} = query(tokens, state, :read)

    cond do
      rest != [] ->
        fail(
          "`#{text(hd(rest))}` is not a clause here. An aggregate takes `where` after its source.",
          hd(rest)
        )

      query.sort != [] or query.page != nil ->
        fail("An aggregate takes `where` after its source; no `sort`, `page` or `limit`.", 0)

      true ->
        {:ok, %{query | measure: measure}}
    end
  catch
    {:syntax, message, offset} -> {:error, message, Syntax.position(ctx, offset)}
  end

  @doc """
  Parses the generic action of `:pm-call` (`PyroManiac.Template.Ash.Call`): a
  name and an action of a resource, with its arguments:

      n <- Batch.stats
      n <- Batch.stats(days: {d})

  The query has `kind: :call` and no clause.
  """
  def parse_call(parts, ctx) do
    state = state(parts, ctx)

    case state.tokens do
      [{:name, _, _, _}, {:op, "<-", _, _} | _] -> :ok
      [t | _] -> fail("`:pm-call` starts with its name: `n <- Batch.stats`.", t)
      [] -> fail("`:pm-call` names a generic action: `n <- Batch.stats`.", 0)
    end

    {query, rest} = query(state.tokens, state, :read)
    {:ok, %{call_alone(query, rest) | kind: :call}}
  catch
    {:syntax, message, offset} -> {:error, message, Syntax.position(ctx, offset)}
  end

  defp call_alone(query, rest) do
    cond do
      rest != [] or query.where != nil or query.sort != [] or query.page != nil ->
        fail(
          "`:pm-call` names a generic action alone, with its arguments: `n <- Batch.stats(days: 7)`.",
          0
        )

      query.source.type != :action ->
        fail("`:pm-call` names a generic action of a resource: `n <- Batch.stats`.", 0)

      true ->
        query
    end
  end

  @doc """
  Parses a read's source alone, `Batch.last_month` (the `:pm-compare-to` of an

  aggregate): a query of kind `:read` named `name`, with no clause and no
  arguments.
  """
  def parse_source(parts, ctx, name) do
    state = state(parts, ctx)

    tokens =
      [{:name, Atom.to_string(name), 0, 0}, {:op, "<-", 0, 0}] ++ state.tokens

    {query, rest} = query(tokens, state, :read)

    cond do
      rest != [] ->
        fail(
          "`#{text(hd(rest))}` is not part of it: name a read alone, `Batch.last_month`.",
          hd(rest)
        )

      query.where != nil or query.sort != [] or query.page != nil ->
        fail("Name a read alone, `Batch.last_month`: the aggregate's `where` applies to it.", 0)

      match?(%{args: [_ | _]}, query.source) ->
        fail("Name a read without arguments, `Batch.last_month`.", 0)

      true ->
        {:ok, query}
    end
  catch
    {:syntax, message, offset} -> {:error, message, Syntax.position(ctx, offset)}
  end

  @doc "The text of a source alone (`parse_source/3`) for the formatter."
  def format_previous(%__MODULE__{} = q, opts) do
    [head | rest] = format(q, opts)
    [_name, source] = String.split(head, " <- ", parts: 2)
    [source | rest]
  end

  defp measure([{:name, "count", start, _}, {:name, "of", _, _} | rest], state),
    do: {{:count, nil, pos(state, start)}, rest}

  defp measure([{:name, kind, start, _}, {:name, field, _, _}, {:name, "of", _, _} | rest], state)
       when kind in @measures,
       do: {{String.to_atom(kind), String.to_atom(field), pos(state, start)}, rest}

  defp measure([t | _], _state),
    do:
      fail(
        "An aggregate starts with its measure and `of`: `n <- count of Batch.read`, `v <- sum volume_l of Batch.read` (#{Enum.join(@measures, ", ")}).",
        t
      )

  defp measure([], state),
    do: fail("An aggregate needs a measure: `n <- count of Batch.read`.", state.size)

  @doc "The text of an aggregate (`parse_aggregate/2`) for the formatter."
  def format_aggregate(%__MODULE__{measure: {kind, field, _}} = q, opts) do
    [head | rest] = format(%{q | measure: nil}, opts)
    [name, source] = String.split(head, " <- ", parts: 2)
    measure = if field, do: "#{kind} #{field}", else: "#{kind}"
    ["#{name} <- #{measure} of #{source}" | rest]
  end

  @doc false
  # The parser's state: the tokens, the holes by offset and the context.
  def state(parts, ctx) do
    holes = for {:expr, e, pos} <- parts, into: %{}, do: {pos.offset, e}
    tokens = Lexer.lex(ctx.text)

    case Enum.find(tokens, &match?({:error, _, _, _}, &1)) do
      nil -> :ok
      {:error, text, start, _} -> throw_or_error(text, start, ctx)
    end

    %{tokens: tokens, holes: holes, ctx: ctx, size: byte_size(ctx.text)}
  end

  defp throw_or_error(text, start, _ctx) do
    message =
      cond do
        String.starts_with?(text, ["'", "\""]) -> "This string has no closing quote."
        String.starts_with?(text, "~") -> "A date is written `~D[2026-12-01]`."
        true -> "`#{text}` is not part of the query syntax."
      end

    throw({:syntax, message, start})
  end

  @doc false
  def fail(message, {_, _, start, _}), do: throw({:syntax, message, start})
  def fail(message, offset) when is_integer(offset), do: throw({:syntax, message, offset})

  @doc false
  def pos(state, {_, _, start, _}), do: Syntax.position(state.ctx, start)
  def pos(state, offset) when is_integer(offset), do: Syntax.position(state.ctx, offset)

  defp text({:atom, t, _, _}), do: ":" <> t
  defp text({:string, t, _, _}), do: "'#{t}'"
  defp text({:key, t, _, _}), do: t <> ":"
  defp text({_, t, _, _}), do: t

  defp clause_help(:read),
    do:
      "A read takes `where`, `sort`, `page` or `limit`, and `load`, in that order, after its source."

  defp clause_help(:get), do: "A get takes `where` and `load` after its source."

  defp query([{:name, name, start, _} = t, {:op, "<-", _, _} | rest], state, kind) do
    if name in @clauses, do: fail("`#{name}` is a clause word; name the records otherwise.", t)
    {source, rest} = source(rest, state, start)
    {clauses, rest} = clauses(rest, state, kind, %{})

    query = %__MODULE__{
      kind: kind,
      name: String.to_atom(name),
      at: pos(state, t),
      source: source,
      where: clauses[:where],
      sort: Map.get(clauses, :sort, []),
      page: clauses[:page],
      load: Map.get(clauses, :load, [])
    }

    {query, rest}
  end

  defp query([{:name, _, _, _} = t | _], _state, kind),
    do: fail("A #{kind} starts with its name: `#{example(kind)}`.", t)

  defp query([t | _], _state, kind),
    do: fail("A #{kind} starts with its name: `#{example(kind)}`.", t)

  defp query([], state, kind),
    do: fail("A #{kind} starts with its name: `#{example(kind)}`.", state.size)

  defp example(:read), do: "batches <- Batch.read"
  defp example(:get), do: "batch <- Batch.read where id == {id}"

  # `Batch.read`, `Brewery.Batch.late(recipe: {r.id})`, `{b}.quality_tests`.
  defp source([{:hole, _, start, _}, {:punct, ".", _, _}, {:name, rel, _, _} | rest], state, _) do
    e = Map.fetch!(state.holes, start)

    {%{type: :relationship, subject: e, relationship: String.to_atom(rel), at: pos(state, start)},
     rest}
  end

  defp source([{:hole, _, start, _} | _], _state, _),
    do: fail("A relationship is read as `{record}.relationship`.", start)

  defp source([{:alias, _, start, _} | _] = tokens, state, _) do
    {segments, rest} = alias_segments(tokens, [])

    case rest do
      [{:punct, ".", _, _}, {:name, action, _, _} | rest] ->
        {args, rest} = call_args(rest, state)

        {%{
           type: :action,
           alias: segments,
           module: Syntax.module(state.ctx, segments),
           action: String.to_atom(action),
           args: args,
           at: pos(state, start)
         }, rest}

      _ ->
        fail(
          "The source names a read action of the resource: `#{Enum.join(segments, ".")}.read`.",
          start
        )
    end
  end

  defp source([t | _], _state, _),
    do: fail("The source is a read action (`Batch.read`) or a relationship (`{b}.tests`).", t)

  defp source([], state, _),
    do: fail("The source is missing after `<-`: `Batch.read`.", state.size)

  defp alias_segments(
         [{:alias, a, _, _}, {:punct, ".", _, _}, {:alias, _, _, _} = next | rest],
         acc
       ),
       do: alias_segments([next | rest], [a | acc])

  defp alias_segments([{:alias, a, _, _} | rest], acc), do: {Enum.reverse([a | acc]), rest}

  defp call_args([{:punct, "(", _, _}, {:punct, ")", _, _} | rest], _state), do: {[], rest}

  defp call_args([{:punct, "(", start, _} | rest], state) do
    {args, rest} = args(rest, state, [])

    case rest do
      [{:punct, ")", _, _} | rest] -> {args, rest}
      [t | _] -> fail("Arguments are separated by `,` and end with `)`.", t)
      [] -> fail("This `(` has no matching `)`.", start)
    end
  end

  defp call_args(rest, _state), do: {[], rest}

  defp args(tokens, state, acc) do
    {arg, rest} =
      case tokens do
        [{:key, key, _, _} | rest] ->
          {value, rest} = value(rest, state)
          {{String.to_atom(key), value}, rest}

        tokens ->
          {value, rest} = value(tokens, state)
          {{nil, value}, rest}
      end

    case rest do
      [{:punct, ",", _, _} | rest] -> args(rest, state, [arg | acc])
      rest -> {Enum.reverse([arg | acc]), rest}
    end
  end

  # The clauses, each once, in order.
  defp clauses([{:name, word, _, _} = t | rest], state, kind, acc) when word in @clauses do
    order = %{"where" => 0, "sort" => 1, "page" => 2, "limit" => 2, "load" => 3}
    key = if word == "limit", do: :page, else: String.to_atom(word)

    cond do
      kind == :get and word not in ["where", "load"] ->
        fail("`:pm-get` reads one record: it takes no `#{word}`.", t)

      Map.has_key?(acc, key) ->
        fail("`#{word}` is given twice#{if key == :page, do: " (with `page` or `limit`)"}.", t)

      Enum.any?(
        Map.keys(acc),
        &(Map.get(%{where: 0, sort: 1, page: 2, load: 3}, &1) > order[word])
      ) ->
        fail("`#{word}` comes before the clauses after it. #{clause_help(kind)}", t)

      true ->
        {value, rest} = clause(word, rest, state, t)
        clauses(rest, state, kind, Map.put(acc, key, value))
    end
  end

  defp clauses(rest, _state, _kind, acc), do: {acc, rest}

  defp clause("where", rest, state, t) do
    if rest == [] or match?([{:name, w, _, _} | _] when w in @clauses, rest),
      do: fail("`where` needs a condition.", t)

    condition(rest, state)
  end

  defp clause("sort", rest, state, t) do
    if rest == [] or match?([{:name, w, _, _} | _] when w in @clauses, rest),
      do: fail("`sort` needs a field: `sort -brew_date`.", t)

    sorts(rest, state, [])
  end

  defp clause("page", [{:hole, _, start, _} | rest], state, _t),
    do: {{:hole, Map.fetch!(state.holes, start), pos(state, start)}, rest}

  defp clause("page", [{:number, n, start, _} | rest], state, _t),
    do: {{:size, positive!(n, start), pos(state, start)}, rest}

  defp clause("page", _rest, _state, t),
    do: fail("`page` takes a Pagination's value (`page {pager}`) or a size (`page 25`).", t)

  defp clause("limit", [{:number, n, start, _} | rest], state, _t),
    do: {{:limit, positive!(n, start), pos(state, start)}, rest}

  defp clause("limit", _rest, _state, t), do: fail("`limit` takes a number: `limit 5`.", t)

  defp clause("load", [{:name, w, _, _} | _] = rest, state, _t) when w not in @clauses,
    do: load_paths(rest, state, [])

  defp clause("load", _rest, _state, t),
    do: fail("`load` needs a field: `load recipe.name, notes`.", t)

  defp load_paths(tokens, state, acc) do
    {p, rest} = path(tokens, state)

    case rest do
      [{:punct, ",", _, _} | rest] -> load_paths(rest, state, [p | acc])
      rest -> {Enum.reverse([p | acc]), rest}
    end
  end

  defp positive!(text, start) do
    case Integer.parse(text) do
      {n, ""} when n > 0 -> n
      _ -> fail("A size is a whole number above 0.", start)
    end
  end

  # Conditions ------------------------------------------------------------------

  @doc false
  def condition(tokens, state), do: or_condition(tokens, state)

  defp or_condition(tokens, state) do
    {first, rest} = and_condition(tokens, state)
    joined(rest, state, "or", [first], &and_condition/2, :or)
  end

  defp and_condition(tokens, state) do
    {first, rest} = unary(tokens, state)
    joined(rest, state, "and", [first], &unary/2, :and)
  end

  defp joined([{:name, word, _, _} | rest], state, word, acc, next, tag) do
    {c, rest} = next.(rest, state)
    joined(rest, state, word, [c | acc], next, tag)
  end

  defp joined(rest, _state, _word, [one], _next, _tag), do: {one, rest}
  defp joined(rest, _state, _word, acc, _next, tag), do: {{tag, Enum.reverse(acc)}, rest}

  defp unary([{:name, "not", _, _} | rest], state) do
    {c, rest} = unary(rest, state)
    {{:not, c}, rest}
  end

  defp unary(tokens, state), do: primary(tokens, state)

  defp primary([{:punct, "(", start, _} | rest], state) do
    {c, rest} = condition(rest, state)

    case rest do
      [{:punct, ")", _, _} | rest] -> {c, rest}
      _ -> fail("This `(` has no matching `)`.", start)
    end
  end

  defp primary([{:hole, _, start, _} | rest], state),
    do: {{:filter, Map.fetch!(state.holes, start), pos(state, start)}, rest}

  defp primary([{:name, fun, start, _}, {:punct, "(", _, _} | rest], state)
       when fun in @functions do
    {p, rest} = path(rest, state)

    {value, rest} =
      case {fun, rest} do
        {"is_nil", rest} ->
          {nil, rest}

        {_, [{:punct, ",", _, _} | rest]} ->
          value(rest, state)

        {_, _} ->
          fail("`#{fun}` takes a field and a value: `#{fun}(name, 'IPA')`.", start)
      end

    case rest do
      [{:punct, ")", _, _} | rest] ->
        {{:call, String.to_atom(fun), p, value, pos(state, start)}, rest}

      _ ->
        fail("`#{fun}(...)` ends with `)`.", start)
    end
  end

  # A calculation with arguments that gives a boolean:
  # `contains_value(value: {x})`.
  defp primary(
         [{:name, calc, start, _}, {:punct, "(", _, _}, {:key, _, _, _} | _] = tokens,
         state
       ) do
    [_, _ | rest] = tokens
    {args, rest} = calc_args(rest, state, calc, start, [])
    p = %{names: [String.to_atom(calc)], at: pos(state, start)}
    {{:calc, p, args, pos(state, start)}, rest}
  end

  defp primary([{:name, fun, start, _}, {:punct, "(", _, _} | _], _state),
    do:
      fail(
        "`#{fun}` is not a function of `where`, which has #{Enum.map_join(@functions, ", ", &"`#{&1}`")}. A calculation on the resource computes anything else.",
        start
      )

  defp primary([{:name, word, _, _} = t | _], _state) when word in @clauses,
    do: fail("A condition is missing before `#{word}`.", t)

  defp primary([{:name, _, _, _} | _] = tokens, state) do
    {p, rest} = path(tokens, state)

    case rest do
      [{:op, op, _, _} | rest] when is_map_key(@cmp, op) ->
        {v, rest} = value(rest, state)
        {{:cmp, Map.fetch!(@cmp, op), p, v}, rest}

      [{:name, "in", _, _} | rest] ->
        {v, rest} = list_or_hole(rest, state)
        {{:in, p, v, false}, rest}

      [{:name, "not", _, _}, {:name, "in", _, _} | rest] ->
        {v, rest} = list_or_hole(rest, state)
        {{:in, p, v, true}, rest}

      [{:op, op, _, _} = t | _] ->
        fail("`#{op}` is not an operator of `where`. #{operators_help()}", t)

      rest ->
        {{:truthy, p}, rest}
    end
  end

  defp primary([t | _], _state),
    do: fail("A condition starts with a field, `not`, `(`, a function or a `{filter}`.", t)

  defp primary([], state), do: fail("A condition is missing here.", state.size)

  defp calc_args([{:key, key, _, _} | rest], state, calc, start, acc) do
    {value, rest} = value(rest, state)
    acc = [{String.to_atom(key), value} | acc]

    case rest do
      [{:punct, ",", _, _} | rest] -> calc_args(rest, state, calc, start, acc)
      [{:punct, ")", _, _} | rest] -> {Enum.reverse(acc), rest}
      _ -> fail("`#{calc}(...)` takes its arguments by name and ends with `)`.", start)
    end
  end

  defp calc_args(_tokens, _state, calc, start, _acc),
    do: fail("`#{calc}(...)` takes its arguments by name: `#{calc}(name: {value})`.", start)

  defp operators_help,
    do:
      "They are `==`, `!=`, `<`, `<=`, `>`, `>=`, `in` and `not in`; a calculation on the resource computes anything else."

  @doc false
  def path([{:name, first, start, _} | rest], state) do
    {names, rest} = path_rest(rest, [first])
    {%{names: Enum.map(names, &String.to_atom/1), at: pos(state, start)}, rest}
  end

  def path([t | _], _state), do: fail("A field is missing here.", t)
  def path([], state), do: fail("A field is missing here.", state.size)

  defp path_rest([{:punct, ".", _, _}, {:name, n, _, _} | rest], acc),
    do: path_rest(rest, acc ++ [n])

  defp path_rest(rest, acc), do: {acc, rest}

  defp list_or_hole([{:hole, _, start, _} | rest], state),
    do: {{:hole, Map.fetch!(state.holes, start), pos(state, start)}, rest}

  defp list_or_hole([{:punct, "[", _, _} | _] = tokens, state), do: value(tokens, state)
  defp list_or_hole([t | _], _state), do: fail("`in` takes a list: `in [:a, :b]`.", t)
  defp list_or_hole([], state), do: fail("`in` takes a list: `in [:a, :b]`.", state.size)

  # Values ----------------------------------------------------------------------

  @doc false
  def value([{:hole, _, start, _} | rest], state),
    do: {{:hole, Map.fetch!(state.holes, start), pos(state, start)}, rest}

  def value([{:atom, a, start, _} | rest], state),
    do: {{:lit, :atom, String.to_atom(a), ":" <> a, pos(state, start)}, rest}

  def value([{:op, "-", start, _}, {:number, n, _, _} | rest], state) do
    {:lit, kind, v, text, _} = number(n, start, state)
    {{:lit, kind, -v, "-" <> text, pos(state, start)}, rest}
  end

  def value([{:number, n, start, _} | rest], state), do: {number(n, start, state), rest}

  def value([{:string, s, start, _} | rest], state),
    do: {{:lit, :string, s, "'#{s}'", pos(state, start)}, rest}

  def value([{:sigil, "~D[" <> _ = s, start, _} | rest], state) do
    date = binary_part(s, 3, byte_size(s) - 4)

    case Date.from_iso8601(date) do
      {:ok, _} -> {{:lit, :date, date, s, pos(state, start)}, rest}
      _ -> fail("`#{s}` is not a date: `~D[2026-12-01]`.", start)
    end
  end

  def value([{:sigil, s, start, _} | _], _state),
    do: fail("`#{s}` is not a value of the query syntax; a date is `~D[2026-12-01]`.", start)

  def value([{:name, b, start, _} | rest], state) when b in ["true", "false"],
    do: {{:lit, :boolean, b == "true", b, pos(state, start)}, rest}

  def value([{:name, "nil", start, _} | rest], state),
    do: {{:lit, nil, nil, "nil", pos(state, start)}, rest}

  def value([{:punct, "[", start, _} | rest], state) do
    {items, rest} = items(rest, state, [])

    case rest do
      [{:punct, "]", _, _} | rest] -> {{:list, items, pos(state, start)}, rest}
      _ -> fail("This `[` has no matching `]`.", start)
    end
  end

  def value([{:name, n, _, _} = t | _], _state),
    do:
      fail("`#{n}` is not a value: a value is a literal (`:a`, `1`, `'text'`) or a `{hole}`.", t)

  def value([t | _], _state), do: fail("A value is missing here.", t)
  def value([], state), do: fail("A value is missing here.", state.size)

  defp items([{:punct, "]", _, _} | _] = rest, _state, acc), do: {Enum.reverse(acc), rest}

  defp items(tokens, state, acc) do
    {v, rest} = value(tokens, state)

    case rest do
      [{:punct, ",", _, _} | rest] -> items(rest, state, [v | acc])
      rest -> {Enum.reverse([v | acc]), rest}
    end
  end

  defp number(n, start, state) do
    clean = String.replace(n, "_", "")

    if String.contains?(clean, "."),
      do: {:lit, :float, String.to_float(clean), n, pos(state, start)},
      else: {:lit, :integer, String.to_integer(clean), n, pos(state, start)}
  end

  # Sort ------------------------------------------------------------------------

  defp sorts(tokens, state, acc) do
    {item, rest} = sort_item(tokens, state)

    case rest do
      [{:punct, ",", _, _} | rest] -> sorts(rest, state, [item | acc])
      rest -> {Enum.reverse([item | acc]), rest}
    end
  end

  defp sort_item([{:hole, _, start, _} | rest], state),
    do: {{:hole, Map.fetch!(state.holes, start), pos(state, start)}, rest}

  defp sort_item([{:op, "-", _, _} | rest], state) do
    {p, rest} = path(rest, state)
    {nils, rest} = nils(rest)
    {{:field, p, :desc, nils}, rest}
  end

  defp sort_item(tokens, state) do
    {p, rest} = path(tokens, state)
    {nils, rest} = nils(rest)
    {{:field, p, :asc, nils}, rest}
  end

  defp nils([{:name, "nils", _, _}, {:name, w, _, _} | rest]) when w in ["first", "last"],
    do: {String.to_atom(w), rest}

  defp nils([{:name, "nils", _, _} = t | _]),
    do: fail("`nils` is followed by `first` or `last`.", t)

  defp nils(rest), do: {nil, rest}

  # Formatting ------------------------------------------------------------------

  @doc """
  The query as lines for the formatter: one line when it is short, else
  the source and one clause per line, indented.
  """
  def format(%__MODULE__{} = q, opts) do
    head = "#{q.name} <- #{format_source(q.source, opts)}"

    clauses =
      [
        q.where && "where " <> format_condition(q.where, opts, 0),
        q.sort != [] && "sort " <> Enum.map_join(q.sort, ", ", &format_sort(&1, opts)),
        q.page && format_page(q.page, opts),
        q.load != [] && "load " <> Enum.map_join(q.load, ", ", &format_path/1)
      ]
      |> Enum.filter(&is_binary/1)

    one = Enum.join([head | clauses], " ")

    if length(clauses) <= 1 and String.length(one) <= 60,
      do: [one],
      else: [head | Enum.map(clauses, &("  " <> &1))]
  end

  defp format_source(%{type: :relationship} = s, opts),
    do: Syntax.hole(s.subject, opts) <> ".#{s.relationship}"

  defp format_source(%{type: :action} = s, opts) do
    base = Enum.join(s.alias, ".") <> ".#{s.action}"

    case s.args do
      [] ->
        base

      args ->
        base <>
          "(" <>
          Enum.map_join(args, ", ", fn
            {nil, v} -> format_value(v, opts)
            {k, v} -> "#{k}: #{format_value(v, opts)}"
          end) <> ")"
    end
  end

  @doc false
  # Precedence: `or` 1, `and` 2, `not` 3.
  def format_condition({:or, cs}, opts, outer),
    do: wrap(Enum.map_join(cs, " or ", &format_condition(&1, opts, 1)), outer > 1)

  def format_condition({:and, cs}, opts, outer),
    do: wrap(Enum.map_join(cs, " and ", &format_condition(&1, opts, 2)), outer > 2)

  def format_condition({:not, c}, opts, _outer), do: "not " <> format_condition(c, opts, 3)

  def format_condition({:cmp, op, p, v}, opts, _),
    do: "#{format_path(p)} #{op} #{format_value(v, opts)}"

  def format_condition({:in, p, v, negated?}, opts, _),
    do: "#{format_path(p)} #{if negated?, do: "not in", else: "in"} #{format_value(v, opts)}"

  def format_condition({:call, fun, p, nil, _}, _opts, _), do: "#{fun}(#{format_path(p)})"

  def format_condition({:call, fun, p, v, _}, opts, _),
    do: "#{fun}(#{format_path(p)}, #{format_value(v, opts)})"

  def format_condition({:calc, p, args, _}, opts, _),
    do:
      "#{format_path(p)}(" <>
        Enum.map_join(args, ", ", fn {k, v} -> "#{k}: #{format_value(v, opts)}" end) <> ")"

  def format_condition({:filter, e, _}, opts, _), do: Syntax.hole(e, opts)
  def format_condition({:truthy, p}, _opts, _), do: format_path(p)

  defp wrap(text, true), do: "(" <> text <> ")"
  defp wrap(text, false), do: text

  @doc false
  def format_path(%{names: names}), do: Enum.join(names, ".")

  @doc false
  def format_value({:hole, e, _}, opts), do: Syntax.hole(e, opts)
  def format_value({:lit, _, _, text, _}, _opts), do: text

  def format_value({:list, items, _}, opts),
    do: "[" <> Enum.map_join(items, ", ", &format_value(&1, opts)) <> "]"

  defp format_sort({:hole, e, _}, opts), do: Syntax.hole(e, opts)

  defp format_sort({:field, p, dir, nils}, _opts) do
    (if(dir == :desc, do: "-", else: "") <> format_path(p)) <>
      if(nils, do: " nils #{nils}", else: "")
  end

  defp format_page({:hole, e, _}, opts), do: "page " <> Syntax.hole(e, opts)
  defp format_page({:size, n, _}, _opts), do: "page #{n}"
  defp format_page({:limit, n, _}, _opts), do: "limit #{n}"

  # Highlighting ----------------------------------------------------------------

  @keywords ~w(where sort page limit and or not in nils first last with)

  @doc """
  The highlight tokens of a query's text (`Pyro.Template.Syntax.highlight/1`):
  the name before `<-` is a variable, aliases are types, the action and
  the functions are functions, fields are properties. It never raises.
  """
  def highlight(text) do
    tokens = Lexer.lex(text)

    tokens
    |> Enum.with_index()
    |> Enum.flat_map(fn {{type, value, start, stop}, i} ->
      before = if i > 1, do: Enum.slice(tokens, i - 2, 2), else: Enum.take(tokens, i)
      next = Enum.at(tokens, i + 1)

      case scope(type, value, before, next) do
        nil -> []
        scope -> [{start, stop, scope}]
      end
    end)
  end

  defp scope(:hole, _, _, _), do: nil
  defp scope(:error, _, _, _), do: nil
  defp scope(:alias, _, _, _), do: "type"
  defp scope(:key, _, _, _), do: "property"
  defp scope(:atom, _, _, _), do: "constant"
  defp scope(:number, _, _, _), do: "number"
  defp scope(:string, _, _, _), do: "string"
  defp scope(:sigil, _, _, _), do: "string"
  defp scope(:op, _, _, _), do: "operator"
  defp scope(:punct, _, _, _), do: "punctuation.delimiter"

  # `before` holds the (up to) two tokens before this one.
  defp scope(:name, value, before, next) do
    cond do
      match?({:op, "<-", _, _}, next) -> "variable"
      value in ["true", "false", "nil"] -> "constant"
      value in @keywords -> "keyword"
      match?({:punct, "(", _, _}, next) -> "function"
      match?([{:alias, _, _, _}, {:punct, ".", _, _}], before) -> "function"
      true -> "property"
    end
  end
end
