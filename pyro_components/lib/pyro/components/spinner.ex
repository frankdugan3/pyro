defmodule Pyro.Components.Spinner do
  @moduledoc "A turning ring that shows that a task is in progress."
  use Pyro.Component, design: "design.json"

  component :spinner do
    description "A turning ring that shows that a task is in progress."

    guide """
    Use a spinner for a short wait, such as a save or a search. Set `label`
    when nothing else tells the user what is in progress; the spinner then
    is a status region. Without `label`, it is decorative, such as inside a
    busy button. Use a skeleton for the first load of a view.
    """

    prop :label, :string,
      text?: true,
      doc:
        "The text for assistive technology, such as \"Loading\". Without it, the spinner is decorative."

    prop :size, {:enum, [:sm, :md, :lg]},
      default: :md,
      reflect?: true,
      doc: "The size of the ring. It uses the icon sizes."

    template ~PYRO"""
    <span role={label != nil and "status"}>
      <span :part="ring" aria-hidden="true"></span>
      <span :if={label != nil} :part="label">{label}</span>
    </span>
    """

    style ~CSS"""
    :host {
      position: relative;
      display: inline-flex;
      align-items: center;
    }

    [part~="ring"] {
      display: block;
      inline-size: --size(icon);
      block-size: --size(icon);
      border: --border-width(strong) solid currentColor;
      border-inline-end-color: transparent;
      border-radius: --radius(pill);
      opacity: 0.8;
      animation: spinner-turn 700ms linear infinite;
    }

    :host([data-size="sm"]) [part~="ring"] {
      inline-size: --size(icon_sm);
      block-size: --size(icon_sm);
    }

    :host([data-size="lg"]) [part~="ring"] {
      inline-size: --size(icon_lg);
      block-size: --size(icon_lg);
    }

    [part~="label"] {
      position: absolute;
      inline-size: 1px;
      block-size: 1px;
      margin: -1px;
      padding: 0;
      overflow: hidden;
      border: 0;
      clip-path: inset(50%);
      white-space: nowrap;
    }

    @keyframes spinner-turn {
      to {
        transform: rotate(1turn);
      }
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="ring"] {
        animation-duration: 2400ms;
      }
    }
    """

    stories do
      story :default do
        part :ring
        no_part :label
        no_attr :role
      end

      story :labelled do
        props label: "Loading"
        root attrs: [role: "status"]
        text :label, "Loading"
      end
    end
  end
end
