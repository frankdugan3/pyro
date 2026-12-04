// The controller of Pyro.Components.CommandPalette: Enter in the search
// clicks the active item, and a click on an item sends `run` with its
// value, unless the item handles its own `run` (`data-runs`), which its
// click sends. The generated active descendant moves the active item.
import type { Context } from "./command-palette.context";

const ACTIVE = '[role="option"][data-active]';

export function keydown(input: HTMLElement, event: KeyboardEvent, _context: Context): void {
  if (event.key !== "Enter" || event.defaultPrevented || event.isComposing) return;
  if (event.altKey || event.metaKey || event.ctrlKey || event.shiftKey) return;
  const root = input.closest<HTMLElement>(".pyro-command-palette");
  const option = root?.querySelector<HTMLElement>(`[data-part~="results"] ${ACTIVE}`);
  if (!option) return;
  event.preventDefault();
  option.click();
}

export function clicked(results: HTMLElement, event: MouseEvent, { emit }: Context): void {
  if (event.defaultPrevented || !(event.target instanceof Element)) return;
  const option = event.target.closest<HTMLElement>('[role="option"]');
  if (!option || !results.contains(option) || option.hasAttribute("data-runs")) return;
  emit("run", { id: option.dataset.value ?? "" });
}
