defmodule Pyro.Exemplars.Sortable do
  @moduledoc false
  # Reordering and motion (`reorder`, `motion`): the generated
  # `Pyro.Reorder` and `Pyro.Motion` modules, which run beside the
  # controller (it has no function: both targets call them). Solid writes
  # them as `<file>.reorder.ts` and `<file>.motion.ts` and imports them into
  # the component; LiveView's hook inlines them. A move sends `move {id, target,
  # position}`; the caller moves the item. With `presence` on, a move also
  # sends `pick_up`, `put_down` and `drop_target`. The motion slides the
  # items to their new places, lifts a picked one and flashes a `moved`
  # one; its props (`presence`, `moved`) come to the controller.
  use Pyro.Component, design: "../design.json"

  @user {:map, [id: :string, name: :string, initials: :string]}

  component :ex_sortable do
    description "A list that reorders."
    guide "An exemplar of `reorder` and `motion`."

    prop :items, {:list, {:map, [id: :string, label: :string]}}, default: [], doc: "The items."
    prop :presence, :boolean, default: false, doc: "When true, moves are shared."

    prop :moving, {:list, {:map, [id: :string, user: @user]}},
      default: [],
      doc: "The items that other users hold."

    prop :moved, {:list, {:map, [id: :string, at: :integer]}},
      default: [],
      doc: "The items that other users moved."

    event :move,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:enum, [:before, :after, :last]}
      ],
      doc: "The user moved an item."

    event :pick_up, detail: [id: :string], doc: "The user picked an item up."
    event :put_down, detail: [id: :string], doc: "The user put the item down."

    controller "sortable.ts", emits: [:move, :pick_up, :put_down]

    reorder :items do
      items :item
      handle :handle
      emit :move
      status :status

      presence :presence do
        moving :moving
        pick_up :pick_up
        put_down :put_down
      end
    end

    motion :items do
      items :item
      lift :tilt
      slide

      flash do
        moved :moved
        duration :base
        color :primary
      end
    end

    template ~PYRO"""
    <div>
      <span
        :part="status"
        role="status"
        data-picked="{name}, position {position} of {count}. Picked up."
        data-moved="{name}, position {position} of {count}. Moved."
        data-dropped="{name}. Dropped, not moved."
        data-cancelled="{name}. Move cancelled."
      ></span>
      <ul>
        <li
          :for={item <- items}
          :key={item.id}
          :part="item"
          data-id={item.id}
          data-label={item.label}
          data-moving={presence and Enum.any?(moving, fn mv -> mv.id == item.id end) and ""}
        >
          <button :part="handle" type="button" aria-label={"Move " <> item.label}>=</button>
          {item.label}
        </li>
      </ul>
    </div>
    """

    stories do
      story :default do
        props items: [%{id: "a", label: "Ales"}, %{id: "l", label: "Lagers"}]
        handles [:move]
        part :handle
      end
    end
  end
end
