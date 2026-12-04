defmodule Pyro.Components.ConfirmDialog do
  @moduledoc "An alert dialog that asks the user to confirm an action."
  use Pyro.Component, design: "design.json"

  component :confirm_dialog do
    composite? true
    propagate [:color, :font_size]
    description "An alert dialog that asks the user to confirm an action."

    guide """
    Use it before an action that the user cannot undo, such as a delete.
    The caller owns `open`. Set `title` to the question and `message` to
    what happens. Cancel comes first and takes the focus. With `danger`,
    the confirm button shows the destroy intent. Set `busy` while the
    action runs, and `error` when it fails: the error shows in the dialog,
    and the dialog stays open. Cancel, the close button, Escape and a press
    on the backdrop send `dismiss` with the reason (`cancel`, `close`,
    `escape` or `outside`); the confirm button sends `confirm`.
    """

    prop :open, :boolean, default: false, doc: "When true, the dialog shows. The caller sets it."

    prop :title, :string,
      text?: true,
      required?: true,
      doc: "The question, such as \"Delete the batch?\"."

    prop :message, :string,
      text?: true,
      required?: true,
      doc: "What happens when the user confirms. It describes the dialog."

    prop :cancel_label, :string,
      text?: true,
      doc: "The text of the cancel button. \"Cancel\" without it."

    prop :confirm_label, :string,
      text?: true,
      required?: true,
      doc: "The text of the confirm button, such as \"Delete\"."

    prop :danger, :boolean,
      default: false,
      doc: "When true, the action destroys data: the confirm button shows the destroy intent."

    prop :busy, :boolean,
      default: false,
      doc: "When true, the action runs: the confirm button shows a spinner."

    prop :error, :string,
      text?: true,
      doc: "The error of the action. It shows in the dialog, as an alert."

    event :confirm, doc: "The user pressed the confirm button."

    event :dismiss,
      detail: [reason: {:enum, [:cancel, :close, :escape, :outside]}],
      doc:
        "The user pressed Cancel (`cancel`), the close button (`close`) or Escape (`escape`), or pressed the backdrop (`outside`). Set `open` to false."

    modal on: :panel, open: :open, dismiss: :dismiss

    messages do
      message :cancel, "Cancel", doc: "The text of the cancel button."
      message :close, "Close", doc: "The accessible name of the close button."
      message :error, "Error:", doc: "The hidden prefix of the error, for assistive technology."
    end

    announce :error, politeness: :assertive

    template ~PYRO"""
    <div>
      <dialog
        :part="panel"
        role="alertdialog"
        aria-labelledby={id_of(:heading)}
        aria-describedby={id_of(:message)}
      >
        <div :if={open} :part="surface">
          <header :part="header">
            <h2 :part="heading" id={id_of(:heading)}>{title}</h2>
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
          </header>
          <div :part="body">
            <p :part="message" id={id_of(:message)}>{message}</p>
            <p :if={error != nil} :part="error">
              <span :part="error_icon"><Pyro.Components.Icon name="alert" /></span>
              <span><span :sr-only>{msg(:error) <> " "}</span>{error}</span>
            </p>
          </div>
          <footer :part="footer">
            <Pyro.Components.Button
              :part="cancel"
              variant={:outline}
              label={cancel_label || msg(:cancel)}
              autofocus
              :on-click={emit(:dismiss, reason: :cancel)}
            />
            <Pyro.Components.Button
              :part="confirm"
              variant={:solid}
              intent={if danger, do: :destroy, else: :confirm}
              label={confirm_label}
              busy={busy}
              :on-click={emit(:confirm)}
            />
          </footer>
        </div>
      </dialog>
    </div>
    """

    style ~CSS"""
    :host {
      display: contents;
    }

    /* The dialog is the box; the browser's ::backdrop dims the page. */
    [part~="panel"] {
      box-sizing: border-box;
      inline-size: min(--width(dialog_sm), calc(100vw - 2 * --space(4)));
      max-inline-size: none;
      max-block-size: calc(100dvh - 2 * --space(8));
      padding: 0;
      overflow: hidden;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
      animation: confirm-dialog-in --duration(base) --easing(standard);
    }

    [part~="panel"]::backdrop {
      background-color: color-mix(in oklch, --color(neutral, contrast) 42%, transparent);
    }

    [part~="surface"] {
      display: flex;
      flex-direction: column;
    }

    [part~="header"] {
      display: flex;
      gap: --space(3);
      align-items: center;
      padding-block: --space(4);
      padding-inline: --space(6) --space(4);
      border-block-end: solid --border-width(control) --color(neutral, muted);
    }

    [part~="heading"] {
      flex: 1;
      margin: 0;
      overflow-wrap: anywhere;
      font-size: --font-size(heading);
      font-weight: --font-weight(heading);
      line-height: 1.3;
    }

    [part~="close"] {
      --_control-padding-inline: 0;
      inline-size: var(--_control-block-size);
    }

    [part~="body"] {
      display: flex;
      flex-direction: column;
      gap: --space(3);
      padding-block: --space(4);
      padding-inline: --space(6);
    }

    [part~="message"] {
      margin: 0;
    }

    [part~="error"] {
      display: flex;
      gap: --space(2);
      align-items: flex-start;
      margin: 0;
      padding: --space(3);
      border: solid --border-width(control) --color(danger, selected);
      border-radius: --radius(control);
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
    }

    [part~="error-icon"] {
      display: inline-flex;
      flex: none;
      color: --color(danger, accent);
    }

    [part~="footer"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      justify-content: flex-end;
      padding-block: --space(3);
      padding-inline: --space(6);
      border-block-start: solid --border-width(control) --color(neutral, muted);
      background-color: --color(neutral, subtle);
    }

    @keyframes confirm-dialog-in {
      from {
        opacity: 0;
        scale: 0.98;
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
        props open: true,
              title: "Delete the batch?",
              message: "B-2026-043 and its readings go away.",
              confirm_label: "Delete",
              danger: true

        handles [:confirm, :dismiss]
        part :cancel
        no_part :error
      end

      story :cancel_label do
        props open: true,
              title: "Leave the form?",
              message: "The changes are not saved.",
              confirm_label: "Leave",
              cancel_label: "Stay"

        handles [:confirm, :dismiss]
        text :cancel, "Stay"
      end

      story :error do
        props open: true,
              title: "Delete the batch?",
              message: "B-2026-043 and its readings go away.",
              confirm_label: "Delete",
              danger: true,
              error: "The batch is in a tank."

        text :error, "Error: The batch is in a tank."
      end

      story :busy do
        props open: true,
              title: "Archive the recipe?",
              message: "It leaves the list of recipes.",
              confirm_label: "Archive",
              busy: true
      end

      story :german do
        locale "de"

        props open: true,
              title: "Charge löschen?",
              message: "B-2026-043 und ihre Messwerte werden gelöscht.",
              confirm_label: "Löschen",
              danger: true,
              error: "Die Charge ist in einem Tank."

        text :error, "Fehler: Die Charge ist in einem Tank."
      end
    end

    conformance do
      behavior "Cancel takes the focus and sends cancel, and confirm sends confirm" do
        story :default
        focused part: :cancel
        press "Enter"
        emitted :dismiss, reason: "cancel"
        click part: :confirm
        emitted :confirm
      end

      behavior "Escape sends dismiss with the reason escape" do
        story :default
        press "Escape"
        emitted :dismiss, reason: "escape"
      end
    end
  end
end
