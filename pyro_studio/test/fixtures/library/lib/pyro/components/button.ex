defmodule Pyro.Components.Button do
  @moduledoc false
  use Pyro.Component, design: "design.json"

  component :button do
    description "Triggers an action."

    # The visual intent of the button.
    prop :intent, :atom, default: :action, values: [:action, :confirm, :danger]

    prop :disabled, :boolean do
      doc "Disables the button."
    end

    template do
      button do
        part :base
        bind(:disabled)
        slot :inner_block, required?: true
      end
    end

    stories do
      story :default do
        slots inner_block: "Save"
      end

      matrix intent: [:action, :confirm], theme: [:light, :dark]
    end
  end
end
