defmodule PyroManiac.Template.Ash.SolidBoards do
  @moduledoc """
  The Solid lowering of `:lanes` and `:range` (`PyroManiac.Template.Ash.Boards`),
  through the read of the node (`createRead` of `pyro-maniac-solid`):

      const readL4C9 = createRead({
        ...,
        sort: () => sortInput(["kanbanPriority"]),
        lanes: { field: "stage", rank: "kanbanPriority", values: [...], move: { rpc: "moveCardBatch", ... } },
      });

      <KanbanBoard lanes={readL4C9.lanes} onMoveCard={readL4C9.onMoveCard()} />

  A range read has `range: { start: "brewDate", end: "packageDate", item:
  {...} }`; the component gets `range={readL4C9.range()}`,
  `onRange={readL4C9.onRange()}`, and its period (and a Calendar's day)
  from `readL4C9.view("period")` and `readL4C9.onView("period", "period")`.

  A grouped range (`:group={:stage}`) has `group: { field: "stage", values:
  [...] }` (or `dynamic: true` and the relationship); the component gets
  `groups={readL4C9.groups()}`, `collapsed={readL4C9.collapsed()}` and
  `onGroupToggle={readL4C9.onGroupToggle()}`.

  An action on an event (`:on-move={run(schedule(detail(:id)), ...)}`) is
  a `createAction` in the setup, and the handler
  `runOnMoveL4C9.fromDetail("id", { brewDate: "start" }, {})`.
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr}
  alias PyroManiac.Template.Ash.Boards.{Group, Lanes, Range, Rows, Run, Tree}
  alias PyroManiac.Template.Ash.Solid

  @doc "The field paths that a board or a range read loads besides the template's."
  # A card and an item have a label (a calendar's title).
  def paths(%Component{ext: ext}) do
    Enum.flat_map(ext, fn
      %Directive{value: %Lanes{attribute: a, rank: r}} ->
        [[a], [r], [:label]]

      %Directive{value: %Range{start: s, end: e}} ->
        Enum.reject([[s], [e], [:label]], &(&1 == [nil]))

      %Directive{value: %Group{dynamic: true, attribute: a, field: f}} ->
        [[a], [f, :label]]

      %Directive{value: %Rows{group: %Group{dynamic: true, attribute: a, field: f}}} ->
        [[a], [f, :label]]

      %Directive{value: %Rows{group: %Group{attribute: a}}} ->
        [[a]]

      %Directive{value: %Tree{resource: resource}} ->
        %{scope: scope, attribute: rank} = PyroManiac.Ordering.Info.ordering(resource)
        [[scope], [rank], [:label]]

      %Directive{value: %Group{attribute: a}} ->
        [[a]]

      _ ->
        []
    end)
  end

  def paths(_node), do: []

  @doc "The sort texts before the read's own: a board's cards by their rank."
  def sort(%Component{ext: ext}) do
    Enum.flat_map(ext, fn
      %Directive{value: %Lanes{rank_client: rank}} -> [rank]
      %Directive{value: %Tree{rank: rank}} -> [rank]
      _ -> []
    end)
  end

  def sort(_node), do: []

  @doc "The options of `createRead` for a board or a range."
  def read_options(%Component{ext: ext}, ctx) do
    Enum.flat_map(ext, fn
      %Directive{value: %Lanes{} = l} -> ["lanes: " <> lanes_ts(l, rows_of(ext), ctx)]
      %Directive{value: %Range{} = r} -> ["range: " <> range_ts(r)]
      %Directive{value: %Group{} = g} -> ["group: " <> group_ts(g)]
      %Directive{value: %Tree{} = t} -> ["tree: " <> tree_ts(t, ext)]
      _ -> []
    end)
  end

  def read_options(_node, _ctx), do: []

  defp lanes_ts(%Lanes{} = l, rows, ctx) do
    %{
      "resource" => inspect(l.resource),
      "field" => l.client,
      "rank" => l.rank_client,
      "dynamic" => l.dynamic,
      "values" => l.values,
      "move" => %{"rpc" => l.move_rpc, "target" => l.target, "placement" => l.placement}
    }
    |> then(&if(rows, do: Map.put(&1, "rows", rows_ts(rows)), else: &1))
    |> then(
      &if(l.presence,
        do:
          Map.put(&1, "presence", %{
            "action" => l.presence.action,
            "channel" => PyroManiac.Template.Ash.SolidLive.channel(ctx)
          }),
        else: &1
      )
    )
    |> then(&if(l.manage, do: Map.put(&1, "manage", manage_ts(l.manage, ctx)), else: &1))
    |> Jason.encode!()
  end

  defp manage_ts(m, ctx) do
    %{
      "resource" => inspect(m.resource),
      "channel" => PyroManiac.Template.Ash.SolidLive.channel(ctx),
      "create" => m.create,
      "update" => m.update,
      "destroy" => m.destroy,
      "move" => m.move,
      "name" => m.name,
      "confirm" => m.confirm
    }
    |> then(
      &if(m.presence && m.move,
        do: Map.put(&1, "presence", %{"action" => m.presence.action}),
        else: &1
      )
    )
  end

  defp rows_of(ext),
    do: Enum.find_value(ext, fn d -> match?(%Rows{}, d.value) && d.value end)

  # The rows of a board: the attribute's client name (`attribute`, the
  # companion's `options` field for a `belongs_to`) besides the groups'.
  defp rows_ts(%Rows{group: g}) do
    %{
      "field" => g.client,
      "attribute" => Atom.to_string(g.attribute),
      "dynamic" => g.dynamic,
      "relationship" => g.relationship,
      "values" => g.values
    }
  end

  # A tree: the parent and the rank, and with `:reorder` the move.
  defp tree_ts(%Tree{} = t, ext) do
    move =
      Enum.find_value(ext, fn
        %Directive{name: :reorder, value: %{rpc: rpc} = m} ->
          %{"rpc" => rpc, "target" => m.target, "placement" => m.placement}

        _ ->
          nil
      end)

    Jason.encode!(%{
      "resource" => inspect(t.resource),
      "parent" => t.parent,
      "rank" => t.rank,
      "move" => move
    })
  end

  defp group_ts(%Group{} = g) do
    Jason.encode!(%{
      "field" => g.client,
      "dynamic" => g.dynamic,
      "relationship" => g.relationship,
      "values" => g.values
    })
  end

  defp range_ts(%Range{} = r) do
    Jason.encode!(
      %{
        "start" => r.start_client,
        "end" => r.end_client,
        "window" => r.window,
        "item" =>
          %{"start" => Atom.to_string(r.start_key)}
          |> put_key("end", r.end_key)
          |> put_key("title", r.title_key)
          |> put_key("allDay", r.all_day_key)
      }
      |> put_view("period", r.period)
      |> then(&if(r.date, do: Map.put(&1, "date", Atom.to_string(r.date.prop)), else: &1))
    )
  end

  defp put_key(map, _key, nil), do: map
  defp put_key(map, key, value), do: Map.put(map, key, Atom.to_string(value))

  defp put_view(map, _key, nil), do: map

  defp put_view(map, key, %{default: default}),
    do:
      Map.put(
        map,
        key,
        if(is_atom(default) and default != nil, do: Atom.to_string(default), else: default)
      )

  @doc """
  Lowers `:lanes`, `:range` and `:group` (the component's props and events
  read and set the read's lanes, range or groups), and a claimed `run(...)`
  in an `:on-*` (a `createAction` and its handler).
  """
  def lower(%Directive{value: %Run{} = run} = d, %Component{} = node, ctx) do
    {setup, attr} = run_lines(d, run, ctx)

    %{
      node: put_attrs(node, [attr]),
      setup: setup,
      imports: [~s(import { createAction } from "#{Solid.package()}";)]
    }
  end

  def lower(%Directive{name: :reorder}, %Component{} = node, _ctx) do
    read = Enum.find(node.ext, &(&1.name == :read))
    %{node: put_attrs(node, [{"on_move", helper("#{Solid.const(read)}.onMove")}])}
  end

  def lower(%Directive{value: value}, %Component{} = node, _ctx)
      when is_struct(value, Lanes) or is_struct(value, Range) or is_struct(value, Group) or
             is_struct(value, Rows) or is_struct(value, Tree) do
    read = Enum.find(node.ext, &(&1.name == :read))
    %{node: put_attrs(node, own_attrs(value, Solid.const(read)))}
  end

  def lower(_d, node, _ctx), do: %{node: node}

  defp own_attrs(%Lanes{event: event} = l, c) do
    if(event, do: [{"on_#{event}", helper("#{c}.onMoveCard")}], else: []) ++
      presence_attrs(l.presence, c) ++ manage_attrs(l.manage, c)
  end

  defp own_attrs(%Rows{prop: prop, add: nil}, c),
    do: [{Atom.to_string(prop), helper("#{c}.boardRows")}]

  defp own_attrs(%Rows{prop: prop, add: add}, c),
    do: [
      {Atom.to_string(prop), helper("#{c}.boardRows")},
      {Atom.to_string(add.options), helper("#{c}.rowOptions")},
      {"on_#{add.search}", helper("#{c}.onRowSearch")},
      {"on_#{add.event}", helper("#{c}.onAddRow")}
    ]

  defp own_attrs(%Tree{}, c), do: [{"on_toggle", helper("#{c}.onToggle")}]

  defp own_attrs(%Group{}, c),
    do: [
      {"groups", helper("#{c}.groups")},
      {"collapsed", helper("#{c}.collapsed")},
      {"on_group_toggle", helper("#{c}.onGroupToggle")}
    ]

  defp own_attrs(%Range{} = r, c) do
    [{Atom.to_string(r.prop), helper("#{c}.range")}] ++
      if(r.event, do: [{"on_#{r.event}", helper("#{c}.onRange")}], else: []) ++
      view_attrs(r.period, c) ++ view_attrs(r.date, c)
  end

  # A board's presence: the props of the moves of other users, and the
  # events of the user's own.
  defp presence_attrs(nil, _c), do: []

  defp presence_attrs(p, c) do
    [
      {Atom.to_string(p.prop), {:lit, :boolean, true}},
      {Atom.to_string(p.moving), helper("#{c}.moving")},
      {Atom.to_string(p.drops), helper("#{c}.remoteDrops")},
      {"on_#{p.pick_up}", helper("#{c}.onPickUp")},
      {"on_#{p.put_down}", helper("#{c}.onPutDown")}
    ] ++ if(p.drop_target, do: [{"on_#{p.drop_target}", helper("#{c}.onDropTarget")}], else: [])
  end

  # The lane management: the events whose action the lanes have.
  defp manage_attrs(nil, _c), do: []

  defp manage_attrs(m, c) do
    [
      {m.add, m.create, "onAddLane"},
      {m.rename, m.update, "onRenameLane"},
      {m.cancel, m.update, "onCancelRename"},
      {m.move_event, m.move, "onMoveLane"},
      {m.menu, m.update || m.destroy, "onLaneMenu"}
    ]
    |> Enum.filter(fn {event, rpc, _} -> event && rpc end)
    |> Enum.map(fn {event, _, handler} -> {"on_#{event}", helper("#{c}.#{handler}")} end)
    |> Kernel.++(lane_presence_attrs(m, c))
  end

  # The moves of lanes: the lanes that other users move, and the user's own
  # steps. The board's `presence` prop is set by the cards' presence.
  defp lane_presence_attrs(%{presence: p, move: move}, c)
       when not is_nil(p) and not is_nil(move) do
    [
      {Atom.to_string(p.moving), helper("#{c}.movingLanes")},
      {"on_#{p.pick_up}", helper("#{c}.onPickUpLane")},
      {"on_#{p.put_down}", helper("#{c}.onPutDownLane")}
    ]
  end

  defp lane_presence_attrs(_m, _c), do: []

  defp view_attrs(nil, _c), do: []

  defp view_attrs(%{prop: prop, event: event, key: key}, c) do
    name = {:lit, :string, Atom.to_string(prop)}

    [
      {Atom.to_string(prop), helper("#{c}.view", [name])},
      {"on_#{event}", helper("#{c}.onView", [name, {:lit, :string, Atom.to_string(key)}])}
    ]
  end

  # The action on a component's event.
  defp run_lines(d, run, ctx) do
    const = Solid.const(d)
    name = "run" <> String.upcase(String.first(const)) <> String.slice(const, 1..-1//1)
    call = run.call

    options = [
      ~s(resource: #{Jason.encode!(inspect(call.resource))}),
      ~s(action: #{Jason.encode!(Atom.to_string(call.fun))}),
      ~s(rpc: #{Jason.encode!(call.rpc)}),
      ~s(kind: #{Jason.encode!(Atom.to_string(call.kind))}),
      ~s(name: #{Jason.encode!(PyroManiac.Template.Ash.Schema.short(call.resource))}),
      ~s(title: #{Jason.encode!(call.title)}),
      ~s(key: #{Jason.encode!("#{inspect(ctx[:module])}:#{name}")})
    ]

    lines = ["const #{name} = createAction({"] ++ Enum.map(options, &"  #{&1},") ++ ["});"]

    detail =
      {:map_lit, :map,
       Enum.map(run.detail, fn {client, key} ->
         {String.to_atom(client), {:lit, :string, Atom.to_string(key)}}
       end)}

    fixed =
      {:map_lit, :map, Enum.map(run.fixed, fn {client, t} -> {String.to_atom(client), t} end)}

    handler =
      helper("#{name}.fromDetail", [{:lit, :string, Atom.to_string(run.id)}, detail, fixed])

    {lines, {"on_#{run.event}", handler}}
  end

  defp helper(name, args \\ []), do: {:helper, :any, String.to_atom(name), args}

  defp put_attrs(node, pairs) do
    attrs =
      Enum.map(pairs, fn {name, typed} ->
        %Attr{
          name: name,
          value: %Expr{typed: typed, source: "", line: node.line, column: node.column},
          line: node.line,
          column: node.column
        }
      end)

    names = Enum.map(attrs, & &1.name)
    %{node | attrs: Enum.reject(node.attrs, &(&1.name in names)) ++ attrs}
  end
end
