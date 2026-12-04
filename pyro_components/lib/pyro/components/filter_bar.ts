// The controller of Pyro.Components.FilterBar. Backspace or Delete on the
// text of a chip sends `chip_remove`, as its Remove button does. Clear all
// sends `clear_all` (or, when the caller owns the value, `change` with an
// empty filter) and moves the focus to the Filter button. (The
// generated `keep_focus` moves the focus when the caller removes the chip
// that had it.)
import type { Context } from "./filter_bar.context";

const part = (root: ParentNode, name: string): HTMLElement | null =>
  root.querySelector<HTMLElement>(`[data-part~="${name}"]`);

const rootOf = (el: Element): HTMLElement | null => el.closest<HTMLElement>(".pyro-filter-bar");

// Backspace or Delete in the chips (their `:keys`): on the text of a chip.
export function remove(list: HTMLElement, event: KeyboardEvent, context: Context): void {
  const target = event.target instanceof Element ? event.target : null;
  const chip = target?.closest<HTMLElement>("[data-value]");
  if (!target || !chip || chip.parentElement !== list || target !== part(chip, "body")) return;
  context.emit("chip-remove", { id: chip.dataset.value ?? "" });
}

export function clear(button: HTMLElement, _event: MouseEvent, context: Context): void {
  const root = rootOf(button);
  if (root?.hasAttribute("data-controlled")) context.emit("change", { value: { conditions: [], searches: [] } });
  else context.emit("clear-all");
  if (root) part(root, "add")?.focus();
}
