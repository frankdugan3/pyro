defmodule PyroManiac.Fixtures.Chart do
  @moduledoc false
  # A time axis with groups, as Gantt: `:pm-visible-range` fills its rows and asks for
  # its days, `:pm-group` its groups, and `pm_run(...)` in `:on-move` runs an
  # action on the moved row's record, whose edit topic carries the drags of
  # other users (presence).
  use Pyro.Component, design: "test/support/template/design.json"

  @fields [
    id: :string,
    label: :string,
    start: {:optional, :string},
    end: {:optional, :string},
    group: {:optional, :string}
  ]

  component :fixture_chart do
    description "A chart."

    guide(
      "A component with a `range`, groups and moves, for the tests of `:pm-visible-range` and `:pm-group`."
    )

    prop(:label, :string, text?: true, default: "Chart", doc: "The accessible name.")

    collection :rows do
      doc("The rows.")
      shape(@fields)
      whole(true)
    end

    prop(:groups, {:list, {:map, [id: :string, label: :string]}}, default: [], doc: "The groups.")
    prop(:collapsed, {:list, :string}, default: [], doc: "The closed groups.")
    prop(:zoom, {:enum, [:day, :week]}, default: :week, doc: "The scale.")
    prop(:range, {:map, [start: :string, end: :string]}, doc: "The loaded days.")

    event(:zoom, detail: [zoom: {:enum, [:day, :week]}], doc: "A scale.")
    event(:range, detail: [start: :string, end: :string], doc: "Other days.")
    event(:group_toggle, detail: [id: :string], doc: "A group's toggle.")
    event(:move, detail: [id: :string, start: :string, end: :string], doc: "A moved row.")

    prop(:presence, :boolean, default: false, doc: "Shows the drags of other users.")

    prop(
      :moving,
      {:list,
       {:map, [id: :string, user: {:map, [id: :string, name: :string, initials: :string]}]}},
      default: [],
      doc: "The rows that other users drag."
    )

    prop(
      :remote_drops,
      {:list,
       {:map,
        [
          id: :string,
          start: :string,
          end: :string,
          user: {:map, [id: :string, name: :string, initials: :string]}
        ]}},
      default: [],
      doc: "Where they would go."
    )

    event(:pick_up, detail: [id: :string], doc: "A drag starts.")
    event(:put_down, detail: [id: :string], doc: "A drag ends.")

    event(:drop_target,
      detail: [id: :string, start: {:optional, :string}, end: {:optional, :string}],
      doc: "The place of a drag."
    )

    range :range do
      event(:range)
      period(:zoom)

      presence :presence do
        move(:move)
        moving(:moving)
        drops(:remote_drops)
        pick_up(:pick_up)
        put_down(:put_down)
        drop_target(:drop_target)
      end
    end

    template(~PYRO"""
    <ul aria-label={label} data-zoom={zoom}>
      <li :for={g <- groups} :key={g.id} data-closed={Enum.any?(collapsed, &(&1 == g.id)) and ""}>{g.label}</li>
      <li :for={r <- rows} :key={r.id} data-group={r.group}>{r.label}</li>
    </ul>
    """)
  end
end

defmodule PyroManiac.Fixtures.Agenda do
  @moduledoc false
  # A time axis with a day of its own, named `day` (`range ..., date:
  # :day`): `:pm-visible-range` keeps it.
  use Pyro.Component, design: "test/support/template/design.json"

  @fields [id: :string, title: :string, start: :string]

  component :fixture_agenda do
    description "An agenda."
    guide("A component with a `range` whose day is `day`, for the tests of `:pm-visible-range`.")

    collection :items do
      doc("The items.")
      shape(@fields)
      whole(true)
    end

    prop(:day, :string, required?: true, doc: "The shown day.")
    prop(:range, {:map, [start: :string, end: :string]}, doc: "The loaded days.")

    event(:day_change, detail: [day: :string], doc: "Another day.")
    event(:range, detail: [start: :string, end: :string], doc: "Other days.")

    range(:range, event: :range, date: :day)

    template(~PYRO"""
    <ul data-day={day}><li :for={i <- items} :key={i.id}>{i.title}</li></ul>
    """)
  end
end

defmodule PyroManiac.Fixtures.Lanes do
  @moduledoc false
  # A board: `:pm-lanes` fills its lanes, moves its cards and loads more of a
  # lane (`lanes ..., load_more: :load_more`).
  use Pyro.Component, design: "test/support/template/design.json"

  @lane [
    id: :string,
    label: :string,
    count: {:optional, :integer},
    has_more: {:optional, :boolean},
    cards: {:list, {:map, [id: :string, label: :string]}}
  ]

  component :fixture_lanes do
    description "A board."
    guide("A component with `lanes`, for the tests of `:pm-lanes`.")

    prop(:lanes, {:list, {:map, @lane}}, default: [], doc: "The lanes.")

    event(:move_card,
      detail: [id: :string, position: {:enum, [:before, :after, :last]}],
      doc: "A moved card."
    )

    event(:load_more, detail: [lane: :string], doc: "More cards of a lane.")

    lanes(:lanes, event: :move_card, load_more: :load_more)

    template(~PYRO"""
    <ul><li :for={l <- lanes} :key={l.id}>{l.label}</li></ul>
    """)
  end
end

defmodule PyroManiac.Fixtures.Tree do
  @moduledoc false
  # A tree, as TreeView: its items nest by `parent` and open.
  use Pyro.Component, design: "test/support/template/design.json"

  @node [
    id: :string,
    parent: {:optional, :string},
    label: :string,
    expandable: {:optional, :boolean},
    expanded: {:optional, :boolean}
  ]

  component :fixture_tree do
    description "A tree."
    guide("A component whose items nest by `parent`, for the tests of `:pm-tree`.")

    prop(:label, :string, text?: true, default: "Tree", doc: "The accessible name.")

    collection :items do
      doc("The items.")
      shape(@node)
      whole(true)
    end

    event(:toggle, detail: [id: :string, expanded: :boolean], doc: "An item opened or closed.")

    template(~PYRO"""
    <ul><li :for={item <- items} :key={item.id}>{item.label}</li></ul>
    """)
  end
end
