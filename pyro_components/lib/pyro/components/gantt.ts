// The controller of Pyro.Components.Gantt: Shift and an arrow (the bars'
// `:keys`) or a drag that moves a bar by days (`move`, the bar `data-pending` until the
// caller's rows come back). The generated roving moves between the bars,
// `zoom_keys` sends `zoom` and `scroll_range` sends `range`; the template
// places the ticks, the tracks and the bars (CSS from their days). The
// caller owns the rows, `zoom` and the groups.
import type { Context } from "./gantt.context";
import { dateAdd } from "./gantt.dates";

const barsOf = (scroll: HTMLElement): HTMLElement[] => Array.from(scroll.querySelectorAll<HTMLElement>('[data-part~="bar"]'));

function move(bar: HTMLElement, days: number, { emit, js }: Context): void {
  if (days === 0) return;
  js.setAttribute(bar, "data-pending", "");
  emit("move", { id: bar.dataset.id ?? "", start: dateAdd(bar.dataset.start ?? "", days), end: dateAdd(bar.dataset.end ?? "", days) });
}

// Shift and the arrow after or before a bar, in the writing direction (its
// `:keys`).
export function later(bar: HTMLElement, _event: KeyboardEvent, context: Context): void {
  move(bar, 1, context);
}

export function earlier(bar: HTMLElement, _event: KeyboardEvent, context: Context): void {
  move(bar, -1, context);
}

// A drag moves a bar by whole days; the click after a drag is not a press.
export function pointerDown(scroll: HTMLElement, event: PointerEvent, context: Context): void {
  const bar = event.target instanceof Element ? event.target.closest<HTMLElement>('[data-part~="bar"]') : null;
  if (!bar || event.button !== 0) return;
  const px = Number(scroll.dataset.px) || 16;
  const x0 = event.clientX;
  let days = 0;
  // While it is dragged, the bar follows by whole days (a property of its
  // own, so the place that the template sets stays).
  const onMove = (e: PointerEvent): void => {
    days = Math.round((e.clientX - x0) / px);
    bar.style.setProperty("translate", `${days * px}px 0`);
  };
  const onUp = (): void => {
    window.removeEventListener("pointermove", onMove);
    window.removeEventListener("pointerup", onUp);
    bar.style.removeProperty("translate");
    if (days !== 0) {
      window.addEventListener("click", (e) => e.stopPropagation(), { capture: true, once: true });
      move(bar, days, context);
    }
  };
  window.addEventListener("pointermove", onMove);
  window.addEventListener("pointerup", onUp);
}

// After a render: the moved bars are no longer pending. (The template
// places the bars; the generated roving keeps their tab stop.)
export function update(root: HTMLElement, { js }: Context): void {
  const scroll = root.querySelector<HTMLElement>('[data-part~="scroll"]');
  if (!scroll) return;
  for (const bar of barsOf(scroll)) js.removeAttribute(bar, "data-pending");
}
