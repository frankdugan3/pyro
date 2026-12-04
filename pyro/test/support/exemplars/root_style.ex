defmodule Pyro.Exemplars.RootStyle do
  @moduledoc false
  # A `style` on the root, merged with the caller's: a private custom
  # property computed per instance, read by the component's `~CSS`.
  use Pyro.Component, design: "../design.json"

  component :ex_root_style do
    description "A computed hue."
    guide "An exemplar of a root `style` and `Integer.to_string/1`."

    prop :hue, :integer, default: 120, doc: "The hue, from 0 to 359."

    template ~PYRO"""
    <span style={"--_ex-hue: " <> Integer.to_string(hue)}>x</span>
    """

    style ~CSS"""
    :host {
      --_ex-hue: 0;
      background-color: oklch(from --color(primary, subtle) l c var(--_ex-hue));
    }
    """

    stories do
      story :default do
        root attrs: [style: "--_ex-hue: 120"]
      end

      story :hue do
        props hue: 300
        root attrs: [style: "--_ex-hue: 300"]
      end
    end
  end
end
