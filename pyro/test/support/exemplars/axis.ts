// The controller of Pyro.Exemplars.Axis: Shift and an arrow on a day send
// `move` with the day after or before it, by the generated `Pyro.Dates`.
import type { Context } from "./axis.context";
import { dateAdd } from "./axis.dates";

export function keydown(_scroll: HTMLElement, event: KeyboardEvent, { emit }: Context): void {
  const target = event.target;
  if (!(target instanceof HTMLElement) || !event.shiftKey) return;
  if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") return;
  event.preventDefault();
  emit("move", { day: dateAdd(target.dataset.day ?? "", event.key === "ArrowRight" ? 1 : -1) });
}
