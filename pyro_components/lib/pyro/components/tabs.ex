defmodule Pyro.Components.Tabs do
  @moduledoc "A tab list and the panel of the selected tab."
  use Pyro.Component, design: "design.json"

  component :tabs do
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :white_space]
    description "A tab list and the panel of the selected tab."

    guide """
    Set `label` to the name of the tab list and `selected` to the value of
    the selected tab, and put one tab for each view in it, with its label
    as its content. The caller owns the selection: it updates `selected` on
    `select`, which holds the value of the tab. A tab with an href is a
    link.

    One tab is in the Tab order. Left and Right (Up and Down with
    `orientation` vertical, the other way in a right-to-left page), Home
    and End move between the tabs and select them; with `activation`
    manual, or on a link tab, they only move the focus. Put the content of
    the selected tab in the `panel` slot; without it there is no panel, as
    for the views of a page.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the tab list."

    prop :selected, :string, doc: "The value of the selected tab."

    prop :orientation, {:enum, [:horizontal, :vertical]},
      default: :horizontal,
      reflect?: true,
      doc: "The axis of the tab list. Vertical puts the tab list at the side of the panel."

    prop :activation, {:enum, [:auto, :manual]},
      default: :auto,
      reflect?: true,
      doc:
        "With `auto`, the arrow keys select the tab that they move to; with `manual`, they only move the focus, and Enter or Space selects."

    slot :panel, doc: "The content of the selected tab."

    event :select,
      detail: [id: :string],
      doc: "The user chose a tab. The detail holds its value as `id`."

    list_value :selected, prop: :selected, event: :select

    roving :tabs do
      on :list
      items :tab
      click_on_focus true
    end

    family do
      member Pyro.Components.Tab, as: :tab
      provide :selected, selected
      provide :base, id_of(:list)
      provide :panel, if(slotted?(:panel), do: id_of(:panel), else: nil)
    end

    template ~PYRO"""
    <div>
      <div
        :part="list"
        id={id_of(:list)}
        role="tablist"
        aria-label={label}
        aria-orientation={orientation}
      >
        <:slot name="tab" />
      </div>
      <div
        :if={slotted?(:panel)}
        :part="panel"
        id={id_of(:panel)}
        role="tabpanel"
        tabindex="0"
        aria-labelledby={if selected != nil, do: id_of(:list) <> "-" <> selected, else: nil}
      >
        <:slot name="panel" />
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
    }

    [part~="list"] {
      display: flex;
      gap: --space(1);
      overflow-x: auto;
      scrollbar-width: none;
      border-block-end: solid --border-width(control) --color(neutral, selected);
    }

    [part~="panel"] {
      padding-block-start: --space(6);
      border-radius: --radius(small);

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: --space(1);
      }
    }

    :host([data-orientation="vertical"]) {
      display: grid;
      grid-template-columns: max-content minmax(0, 1fr);
      gap: --space(6);
      align-items: start;
    }

    :host([data-orientation="vertical"]) [part~="list"] {
      flex-direction: column;
      overflow-x: visible;
      border-block-end: 0;
      border-inline-end: solid --border-width(control) --color(neutral, selected);
    }

    :host([data-orientation="vertical"]) [part~="panel"] {
      padding-block-start: 0;
    }
    """

    stories do
      story :default do
        props label: "Views", selected: "overview"
        handles select: {:selected, :id}

        slots tab: [
                {Pyro.Components.Tab, [value: "overview"], [inner_block: "Overview"]},
                {Pyro.Components.Tab, [value: "batches", count: 12], [inner_block: "Batches"]},
                {Pyro.Components.Tab, [value: "recipe", errors: 2], [inner_block: "Recipe"]}
              ],
              panel: "The overview of the brew."

        root attrs: [data_orientation: "horizontal"]
        part :list
        part :panel
        renders Pyro.Components.Tab
      end

      story :vertical do
        props label: "Settings", selected: "general", orientation: :vertical
        handles select: {:selected, :id}

        slots tab: [
                {Pyro.Components.Tab, [value: "general"], [inner_block: "General"]},
                {Pyro.Components.Tab, [value: "users", count: 3], [inner_block: "Users"]}
              ],
              panel: "The general settings."

        root attrs: [data_orientation: "vertical"]
      end

      story :rtl do
        props label: "Views", selected: "overview"
        dir "rtl"
        handles select: {:selected, :id}

        slots tab: [
                {Pyro.Components.Tab, [value: "overview"], [inner_block: "Overview"]},
                {Pyro.Components.Tab, [value: "batches"], [inner_block: "Batches"]}
              ]
      end

      story :links do
        props label: "Pages", selected: "one", activation: :manual

        slots tab: [
                {Pyro.Components.Tab, [value: "one", href: "#one"], [inner_block: "One"]},
                {Pyro.Components.Tab, [value: "two", href: "#two"], [inner_block: "Two"]}
              ]
      end

      story :german do
        props label: "Ansichten", selected: "recipe"
        locale "de"

        slots tab: [
                {Pyro.Components.Tab, [value: "recipe", errors: 1], [inner_block: "Rezept"]}
              ]
      end
    end

    conformance do
      behavior "the arrows move and select, wrapping" do
        story :default
        focus tab: "overview"
        press "ArrowRight"
        focused tab: "batches"
        emitted :select, id: "batches"
        press "End"
        focused tab: "recipe"
        emitted :select, id: "recipe"
        press "ArrowRight"
        focused tab: "overview"
        emitted :select, id: "overview"
      end

      behavior "right to left swaps the arrows" do
        story :rtl
        focus tab: "overview"
        press "ArrowLeft"
        focused tab: "batches"
        emitted :select, id: "batches"
      end

      behavior "a link tab only moves the focus" do
        story :links
        focus tab: "one"
        press "ArrowRight"
        focused tab: "two"
      end

      behavior "a click selects" do
        story :vertical
        click tab: "users"
        emitted :select, id: "users"
        press "ArrowUp"
        focused tab: "general"
      end
    end
  end
end
