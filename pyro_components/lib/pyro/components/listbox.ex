defmodule Pyro.Components.Listbox do
  @moduledoc "A list of options to pick several from, with the keyboard or the pointer."
  use Pyro.Component, design: "design.json"

  component :listbox do
    composite? true

    propagate [
      :color,
      :cursor,
      :font_size,
      :font_weight,
      :line_height,
      :list_style,
      :text_align,
      :visibility
    ]

    description "A list of options to pick several from, with the keyboard or the pointer."

    guide """
    Set `label` and `options` (`[%{value: "malt", label: "Malt"}]`). The
    list takes the focus as one stop: Up and Down move (with Shift they
    also select), Home and End go to the ends, Space and Enter toggle the
    option, Ctrl or Cmd+A selects all (or none), and a letter moves to the
    next option that starts with it; a click toggles. A count under the
    list says how many are selected. In a LiveView form, pass
    `field={@form[:malts]}`: each selected value is a hidden input named
    `malts[]`. Outside a form, and in Solid, a change sends `change` with
    the selected values in the order of the options, and `value` is the
    caller's. A `read_only` list moves but does not change.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the list."
    prop :name, :string, doc: "The name of the values in the form, such as `malts[]`."
    prop :value, {:list, :string}, default: [], doc: "The selected values; the caller's."

    prop :options, {:list, {:map, [value: :string, label: :string]}},
      default: [],
      doc: "The options, in order: `value` and `label`."

    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the list."

    prop :required, :boolean,
      default: false,
      doc: "When true, the label shows a mark: the form needs a value."

    prop :disabled, :boolean, default: false, doc: "When true, the list takes no input."

    prop :read_only, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the list moves but does not change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    slot :description, doc: "Help text under the label."

    event :change,
      detail: [value: {:list, :string}],
      doc: "The user changed the selection: the selected values, in the order of the options."

    form_field name: :name, value: :value, errors: :errors, multiple: true

    controller "listbox.ts", emits: [:change]

    active_descendant :list do
      reset :selected
      typeahead true
    end

    messages do
      message :count, "{$selected :integer} of {$total :integer} selected",
        doc: "The count under the list."
    end

    announce :count

    field :list do
      frame Pyro.Components.Field
      view Pyro.Components.Value

      display do
        join(
          Enum.map(
            Enum.filter(options, fn o -> Enum.any?(value, &(&1 == o.value)) end),
            & &1.label
          ),
          ", "
        )
      end
    end

    template ~PYRO"""
    <div>
      <input
        :for={selected <- value}
        type="hidden"
        name={name}
        value={selected}
        disabled={disabled}
      />
      <ul
        :part="list"
        :concept={field(:standard)}
        role="listbox"
        tabindex={if disabled, do: -1, else: 0}
        aria-multiselectable="true"
        aria-disabled={disabled and "true"}
        aria-readonly={read_only and "true"}
        :keys="
          Shift+ArrowDown -> controller(:select_next) |> pass()      # Select the next option too
          Shift+ArrowUp   -> controller(:select_previous) |> pass()  # Select the previous option too
          Space | Enter   -> controller(:toggle)                     # Select or clear the option
          Mod+A           -> controller(:toggle_all)                 # Select all, or none
        "
        :on-click={controller(:click)}
      >
        <li
          :for={option <- options}
          :part="option"
          role="option"
          data-value={option.value}
          aria-selected={Enum.any?(value, &(&1 == option.value))}
        >
          <span :part="check" aria-hidden="true">
            <Pyro.Components.Icon name="check" size={:sm} />
          </span>
          <span>{option.label}</span>
        </li>
      </ul>
      <p :part="count">
        {msg(:count, selected: Enum.count(value), total: Enum.count(options))}
      </p>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      inline-size: 100%;
      min-inline-size: 0;
    }

    /* The field concept draws the box and its states (invalid, read-only,
       disabled). */
    [part~="list"] {
      --_field-block-size: auto;
      display: flex;
      flex-direction: column;
      gap: 1px;
      max-block-size: calc(8 * --size(control_sm));
      margin: 0;
      padding-block: --space(1);
      overflow-y: auto;
      list-style: none;
      cursor: default;
    }

    [part~="option"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      min-block-size: --size(control_sm);
      padding-inline: --space(2);
      border-radius: --radius(small);
      color: --color(neutral, contrast);
      font-size: --font-size(small);
    }

    [part~="option"]:is([data-active]) {
      background-color: --color(neutral, hover);
    }

    [part~="list"]:focus-visible [part~="option"]:is([data-active]) {
      outline: solid --border-width(control) --color(primary, accent);
      outline-offset: -1px;
    }

    [part~="check"] {
      display: inline-flex;
      color: --color(primary, accent);
      visibility: hidden;
    }

    [part~="option"]:is([aria-selected="true"]) [part~="check"] {
      visibility: visible;
    }

    [part~="count"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
    }
    """

    stories do
      story :default do
        props label: "Malts",
              name: "malts[]",
              value: ["pilsner", "munich"],
              options: [
                %{value: "pilsner", label: "Pilsner"},
                %{value: "munich", label: "Munich"},
                %{value: "crystal", label: "Crystal"},
                %{value: "chocolate", label: "Chocolate"},
                %{value: "wheat", label: "Wheat"}
              ]

        handles [:change]
        text :count, "2 of 5 selected"
      end

      story :german do
        locale "de"

        props label: "Malze",
              value: ["wheat"],
              options: [%{value: "pilsner", label: "Pilsner"}, %{value: "wheat", label: "Weizen"}]

        text :count, "1 von 2 ausgewählt"
      end
    end

    conformance do
      behavior "Space toggles the active option" do
        story :default
        focus part: :list
        press "ArrowDown"
        press "ArrowDown"
        press " "
        emitted :change, value: ["pilsner", "munich", "crystal"]
      end

      behavior "Shift and Down select the option they reach" do
        story :default
        focus part: :list
        press "End"
        press "Shift+ArrowUp"
        emitted :change, value: ["pilsner", "munich", "chocolate"]
      end

      behavior "Ctrl+A selects all" do
        story :default
        focus part: :list
        press "Control+a"
        emitted :change, value: ["pilsner", "munich", "crystal", "chocolate", "wheat"]
      end

      behavior "a click toggles an option" do
        story :default
        click text: "Munich"
        emitted :change, value: ["pilsner"]
      end
    end
  end
end
