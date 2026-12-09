defmodule Pyro.Components.NavItem do
  @moduledoc "A link of a navigation menu."
  use Pyro.Component, design: "design.json"

  component :nav_item do
    propagate [:color, :cursor, :font, :font_size, :font_weight, :text_align, :white_space]
    description "A link of a navigation menu."

    guide """
    Put nav items in a nav menu or a nav group. Set `navigate` to a page of
    the app (`<.link navigate>` in LiveView) or `href` to any URL, and
    `current` on the item of the page that shows. An `external` link opens
    in a new tab, and says so. Set `icon` for an icon before the label, and
    `dot` with `variant` for a status dot after it, such as new items, or
    `count` (with `count_label`, what it counts) for a number after it, such
    as the late batches, in `variant`. In
    Solid, the link sends `navigate` with its URL, for an app that routes
    in the page.
    """

    prop :href, :string, doc: "The URL of the link, a plain link."

    prop :navigate, :string,
      live_view: :navigate,
      doc: "The page of the app that the link opens: `<.link navigate>` in LiveView."

    prop :current, :boolean,
      default: false,
      doc: "When true, the link is the page that shows, as `aria-current=\"page\"`."

    prop :external, :boolean,
      default: false,
      doc: "When true, the link opens in a new tab, and says so."

    prop :icon, :icon, doc: "The name of an icon before the label."

    prop :dot, :boolean,
      default: false,
      doc: "When true, a status dot after the label, in `variant`."

    prop :count, :integer,
      doc:
        "A count after the label, such as the number of late batches, in `variant`. Nil: no count."

    prop :count_label, :string,
      text?: true,
      doc:
        "What the count counts, read after it by assistive technology and in its tooltip (`late`: \"3 late\")."

    slot :inner_block, required?: true, doc: "The label of the link."

    event :navigate, detail: [href: :string], doc: "The user followed the link."

    messages do
      message :new_tab, "opens in a new tab", doc: "The hidden text of an external link."
    end

    navigation prop: :href

    template ~PYRO"""
    <li>
      <a
        :part="link"
        href={href || navigate}
        aria-current={if current, do: "page", else: nil}
        target={if external, do: "_blank", else: nil}
        rel={if external, do: "noopener", else: nil}
        :on-click={emit(:navigate, href: href || navigate || "")}
      >
        <Pyro.Components.Icon :if={icon != nil} :part="icon" name={icon} size={:sm} />
        <span :part="label"><:slot /></span>
        <span
          :if={count != nil}
          :part="count"
          :concept={status(variant)}
          title={if count_label != nil, do: Integer.to_string(count) <> " " <> count_label, else: nil}
        >
          {Integer.to_string(count)}<span :if={count_label != nil} :sr-only>{" " <> count_label}</span>
        </span>
        <span :if={dot} :part="dot" :concept={status(variant)} aria-hidden="true"></span>
        <span :if={dot and variant_prefix(:status, variant) != ""} :sr-only>
          {variant_prefix(:status, variant)}
        </span>
        <Pyro.Components.Icon :if={external} :part="external" name="external" size={:sm} />
        <span :if={external} :sr-only>{msg(:new_tab)}</span>
      </a>
    </li>
    """

    style ~CSS"""
    :host {
      display: block;
    }

    [part~="link"] {
      position: relative;
      display: flex;
      gap: --space(2);
      align-items: center;
      min-block-size: --size(control);
      padding-inline: --space(2);
      border-radius: --radius(small);
      color: --color(neutral, contrast_muted);
      font-weight: --font-weight(medium);
      text-decoration: none;

      &:hover {
        background-color: --color(neutral, hover);
        color: --color(neutral, contrast);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }
    }

    [part~="link"]:is([aria-current="page"]) {
      background-color: --color(primary, subtle);
      color: --color(primary, contrast);
    }

    [part~="label"] {
      flex: 1 1 auto;
      min-inline-size: 0;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="count"] {
      flex: none;
      min-inline-size: --size(control_sm);
      padding-inline: --space(1);
      border-radius: --radius(pill);
      font-size: --font-size(small);
      font-variant-numeric: tabular-nums;
      text-align: center;
    }

    [part~="dot"] {
      flex: none;
      inline-size: --space(2);
      block-size: --space(2);
      border-radius: --radius(pill);
    }

    [part~="external"] {
      color: --color(neutral, contrast_muted);
    }

    /* In an app shell's collapsed sidebar (a rail, the container
       `app-sidebar`): the icon only, with the label for assistive
       technology, and the count or the dot on the icon's corner. */
    @container app-sidebar (inline-size < 8rem) {
      [part~="link"] {
        justify-content: center;
        padding-inline: 0;
      }

      [part~="label"], [part~="external"] {
        position: absolute;
        inline-size: 1px;
        block-size: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }

      [part~="count"] {
        position: absolute;
        inset-block-start: 0;
        inset-inline-end: 0;
        min-inline-size: auto;
        padding-inline: --space(1);
        font-size: --font-size(caption);
        line-height: 1.25;
      }

      [part~="dot"] {
        position: absolute;
        inset-block-start: --space(1);
        inset-inline-end: --space(1);
      }
    }
    """

    # An item of a nav menu's list: the frame is that list.
    stories do
      story :default do
        frame "ul"
        props navigate: "#batches", icon: "flask", current: true
        slots inner_block: "Batches"
        root tag: :li
        part :link
        part :icon
        text :label, "Batches"
      end

      story :count do
        frame "ul"
        props navigate: "#batches", count: 3, count_label: "late", variant: :warning
        slots inner_block: "Batches"
        part :count
        text :count, "3 late"
      end

      story :external do
        frame "ul"
        props href: "https://example.com/docs", external: true
        slots inner_block: "Docs"
        part :external
      end
    end
  end
end
