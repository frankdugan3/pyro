defmodule Pyro.Exemplars.TargetValue do
  @moduledoc false
  # `target_value()`: an event detail read from the bound element. Solid
  # reads `e.currentTarget.value` in its handler; LiveView's hook sends the
  # event, since a `%JS{}` cannot read the value; it sends to the root's
  # `phx-target` when it has one (`Pyro.ExemplarsTest` runs it).
  use Pyro.Component, design: "../design.json"

  component :ex_target_value do
    description "An event detail from the element."
    guide "An exemplar of `target_value()`."

    prop :sizes, {:list, :integer}, default: [10, 25], doc: "The sizes."
    prop :size, :integer, default: 25, doc: "The current size."
    event :size, detail: [size: :integer], doc: "The user chose a size."

    template ~PYRO"""
    <div>
      <select
        :part="select"
        aria-label="Size"
        :on-change={emit(:size, size: String.to_integer(target_value()))}
      >
        <option :for={s <- sizes} value={Integer.to_string(s)} selected={s == size}>
          {Integer.to_string(s)}
        </option>
      </select>
    </div>
    """

    stories do
      story :default do
        handles [:size]
        part :select
      end
    end
  end
end
