defmodule Pyro.Components.LinkButton do
  @moduledoc "A link that looks like a button."
  use Pyro.Component, design: "design.json"

  component :link_button do
    propagate [:cursor, :font_size]
    description "A link that looks like a button."

    guide """
    Use a link button to go to another page, where a button would start an
    action. It looks like a button: `variant` sets the importance and
    `intent` the meaning. Set `label` to the text, or put the text in the default slot.
    Set `icon` to show an icon before the text; the `leading` slot replaces
    it. A link cannot be disabled: render a button when the action is not
    available. In LiveView, set `navigate` or `patch` as on any link.
    """

    prop :href, :string, required?: true, live_view: :link, doc: "The link target."

    prop :label, :string,
      text?: true,
      doc: "The text of the link. Without it, the default slot holds the text."

    prop :size, {:enum, [:sm, :md]},
      default: :md,
      reflect?: true,
      doc: "The size of the link. Use `sm` in dense rows, such as a table or a toolbar."

    prop :icon, :icon, doc: "The name of an icon before the text. The `leading` slot replaces it."
    prop :tooltip, :string, text?: true, doc: "The tooltip, as the `title` attribute."

    slot :leading, doc: "Content before the text, such as a custom icon. It replaces `icon`."
    slot :inner_block, doc: "The text of the link, when `label` is not set."

    event :click, native: true, doc: "The user followed the link."

    navigation prop: :href

    template ~PYRO"""
    <a :concept={control(variant, intent, size)} href={href} title={tooltip}>
      <span :if={icon != nil or slotted?(:leading)} :part="icon">
        <:slot name="leading"><Pyro.Components.Icon name={icon} size={size} /></:slot>
      </span>
      <span :if={label != nil} :part="label">{label}</span>
      <span :else :part="label"><:slot /></span>
    </a>
    """

    style ~CSS"""
    [part~="icon"] {
      display: inline-flex;
    }
    """

    stories do
      story :default do
        props href: "#batches", label: "All batches"
        root tag: :a, attrs: [href: "#batches"]
        text :label, "All batches"
        no_part :icon
      end

      story :with_icon do
        props href: "#new", label: "New batch", icon: "plus", variant: :outline
        part :icon
        renders Pyro.Components.Icon
      end

      story :ghost do
        props href: "#recipes", label: "Recipes", variant: :ghost, size: :sm
      end

      matrix story: :default, variant: [:variant], theme: [:light, :dark]
    end
  end
end
