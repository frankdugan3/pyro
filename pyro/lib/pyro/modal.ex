defmodule Pyro.Modal do
  @moduledoc """
  Modal dialogs (`modal` in the DSL): a `<dialog>` part that the caller's
  `open` prop shows with `showModal()` and hides with `close()`.

      modal on: :panel, open: :open, dismiss: :dismiss

  The browser does the rest of a modal dialog: the page behind it is
  inert, the element with `autofocus` (or the dialog) takes the focus, and
  the focus goes back to the opener on close. Pyro adds the reasons of
  `dismiss`:

  - **Escape** is the native `cancel`, prevented, so the caller's `open`
    decides: `dismiss` with `reason: "escape"`. When the browser closes
    the dialog anyway (a second Escape without a user action between),
    its `close` while `open` is still true sends the same reason.
  - **The backdrop:** a click whose target is the `<dialog>` itself, with
    the pointer outside its box, sends `reason: "outside"`.

  The template sends the other reasons itself, such as the close button's
  `emit(:dismiss, reason: "close")`.

  It is a generated controller in TypeScript, as `Pyro.Roving` is: Solid
  imports it (`<file>.modal.ts`), LiveView's colocated hook inlines it.
  LiveView keeps the dialog's `open` attribute through a patch
  (`JS.ignore_attributes`, as `:keep` does), and the utilities layer of
  `components.css` stops the page from scrolling while a modal dialog is
  open (`scroll_lock/1`).
  """

  @doc "The reasons that the generated code sends."
  def reasons, do: [:escape, :outside]

  @doc "The TypeScript of the controller."
  def source do
    """
    // A modal dialog: the caller's `open` shows and hides it, and Escape and a
    // press on the backdrop send `dismiss` with their reason.
    type Dismiss = (reason: "escape" | "outside") => void;

    export function modalUpdate(panel: HTMLDialogElement, open: boolean): void {
      if (open && !panel.open) panel.showModal();
      else if (!open && panel.open) panel.close();
    }

    // Escape: the native `cancel`, prevented, so the caller's `open` decides.
    export function modalCancel(event: Event, dismiss: Dismiss): void {
      event.preventDefault();
      dismiss("escape");
    }

    // The browser closed the dialog while the caller's `open` is still true.
    export function modalClose(open: boolean, dismiss: Dismiss): void {
      if (open) dismiss("escape");
    }

    // A press on the backdrop: a click on the dialog itself, outside its box.
    export function modalClick(panel: HTMLDialogElement, event: MouseEvent, dismiss: Dismiss): void {
      if (event.target !== panel) return;
      const box = panel.getBoundingClientRect();
      const inside =
        box.top <= event.clientY && event.clientY <= box.bottom && box.left <= event.clientX && event.clientX <= box.right;
      if (!inside) dismiss("outside");
    }
    """
  end

  @doc """
  The scroll lock, in the utilities layer of `components.css`, when a
  component of the library uses `modal`.
  """
  def scroll_lock(prefix) do
    """
    /* modal */
    @layer #{prefix}.utilities {
      :root:has(dialog:modal) {
        overflow: hidden;
      }
    }\
    """
  end
end
