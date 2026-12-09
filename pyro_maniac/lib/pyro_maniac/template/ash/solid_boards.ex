defmodule PyroManiac.Template.Ash.SolidBoards do
  @moduledoc """
  The Solid lowering of `:pm-lanes` and `:pm-visible-range` (`PyroManiac.Template.Ash.Boards`),
  through the read of the node (`createRead` of `pyro-maniac-solid`):

      const readL4C9 = createRead({
        ...,
        sort: () => sortInput(["kanbanPriority"]),
        lanes: { field: "stage", rank: "kanbanPriority", values: [...], move: { rpc: "moveCardBatch", ... } },
      });

      <KanbanBoard lanes={readL4C9.lanes} onMoveCard={readL4C9.onMoveCard()} />

  A board without rows, whose read paginates, has `perLane` (`per_lane` of
  `PyroManiac.KanBan`) and `count` in its `lanes`: each lane reads its
  first cards with its count, and the component's Load more
  (`onLoadMore={readL4C9.onLoadMore()}`) reads the next ones of a lane.
  Dynamic lanes read when the companion's lanes have come, and "No lane"
  has a read of its own.

  A range read has `range: { start: "brewDate", end: "packageDate", item:
  {...} }`; the component gets `range={readL4C9.range()}`,
  `onRange={readL4C9.onRange()}`, and its period (and a Calendar's day)
  from `readL4C9.view("period")` and `readL4C9.onView("period", "period")`.

  A grouped range (`:pm-group={:stage}`) has `group: { field: "stage", values:
  [...] }` (or `dynamic: true` and the relationship); the component gets
  `groups={readL4C9.groups()}`, `collapsed={readL4C9.collapsed()}` and
  `onGroupToggle={readL4C9.onGroupToggle()}`.

  An action on an event (`:on-move={pm_run(schedule(detail(:id)), ...)}`) is
  a `createAction` in the setup, and the handler
  `runOnMoveL4C9.fromDetail("id", { brewDate: "start" }, {})`. Its
  `prediction` (`PyroManiac.Template.Ash.Prediction`) also maps an input
  that takes the detail's `start` or `end` to the field that the `:pm-visible-range`
  binds it to, so the moved item stays where the user put it until the
  action answers.
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr}
  alias PyroManiac.Template.Ash.Boards.{Group, Lanes, Range, Rows, Run, Tree}
  alias PyroManiac.Template.Ash.{Query, Solid}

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
      %Directive{value: %Lanes{} = l} ->
        ["lanes: " <> lanes_ts(l, rows_of(ext), per_lane(l, ext), ctx)]

      %Directive{value: %Range{} = r} ->
        ["range: " <> range_ts(r, ctx)]

      %Directive{value: %Group{} = g} ->
        ["group: " <> group_ts(g)]

      %Directive{value: %Tree{} = t} ->
        ["tree: " <> tree_ts(t, ext)]

      _ ->
        []
    end)
  end

  def read_options(_node, _ctx), do: []

  # Each lane reads its first `per_lane` cards in rank order, with its count
  # when the action counts, and Load more reads its next ones: a board
  # without rows, whose read paginates and sets no page of its own (dynamic
  # lanes: the companion's lanes, then "No lane"). Else the read loads every
  # card.
  defp per_lane(%Lanes{per_lane: n}, ext) when is_integer(n) do
    with nil <- rows_of(ext),
         %Directive{value: %Query{page: nil, resolved: %{pagination: p}}}
         when p not in [nil, false] <- Enum.find(ext, &(&1.name == :read)) do
      %{"perLane" => n, "count" => p.countable not in [nil, false]}
    else
      _ -> nil
    end
  end

  defp per_lane(_lanes, _ext), do: nil

  defp lanes_ts(%Lanes{} = l, rows, per_lane, ctx) do
    %{
      "resource" => inspect(l.resource),
      "field" => l.client,
      "rank" => l.rank_client,
      "dynamic" => l.dynamic,
      "values" => l.values,
      "move" =>
        Map.merge(
          %{"rpc" => l.move_rpc, "target" => l.target, "placement" => l.placement},
          move_conflict(l.resource, PyroManiac.KanBan.Info.move_action!(l.resource))
        )
    }
    |> then(&if(rows, do: Map.put(&1, "rows", rows_ts(rows)), else: &1))
    |> Map.merge(per_lane || %{})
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

  # A tree: the parent and the rank, and with `:pm-reorder` the move.
  defp tree_ts(%Tree{} = t, ext) do
    move =
      Enum.find_value(ext, fn
        %Directive{name: :reorder, value: %{rpc: rpc} = m} ->
          Map.merge(
            %{"rpc" => rpc, "target" => m.target, "placement" => m.placement},
            move_conflict(t.resource, PyroManiac.Ordering.Info.ordering(t.resource)[:move_action])
          )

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

  # The version that a move sends (`conflicts`), and the read of the record
  # as it is now, for a conflict.
  defp move_conflict(resource, name) do
    action = name && Ash.Resource.Info.action(resource, name)

    case action && PyroManiac.Template.Ash.Actions.version(resource, action) do
      nil ->
        %{}

      version ->
        read = PyroManiac.Template.Ash.Actions.read_rpc(resource)
        if read, do: %{"version" => version, "read" => read}, else: %{"version" => version}
    end
  end

  defp group_ts(%Group{} = g) do
    Jason.encode!(%{
      "field" => g.client,
      "dynamic" => g.dynamic,
      "relationship" => g.relationship,
      "values" => g.values
    })
  end

  defp range_ts(%Range{} = r, ctx) do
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
      |> then(&if(r.datetimes == [], do: &1, else: Map.put(&1, "datetimes", r.datetimes)))
      |> put_view("period", r.period)
      |> then(&if(r.date, do: Map.put(&1, "date", Atom.to_string(r.date.prop)), else: &1))
      |> then(
        &if(r.presence,
          do:
            Map.put(&1, "presence", %{
              "action" => r.presence.action,
              "channel" => PyroManiac.Template.Ash.SolidLive.channel(ctx)
            }),
          else: &1
        )
      )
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
  Lowers `:pm-lanes`, `:pm-visible-range` and `:pm-group` (the component's props and events
  read and set the read's lanes, range or groups), and a claimed `pm_run(...)`
  in an `:on-*` (a `createAction` and its handler).
  """
  def lower(%Directive{value: %Run{} = run} = d, %Component{} = node, ctx) do
    {setup, attr} = run_lines(d, run, bound(run, node.ext), ctx)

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
    attrs = own_attrs(value, Solid.const(read)) ++ load_more_attrs(value, node.ext, read)
    %{node: put_attrs(node, attrs)}
  end

  def lower(_d, node, _ctx), do: %{node: node}

  # The component's Load more of a lane, when the lanes read their cards
  # page by page.
  defp load_more_attrs(%Lanes{load_more: event} = l, ext, read) when not is_nil(event) do
    if per_lane(l, ext),
      do: [{"on_#{event}", helper("#{Solid.const(read)}.onLoadMore")}],
      else: []
  end

  defp load_more_attrs(_value, _ext, _read), do: []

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
      view_attrs(r.period, c) ++ view_attrs(r.date, c) ++ range_presence_attrs(r.presence, c)
  end

  # The drags of other users on a time axis, and the user's own steps.
  defp range_presence_attrs(nil, _c), do: []

  defp range_presence_attrs(p, c) do
    [
      {Atom.to_string(p.prop), {:lit, :boolean, true}},
      {Atom.to_string(p.moving), helper("#{c}.movingItems")}
    ] ++
      if(p.drops, do: [{Atom.to_string(p.drops), helper("#{c}.itemDrops")}], else: []) ++
      [
        {"on_#{p.pick_up}", helper("#{c}.onPickUpItem")},
        {"on_#{p.put_down}", helper("#{c}.onPutDownItem")}
      ] ++
      if(p.drop_target, do: [{"on_#{p.drop_target}", helper("#{c}.onItemDropTarget")}], else: [])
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
    ] ++
      if(p.drops, do: [{Atom.to_string(p.drops), helper("#{c}.remoteLaneDrops")}], else: []) ++
      if(p.drop_target,
        do: [{"on_#{p.drop_target}", helper("#{c}.onLaneDropTarget")}],
        else: []
      )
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

  # The inputs of an event's `pm_run(...)` that take a key of the detail that
  # the component's `:pm-visible-range` binds to a field: the moved item's `start` is
  # the range's start field, its `end` the end field. The client keeps the
  # item where the user put it until the action answers, also when the
  # action's inputs are not named like the fields.
  defp bound(%Run{detail: detail}, ext) do
    case Enum.find_value(ext, &(match?(%Directive{value: %Range{}}, &1) && &1.value)) do
      %Range{} = r ->
        keys = [{r.start_key, r.start_client}, {r.end_key, r.end_client}]

        for {input, key} <- detail,
            {^key, field} when not is_nil(field) <- keys,
            into: %{},
            do: {input, field}

      _ ->
        %{}
    end
  end

  # The action on a component's event.
  defp run_lines(d, run, bound, ctx) do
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

    version = if call.version, do: [~s(version: #{Jason.encode!(call.version)})], else: []

    options =
      options ++
        version ++ PyroManiac.Template.Ash.SolidActions.record_options(call, true, bound)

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
