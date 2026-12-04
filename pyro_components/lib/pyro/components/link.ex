defmodule Pyro.Components.Link do
  @moduledoc "A text link: the link of the current page, or an external link that opens a new tab."
  use Pyro.Component, design: "design.json"

  component :link do
    propagate [:color, :font_weight]

    description "A text link: the link of the current page, or an external link that opens a new tab."

    guide """
    Put the text of the link in the default slot and set `href`. Set
    `current` on the link of the page that shows, such as in a navigation:
    it gets aria-current and does not look like a link. Set `external` for
    a link to another site: it opens in a new tab, shows an icon, and says
    so to assistive technology. Use a button for an action that does not
    navigate. In LiveView, set `navigate` or `patch` as on any link.
    """

    prop :href, :string, required?: true, live_view: :link, doc: "The URL of the link."

    prop :external, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the link opens in a new tab, with an icon and a hidden note."

    prop :current, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the link is the link of the current page, as aria-current."

    slot :inner_block, doc: "The text of the link."

    event :click, native: true, doc: "The user followed the link. The browser then navigates."

    messages do
      message :new_tab, "(opens in a new tab)",
        doc: "The hidden note of an external link, for assistive technology."
    end

    navigation prop: :href

    template ~PYRO"""
    <a
      href={href}
      target={external and "_blank"}
      rel={external and "noopener noreferrer"}
      aria-current={current and "page"}
    >
      <:slot />
      <Pyro.Components.Icon :if={external} :part="icon" name="external" size={:sm} />
      <span :if={external} :sr-only :part="note">{" " <> msg(:new_tab)}</span>
    </a>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      border-radius: --radius(small);
      color: --color(primary, contrast);
      text-decoration: underline;
      text-underline-offset: 0.15em;
      transition: color --duration(fast) --easing(standard);

      &:hover {
        color: --color(primary, accent);
      }

      &:focus-visible {
        outline: --border-width(strong) solid --color(primary, accent);
        outline-offset: --border-width(strong);
      }
    }

    :host([data-current]) {
      color: --color(neutral, contrast);
      font-weight: --font-weight(strong);
      text-decoration: none;
    }

    [part~="icon"] {
      opacity: 0.75;
    }
    """

    stories do
      story :default do
        props href: "#batches"
        slots inner_block: "All batches"
        root tag: :a, attrs: [href: "#batches"]
        no_attr :aria_current
        no_part :icon
        no_part :note
      end

      story :current do
        props href: "#batches", current: true
        slots inner_block: "Batches"
        root attrs: [aria_current: "page", data_current: true]
      end

      story :external do
        props href: "https://example.com", external: true
        slots inner_block: "Documentation"
        root attrs: [target: "_blank", rel: "noopener noreferrer"]
        part :icon
        text :note, "(opens in a new tab)"
      end

      story :external_german do
        locale "de"
        props href: "https://example.com", external: true
        slots inner_block: "Dokumentation"
        text :note, "(öffnet in einem neuen Tab)"
      end
    end
  end
end
