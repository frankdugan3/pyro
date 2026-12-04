defmodule Pyro.Components.EmptyState do
  @moduledoc "The place of a list or a page that has nothing to show, with what to do."
  use Pyro.Component, design: "design.json"

  component :empty_state do
    propagate [:color, :font_size, :text_align]
    description "The place of a list or a page that has nothing to show, with what to do."

    guide """
    Show it where a list, a table or a page has no records: `title` says so
    ("No batches yet"), `description` why or what comes, and the `actions`
    slot holds the button that creates one or clears the filter.
    """

    prop :title, :string,
      text?: true,
      required?: true,
      doc: "What is empty, such as No batches yet."

    prop :description, :string, text?: true, doc: "Why, or what to do."
    prop :icon, :icon, doc: "An icon above the title."
    slot :actions, doc: "The buttons, such as Create or Clear the filter."

    template ~PYRO"""
    <div>
      <Pyro.Components.Icon :if={icon != nil} :part="icon" name={icon} size={:lg} />
      <p :part="title">{title}</p>
      <p :if={description != nil} :part="description">{description}</p>
      <div :if={slotted?(:actions)} :part="actions"><:slot name="actions" /></div>
    </div>
    """

    style ~CSS"""
    :host {
      display: grid;
      gap: --space(2);
      justify-items: center;
      padding: --space(8) --space(4);
      text-align: center;
    }

    [part~="icon"] {
      color: --color(neutral, contrast_muted);
    }

    [part~="title"] {
      margin: 0;
      font-size: --font-size(heading_sm);
      font-weight: --font-weight(strong);
    }

    [part~="description"] {
      max-inline-size: --width(prose);
      margin: 0;
      color: --color(neutral, contrast_muted);
    }

    [part~="actions"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      justify-content: center;
      margin-block-start: --space(2);
    }
    """

    stories do
      story :default do
        props title: "No batches yet", description: "Brew one to see it here.", icon: "inbox"
        slots actions: [{Pyro.Components.Button, label: "New batch"}]
        text :title, "No batches yet"
        part :actions
      end

      story :plain do
        props title: "Nothing found"
        no_part :description
      end
    end
  end
end
