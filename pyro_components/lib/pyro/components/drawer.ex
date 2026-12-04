defmodule Pyro.Components.Drawer do
  @moduledoc "A modal panel at the end side of the page that the caller opens and closes."
  use Pyro.Component, design: "design.json"

  component :drawer do
    composite? true
    propagate [:color, :font_size]
    description "A modal panel at the end side of the page that the caller opens and closes."

    guide """
    Use a drawer for a task beside the page, such as a record or a form
    that the user opens from a list; for a short question, use Dialog.
    The caller owns `open`. The close button, Escape, a press on the
    backdrop and the Back button send `dismiss` with their reason; the
    caller then sets `open` to false, or keeps the drawer open, for example
    to ask about unsaved changes. The content renders only while the
    drawer is open.

    The browser makes the page behind the drawer inert and gives the focus
    to the element with `autofocus`, else to the first control; it gives
    the focus back to the element that opened the drawer when it closes.
    The page does not scroll while the drawer is open.

    Set `title` to the title. The `description` slot describes the
    drawer, `meta` shows above the title, `trail` shows the way to this
    layer on a wide screen, `header_actions` shows next to the close
    button, and `footer` holds the actions. For a drawer over a drawer,
    set `level` to its depth: a deeper drawer is narrower. Set `side` to
    start for a menu, such as the menu of an app shell on a phone. On a narrow
    screen the drawer fills the screen, and with `back_label` a Back button
    replaces the close button.
    """

    prop :open, :boolean, default: false, doc: "When true, the drawer shows. The caller sets it."

    prop :title, :string,
      text?: true,
      required?: true,
      doc: "The title of the drawer. It is also its accessible name."

    prop :level, :integer,
      default: 0,
      doc:
        "The depth of the drawer: 0 for the first, 1 for a drawer over it. A deeper drawer is narrower."

    prop :back_label, :string,
      text?: true,
      doc:
        "The label of the Back button on a narrow screen, such as the title of the drawer below. Without it, the close button shows."

    prop :side, {:enum, [:end, :start]},
      default: :end,
      reflect?: true,
      doc:
        "The side of the page that the drawer opens on: `end` for a task beside the page, `start` for a menu."

    slot :inner_block, doc: "The content."
    slot :description, doc: "The text that describes the drawer."
    slot :meta, doc: "Content above the title, such as a status."

    slot :trail,
      doc: "The way to this layer, such as links to the drawers below. It shows on a wide screen."

    slot :header_actions, doc: "Actions next to the close button."
    slot :footer, doc: "The actions, such as Cancel and Save."

    event :dismiss,
      detail: [reason: {:enum, [:close, :escape, :outside, :back]}],
      doc:
        "The user asked to close: the close button (`close`), Escape (`escape`), a press on the backdrop (`outside`) or the Back button (`back`). Set `open` to false."

    modal on: :panel, open: :open, dismiss: :dismiss

    messages do
      message :close, "Close", doc: "The accessible name of the close button."

      message :back, "Back to {$label}",
        doc:
          "The accessible name of the Back button on a narrow screen. The label is `back_label`."
    end

    template ~PYRO"""
    <div style={"--_drawer-level: " <> Integer.to_string(level)}>
      <dialog
        :part="panel"
        aria-labelledby={id_of(:heading)}
        aria-describedby={slotted?(:description) and id_of(:description)}
      >
        <div :if={open} :part="surface">
          <div :part="header">
            <div :part="heading_group">
              <div :if={slotted?(:trail)} :part="trail"><:slot name="trail" /></div>
              <div :if={slotted?(:meta)} :part="meta"><:slot name="meta" /></div>
              <h2 :part="heading" id={id_of(:heading)}>{title}</h2>
              <div :if={slotted?(:description)} :part="description" id={id_of(:description)}>
                <:slot name="description" />
              </div>
            </div>
            <div :part="header_actions">
              <:slot name="header_actions" />
              <span :if={back_label != nil} :part="back_box">
                <button
                  :part="back"
                  :concept={control(:ghost, nil, :sm)}
                  type="button"
                  aria-label={msg(:back, label: back_label)}
                  :on-click={emit(:dismiss, reason: :back)}
                >
                  <Pyro.Components.Icon name="chevron-left" size={:sm} />
                  <span :part="back_label">{back_label}</span>
                </button>
              </span>
              <span :part="close_box">
                <button
                  :part="close"
                  :concept={control(:ghost, nil, :sm)}
                  type="button"
                  aria-label={msg(:close)}
                  title={msg(:close)}
                  :on-click={emit(:dismiss, reason: :close)}
                >
                  <Pyro.Components.Icon name="x" size={:sm} />
                </button>
              </span>
            </div>
          </div>
          <div :part="body"><:slot /></div>
          <footer :if={slotted?(:footer)} :part="footer"><:slot name="footer" /></footer>
        </div>
      </dialog>
    </div>
    """

    style ~CSS"""
    /* `--_drawer-level` comes from `level`, in the root's style. */
    :host {
      --_drawer-level: 0;
      display: contents;
    }

    /* The dialog is the panel, at the end side; ::backdrop dims the page. */
    [part~="panel"] {
      --_drawer-from: 100%;
      box-sizing: border-box;
      inline-size: min(calc(--width(drawer) - var(--_drawer-level) * --space(8)), 100vw);
      max-inline-size: none;
      block-size: 100dvh;
      max-block-size: none;
      margin-block: 0;
      margin-inline: auto 0;
      padding: 0;
      overflow: hidden;
      border: 0;
      border-inline-start: solid --border-width(control) --color(neutral, accent);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
      animation: drawer-in --duration(slow) --easing(standard);
    }

    [part~="panel"]:dir(rtl) {
      --_drawer-from: -100%;
    }

    /* At the start side, as a menu. */
    :host([data-side="start"]) [part~="panel"] {
      --_drawer-from: -100%;
      margin-inline: 0 auto;
      border-inline-start: 0;
      border-inline-end: solid --border-width(control) --color(neutral, accent);
    }

    :host([data-side="start"]) [part~="panel"]:dir(rtl) {
      --_drawer-from: 100%;
    }

    [part~="panel"]::backdrop {
      background-color: color-mix(in oklch, --color(neutral, contrast) 42%, transparent);
    }

    [part~="surface"] {
      display: flex;
      flex-direction: column;
      block-size: 100%;
    }

    [part~="header"] {
      display: flex;
      flex: none;
      gap: --space(3);
      align-items: flex-start;
      padding-block: --space(4);
      padding-inline: --space(6) --space(4);
      border-block-end: solid --border-width(control) --color(neutral, muted);
    }

    [part~="heading-group"] {
      display: flex;
      flex: 1;
      flex-direction: column;
      gap: --space(1);
      min-inline-size: 0;
      padding-block-start: --space(1);
    }

    [part~="trail"], [part~="meta"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="heading"] {
      margin: 0;
      overflow-wrap: anywhere;
      color: --color(neutral, contrast);
      font-size: --font-size(heading);
      font-weight: --font-weight(heading);
      line-height: 1.3;
    }

    [part~="description"] {
      color: --color(neutral, contrast_muted);
    }

    [part~="header-actions"] {
      display: flex;
      flex: none;
      gap: --space(1);
      align-items: center;
    }

    [part~="close"] {
      --_control-padding-inline: 0;
      inline-size: var(--_control-block-size);
    }

    [part~="back-box"] {
      display: none;
    }

    [part~="close-box"] {
      display: contents;
    }

    [part~="back"] {
      max-inline-size: 60vw;
    }

    [part~="back-label"] {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="body"] {
      flex: 1 1 auto;
      min-block-size: 0;
      padding-block: --space(4);
      padding-inline: --space(6);
      overflow: auto;
      overscroll-behavior: contain;
    }

    [part~="footer"] {
      display: flex;
      flex: none;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
      justify-content: flex-end;
      padding-block: --space(3);
      padding-inline: --space(6);
      border-block-start: solid --border-width(control) --color(neutral, muted);
      background-color: --color(neutral, subtle);
    }

    /* On a narrow screen the drawer fills the screen, the trail hides, and
       the Back button replaces the close button. */
    @media (width <= 40rem) {
      [part~="panel"] {
        inline-size: 100vw;
        border-width: 0;
      }

      [part~="header"] {
        padding-block: --space(3);
        padding-inline: --space(4) --space(2);
      }

      [part~="body"] {
        padding: --space(4);
      }

      [part~="footer"] {
        padding-inline: --space(4);
      }

      [part~="trail"] {
        display: none;
      }

      [part~="back-box"] {
        display: contents;
      }

      [part~="back"] {
        order: -1;
      }

      [part~="back-box"] + [part~="close-box"] {
        display: none;
      }
    }

    @keyframes drawer-in {
      from {
        translate: var(--_drawer-from) 0;
      }
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="panel"] {
        animation: none;
      }
    }
    """

    stories do
      story :default do
        props open: true, title: "Batch B-2026-043"
        handles [:dismiss]

        slots description: "IPA, started on Monday.",
              inner_block: "The tank, the recipe and the readings of the batch.",
              footer: "Save"

        part :panel
        text :heading, "Batch B-2026-043"
      end

      story :layer do
        props open: true, title: "Recipe IPA", level: 1, back_label: "Batch B-2026-043"
        handles [:dismiss]

        slots trail: "Batches › Batch B-2026-043",
              inner_block: "The recipe of the batch."

        part :back
      end

      story :start do
        props open: true, title: "Menu", side: :start
        handles [:dismiss]
        slots inner_block: "Batches, Recipes, Tanks"
        root attrs: [data_side: "start"]
      end

      story :closed do
        props title: "Hidden"
        slots inner_block: "Hidden content"
        no_part :surface
      end

      story :german do
        locale "de"
        props open: true, title: "Charge B-2026-043", back_label: "Chargen"
        slots inner_block: "Der Tank und das Rezept."
        text :back_label, "Chargen"
      end
    end

    conformance do
      behavior "Escape and the backdrop send dismiss with their reasons" do
        story :default
        focus part: :close
        press "Escape"
        emitted :dismiss, reason: "escape"
        click part: :panel, outside: true
        emitted :dismiss, reason: "outside"
      end

      behavior "the autofocus element takes the focus" do
        story :default
        focused part: :close
      end

      behavior "a wide screen shows the close button, not Back" do
        story :layer
        visible part: :close
        not_visible part: :back
      end

      behavior "on a narrow screen Back replaces the close button and sends back" do
        story :layer
        viewport {390, 844}
        visible part: :back
        not_visible part: :close
        not_visible part: :trail
        click part: :back
        emitted :dismiss, reason: "back"
      end
    end
  end
end
