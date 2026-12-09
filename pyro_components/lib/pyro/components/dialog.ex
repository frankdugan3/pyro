defmodule Pyro.Components.Dialog do
  @moduledoc "A modal dialog that the caller opens and closes."
  use Pyro.Component, design: "design.json"

  component :dialog do
    composite? true
    propagate [:color, :font_size]
    description "A modal dialog that the caller opens and closes."

    guide """
    The caller owns `open`. The close button, Escape, a press on the
    backdrop and the Back button send `dismiss` with their reason; the
    caller then sets `open` to false, or keeps the dialog open, for example
    to ask about unsaved changes. The content renders only while the
    dialog is open, unless `keep_content` is true.

    On LiveView, a dialog may also open on the client, without a round
    trip. `show/2` and `hide/2` of its module give a `%JS{}`. Use
    `phx-click={Dialog.show("wish")}` on the opener and
    `on_dismiss={Dialog.hide("wish")}` on the dialog. Set `keep_content`,
    so the content is there before the server opens it.

    The browser makes the page behind the dialog inert and gives the focus
    to the element with `autofocus`, else to the first control; it gives
    the focus back to the element that opened the dialog when it closes.
    The page does not scroll while the dialog is open.

    Set `title` to the title, which also names the dialog. The
    `description` slot describes it, `meta` shows above the title, `trail`
    shows the way to this layer on a wide screen, `header_actions` shows
    next to the close button, and `footer` holds the actions. Set `role` to
    alertdialog for a confirmation, or use ConfirmDialog. For a dialog over
    a dialog, set `level` to its depth. The title is a heading of level 2;
    set `heading_level` for another. On a narrow screen the dialog fills
    the screen, and with `back_label` a Back button replaces the close
    button.
    """

    prop :open, :boolean, default: false, doc: "When true, the dialog shows. The caller sets it."

    prop :keep_content, :boolean,
      default: false,
      doc:
        "When true, the dialog renders its content while closed, as for a dialog that opens on the client (LiveView's `show/2`)."

    prop :title, :string,
      text?: true,
      required?: true,
      doc: "The title of the dialog. It is also its accessible name."

    prop :size, {:enum, [:sm, :md, :lg, :xl]},
      default: :md,
      reflect?: true,
      doc: "The width of the dialog. `width` wins over it."

    prop :width, {:enum, [:full, :record, :form, :prose]},
      reflect?: true,
      doc:
        "The width by the content: the whole screen, a record, a form, or reading text. It wins over `size`."

    prop :role, {:enum, [:dialog, :alertdialog]},
      default: :dialog,
      doc: "The role of the dialog: alertdialog for a confirmation."

    prop :level, :integer,
      default: 0,
      doc:
        "The depth of the dialog: 0 for the first, 1 for a dialog over it. A deeper dialog is offset."

    prop :back_label, :string,
      text?: true,
      doc:
        "The label of the Back button on a narrow screen, such as the title of the dialog below. Without it, the close button shows."

    prop :heading_level, :integer,
      default: 2,
      doc:
        "The level of the title's heading: 1 to 6 (any other is 2). It does not change with `level`, the stacking depth."

    helper :heading do
      arg :level, :integer
      returns :string
      doc "The tag of the title for a heading level: h1 to h6, else h2."
      examples [{[2], "h2"}, {[1], "h1"}, {[6], "h6"}, {[9], "h2"}]

      body do
        if level >= 1 and level <= 6, do: "h" <> Integer.to_string(level), else: "h2"
      end
    end

    slot :inner_block, doc: "The content."
    slot :description, doc: "The text that describes the dialog."
    slot :meta, doc: "Content above the title, such as a status."

    slot :trail,
      doc: "The way to this layer, such as links to the dialogs below. It shows on a wide screen."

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
    <div style={"--_dialog-level: " <> Integer.to_string(level)}>
      <dialog
        :part="panel"
        role={role == :alertdialog and "alertdialog"}
        aria-labelledby={id_of(:heading)}
        aria-describedby={slotted?(:description) and id_of(:description)}
      >
        <div :if={open or keep_content} :part="surface">
          <div :part="header">
            <div :part="heading_group">
              <div :if={slotted?(:trail)} :part="trail"><:slot name="trail" /></div>
              <div :if={slotted?(:meta)} :part="meta"><:slot name="meta" /></div>
              <h2 :part="heading" :tag={heading(heading_level)} id={id_of(:heading)}>{title}</h2>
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
    /* `--_dialog-level` comes from `level`, in the root's style. */
    :host {
      --_dialog-level: 0;
      display: contents;
    }

    /* The dialog is the box; the browser's ::backdrop dims the page. */
    [part~="panel"] {
      --_dialog-width: --width(dialog_md);
      box-sizing: border-box;
      inline-size: min(var(--_dialog-width), calc(100vw - 2 * --space(4)));
      max-inline-size: none;
      max-block-size: calc(100dvh - 2 * --space(8));
      padding: 0;
      overflow: hidden;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
      animation: dialog-in --duration(base) --easing(standard);
      translate: calc(var(--_dialog-level) * --space(4)) calc(var(--_dialog-level) * --space(4));
    }

    [part~="panel"]::backdrop {
      background-color: color-mix(in oklch, --color(neutral, contrast) 42%, transparent);
    }

    :host([data-size="sm"]) [part~="panel"] {
      --_dialog-width: --width(dialog_sm);
    }

    :host([data-size="lg"]) [part~="panel"] {
      --_dialog-width: --width(dialog_lg);
    }

    :host([data-size="xl"]) [part~="panel"] {
      --_dialog-width: --width(dialog_xl);
    }

    :host([data-width="full"]) [part~="panel"] {
      --_dialog-width: 100vw;
    }

    :host([data-width="record"]) [part~="panel"] {
      --_dialog-width: --width(dialog_lg);
    }

    :host([data-width="form"]) [part~="panel"] {
      --_dialog-width: --width(dialog_md);
    }

    :host([data-width="prose"]) [part~="panel"] {
      --_dialog-width: --width(prose);
    }

    [part~="surface"] {
      display: flex;
      flex-direction: column;
      max-block-size: inherit;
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

    /* On a narrow screen the dialog fills the screen, the trail hides, and
       the Back button replaces the close button. */
    @media (width <= 40rem) {
      [part~="panel"] {
        inline-size: 100vw;
        max-block-size: none;
        block-size: 100dvh;
        border-width: 0;
        border-radius: 0;
        animation: dialog-sheet --duration(slow) --easing(standard);
        translate: none;
      }

      [part~="surface"] {
        block-size: 100%;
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

    @keyframes dialog-in {
      from {
        opacity: 0;
        scale: 0.98;
      }
    }

    @keyframes dialog-sheet {
      from {
        translate: 0 100%;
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
        props open: true, title: "Edit batch B-2026-043"
        handles [:dismiss]

        slots description: "The batch starts on Monday.",
              inner_block: "Pick the tank and the start date of the batch.",
              footer: "Save"

        part :panel
        text :heading, "Edit batch B-2026-043"
      end

      story :layer do
        props open: true,
              title: "Recipe IPA",
              level: 1,
              heading_level: 3,
              back_label: "Batch B-2026-043"

        handles [:dismiss]

        slots trail: "Batches › Batch B-2026-043",
              inner_block: "The recipe of the batch."

        part :back
      end

      story :alert do
        props open: true, title: "Delete the batch?", role: :alertdialog, size: :sm
        slots description: "This cannot be undone.", footer: "Delete"
      end

      story :closed do
        props title: "Hidden"
        slots inner_block: "Hidden content"
        no_part :surface
      end

      story :closed_with_content do
        props title: "Send a wish", keep_content: true
        slots inner_block: "What should the page do?"
        part :surface
      end

      story :german do
        locale "de"
        props open: true, title: "Charge bearbeiten", back_label: "Charge B-2026-043"
        slots inner_block: "Wähle den Tank."
        text :back_label, "Charge B-2026-043"
      end
    end

    conformance do
      behavior "Escape sends dismiss with the reason escape" do
        story :default
        focus part: :close
        press "Escape"
        emitted :dismiss, reason: "escape"
        open part: :close
      end

      behavior "a press on the backdrop sends outside, and the close button close" do
        story :default
        click part: :panel, outside: true
        emitted :dismiss, reason: "outside"
        click part: :close
        emitted :dismiss, reason: "close"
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
