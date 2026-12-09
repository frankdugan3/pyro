defmodule Pyro.Components.NavGroup do
  @moduledoc "A group of links in a navigation menu, which opens and closes."
  use Pyro.Component, design: "design.json"

  component :nav_group do
    propagate [
      :color,
      :cursor,
      :font,
      :font_size,
      :font_weight,
      :list_style,
      :text_align,
      :white_space
    ]

    description "A group of links in a navigation menu, which opens and closes."

    guide """
    Put nav groups in a nav menu, or in another nav group, with nav items
    in them. Set `label` to the text of the group's button. In a sidebar,
    the group is a disclosure: `open` opens it, and each open or close
    sends `toggle` with the new state, so the caller can keep it (LiveView
    keeps the user's state across patches). In a bar (`bar`, in a nav menu
    with `orientation` horizontal), the group's links are a menu under its
    button, which Escape or a press outside closes; one is open at a time.
    """

    prop :label, :string, text?: true, required?: true, doc: "The text of the group's button."
    prop :icon, :icon, doc: "The name of an icon before the label."

    prop :open, :boolean,
      default: false,
      doc: "When true, a group in a sidebar is open."

    prop :bar, :boolean,
      default: false,
      doc: "When true, the group is in a bar: its links are a menu under its button."

    event :toggle,
      detail: [open: :boolean],
      doc: "The user opened or closed the group in a sidebar."

    disclosure on: :details, open: :open, toggle: :toggle

    slot :inner_block, required?: true, doc: "The nav items and nav groups of the group."

    fragment :heading, ~PYRO"""
    <Pyro.Components.Icon :if={icon != nil} :part="icon" name={icon} size={:sm} />
    <span :part="label">{label}</span>
    <Pyro.Components.Icon :part="chevron" name="chevron-down" size={:sm} />
    """

    template ~PYRO"""
    <li>
      <details
        :if={not bar}
        :part="details"
        open={open}
        :keep="open"
      >
        <summary :part="group"><.heading /></summary>
        <ul :part="list"><:slot /></ul>
      </details>
      <div :else :part="bar">
        <button :part="group" type="button" popovertarget={id_of(:list)}><.heading /></button>
        <ul :part="list" id={id_of(:list)} popover="auto"><:slot /></ul>
      </div>
    </li>
    """

    style ~CSS"""
    :host {
      display: block;
    }

    [part~="group"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      inline-size: 100%;
      min-block-size: --size(control);
      padding-inline: --space(2);
      border: 0;
      border-radius: --radius(small);
      background-color: transparent;
      color: --color(neutral, contrast_muted);
      font: inherit;
      font-weight: --font-weight(medium);
      list-style: none;
      cursor: pointer;

      &:hover {
        background-color: --color(neutral, hover);
        color: --color(neutral, contrast);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }

      &::-webkit-details-marker {
        display: none;
      }
    }

    [part~="label"] {
      flex: 1 1 auto;
      text-align: start;
    }

    [part~="chevron"] {
      transition: rotate --duration(fast) --easing(standard);
    }

    [part~="details"]:is([open]) [part~="chevron"] {
      rotate: 180deg;
    }

    [part~="list"] {
      margin: 0;
      padding: 0 0 0 --space(4);
      list-style: none;
    }

    /* In a bar, the links are a menu under the button, its implicit anchor. */
    [part~="bar"] [part~="list"] {
      inset: auto;
      position-area: block-end span-inline-end;
      position-try-fallbacks: flip-block, flip-inline;
      min-inline-size: --size(menu);
      margin: --space(1) 0;
      padding: --space(1);
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      box-shadow: --shadow(floating);
    }

    [part~="bar"] [part~="group"] {
      inline-size: auto;
    }

    /* In an app shell's collapsed sidebar (a rail, the container
       `app-sidebar`): the icon only, with the label for assistive
       technology; the group's links follow without an indent. */
    @container app-sidebar (inline-size < 8rem) {
      [part~="group"] {
        justify-content: center;
        padding-inline: 0;
      }

      [part~="label"] {
        position: absolute;
        inline-size: 1px;
        block-size: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }

      [part~="chevron"] {
        display: none;
      }

      [part~="list"] {
        padding-inline-start: 0;
      }
    }
    """

    stories do
      # A group is an item of a nav menu's list: the frame is that list.
      story :default do
        frame "ul"
        props label: "Brewing", icon: "flask", open: true
        handles toggle: {:open, :open}

        slots inner_block: [
                {Pyro.Components.NavItem, [navigate: "#batches"], [inner_block: "Batches"]},
                {Pyro.Components.NavItem, [navigate: "#recipes"], [inner_block: "Recipes"]}
              ]

        root tag: :li
        part :details
        part :group
        text :label, "Brewing"
        no_part :bar
      end
    end

    conformance do
      behavior "the user's open or close sends toggle" do
        story :default
        click part: :group
        emitted :toggle, open: false
        closed part: :details
        click part: :group
        emitted :toggle, open: true
        open part: :details
      end

      behavior "the caller's open opens and closes the group, and sends no toggle" do
        story :default
        # The group mounts open: the native toggle that it fires is not the user's.
        not_emitted :toggle
        set_props open: false
        closed part: :details
        not_emitted :toggle
        set_props open: true
        open part: :details
        not_emitted :toggle
      end
    end
  end
end
