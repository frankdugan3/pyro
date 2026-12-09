defmodule Pyro.Components.CommandItem do
  @moduledoc "A result of a command palette: a command or a page."
  use Pyro.Component, design: "design.json"

  component :command_item do
    composite? true
    propagate [:color, :cursor, :font_size, :font_weight, :white_space]
    description "A result of a command palette: a command or a page."

    guide """
    Put items in the default slot of a command palette, or of a command
    group in it, in order. The content of an item is its label. Set `value`
    to the value that the palette's `run` sends, such as "page:batches". An
    item can have a `description`, an `icon`, and `external` for a target
    that opens in a new tab. The palette marks the active item and gives
    it its id.

    When you handle the item's own `run`, a click on the item sends it,
    and so does Enter while the item is active. The palette then does not
    send its own `run` for this item. Use it for an item that opens a page.
    """

    prop :value, :string,
      required?: true,
      doc: "The value that the palette sends in `run` when the user chooses the item."

    prop :description, :string, text?: true, doc: "A line under the label."
    prop :icon, :icon, doc: "The name of the icon before the label. Without it, an arrow."

    prop :external, :boolean,
      default: false,
      doc: "When true, the target opens in a new tab, and the item says so."

    slot :inner_block, required?: true, doc: "The label of the item."

    event :run,
      detail: [id: :string],
      doc:
        "The user chose the item, with a click or with Enter while it is active. The detail holds its value as `id`. When you handle it, the palette does not send its own `run` for the item."

    navigation event: :run

    messages do
      message :new_tab, "(opens in a new tab)",
        doc: "The note of an external item, for assistive technology."
    end

    template ~PYRO"""
    <div
      role="option"
      data-value={value}
      data-runs={handled?(:run) and ""}
      :on-click={emit(:run, id: value)}
    >
      <span :part="icon" aria-hidden="true">
        <Pyro.Components.Icon name={icon || "arrow-right"} />
      </span>
      <span :part="text">
        <span :part="label"><:slot /></span>
        <span :if={description != nil} :part="description">{description}</span>
      </span>
      <span :if={external} :part="external">
        <Pyro.Components.Icon name="external" size={:sm} />
        <span :sr-only>{" " <> msg(:new_tab)}</span>
      </span>
      <span :part="enter" aria-hidden="true">↵</span>
    </div>
    """

    style ~CSS"""
    :host {
      display: flex;
      gap: --space(3);
      align-items: center;
      min-block-size: --size(control_lg);
      padding-block: --space(2);
      padding-inline: --space(3);
      scroll-margin: --space(2);
      border-radius: --radius(small);
      cursor: pointer;
    }

    /* The palette's active option (`active_descendant`, `selection_follows`). */
    :host(:is([aria-selected="true"])) {
      background-color: --color(primary, subtle);
      color: --color(primary, contrast);
    }

    [part~="icon"] {
      display: inline-flex;
      flex: none;
      align-items: center;
      justify-content: center;
      inline-size: --size(control_sm);
      block-size: --size(control_sm);
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
    }

    [part~="text"] {
      display: flex;
      flex: 1;
      flex-direction: column;
      min-inline-size: 0;
    }

    [part~="label"] {
      overflow: hidden;
      font-weight: --font-weight(medium);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="description"] {
      overflow: hidden;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="external"] {
      display: inline-flex;
      color: --color(neutral, contrast_muted);
    }

    [part~="enter"] {
      opacity: 0;
      font-size: --font-size(small);
    }

    :host(:is([aria-selected="true"])) [part~="enter"] {
      opacity: 1;
    }
    """

    stories do
      story :default do
        frame "listbox"
        props value: "page:batches"
        slots inner_block: "Batches"
        root attrs: [role: "option", data_value: "page:batches"]
        text :label, "Batches"
        no_part :description
        no_part :external
        no_attr :data_runs
      end

      story :description do
        frame "listbox"
        props value: "new_batch", icon: "plus", description: "Start a batch from a recipe"
        slots inner_block: "New batch"
        text :description, "Start a batch from a recipe"
        renders Pyro.Components.Icon
      end

      story :external do
        frame "listbox"
        props value: "docs", icon: "book", external: true
        slots inner_block: "Documentation"
        part :external
      end

      story :runs do
        description "An item whose own `run` the caller handles, such as one that opens a page."
        frame "listbox"
        props value: "page:tanks"
        slots inner_block: "Tanks"
        handles [:run]
        root attrs: [data_runs: true]
      end

      story :german do
        frame "listbox"
        locale "de"
        props value: "docs", external: true
        slots inner_block: "Dokumentation"
        part :external
      end
    end

    conformance do
      behavior "a click sends run with the value" do
        story :runs
        click text: "Tanks"
        emitted :run, id: "page:tanks"
      end
    end
  end
end
