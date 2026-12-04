defmodule Pyro.Exemplars.Lifecycle do
  @moduledoc false
  # A controller's lifecycle: `mount(root, context)` when the component
  # mounts (LiveView's hook `mounted`, Solid's `onSettled`), before the
  # first `update`, and `unmount(root)` when it goes (the hook's
  # `destroyed`, the cleanup that `onSettled` returns).
  use Pyro.Component, design: "../design.json"

  component :ex_lifecycle do
    description "A log that counts its entries."
    guide "An exemplar of a controller's `mount` and `unmount`."

    prop :label, :string, required?: true, doc: "The accessible name of the log."
    slot :inner_block, doc: "The entries."
    event :change, detail: [count: :integer], doc: "The caller added or removed an entry."
    controller "lifecycle.ts", emits: [:change]

    template ~PYRO"""
    <div role="log" aria-label={label}>
      <:slot />
    </div>
    """

    stories do
      story :default do
        props label: "Events"
        slots inner_block: "Started"
        root attrs: [role: "log"]
      end
    end
  end
end
