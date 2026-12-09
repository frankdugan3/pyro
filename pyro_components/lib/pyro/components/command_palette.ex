defmodule Pyro.Components.CommandPalette do
  @moduledoc "A modal search for commands, with grouped results."
  use Pyro.Component, design: "design.json"

  component :command_palette do
    composite? true
    propagate [:color, :font_size, :text_align]
    description "A modal search for commands, with grouped results."

    guide """
    The caller owns `open`, `query` and the results. Typing sends `query`;
    the caller then renders the results that match it in the default slot,
    command groups with their command items, or items without a group, and
    sets `count` to the number of items. `count` drives the empty state and
    the status that assistive technology reads ("12 results").

    The focus stays in the search. Up and Down (wrapping), Home, End, Page
    Up and Page Down move the active item across the groups, and so does
    the pointer; new results make the first item active. Enter or a click
    sends `run` with the item's value. An item whose own `run` you handle
    sends that `run` instead, such as an item that opens a page. Escape or
    a press on the backdrop sends `dismiss` with the reason.

    Set `loading` while the results of a query load, such as from a
    server search: the search shows a spinner, the results that it has
    stay, and with none yet the palette says that it searches instead of
    "No results". Set it back to false with the results.
    """

    active_descendant :results do
      control :input
      wrap true
      page 8
      selection_follows true
    end

    # Enter clicks the active item, so an item's own `run` sends; a click
    # on an item that does not handle it sends the palette's `run`.
    controller "command_palette.ts", emits: [:run]

    prop :open, :boolean, default: false, doc: "When true, the palette shows. The caller sets it."

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the palette, its search and its results."

    prop :placeholder, :string, text?: true, doc: "The placeholder of the search."
    prop :query, :string, default: "", doc: "The text of the search. The caller sets it."

    prop :count, :integer,
      default: 0,
      doc: "The number of items in the results. The caller sets it with the results."

    prop :loading, :boolean,
      default: false,
      reflect?: true,
      doc:
        "When true, the results of the query load: the search shows a spinner, and without results the palette says that it searches."

    slot :inner_block, doc: "The results: command groups with their command items, or items."

    event :query,
      detail: [query: :string],
      doc: "The user typed in the search. Set `query`, and render the results that match it."

    event :run,
      detail: [id: :string],
      doc:
        "The user chose an item, with Enter or a click. The detail holds its value as `id`. An item that handles its own `run` does not send it."

    event :dismiss,
      detail: [reason: {:enum, [:escape, :outside]}],
      doc: "The user pressed Escape (`escape`) or the backdrop (`outside`). Set `open` to false."

    modal on: :panel, open: :open, dismiss: :dismiss

    messages do
      message :results,
              ".match {$count :integer}\n0 {{No results}}\none {{{$count} result}}\n* {{{$count} results}}",
              doc: "The status: the number of results."

      message :no_results_for, "No results for “{$query}”",
        doc: "The text when nothing matches the query."

      message :searching, "Searching…",
        doc: "The text and the status while the results load (`loading`)."

      message :escape_key, "Esc", doc: "The name of the Escape key on its key cap."
      message :to_move, "to move", doc: "After the arrow keys in the footer."
      message :to_run, "to run", doc: "After the Enter key in the footer."
      message :to_close, "to close", doc: "After the Escape key in the footer."
    end

    announce :status

    template ~PYRO"""
    <div>
      <dialog :part="panel" aria-label={label}>
        <div :if={open} :part="surface">
          <div :part="search">
            <span :part="search_icon">
              <Pyro.Components.Spinner :if={loading} :part="spinner" />
              <Pyro.Components.Icon :else name="search" />
            </span>
            <input
              :part="input"
              type="text"
              role="combobox"
              autofocus
              autocomplete="off"
              spellcheck="false"
              aria-autocomplete="list"
              aria-label={label}
              aria-expanded={count != 0}
              aria-controls={id_of(:results)}
              placeholder={placeholder}
              value={query}
              :on-input={emit(:query, query: target_value())}
              :on-keydown={controller(:keydown)}
            />
          </div>
          <div
            :if={count != 0}
            :part="results"
            id={id_of(:results)}
            role="listbox"
            aria-label={label}
            aria-busy={loading}
            :on-click={controller(:clicked)}
          >
            <:slot />
          </div>
          <div :else :part="empty">
            <Pyro.Components.Icon :if={not loading} name="search" size={:lg} />
            <span :part="empty_text">{if loading,
              do: msg(:searching),
              else:
                if(query != "",
                  do: msg(:no_results_for, query: query),
                  else: msg(:results, count: 0)
                )}</span>
          </div>
          <div :part="footer" aria-hidden="true">
            <span><kbd :part="key up_key">↑</kbd> <kbd :part="key down_key">↓</kbd> {msg(:to_move)}</span>
            <span><kbd :part="key enter_key">↵</kbd> {msg(:to_run)}</span>
            <span><kbd :part="key escape_key">{msg(:escape_key)}</kbd> {msg(:to_close)}</span>
          </div>
          <div :part="status" :sr-only>
            {if loading and count == 0, do: msg(:searching), else: msg(:results, count: count)}
          </div>
        </div>
      </dialog>
    </div>
    """

    style ~CSS"""
    :host {
      display: contents;
    }

    /* The dialog is the box, high on the page; ::backdrop dims the page. */
    [part~="panel"] {
      box-sizing: border-box;
      inline-size: min(--width(palette), calc(100vw - 2 * --space(4)));
      max-inline-size: none;
      max-block-size: min(--size(palette), calc(100dvh - 2 * --space(8)));
      margin-block-start: min(14vh, --space(16));
      padding: 0;
      overflow: hidden;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
      animation: command-palette-in --duration(base) --easing(standard);
    }

    [part~="panel"]::backdrop {
      background-color: color-mix(in oklch, --color(neutral, contrast) 42%, transparent);
    }

    [part~="surface"] {
      display: flex;
      flex-direction: column;
      max-block-size: inherit;
    }

    [part~="search"] {
      display: flex;
      flex: none;
      gap: --space(3);
      align-items: center;
      padding-inline: --space(4);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      color: --color(neutral, contrast_muted);
    }

    [part~="search-icon"] {
      display: inline-flex;
    }

    [part~="input"] {
      flex: 1;
      min-inline-size: 0;
      block-size: --size(control_lg);
      padding: 0;
      border: 0;
      outline: none;
      background-color: transparent;
      color: --color(neutral, contrast);
      font: inherit;
      font-size: --font-size(body);
    }

    [part~="results"] {
      flex: 1 1 auto;
      min-block-size: 0;
      padding: --space(2);
      overflow: auto;
      overscroll-behavior: contain;
    }

    [part~="empty"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      align-items: center;
      padding: --space(8) --space(4);
      color: --color(neutral, contrast_muted);
      text-align: center;
    }

    [part~="footer"] {
      display: flex;
      flex: none;
      flex-wrap: wrap;
      gap: --space(4);
      padding-block: --space(2);
      padding-inline: --space(4);
      border-block-start: solid --border-width(control) --color(neutral, muted);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="key"] {
      padding-inline: --space(1);
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(small);
      background-color: --color(neutral, surface);
      font: inherit;
    }

    @media (width <= 40rem) {
      [part~="footer"] {
        display: none;
      }
    }

    @keyframes command-palette-in {
      from {
        opacity: 0;
        scale: 0.98;
      }
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="panel"] {
        animation: none;
      }
    }
    """

    stories do
      story :default do
        props open: true, label: "Commands", placeholder: "Search", count: 3
        handles [:run, :dismiss, :query]

        slots inner_block: [
                {Pyro.Components.CommandGroup, [label: "Pages"],
                 [
                   inner_block: [
                     {Pyro.Components.CommandItem, [value: "batches", icon: "flask"],
                      [inner_block: "Batches"]},
                     {Pyro.Components.CommandItem, [value: "tanks", icon: "box"],
                      [inner_block: "Tanks"]}
                   ]
                 ]},
                {Pyro.Components.CommandGroup, [label: "Help"],
                 [
                   inner_block: [
                     {Pyro.Components.CommandItem, [value: "docs", icon: "book", external: true],
                      [inner_block: "Documentation"]}
                   ]
                 ]}
              ]

        part :input
        part :results
        text :status, "3 results"
      end

      story :empty do
        props open: true, label: "Commands", query: "lager", count: 0
        part :empty
        no_part :results
        text :status, "No results"
      end

      story :german do
        locale "de"
        props open: true, label: "Befehle", count: 0
        text :status, "Keine Ergebnisse"
      end

      story :loading do
        description "The results of the query load: a spinner in the search."
        props open: true, label: "Commands", query: "lager", count: 0, loading: true
        root attrs: [data_loading: true]
        part :spinner
        text :empty_text, "Searching…"
        text :status, "Searching…"
      end

      story :item_runs do
        description "An item that handles its own `run`, such as one that opens a page."
        props open: true, label: "Commands", count: 2
        handles [:run, :dismiss, :query]

        slots inner_block: [
                {Pyro.Components.CommandItem, [value: "batches", icon: "flask"],
                 [inner_block: "Batches"], handles: [:run]},
                {Pyro.Components.CommandItem, [value: "new_batch", icon: "plus"],
                 [inner_block: "New batch"]}
              ]

        part :results
        text :status, "2 results"
      end
    end

    conformance do
      behavior "the arrows move the active item, and Enter runs it" do
        story :default
        focused part: :input
        press "ArrowDown"
        press "Enter"
        emitted :run, id: "tanks"
        press "ArrowUp"
        press "ArrowUp"
        press "Enter"
        emitted :run, id: "docs"
      end

      behavior "a click runs an item, and Escape sends dismiss" do
        story :default
        click text: "Batches"
        emitted :run, id: "batches"
        press "Escape"
        emitted :dismiss, reason: "escape"
      end
    end
  end
end
