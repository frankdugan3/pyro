defmodule Pyro.Exemplars.ControllerFormat do
  @moduledoc false
  # `controller ..., format: true`: the context has `format`, the page's
  # formats. Solid gives `useFormat()`; LiveView's hook reads the locale,
  # the zone and the hour cycle that the server writes on the root
  # (`data-format`).
  use Pyro.Component, design: "../design.json"

  component :ex_controller_format do
    description "A controller that formats in the page's locale."
    guide "An exemplar of a controller with the page's formats."
    controller "controller_format.ts", format: true

    template ~PYRO"""
    <div data-start="2026-11-02T09:00:00" data-end="2026-11-02T11:00:00" :on-click={controller(:show)}>
      <button type="button">Show</button>
      <p role="status"></p>
    </div>
    """

    stories do
      story :default do
        root attrs: [data_start: "2026-11-02T09:00:00"]
      end
    end
  end
end
