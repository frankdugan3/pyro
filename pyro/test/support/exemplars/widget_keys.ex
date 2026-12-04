defmodule Pyro.Exemplars.WidgetKeys do
  @moduledoc false
  # Widget keys (`:keys`): a list whose days move by Page Up and Page Down
  # (a detail that reads the loop variable, which LiveView's server
  # renders into `data-keys-args`), F2 on an editable day only (a `when`
  # that reads the loop variable), Delete with a `when` on a prop, and
  # Escape on the root, an action. Enter on a day itself only (`.self`),
  # Shift+ArrowDown that lets the key go on (`|> pass()`), keys on a nested
  # component (bound on its root) and on an element in a nested
  # component's slot. Solid lowers each element's keys to one `onKeyDown`;
  # LiveView's hook to one `keydown` listener on the root.
  use Pyro.Component, design: "../design.json"

  @day {:map, [date: :string, label: :string, editable: :boolean]}

  component :ex_widget_keys do
    description "A list of days with widget keys."
    guide "An exemplar of `:keys` on both targets."

    prop :days, {:list, @day}, default: [], doc: "The days."
    prop :removable, :boolean, default: false, doc: "Whether Delete removes a day."

    event :date_change, detail: [date: :string], doc: "Page Up or Page Down on a day."
    event :edit, detail: [date: :string], doc: "F2 on an editable day."
    event :remove, detail: [date: :string], doc: "Delete on a day."

    state :open, :boolean, default: true, doc: "Whether the list shows."

    action :close do
      set :open, false
    end

    template ~PYRO"""
    <div :keys="Escape -> close()  # Close the list">
      <ul :part="list" hidden={not open}>
        <li
          :for={day <- days}
          :key={day.date}
          :part="day"
          tabindex="-1"
          :keys="
            PageDown                          -> emit(:date_change, date: date_add_months(day.date, 1))   # A month later
            PageUp                            -> emit(:date_change, date: date_add_months(day.date, -1))  # A month earlier
            F2 when day.editable              -> emit(:edit, date: day.date)                              # Edit the day
            Delete | Backspace when removable -> emit(:remove, date: day.date)
            Shift+InlineEnd                   -> emit(:date_change, date: date_add(day.date, 1))
            Enter.self                        -> emit(:edit, date: day.date)
            Shift+ArrowDown                   -> emit(:date_change, date: day.date) |> pass()
          "
        >
          {day.label}
          <button :part="day_menu" type="button">…</button>
        </li>
      </ul>
      <Pyro.Exemplars.NativeRoot
        :part="close_button"
        label="Close"
        :keys="ArrowDown | ArrowUp -> close()  # Close the list"
      />
      <Pyro.Exemplars.Slots :part="note">
        <span :part="note_text" tabindex="0" :keys="Delete.self when removable -> close()">Note</span>
      </Pyro.Exemplars.Slots>
    </div>
    """

    stories do
      story :default do
        handles [:date_change, :edit, :remove]

        props days: [
                %{date: "2026-12-01", label: "Dec 1", editable: true},
                %{date: "2026-12-02", label: "Dec 2", editable: false}
              ]

        part :list
        part :day
      end
    end
  end
end
