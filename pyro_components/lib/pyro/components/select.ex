defmodule Pyro.Components.Select do
  @moduledoc "A native select of options, with its label, help text and errors."
  use Pyro.Component, design: "design.json"

  component :select do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "A native select of options, with its label, help text and errors."

    guide """
    Set `label` and `options` (`[%{value: "ipa", label: "IPA"}]`, with an
    optional `description`, which shows as the option's tooltip). The
    empty option comes first while there is no value, with the `prompt`
    as its text; a `required` select disables it once a value is set. A
    value that is not among the options shows as its own option, so it is
    not lost. In a LiveView form, pass `field={@form[:style]}`. Outside a
    form, and in Solid, a choice sends `change` with the value (nil for
    the empty option), and `value` is the caller's. A `read_only` select
    shows its value and does not open.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the select."
    prop :name, :string, doc: "The name of the select in the form."
    prop :value, :string, doc: "The chosen value; the caller's."

    prop :options,
         {:list,
          {:map,
           [
             value: :string,
             label: :string,
             description: {:optional, :string},
             count: {:optional, :integer}
           ]}},
         default: [],
         doc:
           "The options, in order: `value`, `label`, an optional `description`, and an optional `count` (the records that the option finds, a facet count) shown after the label."

    prop :prompt, :string,
      text?: true,
      doc: "The text of the empty option, such as \"Choose a style\"."

    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the select."

    prop :describedby, :string,
      doc:
        "Ids of elements that also describe the control (space separated), such as an error that the caller shows."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs a value. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the select takes no input."

    prop :read_only, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the select shows its value and does not open."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :autofocus, :boolean,
      default: false,
      doc: "When true, the select takes the focus when it shows."

    prop :width, {:enum, [:code, :term, :name, :phrase, :prose]},
      reflect?: true,
      doc:
        "The width, from the content role of the value. Without it, the select is as wide as its container."

    slot :description, doc: "Help text under the label."

    event :change,
      detail: [value: {:optional, :string}],
      doc: "The user chose an option: its value, or nil for the empty option."

    form_field name: :name, value: :value, errors: :errors

    read_only :read_only

    field :control do
      frame Pyro.Components.Field
      view Pyro.Components.Value

      display do
        join(Enum.map(Enum.filter(options, &(&1.value == value)), & &1.label), "")
      end
    end

    template ~PYRO"""
    <div>
      <select
        :part="control"
        :concept={field(:standard)}
        name={name}
        value={value || ""}
        required={required}
        disabled={disabled}
        aria-readonly={read_only}
        autofocus={autofocus}
        :on-change={emit(:change, value: if(target_value() == "", do: nil, else: target_value()))}
      >
        <option
          :if={prompt != nil or value == nil}
          value=""
          disabled={required and value != nil}
          selected={value == nil}
        >
          {prompt || ""}
        </option>
        <option
          :if={value != nil and not Enum.any?(options, &(&1.value == value))}
          value={value}
          selected
        >
          {value}
        </option>
        <option
          :for={option <- options}
          value={option.value}
          title={option.description}
          selected={option.value == value}
        >
          {option.label}{if option.count == nil,
            do: "",
            else: " (" <> format(option.count, :number) <> ")"}
        </option>
      </select>
    </div>
    """

    style ~CSS"""
    :host {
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

    /* The field concept draws the box and its states (invalid, read-only
       by `aria-readonly`, disabled). */
    [part~="control"] {
      inline-size: 100%;
      margin: 0;
      font-family: inherit;
      line-height: 1.5;
      cursor: pointer;

      &:disabled {
        cursor: not-allowed;
      }
    }

    :host([data-read-only]) [part~="control"] {
      cursor: default;
    }
    """

    stories do
      story :default do
        props label: "Style",
              name: "style",
              value: "ipa",
              options: [
                %{value: "pale", label: "Pale ale"},
                %{value: "ipa", label: "IPA", description: "India pale ale"},
                %{value: "stout", label: "Stout"}
              ]

        handles [:change]
        part :control
      end

      story :counts do
        description "Facet counts after the labels; an option holds only text."

        props label: "Stage",
              options: [
                %{value: "brewing", label: "Brewing", count: 3},
                %{value: "fermenting", label: "Fermenting", count: 1250}
              ]

        handles [:change]
      end

      story :controlled do
        description "A caller that takes the choice."

        props label: "Style",
              name: "style",
              value: "ipa",
              options: [
                %{value: "pale", label: "Pale ale"},
                %{value: "ipa", label: "IPA"},
                %{value: "stout", label: "Stout"}
              ]

        handles change: {:value, :value}
      end

      story :prompt do
        props label: "Style",
              name: "style",
              prompt: "Choose a style",
              required: true,
              options: [%{value: "pale", label: "Pale ale"}, %{value: "stout", label: "Stout"}]
      end

      story :missing do
        props label: "Style",
              name: "style",
              value: "lager",
              options: [%{value: "pale", label: "Pale ale"}, %{value: "stout", label: "Stout"}]
      end

      story :read_only do
        props label: "Style",
              name: "style",
              value: "stout",
              read_only: true,
              options: [%{value: "pale", label: "Pale ale"}, %{value: "stout", label: "Stout"}]

        handles [:change]
      end

      story :view do
        props label: "Style",
              value: "ipa",
              view: true,
              options: [%{value: "ipa", label: "IPA"}, %{value: "stout", label: "Stout"}]

        no_part :control
      end
    end

    conformance do
      behavior "a choice sends change, and the caller's value stays" do
        story :default
        focus part: :control
        press "ArrowDown"
        emitted :change, value: "stout"
        property part: :control, value: "ipa"
      end

      behavior "a caller that takes the choice shows it" do
        story :controlled
        focus part: :control
        press "ArrowDown"
        emitted :change, value: "stout"
        property part: :control, value: "stout"
      end
    end
  end
end
