defmodule Pyro.Components.CopyButton do
  @moduledoc "A button that copies a value to the clipboard and says that it did."
  use Pyro.Component, design: "design.json"

  component :copy_button do
    propagate [:color, :cursor]
    concept_defaults variant: :ghost
    description "A button that copies a value to the clipboard and says that it did."

    guide """
    Set `value` to the text to copy, such as an id, a link or a token. The
    button shows a copy icon and, with `show_label`, its `label` as text.
    After a copy, the icon is a check for a moment, and a hidden status
    says "Copied" to assistive technology. A browser that refuses the
    clipboard leaves the button as it was. Copying does not send an event:
    the value is on the page already.
    """

    controller "copy_button.ts"

    prop :value, :string, required?: true, doc: "The text that the button copies."

    prop :label, :string,
      text?: true,
      doc: "The accessible name of the button. Defaults to \"Copy\"."

    prop :show_label, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the label shows as text after the icon."

    prop :size, {:enum, [:sm, :md]},
      default: :md,
      reflect?: true,
      doc: "The size of the button. Use `sm` in dense rows, such as a table."

    prop :disabled, :boolean,
      default: false,
      doc: "When true, the button does not respond to input."

    messages do
      message :copy, "Copy", doc: "The default name of the button."
      message :copied, "Copied", doc: "The status after a copy."
    end

    template ~PYRO"""
    <span>
      <button
        :part="button"
        :concept={control(variant, intent, size)}
        type="button"
        disabled={disabled}
        data-value={value}
        aria-label={if show_label, do: nil, else: label || msg(:copy)}
        title={if show_label, do: nil, else: label || msg(:copy)}
        :on-click={controller(:copy)}
      >
        <Pyro.Components.Icon :part="icon" name="copy" size={size} />
        <Pyro.Components.Icon :part="done" name="check" size={size} />
        <span :if={show_label} :part="label">{label || msg(:copy)}</span>
      </button>
      <span :part="status" :sr-only role="status" aria-live="polite" data-message={msg(:copied)}></span>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
    }

    /* Icon only: the button is as wide as it is tall. */
    :host(:not([data-show-label])) [part~="button"] {
      --_control-padding-inline: 0;
      aspect-ratio: 1;
    }

    [part~="done"] {
      display: none;
      color: --color(success, contrast);
    }

    [part~="button"]:is([data-copied]) [part~="icon"] {
      display: none;
    }

    [part~="button"]:is([data-copied]) [part~="done"] {
      display: inline-flex;
    }
    """

    stories do
      story :default do
        props value: "B-1024"
        root tag: :span
        part :button
        part :status
        no_part :label
      end

      story :with_label do
        props value: "https://example.com/batches/B-1024",
              label: "Copy the link",
              show_label: true

        part :label
        text :label, "Copy the link"
      end

      story :small do
        props value: "B-1024", label: "Copy the batch number", size: :sm
        root attrs: [data_size: "sm"]
      end
    end

    conformance do
      expect "the button is named Copy without a label" do
        given value: "B-1024"
        part :button
      end
    end
  end
end
