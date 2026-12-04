defmodule Pyro.Picker do
  @moduledoc """
  The picker of a date or time input (`picker` in the DSL): a press on the
  part, a button beside the `<input>` in the same parent, focuses the input
  and opens the browser's picker (`showPicker()`), unless the input is
  disabled or read-only.

      picker :picker

  It is generated TypeScript, as `Pyro.Roving` is: Solid imports it
  (`<file>.picker.ts`) and calls it from the part's `onClick`; LiveView's
  colocated hook inlines it and calls it from a click on the part.
  """

  @doc "The TypeScript: `picker(el)`, for the pressed part."
  def source do
    """
    // A press on the part opens the picker of the input beside it (`Pyro.Picker`).
    export function picker(el: HTMLElement): void {
      const input = el.parentElement?.querySelector("input");
      if (!(input instanceof HTMLInputElement) || input.disabled || input.readOnly) return;
      input.focus();
      try {
        input.showPicker();
      } catch {
        // Not allowed here, such as in a cross-origin frame: the focus stays.
      }
    }
    """
  end
end
