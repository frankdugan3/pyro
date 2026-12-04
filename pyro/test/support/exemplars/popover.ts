// The controller of Pyro.Exemplars.Popover: a controlled `open` shows or
// hides the panel, and the panel's closing emits `close`. A controller with
// `props:` or `emits:` gets the context as the last argument; its type is
// generated (`<controller>.context`).
import type { Context } from "./popover.context";

export function update(root: HTMLElement, { props }: Context): void {
  const panel = root.querySelector<HTMLElement>("[popover]");
  if (!panel || props.open == null || props.open === panel.matches(":popover-open")) return;
  if (props.open) panel.showPopover();
  else panel.hidePopover();
}

export function toggled(_panel: HTMLElement, event: ToggleEvent, { emit }: Context): void {
  if (event.newState === "closed") emit("close");
}
