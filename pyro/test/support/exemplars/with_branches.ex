defmodule Pyro.Exemplars.WithBranches do
  @moduledoc false
  # An `if` or a `cond` on `detail(:key)`: a nested component's event fires
  # the event of the branch whose condition holds, each with its own detail
  # (typed against that event), or none (`nil`, last). Solid's callback
  # tests the child's detail; in LiveView the child's hook dispatches the
  # values of the render for every branch (`values: [...]`), and this
  # component's hook tests the child's detail and sends that branch's event.
  use Pyro.Component, design: "../design.json"

  component :ex_with_branches do
    description "Events picked by a nested event's detail."
    guide "An exemplar of `if` and `cond` on `detail/1`."

    prop :rows, {:list, :string}, default: ["a", "b"], doc: "The rows."
    event :grow, detail: [row: :string, size: :integer], doc: "A row grew past 10."
    event :shrink, detail: [row: :string], doc: "A row shrank to 10 or less."
    event :reset, doc: "The first row went back to 10."
    event :pick, detail: [size: :integer, large: :boolean], doc: "The first row's size."

    template ~PYRO"""
    <div>
      <Pyro.Exemplars.TargetValue
        :for={r <- rows}
        :part="row"
        id={id_of(:row) <> "-" <> r}
        :on-size={if detail(:size) > 10,
          do: emit(:grow, row: r, size: detail(:size)),
          else: emit(:shrink, row: r)}
      />
      <Pyro.Exemplars.TargetValue
        :part="first"
        id={id_of(:first)}
        :on-size={cond do
          detail(:size) == 10 -> emit(:reset)
          detail(:size) > 20 -> emit(:pick, size: detail(:size), large: detail(:size) > 100)
          true -> nil
        end}
      />
    </div>
    """

    stories do
      story :default do
        handles [:grow, :shrink, :reset, :pick]
        part :row
        part :first
      end
    end
  end
end
