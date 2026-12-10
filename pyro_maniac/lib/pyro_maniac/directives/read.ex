defmodule PyroManiac.Directives.Read do
  @moduledoc """
  `:pm-read` reads a list of records through a read action of a resource.

      :pm-read="rows <- Resource.action(args) where ... sort ... page ... load ..."

  The value is a query (`PyroManiac.Template.Ash.Query`): a name, `<-`, the
  source (a read action of a resource with its arguments, by name or in
  order, or a to-many relationship of a record, `{b}.quality_tests`), and
  the optional clauses `where`, `sort`, `page` (or `limit`) and `load`.
  `{...}` holes take template values: a FilterBar's filter (`where {f}`), a
  DataTable's sort (`sort {table.sort}`), a Pagination's page
  (`page {pager}`). `where`, `sort`, `page` and `load` are typed against
  the resource and checked against its surface (`expose`): a field or an
  action outside it is an error that prints the `expose` line to add.

  The fields to load are inferred from what the template reads of the
  records (`PyroManiac.Template.Ash.Fields`). `load recipe.name, notes`
  loads paths that the template does not read itself, and adds them to the
  records' type.

  **Where:** an element or a component.

    * On a component with a `collection` (a DataTable, a KanbanBoard, a
      Calendar), it fills the collection, and the component's item slots
      (`:let`) get the records. The name is bound in the whole template to
      the read's state, when no other read takes the name: `name.rows`,
      `name.count` (with `page`), `name.loading`, `name.refreshing`,
      `name.error` and `name.has_more`.
    * On a chart (a component with a `measure`), it is the grouped measure
      of the chart (`PyroManiac.Template.Ash.Grouped`).
    * On an element, or a component without a collection (a Section), the
      name is the list of records for the subtree:
      `<div :pm-read="lines <- {s}.lines"><p :for={l <- lines}>`.

  **Companions:** `:pm-realtime` (how the read follows changes),
  `:pm-preload` (read ahead inside a closed `:if`), `:pm-column`,
  `:pm-group`, `:pm-lanes`, `:pm-visible-range` on its component.

  **Example** (Brewery, `pages/batches_page.ex`):

      <DataTable label="Batches" :pm-bind="table" :pm-selectable :pm-read="
        batches <- Batch.read
          where {f}
          sort {table.sort}, -batch_number
          page {pager}
      ">

  **Errors:** a source that is not a read action or a to-many
  relationship; a field, a sort or an action outside the resource's
  `expose`; a hole of the wrong type; a component's collection prop that
  the template also sets (`` `:pm-read` fills `rows` ``); a name that two
  reads bind differently.

  **Runtime:** `createRead` (`read.ts`) with the query of `query.ts`, over
  the AshTypescript RPC function of the action; a read of a tree and a
  board go through `views.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :read,
    syntax: PyroManiac.Template.Ash.ReadSyntax,
    on: [:element, :component],
    group: :lists,
    companions: [:realtime, :preload],
    runtime: ["read.ts", "query.ts", "views.ts"],
    doc:
      "Reads a list of records: `:pm-read=\"batches <- Batch.read where ... sort ... page ...\"`."

  alias Pyro.Template.Text
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.{Boards, Check, Grouped, Lists, Query, Solid}

  import PyroManiac.Directive, only: [error: 2]

  @impl true
  def check(%Directive{value: %Query{} = q} = d, node, env) do
    with {:ok, q} <- Check.query(q, env), do: check_read(d, q, node, env)
  end

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)

  @impl true
  def bound(:solid, d), do: Solid.bound(d)
  def bound(_target, _d), do: %{}

  # A checked read: a chart's measure, a component's collection, or a list.
  defp check_read(d, q, node, env) do
    record = q.resolved.record

    cond do
      Grouped.measure?(node, env) ->
        Grouped.check_chart(d, q, node, env)

      match?(%Component{}, node) ->
        with :ok <- Lists.check_expansion(d, node, env),
             {:ok, node, bindings} <- fill_collection(d, q, node, env, record),
             {:ok, node} <- Grouped.check_table(d, q, node, env),
             do: {:ok, node, bindings}

      true ->
        {:ok, Extension.put(node, %{d | value: q}), %{q.name => {:list, record}}}
    end
  end

  # A read on a component fills its `collection` with the read's rows, and
  # its `:pm-column` columns name fields of the read's resource.
  defp fill_collection(d, q, %Component{} = node, env, record) do
    with {:ok, node} <- Lists.check_fields(node, q.resolved.resource, q.resolved.action, env) do
      fill_rows(d, q, node, env, record)
    end
  end

  defp fill_rows(d, q, %Component{} = node, env, record) do
    ir = env[:component] && env.component.(node.module)
    name = inspect(node.module) |> String.split(".") |> List.last()

    case ir && ir.collections do
      [collection | _] ->
        prop = Atom.to_string(collection.name)

        if Enum.any?(node.attrs, &(&1.name == prop)) do
          {:error, [error(d, "`:pm-read` fills `#{prop}` of #{name}; remove `#{prop}=...`.")]}
        else
          hidden = Ash.hidden(d)

          {key, state} = state_field(node, record, env)
          node = with_tree(node, record, env, d)

          {:ok,
           Extension.put(%{node | attrs: node.attrs ++ [field_attr(prop, hidden, key, d)]}, %{
             d
             | value: q
           }), %{hidden => state}}
        end

      # A component without a collection (a Section): the name is the list of
      # records for its children and slot entries, as on an element.
      _ ->
        {:ok, Extension.put(node, %{d | value: q}), %{q.name => {:list, record}}}
    end
  end

  # A read of a tree on a TreeView: the tree's directive (`:tree`), which
  # the read's lowering takes.
  defp with_tree(node, record, env, d) do
    case Boards.tree(node, record, env) do
      nil ->
        node

      tree ->
        case Enum.split_with(node.ext, &(&1.name == :tree)) do
          {[written | _], rest} ->
            %{node | ext: rest ++ [%{written | value: tree}]}

          {[], _} ->
            directive = %Directive{
              name: :tree,
              extension: Ash,
              value: tree,
              line: d.line,
              column: d.column
            }

            %{node | ext: node.ext ++ [directive]}
        end
    end
  end

  # A board fills its lanes, a time axis its items, else the rows.
  defp state_field(node, record, env) do
    case Boards.state_field(node, record, env) do
      {key, type} ->
        {:map, fields} = Ash.read_state(record)
        {key, {:map, fields ++ [{key, type}]}}

      nil ->
        {:rows, Ash.read_state(record)}
    end
  end

  # `prop={hidden.key}`, at the directive's place.
  defp field_attr(prop, hidden, key, d) do
    meta = [line: d.line, column: d.column]
    quoted = {{:., meta, [{hidden, meta, nil}, key]}, [no_parens: true] ++ meta, []}

    %Attr{
      name: prop,
      value: %Expr{quoted: quoted, source: "#{hidden}.#{key}", line: d.line, column: d.column},
      line: d.line,
      column: d.column
    }
  end

  @doc false
  # A get's subtree renders once its record is found (`PyroManiac.Directives.Get`).
  def when_found(node, hidden, d) do
    meta = [line: d.line, column: d.column]
    quoted = {{:., meta, [{hidden, meta, nil}, :found]}, [no_parens: true] ++ meta, []}
    condition = %Expr{quoted: quoted, source: "#{hidden}.found", line: d.line, column: d.column}

    wrap = fn children -> Enum.map(children, &when_found_child(&1, condition)) end

    case node do
      %Component{} = c ->
        %{
          c
          | children: wrap.(c.children),
            slots:
              Enum.map(c.slots, fn %SlotEntry{} = s -> %{s | children: wrap.(s.children)} end)
        }

      %Element{} = e ->
        %{e | children: wrap.(e.children)}
    end
  end

  defp when_found_child(%Text{text: text} = t, condition) do
    if String.trim(text) == "",
      do: t,
      else: %Pyro.Template.If{condition: condition, then: t}
  end

  defp when_found_child(child, condition),
    do: %Pyro.Template.If{condition: condition, then: child}
end
