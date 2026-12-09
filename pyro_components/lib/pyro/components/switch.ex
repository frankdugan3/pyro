defmodule Pyro.Components.Switch do
  @moduledoc "An on and off switch with its label after it, help text and errors."
  use Pyro.Component, design: "design.json"

  component :switch do
    composite? true
    propagate [:color, :cursor, :font_size, :font_weight, :line_height, :text_align]
    description "An on and off switch with its label after it, help text and errors."

    guide """
    A switch turns a setting on or off at once; use a Checkbox for a
    choice that a form submits later. Set `label`; it follows the switch.
    In a LiveView form, pass `field={@form[:notify]}`. Outside a form, and
    in Solid, a click sends `change` with the new state, and `checked` is
    the caller's. A `read_only` switch shows its state and does not
    change.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label, after the switch."
    prop :name, :string, doc: "The name of the switch in the form."
    prop :checked, :boolean, default: false, doc: "Whether the switch is on; the caller's."
    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the label."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs the switch on. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the switch takes no input."

    prop :read_only, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the switch shows its state and does not change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :autofocus, :boolean,
      default: false,
      doc: "When true, the switch takes the focus when it shows."

    slot :description, doc: "Help text under the label."

    event :change, detail: [value: :boolean], doc: "The user turned the switch on or off."

    form_field name: :name, checked: :checked, errors: :errors

    read_only :read_only

    field :control do
      frame Pyro.Components.Field
      inline true
      view Pyro.Components.Value

      display do
        if checked, do: msg(:yes), else: msg(:no)
      end
    end

    messages do
      message :yes, "Yes", doc: "The value of a checked switch in view mode."
      message :no, "No", doc: "The value of an unchecked switch in view mode."
    end

    template ~PYRO"""
    <div>
      <input :if={name != nil} type="hidden" name={name} value="false" disabled={disabled} />
      <span :part="box">
        <input
          :part="control"
          type="checkbox"
          role="switch"
          name={name}
          value="true"
          checked={checked}
          required={required}
          disabled={disabled}
          autofocus={autofocus}
          aria-readonly={read_only and "true"}
          :on-change={emit(:change, value: target_checked())}
        />
        <span :part="track" aria-hidden="true"><span :part="thumb"></span></span>
      </span>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="box"] {
      position: relative;
      display: inline-flex;
      align-items: center;
      block-size: 1lh;
      font-size: --font-size(small);
      line-height: 1.25;
    }

    /* The native input covers the track: it takes the clicks and the
       focus, and the track after it shows the state. */
    [part~="control"] {
      position: absolute;
      inset: 0;
      z-index: 1;
      inline-size: 100%;
      block-size: 100%;
      margin: 0;
      opacity: 0;
      cursor: pointer;

      &:disabled {
        cursor: not-allowed;
      }
    }

    [part~="track"] {
      position: relative;
      display: inline-block;
      box-sizing: border-box;
      inline-size: calc(--size(icon) * 2);
      block-size: calc(--size(icon) + --space(1));
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(pill);
      background-color: --color(neutral, hover);
      transition: background-color --duration(fast) --easing(standard), border-color --duration(fast) --easing(standard);
    }

    [part~="thumb"] {
      position: absolute;
      inset-block-start: calc(--space(1) / 2 - --border-width(control));
      inset-inline-start: calc(--space(1) / 2 - --border-width(control));
      inline-size: --size(icon);
      block-size: --size(icon);
      border-radius: --radius(pill);
      background-color: --color(neutral, surface);
      box-shadow: --shadow(floating);
      transition: translate --duration(base) --easing(standard);
    }

    [part~="control"]:checked + [part~="track"] {
      border-color: --color(primary, accent);
      background-color: --color(primary, accent);
    }

    [part~="control"]:checked + [part~="track"] [part~="thumb"] {
      translate: calc(--size(icon) - --space(1) / 2) 0;
    }

    [part~="control"]:checked + [part~="track"] [part~="thumb"]:dir(rtl) {
      translate: calc((--size(icon) - --space(1) / 2) * -1) 0;
    }

    [part~="control"]:focus-visible + [part~="track"] {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: --border-width(strong);
    }

    [part~="control"]:is([aria-invalid="true"]) + [part~="track"] {
      border-color: --color(danger, accent);
    }

    [part~="control"]:disabled + [part~="track"] {
      opacity: 0.6;
    }

    :host([data-read-only]) [part~="control"] {
      cursor: default;
    }

    :host([data-read-only]) [part~="track"] {
      border-style: dashed;
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="thumb"] {
        transition: none;
      }
    }
    """

    stories do
      story :default do
        props label: "Notify the team", name: "notify"
        handles [:change]
        part :track
      end

      story :on do
        props label: "Notify the team", name: "notify", checked: true
        handles [:change]
      end

      story :read_only do
        props label: "Notify the team", name: "notify", checked: true, read_only: true
        handles [:change]
      end

      story :errors do
        props label: "Share the recipe",
              name: "share",
              required: true,
              errors: ["must be on to share"]

        part :control
      end

      story :view do
        props label: "Active", checked: true, view: true
        no_part :control
      end
    end

    conformance do
      behavior "a click sends change, and the caller's state stays" do
        story :on
        click part: :control
        emitted :change, value: false
        property part: :control, checked: true
      end

      behavior "a read-only switch does not change" do
        story :read_only
        click part: :control
        not_emitted :change
        property part: :control, checked: true
      end
    end
  end
end
