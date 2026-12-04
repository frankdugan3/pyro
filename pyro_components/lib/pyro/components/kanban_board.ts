// The controller of Pyro.Components.KanbanBoard: the rename input (Enter
// renames, an unchanged blur cancels; the template's `:keys` binds Enter
// and Escape). The lane menus (with Move
// left and Move right) are the template's, and the Add lane form is the
// component's state and actions. The generated roving moves between the
// cards (Up and Down in a lane, Left and Right to the next lanes) and opens
// them with Enter or a click; the generated reorders (the cards between the
// lanes, the lanes by their grips and headers) and motion (the slide of the
// cards and lanes that moved, the lift and the flash of a card that another
// user moved) run beside it.
import type { Context } from "./kanban-board.context";

const lanesIn = (root: HTMLElement): HTMLElement | null => root.querySelector<HTMLElement>(':scope > [data-part~="lanes"]');

function rename(input: HTMLInputElement, emit: Context["emit"]): void {
  const name = input.value.trim();
  if (name === "" || name === input.dataset.label) emit("cancel-rename", {});
  else emit("rename-lane", { lane: input.dataset.rename ?? "", name });
}

// Enter in the rename input (its `:keys`; Escape cancels there).
export function renamed(input: HTMLElement, _event: KeyboardEvent, { emit }: Context): void {
  if (input instanceof HTMLInputElement) rename(input, emit);
}

// Leaving the rename input renames the lane, or cancels when unchanged.
export function blurred(_lanes: HTMLElement, event: FocusEvent, { emit }: Context): void {
  if (event.target instanceof HTMLInputElement && event.target.dataset.rename !== undefined) rename(event.target, emit);
}

// After each render (the first too): the rename input takes the focus. The
// generated reorders, motion and roving run around it.
export function update(root: HTMLElement, _context: Context): void {
  const input = lanesIn(root)?.querySelector<HTMLInputElement>("[data-rename]");
  if (input && document.activeElement !== input) {
    input.focus();
    input.select();
  }
}
