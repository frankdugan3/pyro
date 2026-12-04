// The controller of Pyro.Components.Popover: with `anchor` (an element
// id), the panel sits next to that element: the element gets a CSS
// `anchor-name` and the panel the same `position-anchor`, written through
// `js` so a LiveView patch keeps them. The generated popover (`popover` in
// the DSL) shows and hides it from `open`, and sends `close`.
import type { Context } from "./popover.context";

const anchors = new WeakMap<HTMLElement, HTMLElement>();

/** Sets (or, with null, removes) one declaration of an element's `style`. */
function setStyle(el: Element, js: Context["js"], property: string, value: string | null): void {
  const kept = (el.getAttribute("style") ?? "")
    .split(";")
    .map((d) => d.trim())
    .filter((d) => d !== "" && !d.startsWith(`${property}:`));
  const next = value === null ? kept : [...kept, `${property}: ${value}`];
  const text = next.join("; ");
  if (text !== (el.getAttribute("style") ?? "")) js.setAttribute(el, "style", text);
}

export function update(root: HTMLElement, { props, js }: Context): void {
  const id = props.anchor;
  const target = id ? document.getElementById(id) : null;
  const before = anchors.get(root);
  if (before && before !== target) setStyle(before, js, "anchor-name", null);
  if (!target) {
    anchors.delete(root);
    setStyle(root, js, "position-anchor", null);
    return;
  }
  // One name per anchor element: popovers anchored to it share it.
  const name = `--pyro-anchor-${id}`;
  setStyle(target, js, "anchor-name", name);
  setStyle(root, js, "position-anchor", name);
  anchors.set(root, target);
}

export function unmount(root: HTMLElement): void {
  anchors.delete(root);
}
