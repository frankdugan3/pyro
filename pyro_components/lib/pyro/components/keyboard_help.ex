defmodule Pyro.Components.KeyboardHelp do
  @moduledoc "The keyboard shortcuts of the page: runs the commands, lists them on `?`, and keeps the user's keys."
  use Pyro.Component, design: "design.json"

  component :keyboard_help do
    propagate [:color, :font_size]

    description "The keyboard shortcuts of the page: runs the commands, lists them on `?`, and keeps the user's keys."

    guide """
    Put one KeyboardHelp in the app's shell. It runs the commands of the
    page, the elements with a `:shortcut` (`<Button :shortcut="new_batch:
    N">`): a press of a command's keys activates its element, from
    anywhere on the page, or only inside the open modal dialog when one is
    open. When several elements have the command, the one nearest the
    focus wins. A key that a component handled itself (its default
    prevented) runs no command, and a command whose key types a character
    does not run while the focus is in a text field.

    `?` opens the list of the commands, by the part of the page that
    they belong to (the closest `data-shortcut-scope`, an open dialog, or
    the page), and the keys of the control that had the focus (its
    `:keys` help). Set `help_key` to false to turn `?` off; a
    `pyro-keyboard-help` event on `window` opens the list too (the
    Preferences menu has a button for it).

    In the list, the user changes a command's keys (Change, then the new
    keys), turns it off, or resets it. The choices stay in `localStorage`
    under `pyro-shortcuts`, by the command's id, and each fires `change`
    and a `pyro-preference` event on `window` with the key
    `pyro-shortcuts`, so an app can keep them on the server. An app that
    writes `pyro-shortcuts` itself (the user's keys from the server)
    fires a `storage` event on `window` with that key, and the controls
    show the new keys.

    A command activates its element: a control is clicked, a text field
    gets the focus, and an element that is not a control (a search
    landmark) moves the focus to its first text field, else to its first
    control.
    """

    controller "keyboard_help.ts", emits: [:change]

    prop :help_key, :boolean,
      default: true,
      doc: "When true, `?` opens the list. Turn it off when the app uses `?` itself."

    event :change,
      detail: [id: :string, keys: :string],
      doc:
        "The user changed the keys of a command: its id, and its new keys (empty when turned off). Reset sends the default keys."

    messages do
      message :title, "Keyboard shortcuts", doc: "The heading of the list."
      message :close, "Close", doc: "The accessible name of the close button."
      message :page, "This page", doc: "The group of the commands of the page."
      message :here, "Keys here", doc: "The group of the keys of the focused control."
      message :change, "Change", doc: "The button that records new keys for a command."
      message :turn_off, "Turn off", doc: "The button that turns a command off."
      message :reset, "Reset", doc: "The button that gives a command its default keys back."
      message :off, "Off", doc: "The keys of a command that the user turned off."

      message :record, "Press the new keys, or Escape to keep the old ones.",
        doc: "The status while the list records new keys."

      message :taken, "Those keys belong to another command.",
        doc: "The status when the new keys are another command's."

      message :saved, "Saved.", doc: "The status after a change."
      message :none, "This page has no shortcuts.", doc: "The list when the page has no command."
      message :hint, "Press ? to open this list.", doc: "The note at the end of the list."
    end

    template ~PYRO"""
    <div
      data-help-key={if help_key, do: "on", else: "off"}
      data-page-label={msg(:page)}
      data-here-label={msg(:here)}
      data-off-label={msg(:off)}
      data-record-label={msg(:record)}
      data-taken-label={msg(:taken)}
      data-saved-label={msg(:saved)}
      data-none-label={msg(:none)}
    >
      <dialog :part="panel" aria-labelledby={id_of(:heading)}>
        <div :part="header">
          <h2 :part="heading" id={id_of(:heading)}>{msg(:title)}</h2>
          <button
            :part="close"
            :concept={control(:ghost, nil, :sm)}
            type="button"
            aria-label={msg(:close)}
            title={msg(:close)}
            :on-click={controller(:close)}
          >
            <Pyro.Components.Icon name="x" size={:sm} />
          </button>
        </div>
        <div :part="body"></div>
        <p :part="status" role="status"></p>
        <p :part="hint">{msg(:hint)}</p>
        <div :part="prototypes" hidden>
          <section :part="group">
            <h3 :part="group_heading"></h3>
            <dl :part="rows">
              <div :part="row">
                <dt :part="label"></dt>
                <dd :part="keys"><kbd :part="key"></kbd></dd>
                <dd :part="row_actions">
                  <button :part="change" :concept={control(:outline, nil, :sm)} type="button">
                    {msg(:change)}
                  </button>
                  <button :part="turn_off" :concept={control(:ghost, nil, :sm)} type="button">
                    {msg(:turn_off)}
                  </button>
                  <button :part="reset" :concept={control(:ghost, nil, :sm)} type="button">
                    {msg(:reset)}
                  </button>
                </dd>
              </div>
            </dl>
          </section>
        </div>
      </dialog>
    </div>
    """

    style ~CSS"""
    :host {
      display: contents;
    }

    [part~="panel"] {
      box-sizing: border-box;
      inline-size: min(--width(dialog_md), calc(100vw - 2 * --space(4)));
      max-inline-size: none;
      max-block-size: calc(100dvh - 2 * --space(8));
      padding: 0;
      overflow: auto;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
    }

    [part~="panel"]::backdrop {
      background-color: color-mix(in oklch, --color(neutral, contrast) 42%, transparent);
    }

    [part~="header"] {
      display: flex;
      gap: --space(3);
      align-items: center;
      justify-content: space-between;
      padding-block: --space(4);
      padding-inline: --space(6) --space(4);
      border-block-end: solid --border-width(control) --color(neutral, muted);
    }

    [part~="heading"] {
      margin: 0;
      font-size: --font-size(heading);
      font-weight: --font-weight(heading);
    }

    [part~="body"] {
      display: grid;
      gap: --space(6);
      padding-block: --space(4);
      padding-inline: --space(6);
    }

    [part~="group-heading"] {
      margin: 0 0 --space(2);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      font-weight: --font-weight(heading);
    }

    [part~="rows"] {
      display: grid;
      gap: --space(1);
      margin: 0;
    }

    [part~="row"] {
      display: grid;
      grid-template-columns: 1fr auto auto;
      gap: --space(3);
      align-items: center;
      min-block-size: --size(control_sm);
    }

    [part~="label"], [part~="keys"], [part~="row-actions"] {
      margin: 0;
    }

    [part~="keys"] {
      display: inline-flex;
      flex-wrap: wrap;
      gap: --space(1);
      color: --color(neutral, contrast_muted);
    }

    [part~="key"] {
      padding-inline: --space(1);
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast);
      font: inherit;
      font-size: --font-size(small);
    }

    [part~="row-actions"] {
      display: inline-flex;
      gap: --space(1);
    }

    [part~="status"]:empty {
      display: none;
    }

    [part~="status"], [part~="hint"] {
      margin: 0;
      padding-block-end: --space(4);
      padding-inline: --space(6);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }
    """

    stories do
      story :default do
        description "Closed until `?`; it runs the commands of the page."
        part :panel
      end

      story :no_help_key do
        description "`?` does not open the list."
        props help_key: false
        root attrs: [data_help_key: "off"]
      end

      story :german do
        locale "de"
      end
    end
  end
end
