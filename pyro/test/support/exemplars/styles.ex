defmodule Pyro.Exemplars.Styles do
  @moduledoc false
  # `~CSS` lowering: `:host`, parts, reflected props, ancestors and media,
  # and rich text (`rich_text()`), whose elements the style reaches by tag.
  use Pyro.Component, design: "../design.json"

  component :ex_styles do
    description "Styles."
    guide "An exemplar of the CSS lowering."

    prop :size, {:enum, [:sm, :md]}, default: :md, reflect?: true, doc: "The size."
    prop :busy, :boolean, default: false, reflect?: true, doc: "A reflected boolean."

    template ~PYRO"""
    <div>
      <span :part="card"><span :part="menu">m</span></span>
      <div :part="note" :concept={rich_text()}></div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
    }

    :host([data-size="sm"]) [part~="card"] {
      padding: --space(1);
    }

    :host([data-busy]) {
      cursor: progress;
    }

    [part~="card"]:hover [part~="menu"] {
      opacity: 1;
    }

    [part~="note"] {
      overflow-wrap: anywhere;

      & :where(ul, ol) > li::marker {
        color: --color(neutral, contrast);
      }
    }

    [part~="note"] a:hover {
      text-decoration: none;
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="menu"] {
        transition: none;
      }
    }
    """

    stories do
      story :default do
        part :card
        part :menu
      end
    end
  end
end
