// The controller of Pyro.Exemplars.ControllerFormat: a click writes the
// root's start and end, in the page's format, into the status.
import type { Context } from "./controller_format.context";

export function show(root: HTMLElement, _event: MouseEvent, { format }: Context): void {
  const status = root.querySelector<HTMLElement>('[role="status"]');
  const { start, end } = root.dataset;
  if (status && start && end) status.textContent = format.datetimeRange(start, end, { weekday: "short", hour: "numeric", minute: "two_digit" });
}
