defmodule PyroManiac.Template.Ash.Boards do
  @moduledoc """
  The checks of `:pm-lanes` and `:pm-visible-range` (`PyroManiac.Template.Ash`): a board
  and a time axis over the records of a `:pm-read`.

    * `<KanbanBoard :pm-read="b <- Batch.read" :pm-lanes={:stage}>` groups the
      records into the lanes of the resource's board (`PyroManiac.KanBan`):
      the values of an enum attribute, or the records of a `belongs_to`'s
      destination. The component's `lanes` declaration names the prop of
      the lanes and the event that moves a card; a move runs the board's
      move action (`move_card`), which ranks the card in its new lane.
    * `<Calendar :pm-read="b <- Batch.read" :pm-visible-range={{:brew_date, :package_date}}>`
      (or one field, `:pm-visible-range={:due_on}`) limits the read to the days that
      the component shows: its `range` declaration names the prop of the
      loaded days and the event that asks for others. The component's
      period (its `period` prop and the event that sends it) and, on a
      Calendar, its `date` follow the user.

    * `<Gantt :pm-read="b <- Batch.read" :pm-visible-range={...} :pm-group={:stage}>` groups
      the items by an enum attribute or a `belongs_to` of the records: it
      fills the component's `groups` and each item's `group`.

  On a component with a `:pm-read`, an event may run an action on the record
  of its detail: `:on-move={run(schedule(detail(:id)), brew_date:
  detail(:start), package_date: detail(:end))}`. The extension claims
  `pm_run(...)` in any `:on-*` (`Pyro.Template.Extension.handlers/0`).
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr, Extension, Types}
  alias PyroManiac.Template.Ash.Actions
  alias PyroManiac.Template.Ash.Actions.Call
  alias PyroManiac.Template.Ash.{Query, Schema}

  defmodule Lanes do
    @moduledoc """
    A checked `:pm-lanes`: the lane `field` of the resource's board, the
    attribute that holds a card's lane (`attribute`, its `client` name),
    the rank (`rank`, `rank_client`), the static lanes (`values`,
    `[%{value:, label:, limit:}]`, `limit` nil for no limit) or `dynamic:
    true` (the companion's `lanes`, each with its limit), the RPC of the
    move action and the client names of its arguments, and the
    component's lanes prop and move event.

    `per_lane` is the number of cards that a lane reads at first and on
    each Load more (`per_lane` of `PyroManiac.KanBan`), and `load_more`
    the component's event that asks for more cards of a lane (nil: none).

    `presence` (nil when the component shows no moves of other users): the
    move action (`action`, its name, whose edit topic carries the moves)
    and the component's props and events of its reorder's `presence`
    (`prop`, `moving`, `drops`, `pick_up`, `put_down`, `drop_target`).

    `manage` (nil but for dynamic lanes that the component can manage): the
    lane resource (`resource`), the
    RPC functions of its `create`, `update`, `destroy` and
    `move` actions (nil when there is none, or it is not exposed), the
    client name of a lane's name (`name`), the confirmation of a delete
    (`confirm`), the component's events (`add`, `rename`, `cancel`,
    `move_event`, `menu`), and `presence` (nil when the lane reorder shows
    no moves of other users): the lane resource's move action (`action`)
    and the reorder's `prop`, `moving`, `drops`, `pick_up`, `put_down` and
    `drop_target` (`drops` and `drop_target` nil when it has none).
    """
    defstruct [
      :field,
      :resource,
      :attribute,
      :client,
      :rank,
      :rank_client,
      :move_rpc,
      :target,
      :placement,
      :prop,
      :event,
      :load_more,
      :per_lane,
      :presence,
      :manage,
      dynamic: false,
      values: []
    ]
  end

  defmodule Range do
    @moduledoc """
    A checked `:pm-visible-range`: the start and the end fields of the records (`end`
    nil for one field) and their client names, the keys of the
    component's item that take them (`start_key`, `end_key`) and its
    `title` (filled with the record's label), the component's range prop
    and event, its period (`{prop, event, key}`) and its day (`date`, the
    same; the prop that the `range` declaration names `date:`), and
    `window` (the component has no day of its own, a Gantt or a Timeline:
    the first range is four weeks before today to eight after), and
    `datetimes`, the client names of the fields that are date-times (the
    client bounds them by instants in the page's time zone, a date by
    days).

    `presence` (nil when the component shows no drags of other users, or
    its move event runs no update action of the resource): the action of
    the move event's `pm_run(...)` (`action`, its name, whose edit topic
    carries the drags) and the component's props and events of its `range`
    declaration (`prop`, `moving`, `drops`, `pick_up`, `put_down`,
    `drop_target`).
    """
    defstruct [
      :start,
      :end,
      :start_client,
      :end_client,
      :start_key,
      :end_key,
      :title_key,
      :all_day_key,
      :prop,
      :event,
      :period,
      :date,
      :item,
      :presence,
      window: false,
      datetimes: []
    ]
  end

  defmodule Group do
    @moduledoc """
    A checked `:pm-group`: the field that groups the items (`field`), the
    client name of the attribute that holds an item's group (`client`),
    and the groups: an enum's values in order (`values`, `[%{id:,
    label:}]`), or `dynamic: true` (a `belongs_to`: the records of the
    items, by the client name of the relationship, `relationship`, whose
    `label` names each group).
    """
    defstruct [:field, :client, :relationship, :attribute, dynamic: false, values: []]
  end

  defmodule Rows do
    @moduledoc """
    A checked `:pm-swimlanes` (swimlanes): the field of the rows as a `Group` (an
    enum's values, or `dynamic` for a `belongs_to`'s records) and the
    component's rows prop (`rows:` of its `lanes` declaration). For a
    `belongs_to`, the rows are the records of the cards, and `add` names
    the declaration's `add_row`, `row_search` and `row_options` (a search
    of the related resource's own read that adds an empty row), when it
    has them.
    """
    defstruct [:group, :prop, :add]
  end

  defmodule Tree do
    @moduledoc """
    The tree of a `:pm-read` on a TreeView: a resource with
    `PyroManiac.Ordering`'s `parent`, or a `belongs_to` of the resource to
    itself (`:pm-tree={:parent}`). The client names of the parent attribute
    (`parent`) and of the rank (`rank`, nil without the Ordering: the
    read's sort orders the siblings), and the attributes (`attributes`).
    A `:pm-reorder` beside it holds the move.
    """
    defstruct [:resource, :parent, :rank, attributes: []]
  end

  defmodule Run do
    @moduledoc """
    A checked `pm_run(...)` in an `:on-*` (`event`, the event as an atom): the
    action's call, the key of the record's id in the event's detail (`id`),
    the inputs from the detail (`detail`, `[{client, key}]`) and the fixed
    ones (`fixed`, `[{client, typed}]`).
    """
    defstruct [:event, :call, :id, detail: [], fixed: []]
  end

  defp err(%{line: l, column: c}, message), do: %{line: l, column: c, message: message}

  defp short(module), do: inspect(module) |> String.split(".") |> List.last()

  # `:pm-lanes` -------------------------------------------------------------------------

  @doc "Checks `:pm-lanes={:field}`: a component that declares `lanes`, with a `:pm-read` of a board."
  def check_lanes(%Directive{value: %Lanes{}}, node, _env), do: {:ok, node}

  def check_lanes(%Directive{value: %Expr{quoted: field}} = d, %Component{} = node, env)
      when is_atom(field) and field not in [nil, true, false] do
    ir = env[:component] && env.component.(node.module)

    with {:ok, decl} <- declaration(d, node, ir, :lanes),
         {:ok, resource} <- read_resource(d, node, ":pm-lanes"),
         {:ok, lanes} <- board(d, resource, field) do
      lanes = %{
        lanes
        | prop: decl.name,
          event: decl.event,
          load_more: Map.get(decl, :load_more),
          presence: board_presence(ir, decl, resource),
          manage: if(lanes.dynamic, do: manage(ir, resource, decl))
      }

      {:ok, Extension.put(node, %{d | value: lanes})}
    end
  end

  def check_lanes(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-lanes` names the lane field of the read's resource, on a board: `<KanbanBoard :pm-read=\"b <- Batch.read\" :pm-lanes={:stage}>`."
         )
       ]}

  defp board(d, resource, field) do
    name = Schema.short(resource)

    cond do
      not PyroManiac.KanBan.Info.has_kanban?(resource) ->
        {:error,
         [
           err(
             d,
             "#{name} is not a board: add `PyroManiac.KanBan` to its extensions, with `kan_ban do lane #{inspect(field)} ... end`."
           )
         ]}

      PyroManiac.KanBan.Info.lane!(resource) != field ->
        {:error,
         [
           err(
             d,
             "The lanes of #{name}'s board are `#{PyroManiac.KanBan.Info.lane!(resource)}` (its `kan_ban` `lane`), not `#{field}`."
           )
         ]}

      true ->
        move = PyroManiac.KanBan.Info.move_action!(resource)

        with {:ok, rpc} <- exposed_rpc(d, resource, move) do
          attribute = PyroManiac.KanBan.Info.lane_attribute!(resource)
          rank = PyroManiac.KanBan.Info.priority!(resource)
          dynamic? = PyroManiac.KanBan.Info.dynamic_lanes?(resource)

          {:ok,
           %Lanes{
             field: field,
             resource: resource,
             attribute: attribute,
             client: Schema.client(resource, attribute),
             rank: rank,
             rank_client: Schema.client(resource, rank),
             move_rpc: rpc,
             target: Schema.client_name(:target_id),
             placement: Schema.client_name(:placement),
             dynamic: dynamic?,
             per_lane: PyroManiac.KanBan.Info.per_lane(resource),
             values: if(dynamic?, do: [], else: static_lanes(resource))
           }}
        end
    end
  end

  # The moves of other users, when the component's move reorder shows them.
  defp board_presence(ir, decl, resource) do
    reorders = (ir && ir.reorder && ir.reorder.reorders) || []

    case Enum.find(reorders, &(&1.emit == decl.event and &1[:presence] != nil)) do
      nil ->
        nil

      %{presence: p} ->
        %{
          action: Atom.to_string(PyroManiac.KanBan.Info.move_action!(resource)),
          prop: p.prop,
          moving: p.moving,
          drops: p.drops,
          pick_up: p.pick_up,
          put_down: p.put_down,
          drop_target: p.drop_target
        }
    end
  end

  # The lane management of dynamic lanes: the exposed actions of the lane
  # resource, and the component's events. Nil when the component has none.
  defp manage(ir, resource, decl) do
    lanes = PyroManiac.KanBan.Info.lane_resource(resource)

    rpc = fn type ->
      with action when not is_nil(action) <- PyroManiac.KanBan.Info.lane_action(resource, type),
           %{} <- Schema.exposed(lanes, action) do
        Schema.rpc_function(lanes, action)
      else
        _ -> nil
      end
    end

    name =
      case PyroManiac.Resource.Info.default_label(lanes) do
        attribute when is_atom(attribute) and not is_nil(attribute) ->
          if Ash.Resource.Info.attribute(lanes, attribute), do: Schema.client(lanes, attribute)

        _ ->
          nil
      end

    manage = %{
      resource: lanes,
      create: if(name, do: rpc.(:create)),
      update: if(name, do: rpc.(:update)),
      destroy: rpc.(:destroy),
      move: rpc.(:move),
      name: name,
      confirm: confirm(PyroManiac.KanBan.Info.lane(resource).destroy_confirm),
      add: Map.get(decl, :add_lane),
      rename: Map.get(decl, :rename_lane),
      cancel: Map.get(decl, :cancel_rename),
      move_event: Map.get(decl, :move_lane),
      menu: Map.get(decl, :lane_menu),
      presence: lane_presence(ir, resource, Map.get(decl, :move_lane))
    }

    if Enum.any?([manage.add, manage.rename, manage.move_event, manage.menu]), do: manage
  end

  # The moves of lanes by other users, when the component's lane reorder
  # shows them: the lane resource's move action (its edit topic carries
  # them) and the reorder's props and events.
  defp lane_presence(_ir, _resource, nil), do: nil

  defp lane_presence(ir, resource, event) do
    reorders = (ir && ir.reorder && ir.reorder.reorders) || []

    with %{presence: p} <- Enum.find(reorders, &(&1.emit == event and &1[:presence] != nil)),
         action when not is_nil(action) <- PyroManiac.KanBan.Info.lane_action(resource, :move) do
      %{
        action: Atom.to_string(action),
        prop: p.prop,
        moving: p.moving,
        drops: p.drops,
        pick_up: p.pick_up,
        put_down: p.put_down,
        drop_target: p.drop_target
      }
    else
      _ -> nil
    end
  end

  defp confirm(text) when is_binary(text), do: text
  defp confirm(_), do: nil

  defp static_lanes(resource) do
    {:ok, lanes} = PyroManiac.KanBan.Info.lanes(resource)

    for %{value: value, label: label} = lane <- lanes,
        do: %{value: to_string(value), label: label, limit: Map.get(lane, :limit)}
  end

  defp exposed_rpc(d, resource, action, what \\ "The board moves its cards") do
    rpc = Schema.rpc_function(resource, action)

    cond do
      Schema.exposed(resource, action) == nil ->
        {:error,
         [
           err(
             d,
             "#{what} with `#{action}` of #{Schema.short(resource)}, which is not exposed. Add `expose #{inspect(action)}` to its `pyro_maniac` section."
           )
         ]}

      rpc == nil ->
        {:error,
         [
           err(
             d,
             "`#{action}` of #{Schema.short(resource)} has no RPC action. Add `PyroManiac.Domain.Typescript` (`mode :auto`) to its domain."
           )
         ]}

      true ->
        {:ok, rpc}
    end
  end

  # `:pm-visible-range` -------------------------------------------------------------------------

  @doc "Checks `:pm-visible-range={{:start, :end}}` or `:pm-visible-range={:day}`: date fields, on a component that declares `range`."
  def check_range(%Directive{value: %Range{}}, node, _env), do: {:ok, node}

  def check_range(%Directive{value: %Expr{quoted: quoted}} = d, %Component{} = node, env) do
    ir = env[:component] && env.component.(node.module)

    with {:ok, fields} <- range_fields(d, quoted),
         {:ok, decl} <- declaration(d, node, ir, :ranges),
         {:ok, resource} <- read_resource(d, node, ":pm-visible-range"),
         {:ok, clients, kinds, datetimes} <- date_fields(d, resource, fields),
         {:ok, item} <- range_item(d, node, ir) do
      {start, end_} = fields
      date = controlled(ir, node, decl.date)
      [start_client, end_client] = clients
      keys = Keyword.keys(elem(item, 1))
      start_key = Enum.find([:start, :date], &(&1 in keys))

      range = %Range{
        start: start,
        end: end_,
        start_client: start_client,
        end_client: end_client,
        start_key: start_key,
        end_key: if(:end in keys, do: :end),
        title_key: if(:title in keys, do: :title),
        all_day_key: if(:all_day in keys and kinds == [:date], do: :all_day),
        prop: decl.name,
        event: decl.event,
        period: controlled(ir, node, decl.period),
        date: date,
        item: item,
        window: date == nil,
        datetimes: datetimes,
        presence: range_presence(decl, node, resource)
      }

      {:ok, node |> fill_day(range, d) |> Extension.put(%{d | value: range})}
    end
  end

  def check_range(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-visible-range` names the date fields of the read's records, on a calendar or a time axis: `:pm-visible-range={{:brew_date, :package_date}}` or `:pm-visible-range={:due_on}`."
         )
       ]}

  # The drags of other users, when the component's `range` declares them (its
  # `presence` block) and its move event runs an exposed update action of
  # the resource (`:on-move={pm_run(schedule(detail(:id)), ...)}`): its edit
  # topic carries them.
  defp range_presence(%{presence: %{prop: prop, move: move} = p}, node, resource)
       when not is_nil(move) do
    handler = move |> Atom.to_string() |> String.replace("_", "-")

    fun =
      Enum.find_value(node.ext, fn
        %Directive{handler: ^handler, value: %Run{call: %{fun: fun}}} -> fun
        %Directive{handler: ^handler, value: %Expr{quoted: {:run, _, [{fun, _, _} | _]}}} -> fun
        _ -> nil
      end)

    with fun when is_atom(fun) and not is_nil(fun) <- fun,
         %{type: :update} <- Ash.Resource.Info.action(resource, fun),
         %{} <- Schema.exposed(resource, fun) do
      %{
        action: Atom.to_string(fun),
        prop: prop,
        moving: p.moving,
        drops: p.drops,
        pick_up: p.pick_up,
        put_down: p.put_down,
        drop_target: p.drop_target
      }
    else
      _ -> nil
    end
  end

  defp range_presence(_decl, _node, _resource), do: nil

  defp range_fields(_d, {start, end_})
       when is_atom(start) and is_atom(end_) and start not in [nil, true, false] and
              end_ not in [nil, true, false],
       do: {:ok, {start, end_}}

  defp range_fields(_d, field) when is_atom(field) and field not in [nil, true, false],
    do: {:ok, {field, nil}}

  defp range_fields(d, _quoted),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-visible-range` takes a date field, or a start and an end field: `:pm-visible-range={:due_on}`, `:pm-visible-range={{:brew_date, :package_date}}`."
         )
       ]}

  defp date_fields(d, resource, {start, end_}) do
    Enum.reduce_while(Enum.reject([start, end_], &is_nil/1), {:ok, []}, fn field, {:ok, acc} ->
      case Schema.field(resource, [field]) do
        {:ok, %{kind: kind}} when kind in [:date, :datetime] ->
          {:cont, {:ok, acc ++ [{Schema.client(resource, field), kind}]}}

        {:ok, %{kind: kind}} ->
          {:halt,
           {:error,
            [
              err(
                d,
                "`#{field}` of #{Schema.short(resource)} is #{Schema.show(kind)}, not a date."
              )
            ]}}

        {:error, message} ->
          {:halt, {:error, [err(d, message)]}}
      end
    end)
    |> case do
      {:ok, found} ->
        clients = Enum.map(found, &elem(&1, 0))
        datetimes = for {client, :datetime} <- found, do: client

        {:ok, Enum.take(clients ++ [nil], 2), Enum.uniq(Enum.map(found, &elem(&1, 1))), datetimes}

      other ->
        other
    end
  end

  # The item of the component's collection, which takes a start day.
  defp range_item(d, node, ir) do
    case ir.collections do
      [%{item: {:map, fields} = item} | _] ->
        if Enum.any?([:start, :date], &Keyword.has_key?(fields, &1)),
          do: {:ok, item},
          else:
            {:error,
             [
               err(
                 d,
                 "The items of #{short(node.module)} have no `start` or `date`, which `:pm-visible-range` fills."
               )
             ]}

      _ ->
        {:error,
         [
           err(
             d,
             "#{short(node.module)} declares no `collection`, whose items `:pm-visible-range` fills."
           )
         ]}
    end
  end

  # A controlled prop that `:pm-visible-range` keeps when the template does not set it
  # (the `period:` and `date:` of the `range` declaration): the prop and the
  # event whose detail is a field of the prop's name (`period` and
  # `period_change`, `zoom` and `zoom`, `date` and `date_change`).
  defp controlled(_ir, _node, nil), do: nil

  defp controlled(ir, node, prop) do
    with %{} = p <- Enum.find(ir.props, &(&1.name == prop)),
         false <- Enum.any?(node.attrs, &(&1.name == Atom.to_string(prop))),
         %{name: event} <- Enum.find(ir.events, &Keyword.has_key?(&1.detail, prop)) do
      %{prop: prop, event: event, key: prop, default: p.default}
    else
      _ -> nil
    end
  end

  # A required day (Calendar's `date`) that the template does not set: a
  # string here, the lowering's day.
  defp fill_day(node, %Range{date: %{prop: prop}}, d) do
    attr = %Attr{
      name: Atom.to_string(prop),
      value: %Expr{quoted: "", source: ~s(""), line: d.line, column: d.column},
      line: d.line,
      column: d.column
    }

    %{node | attrs: node.attrs ++ [attr]}
  end

  defp fill_day(node, _range, _d), do: node

  # `:pm-swimlanes` --------------------------------------------------------------------------

  @doc """
  Checks `:pm-swimlanes={:field}` beside `:pm-lanes`: swimlanes, rows across the lanes
  by an enum attribute or a `belongs_to` that the resource's board lists in
  its `rows` (its move action accepts it), on a component whose `lanes`
  declaration names a `rows` prop (a KanbanBoard).
  """
  def check_rows(%Directive{value: %Rows{}}, node, _env), do: {:ok, node}

  def check_rows(%Directive{value: %Expr{quoted: field}} = d, %Component{} = node, env)
      when is_atom(field) and field not in [nil, true, false] do
    ir = env[:component] && env.component.(node.module)

    with {:ok, decl} <- declaration(d, node, ir, :lanes),
         :ok <- rows_prop(d, node, decl),
         :ok <- beside_lanes(d, node),
         {:ok, resource} <- read_resource(d, node, ":pm-swimlanes"),
         :ok <- board_row(d, resource, field),
         {:ok, group} <- group_field(d, resource, field) do
      rows = %Rows{group: group, prop: Map.get(decl, :rows), add: row_add(group, decl)}
      {:ok, Extension.put(node, %{d | value: rows})}
    end
  end

  def check_rows(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-swimlanes` names the field of the rows across the lanes: `<KanbanBoard :pm-read=\"t <- Task.read\" :pm-lanes={:stage} :pm-swimlanes={:assignee}>`."
         )
       ]}

  defp row_add(%Group{dynamic: true}, decl) do
    case {Map.get(decl, :add_row), Map.get(decl, :row_search), Map.get(decl, :row_options)} do
      {add, search, options}
      when is_atom(add) and add != nil and is_atom(search) and search != nil and
             is_atom(options) and options != nil ->
        %{event: add, search: search, options: options}

      _ ->
        nil
    end
  end

  defp row_add(_group, _decl), do: nil

  defp rows_prop(d, node, decl) do
    if Map.get(decl, :rows),
      do: :ok,
      else:
        {:error,
         [
           err(
             d,
             "#{short(node.module)} has no rows: its `lanes` declaration names no `rows` prop."
           )
         ]}
  end

  defp beside_lanes(d, node) do
    if Enum.any?(node.ext, &(&1.name == :lanes)),
      do: :ok,
      else:
        {:error,
         [
           err(
             d,
             "`:pm-swimlanes` splits the lanes of a board; add `:pm-lanes` to the component."
           )
         ]}
  end

  defp board_row(d, resource, field) do
    if PyroManiac.KanBan.Info.has_kanban?(resource) and
         field in PyroManiac.KanBan.Info.rows(resource),
       do: :ok,
       else:
         {:error,
          [
            err(
              d,
              "#{Schema.short(resource)}'s board has no rows by `#{field}`: add `rows [#{inspect(field)}]` to its `kan_ban` section, so a move may change it."
            )
          ]}
  end

  # `:pm-group` -------------------------------------------------------------------------

  @doc """
  Checks `:pm-group={:field}`: beside a `:pm-visible-range`, on a component whose items
  have a `group` and that takes `groups` (a Gantt); the field is an enum
  attribute or a `belongs_to` of the read's records.
  """
  def check_group(%Directive{value: %Group{}}, node, _env), do: {:ok, node}

  def check_group(%Directive{value: %Expr{quoted: field}} = d, %Component{} = node, env)
      when is_atom(field) and field not in [nil, true, false] do
    ir = env[:component] && env.component.(node.module)

    with :ok <- beside_range(d, node),
         :ok <- groups_of(d, node, ir),
         {:ok, resource} <- read_resource(d, node, ":pm-group"),
         {:ok, group} <- group_field(d, resource, field) do
      {:ok, Extension.put(node, %{d | value: group})}
    end
  end

  def check_group(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-group` names the field that groups the items, beside a `:pm-visible-range`: `<Gantt :pm-read=\"b <- Batch.read\" :pm-visible-range={...} :pm-group={:stage}>`."
         )
       ]}

  defp beside_range(d, node) do
    if Enum.any?(node.ext, &(&1.name == :"visible-range")),
      do: :ok,
      else:
        {:error,
         [
           err(
             d,
             "`:pm-group` groups the items of a `:pm-visible-range`; add `:pm-visible-range` to the component."
           )
         ]}
  end

  defp groups_of(d, node, ir) do
    item_keys =
      case ir && ir.collections do
        [%{item: {:map, fields}} | _] -> Keyword.keys(fields)
        _ -> []
      end

    if :group in item_keys and Enum.any?((ir && ir.props) || [], &(&1.name == :groups)),
      do: :ok,
      else:
        {:error,
         [
           err(
             d,
             "#{short(node.module)} has no groups: `:pm-group` fills a component whose items have a `group` and that takes `groups` (a Gantt)."
           )
         ]}
  end

  defp group_field(d, resource, field) do
    case Ash.Resource.Info.public_relationship(resource, field) do
      %Ash.Resource.Relationships.BelongsTo{} = rel ->
        {:ok,
         %Group{
           field: field,
           attribute: rel.source_attribute,
           client: Schema.client(resource, rel.source_attribute),
           relationship: Schema.client(resource, field),
           dynamic: true
         }}

      %{} ->
        {:error,
         [
           err(
             d,
             "`#{field}` of #{Schema.short(resource)} is a to-many relationship; `:pm-group` takes an enum attribute or a `belongs_to`."
           )
         ]}

      nil ->
        enum_group(d, resource, field)
    end
  end

  defp enum_group(d, resource, field) do
    case Schema.field(resource, [field]) do
      {:ok, %{field: attribute, kind: {:enum, values}}} ->
        {:ok,
         %Group{
           field: field,
           attribute: field,
           client: Schema.client(resource, field),
           values: for(v <- values, do: %{id: to_string(v), label: value_label(attribute, v)})
         }}

      {:ok, %{kind: kind}} ->
        {:error,
         [
           err(
             d,
             "`#{field}` of #{Schema.short(resource)} is #{Schema.show(kind)}; `:pm-group` takes an enum attribute or a `belongs_to`."
           )
         ]}

      {:error, message} ->
        {:error, [err(d, message)]}
    end
  end

  @doc false
  # An enum's label of a value, else the value in words.
  def value_label(%{type: type}, value) do
    if is_atom(type) and Code.ensure_loaded?(type) and function_exported?(type, :label, 1) and
         is_binary(type.label(value)),
       do: type.label(value),
       else: value |> to_string() |> String.replace("_", " ") |> String.capitalize()
  end

  @doc false
  # An enum's description of a value (`Ash.Type.Enum`), else nil.
  def value_description(%{type: type}, value) do
    if is_atom(type) and Code.ensure_loaded?(type) and function_exported?(type, :description, 1) and
         is_binary(type.description(value)),
       do: type.description(value)
  end

  # The read's state ------------------------------------------------------------------

  @doc """
  What a `:pm-read` on a board or a time axis fills instead of its rows: `{key,
  type}`, the field of the read's state and its type (`lanes`, the lanes
  with their cards; `items`, the records as the component's items, with
  their days), or nil for a plain read.
  """
  def state_field(%Component{ext: ext, module: module}, record, env) do
    cond do
      Enum.any?(ext, &(&1.name == :lanes)) ->
        {:lanes, {:list, lane_type(record)}}

      tree_component?(module, env) and tree_of(ext, record) != nil ->
        {:items, {:list, tree_item_type(record)}}

      Enum.any?(ext, &(&1.name == :"visible-range")) ->
        range_field(module, record, env)

      true ->
        nil
    end
  end

  def state_field(_node, _record, _env), do: nil

  defp range_field(module, record, env) do
    ir = env[:component] && env.component.(module)

    case ir && ir.collections do
      [%{item: {:map, _} = item, open: open?} | _] ->
        {:items, {:list, item_type(item, open?, record)}}

      _ ->
        nil
    end
  end

  # A component whose items nest by a `parent` id and open (a TreeView).
  defp tree_component?(module, env) do
    ir = env[:component] && env.component.(module)

    case ir && ir.collections do
      [%{item: {:map, fields}} | _] ->
        Keyword.has_key?(fields, :parent) and Keyword.has_key?(fields, :expanded)

      _ ->
        false
    end
  end

  # `{resource, parent attribute, rank attribute}` of a tree: the
  # Ordering's `parent`, or else the `belongs_to` of `:pm-tree={:parent}`
  # (no rank). Nil for a read that is not a tree.
  defp tree_of(ext, record) do
    with resource when resource != nil <- Schema.resource_of(record) do
      case {PyroManiac.Ordering.Info.ordering(resource), written_tree(ext)} do
        {%{parent: parent, scope: scope, attribute: rank}, nil} when parent != nil ->
          {resource, scope, rank}

        {_, field} when is_atom(field) and field != nil ->
          case tree_parent(resource, field) do
            {:ok, attribute} -> {resource, attribute, nil}
            {:error, _} -> nil
          end

        _ ->
          nil
      end
    end
  end

  defp written_tree(ext) do
    Enum.find_value(ext, fn
      %Directive{name: :tree, value: %Expr{quoted: field}} -> field
      _ -> nil
    end)
  end

  @doc """
  The parent attribute of `:pm-tree={:field}` on a read of `resource`:
  `field` is a `belongs_to` of the resource to itself. `{:ok, attribute}`
  or `{:error, message}`.
  """
  def tree_parent(resource, field) do
    case Ash.Resource.Info.relationship(resource, field) do
      %{type: :belongs_to, destination: ^resource, source_attribute: attribute} ->
        {:ok, attribute}

      %{type: :belongs_to} ->
        {:error,
         "`#{field}` of #{Schema.short(resource)} relates another resource; `:pm-tree` nests the records by a `belongs_to` of #{Schema.short(resource)} to itself."}

      %{} ->
        {:error,
         "`#{field}` of #{Schema.short(resource)} is not a `belongs_to`; `:pm-tree` nests the records by a `belongs_to` of #{Schema.short(resource)} to itself (`belongs_to :parent, #{Schema.short(resource)}`)."}

      nil ->
        {:error,
         "#{Schema.short(resource)} has no relationship `#{field}`; `:pm-tree` nests the records by a `belongs_to` of #{Schema.short(resource)} to itself (`belongs_to :parent, #{Schema.short(resource)}`)."}
    end
  end

  # A record as an item of a tree: its parent's id, whether it has children
  # and is open.
  defp tree_item_type({:map, fields}) do
    {:map,
     Keyword.drop(fields, [:parent, :expandable, :expanded]) ++
       [parent: {:optional, :string}, expandable: :boolean, expanded: :boolean]}
  end

  @doc """
  The tree of a `:pm-read` on a TreeView of a resource with
  `PyroManiac.Ordering`'s `parent`, or with `:pm-tree={:parent}` (nil for
  another read): a `Tree`, which the read's lowering takes from the node.
  """
  def tree(%Component{module: module, ext: ext}, record, env) do
    with true <- tree_component?(module, env),
         {resource, parent, rank} <- tree_of(ext, record) do
      %Tree{
        resource: resource,
        parent: Schema.client(resource, parent),
        rank: rank && Schema.client(resource, rank),
        attributes: Enum.reject([parent, rank], &is_nil/1)
      }
    else
      _ -> nil
    end
  end

  @doc """
  Checks a written `:pm-tree={:parent}`: the TreeView's `:pm-read` made it
  a `Tree`, or this says why it did not.
  """
  def check_tree(%Directive{value: %Tree{}}, node, _env), do: {:ok, node}

  def check_tree(%Directive{value: %Expr{quoted: field}} = d, %Component{} = node, env)
      when is_atom(field) and field not in [nil, true, false] do
    with {:ok, resource} <- read_resource(d, node, ":pm-tree") do
      case tree_parent(resource, field) do
        {:error, message} ->
          {:error, [err(d, message)]}

        {:ok, _} ->
          if tree_component?(node.module, env),
            do: {:ok, node},
            else:
              {:error,
               [
                 err(
                   d,
                   "`:pm-tree` nests the items of a component whose items have a `parent` and `expanded` (a TreeView); #{short(node.module)} has none."
                 )
               ]}
      end
    end
  end

  def check_tree(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-tree` names the `belongs_to` of the read's resource to itself that nests the items of a TreeView: `<TreeView :pm-read=\"c <- Category.read\" :pm-tree={:parent} />`."
         )
       ]}

  @doc """
  Checks `:pm-reorder` on a TreeView with a `:pm-read` of a tree (a resource with
  `PyroManiac.Ordering`'s `parent`): its `move` runs the ordering's move
  action, exposed on the resource.
  """
  def check_reorder(%Directive{} = d, %Component{} = node, env) do
    ir = env[:component] && env.component.(node.module)

    with {:ok, resource} <- read_resource(d, node, ":pm-reorder"),
         :ok <- tree_reorder(d, node, ir, resource),
         %{move_action: move} = PyroManiac.Ordering.Info.ordering(resource),
         {:ok, rpc} <- exposed_rpc(d, resource, move, "The tree moves its items") do
      value = %{
        rpc: rpc,
        target: Schema.client_name(:target_id),
        placement: Schema.client_name(:placement)
      }

      {:ok, Extension.put(node, %{d | value: value})}
    end
  end

  def check_reorder(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-reorder` moves the items of a TreeView with a `:pm-read` of a tree: `<TreeView :pm-read=\"c <- Category.read\" :pm-reorder>`."
         )
       ]}

  defp tree_reorder(d, node, ir, resource) do
    move? = ir && Enum.any?(ir.events, &(&1.name == :move))

    cond do
      not (ir && move?) ->
        {:error,
         [err(d, "#{short(node.module)} has no `move` event, which `:pm-reorder` handles.")]}

      PyroManiac.Ordering.Info.ordering(resource)[:parent] == nil ->
        {:error,
         [
           err(
             d,
             "`:pm-reorder` moves the items of a tree so far: #{Schema.short(resource)} needs `PyroManiac.Ordering` with a `parent` (`ordering do attribute :position; parent :parent end`)."
           )
         ]}

      true ->
        :ok
    end
  end

  defp lane_type(record) do
    {:map,
     [
       id: :string,
       label: :string,
       count: {:optional, :integer},
       cards: {:list, record},
       has_more: :boolean,
       loading: :boolean
     ]}
  end

  # The record with the component's day fields (`start`, `end`, `date`) and
  # `title`; a closed item takes only its own fields.
  defp item_type({:map, declared}, open?, {:map, fields} = _record) do
    keys = Keyword.keys(declared)
    start_key = Enum.find([:start, :date], &(&1 in keys))

    days =
      [{start_key, :string}] ++
        if(:end in keys, do: [end: {:optional, :string}], else: []) ++
        if(:title in keys, do: [title: :string], else: []) ++
        if(:all_day in keys, do: [all_day: {:optional, :boolean}], else: [])

    if open? do
      {:map, Keyword.drop(fields, Keyword.keys(days)) ++ days}
    else
      own =
        Enum.filter(fields, fn {k, _} -> k in keys and k not in Keyword.keys(days) end)

      {:map, own ++ days}
    end
  end

  # Shared ---------------------------------------------------------------------------

  defp declaration(d, node, ir, key) do
    name = short(node.module)
    word = if key == :lanes, do: "lanes", else: "range"

    case ir && Map.get(ir, key) do
      [decl | _] ->
        {:ok, decl}

      _ ->
        {:error,
         [
           err(
             d,
             "#{name} declares no `#{word}`, which `:pm-#{if key == :lanes, do: "lanes", else: "visible-range"}` fills. Use a component that declares it (#{if key == :lanes, do: "a KanbanBoard", else: "a Calendar, a Gantt or a Timeline"})."
           )
         ]}
    end
  end

  # The resource of the `:pm-read` on the node.
  defp read_resource(d, node, what) do
    case Enum.find(node.ext, &(&1.name == :read)) do
      %Directive{value: %Query{resolved: %{resource: resource}}} when resource != nil ->
        {:ok, resource}

      %Directive{value: %Query{source: %{type: :action} = source}} ->
        case Schema.resource(source.module, source.alias) do
          {:ok, resource} -> {:ok, resource}
          {:error, message} -> {:error, [err(d, message)]}
        end

      _ ->
        {:error,
         [
           err(
             d,
             "`#{what}` works on the records of a `:pm-read` of a resource's action on the same component: `:pm-read=\"b <- Batch.read\"`."
           )
         ]}
    end
  end

  # Actions on events ----------------------------------------------------------------

  @doc """
  Checks a claimed `:on-*` handler that runs an action on the record of the
  event's detail (`:on-move={pm_run(schedule(detail(:id)), brew_date:
  detail(:start))}`), on a component with a `:pm-read` of the record's
  resource: puts back a `Run`.
  """
  def check_handler(%Directive{value: %Run{}}, node, _env), do: {:ok, node}

  def check_handler(%Directive{handler: event, value: %Expr{} = e} = d, %Component{} = node, env) do
    ir = env[:component] && env.component.(node.module)

    with {:ok, resource} <- read_resource(d, node, "pm_run(...)` in `:on-#{event}"),
         {:ok, run} <- event_run(event, e, resource, ir, env) do
      {:ok, Extension.put(node, %{d | value: run})}
    end
  end

  def check_handler(%Directive{handler: event} = d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`pm_run(...)` in `:on-#{event}` runs an action on the record of a component's event, on a component with a `:pm-read`: `<Gantt :pm-read=\"b <- Batch.read\" :on-move={pm_run(schedule(detail(:id)), brew_date: detail(:start))}>`."
         )
       ]}

  defp event_run(event, %Expr{quoted: {:run, _, args}} = e, resource, ir, env) do
    key = String.to_atom(String.replace(event, "-", "_"))
    detail = Enum.find_value(ir.events, [], &(&1.name == key && &1.detail))

    with {:ok, {fun, id_key, kw}} <- run_args(args, e),
         :ok <- detail_key(id_key, detail, e),
         {:ok, action} <- record_action(resource, fun, e),
         {:ok, rpc} <- exposed_rpc(e, resource, fun),
         {:ok, detail_inputs, fixed} <- run_inputs(kw, resource, action, detail, e, env) do
      call = %Call{
        fun: fun,
        kind: if(action.type == :destroy, do: :destroy, else: :update),
        resource: resource,
        action: action,
        rpc: rpc,
        fields: Actions.fields(resource, action, Keyword.keys(kw)),
        read: Actions.read_rpc(resource),
        version: Actions.version(resource, action),
        title: PyroManiac.Template.Ash.Lists.humanize(fun)
      }

      {:ok, %Run{event: key, call: call, id: id_key, detail: detail_inputs, fixed: fixed}}
    end
  end

  defp run_args([call], e), do: run_args([call, []], e)

  defp run_args([{fun, _, [{:detail, _, [id]}]}, kw], _e)
       when is_atom(fun) and is_atom(id) and is_list(kw),
       do: {:ok, {fun, id, kw}}

  defp run_args(_args, e),
    do:
      {:error,
       [
         err(
           e,
           "`pm_run` takes an action on the record of the event's detail, then its inputs: `pm_run(schedule(detail(:id)), brew_date: detail(:start))`."
         )
       ]}

  defp detail_key(key, detail, e) do
    if Keyword.has_key?(detail, key),
      do: :ok,
      else:
        {:error,
         [
           err(
             e,
             "The event's detail has no `#{key}`; it has #{Enum.map_join(Keyword.keys(detail), ", ", &"`#{&1}`")}."
           )
         ]}
  end

  defp record_action(resource, fun, e) do
    case Ash.Resource.Info.action(resource, fun) do
      %{type: type} = action when type in [:update, :destroy] ->
        {:ok, action}

      nil ->
        {:error, [err(e, "#{Schema.short(resource)} has no action #{inspect(fun)}.")]}

      _ ->
        {:error,
         [
           err(
             e,
             "`#{fun}` of #{Schema.short(resource)} does not change a record; an event's `pm_run` runs an update or a destroy on the record of its detail."
           )
         ]}
    end
  end

  defp run_inputs(kw, resource, action, detail, e, env) do
    Enum.reduce_while(kw, {:ok, [], []}, fn {name, value}, {:ok, from_detail, fixed} ->
      case input(resource, action, name, value, detail, e, env) do
        {:detail, client, key} -> {:cont, {:ok, from_detail ++ [{client, key}], fixed}}
        {:fixed, client, typed} -> {:cont, {:ok, from_detail, fixed ++ [{client, typed}]}}
        {:error, errors} -> {:halt, {:error, errors}}
      end
    end)
  end

  defp input(resource, action, name, value, detail, e, env) do
    with {:ok, field, client} <- input_field(resource, action, name, e),
         do: input_value(value, Schema.kind(field), name, client, detail, e, env)
  end

  defp input_value({:detail, _, [key]}, kind, name, client, detail, e, _env) when is_atom(key) do
    with :ok <- detail_key(key, detail, e),
         do: detail_input(Types.base(Keyword.fetch!(detail, key)), kind, name, client, key, e)
  end

  defp input_value(quoted, _kind, _name, client, _detail, e, env),
    do: fixed_input(quoted, client, e, env)

  defp fixed_input(quoted, client, e, env) do
    expr = %Expr{quoted: quoted, source: Macro.to_string(quoted), line: e.line, column: e.column}

    case Types.type_expr(expr, env) do
      {:ok, %Expr{typed: typed}} -> {:fixed, client, typed}
      {:error, error} -> {:error, [error]}
    end
  end

  defp detail_input(type, kind, name, client, key, e) do
    if kind == :other or Schema.accepts?(kind, type),
      do: {:detail, client, key},
      else:
        {:error,
         [
           err(
             e,
             "`detail(#{inspect(key)})` is #{Types.show(type)}, but `#{name}` is #{Schema.show(kind)}."
           )
         ]}
  end

  defp input_field(resource, action, name, e) do
    argument = Enum.find(action.arguments, &(&1.name == name and &1.public?))

    cond do
      argument ->
        {:ok, argument, Schema.client_name(name)}

      name in (Map.get(action, :accept) || []) ->
        {:ok, Ash.Resource.Info.attribute(resource, name), Schema.client(resource, name)}

      true ->
        {:error,
         [err(e, "`#{action.name}` of #{Schema.short(resource)} takes no input `#{name}`.")]}
    end
  end
end
