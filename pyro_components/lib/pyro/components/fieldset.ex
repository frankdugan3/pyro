defmodule Pyro.Components.Fieldset do
  @moduledoc "A group of controls with a legend, help text and errors."
  use Pyro.Component, design: "design.json"

  component :fieldset do
    composite? true
    propagate [:color, :font_size, :font_weight, :line_height, :text_align]
    description "A group of controls with a legend, help text and errors."

    guide """
    Put related controls in the default slot, such as the parts of an
    address, and name them with `legend`; `hide_legend` keeps it for
    assistive technology only. Help text goes in the `description` slot,
    and `errors` of the group as a whole show under it. It has no value of
    its own: each control takes part in the form.
    """

    prop :legend, :string, text?: true, required?: true, doc: "The legend of the group."

    prop :hide_legend, :boolean,
      default: false,
      doc: "When true, the legend is for assistive technology only."

    prop :errors, {:list, :string}, default: [], doc: "The errors of the group as a whole."

    slot :description, doc: "Help text under the legend."
    slot :inner_block, doc: "The controls."

    template ~PYRO"""
    <div>
      <Pyro.Components.Field
        for={id_of(:content)}
        label={legend}
        hide_label={hide_legend}
        errors={errors}
        group
      >
        <:description :if={slotted?(:description)}><:slot name="description" /></:description>
        <div :part="content" id={id_of(:content)}><:slot /></div>
      </Pyro.Components.Field>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="content"] {
      display: flex;
      flex-direction: column;
      gap: --space(3);
      padding-block-start: --space(1);
    }
    """

    stories do
      story :default do
        props legend: "Delivery address"
        slots inner_block: "The controls", description: "Where the brewery ships the order."
        part :content
      end

      story :errors do
        props legend: "Delivery address", errors: ["the postal code does not match the city"]
        slots inner_block: "The controls"
      end
    end
  end
end
