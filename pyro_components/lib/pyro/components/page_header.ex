defmodule Pyro.Components.PageHeader do
  @moduledoc "The header of a page: a link back, the heading, a description, the meta and the actions."
  use Pyro.Component, design: "design.json"

  component :page_header do
    propagate [:color, :font_size, :font_weight]

    description "The header of a page: a link back, the heading, a description, the meta and the actions."

    guide """
    Set `title` to the title of the page. A page has `level` 1; a card on a
    full page has `level` 2. Set `back_navigate` (a page of the app) or
    `back_href` (any URL), and `back_label`, for a link back,
    such as back to the list. Put a short summary in the `description` slot,
    the presence or the status in the `meta` slot, and the buttons in the
    `actions` slot. The meta and the actions sit at the end of the line, and
    move below the heading on a small screen.
    """

    prop :title, :string, text?: true, required?: true, doc: "The title of the page."

    prop :level, :integer,
      default: 1,
      reflect?: true,
      doc: "The heading level: 1 on a page, 2 for a card on a full page."

    prop :back_href, :string,
      doc:
        "The URL of the link back, a plain link. Without it or `back_navigate`, there is no link back."

    prop :back_navigate, :string,
      live_view: :navigate,
      doc:
        "The page of the app that the link back opens: `<.link navigate>` in LiveView, a plain link in Solid."

    prop :back_label, :string,
      text?: true,
      doc:
        "The text of the link back, such as the name of the page it opens. Without it, the link says \"Back\"."

    slot :description, doc: "A short summary of the page."
    slot :meta, doc: "Beside the heading: the presence, a status."
    slot :actions, doc: "The actions of the page, such as Edit and Delete."

    messages do
      message :back, "Back", doc: "The text of the link back, when the page gives none."
    end

    template ~PYRO"""
    <header>
      <a
        :if={back_href != nil or back_navigate != nil}
        :part="back"
        :concept={control(:ghost, nil, :sm)}
        href={back_href || back_navigate}
      >
        <Pyro.Components.Icon :part="back_icon" name="arrow-left" size={:sm} />
        <span>{back_label || msg(:back)}</span>
      </a>
      <div :part="main">
        <div :part="text">
          <h2 :if={level == 2} :part="heading">{title}</h2>
          <h1 :else :part="heading">{title}</h1>
          <div :if={slotted?(:description)} :part="description"><:slot name="description" /></div>
        </div>
        <div :if={slotted?(:meta) or slotted?(:actions)} :part="aside">
          <div :if={slotted?(:meta)} :part="meta"><:slot name="meta" /></div>
          <div :if={slotted?(:actions)} :part="actions"><:slot name="actions" /></div>
        </div>
      </div>
    </header>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(2);
    }

    [part~="back"] {
      align-self: flex-start;
      margin-inline-start: calc(-1 * --space(2));
      font-weight: --font-weight(medium);
    }

    /* The arrow moves back a little under the pointer. */
    [part~="back-icon"] {
      transition: translate --duration(fast) --easing(standard);
    }

    [part~="back"]:hover [part~="back-icon"] {
      translate: calc(-1 * --space(1)) 0;
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="back-icon"] {
        transition: none;
      }
    }

    [part~="main"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(3) --space(6);
      align-items: flex-start;
      justify-content: space-between;
    }

    [part~="text"] {
      display: flex;
      flex: 1 1 26rem;
      flex-direction: column;
      gap: --space(1);
      min-inline-size: 0;
    }

    [part~="heading"] {
      margin: 0;
      overflow-wrap: anywhere;
      color: --color(neutral, contrast);
      font-size: --font-size(title);
      font-weight: --font-weight(heading);
      line-height: 1.2;
    }

    :host([data-level="2"]) [part~="heading"] {
      font-size: --font-size(heading);
    }

    [part~="description"] {
      max-inline-size: --width(prose);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(body);
    }

    :host([data-level="2"]) [part~="description"] {
      font-size: --font-size(control);
    }

    [part~="aside"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(3);
      align-items: center;
      justify-content: flex-end;
      margin-inline-start: auto;
      padding-block-start: --space(1);
    }

    [part~="meta"], [part~="actions"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
    }

    @media (max-width: 40rem) {
      [part~="heading"] {
        font-size: --font-size(heading);
      }

      [part~="aside"] {
        justify-content: flex-start;
        inline-size: 100%;
        margin-inline-start: 0;
      }

      [part~="description"] {
        font-size: --font-size(control);
      }
    }
    """

    stories do
      story :default do
        props title: "Batches", back_href: "#home", back_label: "Home"

        slots description: "Every batch of the brewery.",
              actions: [{Pyro.Components.Button, [label: "New batch"]}]

        root tag: :header, attrs: [data_level: "1"]
        part :back
        text :heading, "Batches"
        part :actions
        no_part :meta
      end

      story :level_2 do
        props title: "B-2026-043", level: 2
        slots meta: "Fermenting"
        root attrs: [data_level: "2"]
        no_part :back
        text :meta, "Fermenting"
      end

      story :navigate do
        props title: "B-2026-043", back_navigate: "/batches", back_label: "Batches"
        part :back
      end

      story :back_german do
        locale "de"
        props title: "Sude", back_href: "#home"
        text :back, "Zurück"
      end
    end
  end
end
