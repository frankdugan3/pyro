defmodule Pyro.Components.TextInput do
  @moduledoc "A single-line text input with its label, help text and errors."
  use Pyro.Component, design: "design.json"

  component :text_input do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "A single-line text input with its label, help text and errors."

    guide """
    Always set `label`; `hide_label` keeps it for assistive technology
    only, such as in a table cell. Help text goes in the `description`
    slot and `errors` show under the input. In a LiveView form, pass
    `field={@form[:email]}`: it gives the id, the name, the value and the
    errors, and the form's `phx-change` gets the text. Outside a form, and
    in Solid, the input sends `input` with the text; with `value` the text
    is the caller's. The `type` sets the kind of text: a search has a
    search icon, a number opens a numeric keyboard, and a password has a
    button that shows it. With `max_length`, a counter shows while the
    input is editable. A `suffix`, such as the unit of a number, shows
    after the value inside the box, and assistive technology reads it
    with the description (`aria-describedby`). `width` sets the width from the content role of the
    value, as a form grid lays it out.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the input."
    prop :name, :string, doc: "The name of the input in the form."
    prop :value, :string, doc: "The text. Without it, the text is the user's."

    prop :type, {:enum, [:text, :email, :tel, :url, :search, :password, :number]},
      default: :text,
      reflect?: true,
      doc: "The kind of text."

    prop :placeholder, :string,
      text?: true,
      doc: "A hint in the empty input. It does not replace the label."

    prop :min, :string, doc: "The smallest number, for a number."
    prop :max, :string, doc: "The largest number, for a number."

    prop :step, :string,
      doc: "The step of a number, such as \"1\" (a numeric keyboard), \"0.01\" or \"any\"."

    prop :suffix, :string,
      doc: "A short text after the value, inside the box, such as the unit \"l\" of a number."

    prop :max_length, :integer, doc: "The most characters. A counter shows while editable."
    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the input."

    prop :describedby, :string,
      doc:
        "Ids of elements that also describe the control (space separated), such as an error that the caller shows."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs a value. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the input takes no input."
    prop :read_only, :boolean, default: false, doc: "When true, the text shows but cannot change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :autofocus, :boolean,
      default: false,
      doc: "When true, the input takes the focus when it shows."

    prop :width, {:enum, [:code, :term, :name, :phrase, :prose]},
      reflect?: true,
      doc:
        "The width, from the content role of the value. Without it, the input is as wide as its container."

    slot :description, doc: "Help text under the label, such as the format of the value."

    event :input, detail: [value: :string], doc: "The user changed the text."

    form_field name: :name, value: :value, errors: :errors

    field :control do
      frame Pyro.Components.Field
      also [:suffix]
      view Pyro.Components.Value

      display do
        if value != nil and value != "" and suffix != nil, do: value <> " " <> suffix, else: value
      end

      masked do
        type == :password
      end
    end

    state :reveal, :boolean, default: false, doc: "Whether a password shows."

    action :toggle_reveal do
      set :reveal, not reveal
    end

    helper :counter do
      arg :value, {:optional, :string}
      arg :max_length, :integer
      returns :string
      doc "The counter of a text and its most characters, such as \"3/8\"."
      examples [{[nil, 8], "0/8"}, {["IPA", 8], "3/8"}, {["Grüße", 10], "5/10"}]

      body do
        if value != nil,
          do: Integer.to_string(grapheme_count(value)) <> "/" <> Integer.to_string(max_length),
          else: "0/" <> Integer.to_string(max_length)
      end
    end

    template ~PYRO"""
    <div style={if suffix != nil,
      do: "--_suffix: " <> Integer.to_string(grapheme_count(suffix)) <> "ch",
      else: nil}>
      <div :part="box">
        <span :if={type == :search} :part="leading" aria-hidden="true">
          <Pyro.Components.Icon name="search" size={:sm} />
        </span>
        <input
          :part="control"
          :concept={field(:standard)}
          type={if type == :password and reveal, do: :text, else: type}
          inputmode={type == :number and if(step == "1", do: "numeric", else: "decimal")}
          name={name}
          value={value}
          placeholder={placeholder}
          min={min}
          max={max}
          step={step}
          maxlength={max_length}
          required={required}
          disabled={disabled}
          readonly={read_only}
          autofocus={autofocus}
          autocomplete={type == :password and "current-password"}
          :on-input={emit(:input, value: target_value())}
        />
        <span :if={suffix != nil and type != :password} :part="suffix">
          {suffix}
        </span>
        <button
          :if={type == :password}
          type="button"
          :part="reveal"
          :concept={control(:ghost, nil, :sm)}
          aria-label={msg(:show_password)}
          aria-pressed={reveal}
          aria-controls={id_of(:control)}
          disabled={disabled}
          :on-click={toggle_reveal()}
        >
          <Pyro.Components.Icon name="eye" size={:sm} />
        </button>
      </div>
      <span
        :if={max_length != nil and not read_only and not disabled}
        :part="count"
        aria-hidden="true"
      >
        {counter(value, max_length)}
      </span>
    </div>
    """

    style ~CSS"""
    /* `--_suffix` is the length of `suffix`, in the root's style. */
    :host {
      --_suffix: 0ch;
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

    [part~="box"] {
      position: relative;
      display: flex;
      align-items: center;
      inline-size: 100%;
    }

    /* The field concept draws the box and its states (invalid, read-only,
       disabled); these rules set its sizes. */
    [part~="control"] {
      inline-size: 100%;
      margin: 0;
      font-family: inherit;
      line-height: 1.5;

      &:disabled {
        cursor: not-allowed;
      }

      &::placeholder {
        color: --color(neutral, contrast_muted);
      }
    }

    :host([data-type="number"]) [part~="control"] {
      font-variant-numeric: tabular-nums;
    }

    :host([data-type="search"]) [part~="control"] {
      --_field-padding-inline: calc(--inset(control) + --size(icon_sm) + --space(2)) --inset(control);
    }

    :host([data-type="password"]) [part~="control"] {
      --_field-padding-inline: --inset(control) calc(--size(control) + --space(1));
    }

    /* A suffix sits inside the box, after the value: the control keeps
       room for it (`--_suffix`, its length in ch). */
    [part~="box"]:has([part~="suffix"]) [part~="control"] {
      --_field-padding-inline: --inset(control) calc(--inset(control) + var(--_suffix) + --space(2));
    }

    :host([data-type="search"]) [part~="box"]:has([part~="suffix"]) [part~="control"] {
      --_field-padding-inline: calc(--inset(control) + --size(icon_sm) + --space(2)) calc(--inset(control) + var(--_suffix) + --space(2));
    }

    [part~="suffix"] {
      position: absolute;
      inset-inline-end: --inset(control);
      color: --color(neutral, contrast_muted);
      white-space: nowrap;
      pointer-events: none;
    }

    [part~="leading"] {
      position: absolute;
      inset-inline-start: --inset(control);
      display: flex;
      color: --color(neutral, contrast_muted);
      pointer-events: none;
    }

    [part~="reveal"] {
      --_control-padding-inline: 0;
      position: absolute;
      inset-inline-end: --space(1);
      aspect-ratio: 1;
    }

    [part~="count"] {
      align-self: flex-end;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
    }
    """

    messages do
      message :show_password, "Show the password",
        doc: "The name of the button that shows the password; it is pressed while it shows."
    end

    stories do
      story :default do
        props label: "Name", name: "name", value: "Pale ale"
        part :control
        no_part :reveal
      end

      story :search do
        props label: "Search", name: "q", type: :search, placeholder: "Search batches"
        handles [:input]
        part :leading
      end

      story :password do
        props label: "Password", name: "password", type: :password, required: true
        part :reveal
      end

      story :errors do
        props label: "Email", name: "email", type: :email, value: "frank@", errors: ["is invalid"]
        slots description: "We send the receipt here."
      end

      story :counter do
        props label: "Code", name: "code", width: :code, max_length: 8, value: "IPA"
        text :count, "3/8"
      end

      story :suffix do
        props label: "Volume", name: "volume", type: :number, value: "1200", suffix: "l"
        part :suffix
        text :suffix, "l"
        root attrs: [style: "--_suffix: 1ch"]
      end

      story :view do
        props label: "Volume",
              name: "volume",
              type: :number,
              value: "1200",
              suffix: "l",
              view: true

        no_part :control
        no_part :suffix
      end

      story :view_password do
        props label: "Password", name: "password", type: :password, value: "secret", view: true
        no_part :control
        no_part :reveal
      end

      story :german do
        locale "de"
        props label: "Passwort", name: "password", type: :password
        part :reveal
      end
    end

    conformance do
      behavior "typing sends input with the text" do
        story :search
        focus part: :control
        press "a"
        emitted :input, value: "a"
      end

      behavior "the reveal button shows the password" do
        story :password
        click part: :reveal
        attrs part: :control, type: "text"
        attrs part: :reveal, aria_pressed: "true"
      end
    end
  end
end
