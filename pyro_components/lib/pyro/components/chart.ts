// The controller of the charts (BarChart, DonutChart, StackedBarChart,
// LineChart, AreaChart): a part with `data-tip` (a bar's row, a slice, a
// segment, a point) shows its text in the chart's tip, a popover in the top
// layer, while the pointer is on it (by the pointer) or it has the focus
// (over it, or over its `[data-tip-anchor]`). The tip is aria-hidden: the
// part's link or the chart's table says the same to assistive technology.

interface Session {
  listeners: Array<[string, (event: Event) => void]>;
  part: Element | null;
}

const sessions = new WeakMap<HTMLElement, Session>();

const tipOf = (root: HTMLElement): HTMLElement | null =>
  root.querySelector<HTMLElement>('[data-part~="tip"]');

const partOf = (root: HTMLElement, target: EventTarget | null): Element | null => {
  if (!(target instanceof Element)) return null;
  const part = target.closest("[data-tip]");
  return part && root.contains(part) ? part : null;
};

function place(tip: HTMLElement, x: number, y: number): void {
  tip.style.setProperty("left", `${Math.round(x)}px`);
  tip.style.setProperty("top", `${Math.round(y)}px`);
}

function show(root: HTMLElement, part: Element, at: { x: number; y: number } | null): void {
  const tip = tipOf(root);
  const text = part.getAttribute("data-tip");
  if (!tip || !text) return;
  if (tip.textContent !== text) tip.textContent = text;
  if (at) place(tip, at.x, at.y);
  else {
    const anchor = part.querySelector("[data-tip-anchor]") ?? part;
    const box = anchor.getBoundingClientRect();
    place(tip, box.left + box.width / 2, box.top);
  }
  if (!tip.matches(":popover-open")) tip.showPopover();
}

function hide(root: HTMLElement): void {
  const tip = tipOf(root);
  if (tip?.matches(":popover-open")) tip.hidePopover();
}

// Each render: the listeners, once; a render that dropped the part hides it.
export function update(root: HTMLElement): void {
  const known = sessions.get(root);
  if (known) {
    if (known.part && !known.part.isConnected) {
      known.part = null;
      hide(root);
    }
    return;
  }

  const session: Session = { listeners: [], part: null };
  const on = (type: string, listener: (event: Event) => void) => {
    root.addEventListener(type, listener);
    session.listeners.push([type, listener]);
  };

  on("pointermove", (event) => {
    const part = partOf(root, event.target);
    if (!part) {
      if (session.part) hide(root);
      session.part = null;
      return;
    }
    session.part = part;
    const pointer = event as PointerEvent;
    show(root, part, { x: pointer.clientX, y: pointer.clientY });
  });
  on("pointerleave", () => {
    session.part = null;
    hide(root);
  });
  on("focusin", (event) => {
    const part = partOf(root, event.target);
    session.part = part;
    if (part) show(root, part, null);
    else hide(root);
  });
  on("focusout", () => {
    session.part = null;
    hide(root);
  });

  sessions.set(root, session);
}

export function unmount(root: HTMLElement): void {
  const session = sessions.get(root);
  if (!session) return;
  for (const [type, listener] of session.listeners) root.removeEventListener(type, listener);
  sessions.delete(root);
}
