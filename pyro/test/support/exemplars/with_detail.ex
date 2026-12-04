defmodule Pyro.Exemplars.WithDetail do
  @moduledoc false
  # `detail(:key)`: a nested component's event fired as this component's,
  # with a detail that reads the child's (`detail(:size)`) and values of the
  # render (`row: r`). Solid's callback gets the child's detail; in LiveView
  # the child's hook dispatches a DOM event with the render's values, and
  # this component's hook adds the child's detail and sends the event.
  use Pyro.Component, design: "../design.json"

  component :ex_with_detail do
    description "A nested event's detail."
    guide "An exemplar of `detail/1`."

    prop :rows, {:list, :string}, default: ["a", "b"], doc: "The rows."
    event :resize, detail: [row: :string, size: :integer, large: :boolean], doc: "A row's size."
    event :pick, detail: [size: :integer], doc: "The first row's size."

    template ~PYRO"""
    <div>
      <Pyro.Exemplars.TargetValue
        :for={r <- rows}
        :part="row"
        id={id_of(:row) <> "-" <> r}
        :on-size={emit(:resize, row: r, size: detail(:size), large: detail(:size) > 10)}
      />
      <Pyro.Exemplars.TargetValue
        :part="first"
        id={id_of(:first)}
        :on-size={emit(:pick, size: detail(:size))}
      />
    </div>
    """

    stories do
      story :default do
        handles [:resize, :pick]
        part :row
        part :first
      end
    end
  end
end
