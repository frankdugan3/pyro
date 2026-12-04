// The controller of Pyro.Components.Notifications. The notifications are
// the caller's; a press on one sends `read` with its id and closes the
// panel (a link then goes where it points), and Mark all read sends
// `read_all`. The panel is a native popover.
import type { Context } from "./notifications.context";

const rootOf = (el: Element): HTMLElement | null => el.closest<HTMLElement>(".pyro-notifications");

function close(root: HTMLElement | null): void {
  const panel = root?.querySelector<HTMLElement>('[data-part~="panel"]');
  if (panel?.matches(":popover-open")) panel.hidePopover();
}

export function open(el: HTMLElement, _event: MouseEvent, context: Context): void {
  const id = el.closest<HTMLElement>("[data-notification]")?.dataset.notification;
  if (id === undefined) return;
  context.emit("read", { id });
  close(rootOf(el));
}

export function readAll(_button: HTMLElement, _event: MouseEvent, context: Context): void {
  context.emit("read-all", {});
}
