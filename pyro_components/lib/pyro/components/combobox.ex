defmodule Pyro.Components.Combobox do
  @moduledoc "A searchable choice of one or several options, whose caller runs the search."
  use Pyro.Component, design: "design.json"

  component :combobox do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "A searchable choice of one or several options, whose caller runs the search."

    guide """
    Typing sends `search` with the text (200 ms after the last key); set
    `options` (`[%{value: "citra", label: "Citra"}]`) from the results,
    with `loading` while they come and `failed` if they do not. The list
    opens under the input. A choice sends `change` with the new
    `selected` list, which you set: one option, or with `multiple` any
    number, shown as chips with Remove buttons.

    With `free_text` the options are suggestions, and the typed text is the
    value. Enter or leaving the input commits it (`change` with
    `%{value: text, label: text}`). An emptied input clears a single value.
    `multiple` with `free_text` and no options is an input of words, such
    as tags.

    In a LiveView form, each chosen value is a hidden input named `name`
    (`hops[]` for several). Keys: Down opens or moves, Up moves, Alt+Up
    closes, Enter chooses, Escape closes. Tab chooses after the arrow keys.
    Backspace in an empty input removes the last chip.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the input."
    prop :name, :string, doc: "The name of the values in the form, such as `hops[]` for several."

    prop :selected, {:list, {:map, [value: :string, label: :string]}},
      default: [],
      doc: "The chosen options; the caller's."

    prop :options,
         {:list, {:map, [value: :string, label: :string, count: {:optional, :integer}]}},
         default: [],
         doc:
           "The results of the last search; an optional `count` (the records that the option finds, a facet count) shows after the label."

    prop :multiple, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, several options can be chosen."

    prop :free_text, :boolean,
      default: false,
      doc:
        "When true, the typed text is the value (the options are suggestions): Enter or leaving the input commits it."

    prop :loading, :boolean, default: false, doc: "When true, a search is running."
    prop :failed, :boolean, default: false, doc: "When true, the last search failed."
    prop :placeholder, :string, text?: true, doc: "A hint in the empty input."
    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the input."

    prop :describedby, :string,
      doc:
        "Ids of elements that also describe the control (space separated), such as an error that the caller shows."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs a value. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the input takes no input."

    prop :read_only, :boolean,
      default: false,
      doc: "When true, the choice shows but cannot change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :width, {:enum, [:code, :term, :name, :phrase, :prose]},
      reflect?: true,
      doc:
        "The width, from the content role of the value. Without it, the input is as wide as its container."

    slot :description, doc: "Help text under the label."

    event :search, detail: [text: :string], doc: "The user typed: run the search for the text."

    event :change,
      detail: [value: {:list, {:map, [value: :string, label: :string]}}],
      doc: "The user changed the choice: the new list of chosen options."

    controller "combobox.ts",
      props: [:selected, :multiple, :free_text, :disabled, :read_only],
      emits: [:search, :change]

    popover on: :popup, trigger: :input

    messages do
      message :show_options, "Show the options",
        doc: "The name of the button that opens the list."

      message :clear, "Clear the choice",
        doc: "The name of the button that clears a single choice."

      message :remove, "Remove {$name :string}", doc: "The name of a chip's Remove button."
      message :loading, "Searching…", doc: "The status while a search runs."
      message :failed, "The search failed.", doc: "The status of a failed search."
      message :none, "No suggestions", doc: "The status of a search with no results."
      message :add_hint, "Press Enter to add the text.", doc: "The hint of free text."

      message :results,
              ".match {$count :integer}\none {{{$count} suggestion}}\n* {{{$count} suggestions}}",
              doc: "The status of a search: the number of results."
    end

    announce :status
    form_field name: :name, errors: :errors

    field :input do
      frame Pyro.Components.Field
      view Pyro.Components.Value

      display do
        join(Enum.map(selected, & &1.label), ", ")
      end
    end

    template ~PYRO"""
    <div>
      <input
        :for={option <- selected}
        type="hidden"
        name={name}
        value={option.value}
        disabled={disabled}
      />
      <div :part="control" :concept={field(:standard)} :on-mousedown={controller(:press)}>
        <span :if={multiple} :part="chips" :on-click={controller(:remove)}>
          <span :for={option <- selected} :part="chip">
            {option.label}
            <button
              type="button"
              :part="chip_remove"
              tabindex="-1"
              data-value={option.value}
              aria-label={msg(:remove, name: option.label)}
              disabled={disabled or read_only}
            >
              <Pyro.Components.Icon name="x" size={:sm} />
            </button>
          </span>
        </span>
        <input
          :part="input"
          type="text"
          role="combobox"
          autocomplete="off"
          aria-autocomplete="list"
          aria-expanded="false"
          aria-controls={id_of(:listbox)}
          placeholder={placeholder}
          disabled={disabled}
          readonly={read_only}
          :on-input={controller(:typed)}
          :on-keydown={controller(:key)}
        />
        <button
          :if={not multiple and not Enum.empty?(selected)}
          type="button"
          :part="clear"
          tabindex="-1"
          aria-label={msg(:clear)}
          disabled={disabled or read_only}
          :on-click={controller(:clear)}
        >
          <Pyro.Components.Icon name="x" size={:sm} />
        </button>
        <button
          type="button"
          :part="toggle"
          tabindex="-1"
          aria-label={msg(:show_options)}
          disabled={disabled or read_only}
          :on-click={controller(:toggle)}
        >
          <Pyro.Components.Icon name="chevron-down" size={:sm} />
        </button>
      </div>
      <div :part="popup" popover="manual">
        <ul
          :part="listbox"
          id={id_of(:listbox)}
          role="listbox"
          aria-label={label}
          aria-multiselectable={multiple and "true"}
          :on-pointermove={controller(:hover)}
          :on-click={controller(:pick)}
        >
          <li
            :for={option <- options}
            :part="option"
            role="option"
            data-value={option.value}
            data-label={option.label}
            aria-selected={Enum.any?(selected, &(&1.value == option.value))}
          >
            {option.label}
            <span :if={option.count != nil} :part="option_count">{format(option.count, :number)}</span>
          </li>
        </ul>
        <p :if={free_text and multiple} :part="hint">{msg(:add_hint)}</p>
        <p :part="status">
          {if loading,
            do: msg(:loading),
            else:
              if(failed,
                do: msg(:failed),
                else:
                  if(Enum.empty?(options),
                    do: msg(:none),
                    else: msg(:results, count: Enum.count(options))
                  )
              )}
        </p>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      anchor-scope: --combobox;
      display: block;
      inline-size: 100%;
      min-inline-size: 0;
    }

    :host([data-width="code"]) {
      max-inline-size: --width(code);
    }

    :host([data-width="term"]) {
      max-inline-size: --width(term);
    }

    :host([data-width="name"]) {
      max-inline-size: --width(name);
    }

    :host([data-width="phrase"]) {
      max-inline-size: --width(phrase);
    }

    /* The field concept draws the box around the chips and the input, red
       when the input is invalid. */
    [part~="control"] {
      --_field-padding-inline: --space(1);
      anchor-name: --combobox;
      display: flex;
      flex-wrap: wrap;
      gap: --space(1);
      align-items: center;
      cursor: text;
    }

    [part~="chips"] {
      display: contents;
    }

    [part~="chip"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      padding-inline: --space(2) 0;
      border-radius: --radius(small);
      background-color: --color(neutral, selected);
      color: --color(neutral, contrast);
      font-size: --font-size(small);
    }

    [part~="chip-remove"], [part~="clear"], [part~="toggle"] {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      padding: --space(1);
      border: 0;
      border-radius: --radius(small);
      background: none;
      color: --color(neutral, contrast_muted);
      cursor: pointer;

      &:disabled {
        cursor: not-allowed;
      }
    }

    [part~="input"] {
      flex: 1 1 6rem;
      min-inline-size: 0;
      min-block-size: calc(--size(control) - 2 * --border-width(control));
      padding-inline: --space(2);
      border: 0;
      outline: none;
      background: none;
      color: inherit;
      font: inherit;
    }

    [part~="popup"] {
      position-anchor: --combobox;
      position-area: block-end span-inline-end;
      position-try-fallbacks: flip-block;
      inline-size: anchor-size(inline);
      max-block-size: 18rem;
      margin: --space(1) 0 0;
      padding: --space(1);
      overflow-y: auto;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
    }

    [part~="listbox"] {
      display: flex;
      flex-direction: column;
      gap: 1px;
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="option"] {
      display: flex;
      align-items: center;
      min-block-size: --size(control_sm);
      padding-inline: --space(2);
      border-radius: --radius(small);
      font-size: --font-size(small);
      cursor: pointer;
    }

    [part~="option"]:is([data-active]) {
      background-color: --color(neutral, hover);
    }

    [part~="option"]:is([aria-selected="true"]) {
      font-weight: --font-weight(medium);
    }

    /* A count of the option's records (a facet count), like FilterBar's. */
    [part~="option-count"] {
      min-inline-size: --space(5);
      margin-inline-start: auto;
      padding-inline: --space(1);
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(regular);
      font-variant-numeric: tabular-nums;
      text-align: center;
    }

    [part~="hint"], [part~="status"] {
      margin: 0;
      padding: --space(1) --space(2);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
    }
    """

    stories do
      story :default do
        props label: "Hop",
              name: "hop",
              selected: [%{value: "citra", label: "Citra"}],
              options: [
                %{value: "citra", label: "Citra"},
                %{value: "cascade", label: "Cascade"},
                %{value: "mosaic", label: "Mosaic"}
              ]

        handles [:search, :change]
        part :input
      end

      story :multiple do
        props label: "Hops",
              name: "hops[]",
              multiple: true,
              selected: [%{value: "citra", label: "Citra"}, %{value: "mosaic", label: "Mosaic"}],
              options: [
                %{value: "cascade", label: "Cascade"},
                %{value: "simcoe", label: "Simcoe"}
              ]

        handles [:search, :change]
        part :chips
      end

      story :empty do
        props label: "Hop", placeholder: "Search hops"
        handles [:search, :change]
        text :status, "No suggestions"
      end

      story :free_text do
        props label: "City",
              name: "city",
              free_text: true,
              selected: [%{value: "Akron", label: "Akron"}],
              options: [%{value: "Akron", label: "Akron"}, %{value: "Canton", label: "Canton"}]

        handles [:search, :change]
        part :input
      end

      story :tags do
        props label: "Labels",
              name: "labels[]",
              multiple: true,
              free_text: true,
              selected: [%{value: "bug", label: "bug"}]

        handles [:search, :change]
        part :chips
      end

      story :german do
        locale "de"

        props label: "Hopfen",
              options: [%{value: "citra", label: "Citra"}, %{value: "mosaic", label: "Mosaic"}]

        text :status, "2 Vorschläge"
      end
    end

    conformance do
      behavior "typing sends search" do
        story :empty
        focus part: :input
        press "c"
        emitted :search, text: "c"
      end

      behavior "Down opens the list, and Enter chooses" do
        story :default
        focus part: :input
        press "ArrowDown"
        open part: :listbox
        press "ArrowDown"
        press "Enter"
        emitted :change
      end

      behavior "Escape closes the list" do
        story :default
        focus part: :input
        press "ArrowDown"
        open part: :listbox
        press "Escape"
        closed part: :listbox
      end

      behavior "free text: Enter makes the typed text the value" do
        story :free_text
        focus part: :input
        press "Backspace"
        press "x"
        press "Enter"
        emitted :change
      end

      behavior "tags: Enter adds the typed text" do
        story :tags
        focus part: :input
        press "x"
        press "Enter"
        emitted :change
      end

      behavior "Backspace in an empty input removes the last chip" do
        story :multiple
        focus part: :input
        press "Backspace"
        emitted :change
      end
    end
  end
end
