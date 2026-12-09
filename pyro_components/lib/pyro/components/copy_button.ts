// The controller of Pyro.Components.CopyButton: a press writes the value
// (the button's `data-value`) to the clipboard; on success the button has `data-copied` (the icon is a check)
// and the status says the message of its `data-message`, for a moment.
import type { Context } from "./copy_button.context";

const SHOWN = 2000;
const timers = new WeakMap<HTMLElement, ReturnType<typeof setTimeout>>();

export function copy(button: HTMLElement, _event: Event, { js }: Context): void {
  const root = button.parentElement;
  const status = root?.querySelector<HTMLElement>('[data-part~="status"]');
  if (!root || !status || typeof navigator === "undefined" || !navigator.clipboard) return;

  void navigator.clipboard.writeText(button.dataset.value ?? "").then(
    () => {
      js.setAttribute(button, "data-copied", "");
      status.textContent = status.dataset.message ?? "";
      clearTimeout(timers.get(root));
      timers.set(
        root,
        setTimeout(() => {
          js.removeAttribute(button, "data-copied");
          status.textContent = "";
        }, SHOWN),
      );
    },
    () => undefined,
  );
}

export function unmount(root: HTMLElement): void {
  clearTimeout(timers.get(root));
  timers.delete(root);
}
