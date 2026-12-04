// jsdom has no popover API. A polyfill of the part that the generated
// components use, close to the browser's:
//
// - `showPopover`, `hidePopover` and `togglePopover` (a `NotSupportedError`
//   on an element without `popover`, as in the browser);
// - `:popover-open` in `matches`, `closest` and `querySelector(All)`;
// - `beforetoggle` (sync, cancelable on open) and `toggle` (a task, so after
//   `await tick()`; two changes in one task give one event), both a
//   `ToggleEvent` with `oldState` and `newState`;
// - a click on a button with `popovertarget` toggles its popover
//   (`popovertargetaction`), unless the click was prevented.
//
// Not covered: the light dismiss and the stack of `auto` popovers (showing
// one does not close the others), and the expanded state that the browser
// derives for a `popovertarget` button (no ARIA tree in jsdom).

const OPEN = 'data-test-popover-open';

if (typeof HTMLElement.prototype.showPopover !== 'function') {
  class ToggleEventShim extends Event {
    readonly oldState: string;
    readonly newState: string;
    constructor(type: string, init: EventInit & { oldState?: string; newState?: string } = {}) {
      super(type, init);
      this.oldState = init.oldState ?? '';
      this.newState = init.newState ?? '';
    }
  }
  if (typeof globalThis.ToggleEvent !== 'function') {
    Object.defineProperty(globalThis, 'ToggleEvent', { value: ToggleEventShim, configurable: true, writable: true });
  }
  const Toggle = globalThis.ToggleEvent as unknown as typeof ToggleEventShim;

  // The queued `toggle` of an element: a second change in the same task
  // keeps its `oldState` and takes the new `newState`.
  const pending = new WeakMap<HTMLElement, { oldState: string; newState: string }>();
  const queueToggle = (el: HTMLElement, oldState: string, newState: string) => {
    const queued = pending.get(el);
    if (queued) {
      queued.newState = newState;
      return;
    }
    const entry = { oldState, newState };
    pending.set(el, entry);
    setTimeout(() => {
      pending.delete(el);
      el.dispatchEvent(new Toggle('toggle', { oldState: entry.oldState, newState: entry.newState }));
    }, 0);
  };

  const check = (el: HTMLElement) => {
    if (!el.hasAttribute('popover')) throw new DOMException('Not a popover.', 'NotSupportedError');
    if (!el.isConnected) throw new DOMException('The popover is not connected.', 'InvalidStateError');
  };
  const isOpen = (el: Element) => el.hasAttribute(OPEN);

  function showPopover(this: HTMLElement) {
    check(this);
    if (isOpen(this)) return;
    const before = new Toggle('beforetoggle', { cancelable: true, oldState: 'closed', newState: 'open' });
    if (!this.dispatchEvent(before) || isOpen(this)) return;
    this.setAttribute(OPEN, '');
    queueToggle(this, 'closed', 'open');
  }
  function hidePopover(this: HTMLElement) {
    check(this);
    if (!isOpen(this)) return;
    this.dispatchEvent(new Toggle('beforetoggle', { oldState: 'open', newState: 'closed' }));
    if (!isOpen(this)) return;
    this.removeAttribute(OPEN);
    queueToggle(this, 'open', 'closed');
  }
  function togglePopover(this: HTMLElement, options?: boolean | { force?: boolean }) {
    const force = typeof options === 'boolean' ? options : options?.force;
    const open = force ?? !isOpen(this);
    if (open) showPopover.call(this);
    else hidePopover.call(this);
    return isOpen(this);
  }
  Object.assign(HTMLElement.prototype, { showPopover, hidePopover, togglePopover });

  // `:popover-open` in selectors: the mark of the open popovers.
  const rewrite = (selector: string) => selector.replaceAll(':popover-open', `[${OPEN}]`);
  const patch = <T extends object>(proto: T, names: (keyof T & string)[]) => {
    for (const name of names) {
      const original = proto[name] as unknown as (this: unknown, selector: string) => unknown;
      Object.defineProperty(proto, name, {
        configurable: true,
        writable: true,
        value(this: unknown, selector: string) {
          return original.call(this, typeof selector === 'string' ? rewrite(selector) : selector);
        },
      });
    }
  };
  patch(Element.prototype, ['matches', 'closest', 'querySelector', 'querySelectorAll']);
  patch(Document.prototype, ['querySelector', 'querySelectorAll']);
  patch(DocumentFragment.prototype, ['querySelector', 'querySelectorAll']);

  // The activation of a `popovertarget` button: after the click's dispatch.
  document.addEventListener('click', (event) => {
    if (event.defaultPrevented || !(event.target instanceof Element)) return;
    const invoker = event.target.closest<HTMLButtonElement | HTMLInputElement>('button[popovertarget], input[popovertarget]');
    if (!invoker || invoker.disabled) return;
    if (invoker instanceof HTMLInputElement && !['button', 'reset', 'submit', 'image'].includes(invoker.type)) return;
    const target = invoker.ownerDocument.getElementById(invoker.getAttribute('popovertarget') ?? '');
    if (!target?.hasAttribute('popover')) return;
    const action = invoker.getAttribute('popovertargetaction') ?? 'toggle';
    if (action === 'show') target.showPopover();
    else if (action === 'hide') target.hidePopover();
    else target.togglePopover();
  });
}
