// The controller of Pyro.Exemplars.Lifecycle: `mount` marks the root and
// watches the entries that the caller renders, and `unmount` stops
// watching. A controller with `emits:` gets the context as the last
// argument of `mount`; its type is generated (`<controller>.context`).
import type { Context } from "./lifecycle.context";

const observers = new WeakMap<HTMLElement, MutationObserver>();

export function mount(root: HTMLElement, { emit, js }: Context): void {
  js.setAttribute(root, "data-mounted", "");
  const observer = new MutationObserver(() => emit("change", { count: root.children.length }));
  observer.observe(root, { childList: true });
  observers.set(root, observer);
}

export function unmount(root: HTMLElement): void {
  observers.get(root)?.disconnect();
  observers.delete(root);
}
