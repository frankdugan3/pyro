defmodule Pyro.Exemplars.Controller do
  @moduledoc false
  # `controller`: the functions of `controller.ts`, bound in the template.
  # Solid imports the module; LiveView runs it in the colocated hook.
  use Pyro.Component, design: "../design.json"

  component :ex_controller do
    description "A controller."
    guide "An exemplar of a controller."
    controller "controller.ts"

    template ~PYRO"""
    <div role="toolbar" aria-label="Tools" :on-keydown={controller(:keydown)}>
      <button type="button">One</button>
      <button type="button">Two</button>
    </div>
    """

    stories do
      story :default do
        root attrs: [role: "toolbar"]
      end
    end
  end
end
