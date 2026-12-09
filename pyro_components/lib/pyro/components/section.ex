defmodule Pyro.Components.Section do
  @moduledoc "A section of a page: a heading, a description, the actions and the content."
  use Pyro.Component, design: "design.json"

  component :section do
    propagate [
      :color,
      :cursor,
      :font,
      :font_size,
      :font_weight,
      :letter_spacing,
      :line_height,
      :text_align,
      :text_transform
    ]

    description "A section of a page: a heading, a description, the actions and the content."

    guide """
    Set `title` and `level` (2, 3 or 4) for the heading of the section. Put
    a short text in the `description` slot and the buttons in the `actions`
    slot. A `collapsible` section is a disclosure: its heading is a button
    with `aria-expanded`, and the content hides when it closes. Without
    `open`, the section keeps its own state, which starts at `default_open`
    (open unless it is false). With `open`, the caller owns the state: a
    press sends `toggle` with the next value, and the caller sets `open` to
    it.
    """

    prop :title, :string,
      text?: true,
      doc: "The heading of the section. Without it, the section has no heading."

    prop :level, :integer,
      default: 2,
      reflect?: true,
      doc: "The heading level: 2, 3 or 4. Any other level is 2."

    prop :collapsible, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the heading is a button that shows and hides the content."

    prop :open, :boolean,
      doc:
        "Whether a collapsible section is open. Without a value, the section keeps its own state."

    prop :default_open, :boolean,
      default: true,
      doc:
        "Whether a collapsible section without `open` is open at the start. After that, the section keeps its own state."

    slot :actions, doc: "The actions of the section, such as Add."
    slot :description, doc: "A short text under the heading."
    slot :inner_block, doc: "The content of the section."

    event :toggle,
      detail: [open: :boolean],
      doc: "The user opened or closed a collapsible section. The detail holds the next value."

    state :toggled, :boolean,
      default: false,
      doc: "Whether the user turned a section without `open` from its `default_open`."

    action :toggle do
      set :toggled, if(open == nil, do: not toggled, else: toggled)

      emit :toggle, open: if(open == nil, do: shown(open, default_open, toggled), else: not open)
    end

    helper :shown do
      arg :open, {:optional, :boolean}
      arg :default_open, :boolean
      arg :toggled, :boolean
      returns :boolean
      doc "Whether the section shows: `open`, else `default_open` unless the user turned it."

      examples [
        {[nil, true, false], true},
        {[nil, false, true], true},
        {[false, true, true], false}
      ]

      body do:
             if(open == nil,
               do: if(toggled, do: not default_open, else: default_open),
               else: open
             )
    end

    helper :heading do
      arg :level, :integer
      returns :string
      doc "The tag of the heading of a level: h3, h4, else h2."
      examples [{[2], "h2"}, {[3], "h3"}, {[4], "h4"}, {[1], "h2"}]

      body do: if(level == 3, do: "h3", else: if(level == 4, do: "h4", else: "h2"))
    end

    template ~PYRO"""
    <section aria-label={title}>
      <div :if={title != nil or slotted?(:actions)} :part="header">
        <h2 :if={title != nil} :part="heading" :tag={heading(level)}>
          <button
            :if={collapsible}
            type="button"
            :part="toggle"
            aria-expanded={shown(open, default_open, toggled)}
            aria-controls={id_of(:content)}
            :on-click={toggle()}
          >
            <Pyro.Components.Icon :part="chevron" name="chevron-right" size={:sm} />
            <span :part="title">{title}</span>
          </button>
          <span :else :part="title">{title}</span>
        </h2>
        <div :if={slotted?(:actions)} :part="actions"><:slot name="actions" /></div>
      </div>
      <div :if={slotted?(:description)} :part="description"><:slot name="description" /></div>
      <div
        :part="content"
        id={id_of(:content)}
        hidden={collapsible and not shown(open, default_open, toggled)}
      >
        <:slot />
      </div>
    </section>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(3);
    }

    [part~="header"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2) --space(4);
      align-items: center;
      justify-content: space-between;
      min-block-size: --size(control);
    }

    [part~="heading"] {
      flex: 1 1 auto;
      min-inline-size: 0;
      margin: 0;
      color: --color(neutral, contrast);
      font-size: --font-size(heading);
      font-weight: --font-weight(heading);
      line-height: 1.25;
    }

    :host([data-level="3"]) [part~="heading"] {
      font-size: --font-size(heading_xs);
    }

    :host([data-level="4"]) [part~="heading"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    :host([data-level="4"]) [part~="title"] {
      letter-spacing: 0.04em;
      text-transform: uppercase;
    }

    [part~="toggle"] {
      display: inline-flex;
      gap: --space(2);
      align-items: center;
      max-inline-size: 100%;
      margin-inline-start: calc(-1 * --space(1));
      padding-block: --space(1);
      padding-inline: --space(1) --space(2);
      border: 0;
      border-radius: --radius(small);
      background-color: transparent;
      color: inherit;
      font: inherit;
      letter-spacing: inherit;
      text-align: start;
      text-transform: inherit;
      cursor: pointer;
      transition: background-color --duration(fast) --easing(standard);

      &:hover {
        background-color: --color(neutral, hover);
      }
    }

    [part~="chevron"] {
      color: --color(neutral, contrast_muted);
      transition: rotate --duration(base) --easing(standard);
    }

    [part~="toggle"]:is([aria-expanded="true"]) [part~="chevron"] {
      rotate: 90deg;
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="chevron"] {
        transition: none;
      }
    }

    [part~="actions"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
    }

    [part~="description"] {
      max-inline-size: 70ch;
      color: --color(neutral, contrast_muted);
    }

    /* The description sits close under the heading. */
    [part~="header"] + [part~="description"] {
      margin-block-start: calc(-1 * --space(2));
    }

    :host([data-collapsible]) [part~="description"] {
      padding-inline-start: calc(--size(icon_sm) + --space(2));
    }

    [part~="content"] {
      min-inline-size: 0;
    }
    """

    stories do
      story :default do
        props title: "Recipe"
        slots inner_block: "Mix the flour and the water."
        root tag: :section, attrs: [aria_label: "Recipe", data_level: "2"]
        text :title, "Recipe"
        no_part :toggle
      end

      story :collapsible do
        props title: "Fermentation", level: 3, collapsible: true
        slots inner_block: "Two days at 20 °C.", actions: "Add"
        handles [:toggle]
        part :toggle
        part :actions
        text :title, "Fermentation"
      end

      story :closed do
        props title: "Fermentation", collapsible: true, open: false
        slots inner_block: "Two days at 20 °C."
        handles [:toggle]
        part :toggle
        part :content
      end

      story :closed_at_first do
        props title: "Fermentation", collapsible: true, default_open: false
        slots inner_block: "Two days at 20 °C."
        handles [:toggle]
        part :toggle
        part :content
      end

      story :description do
        props title: "Recipe", level: 4
        slots inner_block: "Mix the flour and the water.", description: "For one loaf."
        text :description, "For one loaf."
      end
    end

    conformance do
      behavior "the toggle closes and opens the section" do
        story :collapsible
        click part: :toggle
        emitted :toggle, open: false
        focused part: :toggle
        click part: :toggle
        emitted :toggle, open: true
      end

      behavior "a section closed at first opens on the toggle" do
        story :closed_at_first
        click part: :toggle
        emitted :toggle, open: true
      end
    end
  end
end
