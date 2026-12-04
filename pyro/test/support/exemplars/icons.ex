defmodule Pyro.Exemplars.Icons do
  @moduledoc false
  # The `:icon` type, and `icons.css`.
  use Pyro.Component, design: "../design.json"

  component :ex_icons do
    description "Icons."
    guide "An exemplar of icon names."

    prop :name, :icon, required?: true, doc: "An icon name."
    prop :extra, :icon, doc: "An optional icon name."

    template ~PYRO"""
    <span data-icon={name} data-extra={extra}></span>
    """

    stories do
      story :default do
        props name: "plus"
        root attrs: [data_icon: "plus"]
        no_attr :data_extra
      end
    end
  end
end
