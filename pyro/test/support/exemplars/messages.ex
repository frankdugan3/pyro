defmodule Pyro.Exemplars.Messages do
  @moduledoc false
  # `messages` and `msg`: strings of the UI, translated with the library's
  # PO files (`test/support/gettext`), as an attribute and as text, and a
  # message with a variable (`msg(:page, page: page)`), and a plural
  # (`.match`), whose text follows the count's CLDR category.
  use Pyro.Component, design: "../design.json"

  component :ex_messages do
    description "Messages."
    guide "An exemplar of messages."

    prop :label, :string, doc: "A label. Without it, the component's own."
    prop :page, :integer, default: 1, doc: "A page."
    prop :count, :integer, default: 1, doc: "A count."

    messages do
      message :close, "Close", doc: "The accessible name of the button."
      message :untitled, "Untitled", doc: "The label when the caller gives none."
      message :page, "Page {$page :integer}", doc: "The page."

      message :items,
              ".match {$count :integer}\none {{{$count} item}}\n* {{{$count} items}}",
              doc: "The count."

      message :results,
              ".match {$count :integer}\n0 {{No results}}\none {{{$count} result}}\n* {{{$count} results}}",
              doc: "The results."
    end

    template ~PYRO"""
    <button type="button" aria-label={msg(:close)}>
      <span :part="label">{label || msg(:untitled)}</span>
      <span :part="page">{msg(:page, page: page)}</span>
      <span :part="items">{msg(:items, count: count)}</span>
      <span :part="results">{msg(:results, count: count)}</span>
    </button>
    """

    stories do
      story :default do
        root attrs: [aria_label: "Close"]
        text :label, "Untitled"
      end

      story :label do
        props label: "Notes", page: 3, count: 3
        text :label, "Notes"
        text :page, "Page 3"
        text :items, "3 items"
        text :results, "3 results"
      end

      story :none do
        props count: 0
        text :items, "0 items"
        text :results, "No results"
      end

      story :german_none do
        locale "de"
        props count: 0
        text :results, "Keine Treffer"
      end

      story :german do
        locale "de"
        root attrs: [aria_label: "Schließen"]
        text :label, "Ohne Titel"
        text :page, "Seite 1"
        text :items, "1 Element"
        text :results, "1 Treffer"
      end
    end
  end
end
