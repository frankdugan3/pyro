// The controller of Pyro.Components.Gantt: Shift and an arrow (the bars'
// `:keys`) or a drag that moves a bar by steps (`move`, the bar
// `data-pending` until the caller's rows come back), and Alt and an arrow or
// a drag of an edge that moves its start or its end (`resize`). A step is
// the scroll's `data-step` minutes; a bar of dates moves by whole days. A
// date-time moves to a multiple of the step in the local time of its day
// (9:07 moved by 15 minutes goes to 9:15), and a move keeps the length. A
// drag of a bar, or of an edge, moves it as far as the pointer moves since
// the grab. While a bar moves or resizes, its ghost shows
// where it would go (`data-on`, and how far its start and its end move in
// `--_by-start` and `--_by-end`), the tip shows its new start and end in
// the page's format (`context.format`), and a move by a key or a drop
// writes them into the status. The generated roving moves between the bars, `zoom_keys`
// sends `zoom` and `scroll_range` sends `range`; the template places the
// ticks, the tracks and the bars (CSS from their days and minutes). The
// caller owns the rows, `zoom` and the groups.
import type { Context } from "./gantt.context";
import { dateAdd } from "./gantt.dates";

const DAY = 1440;
const OFFSET = /(Z|[+-]\d{2}:?\d{2})$/;

type Format = Context["format"];

// A day or a date-time (ISO) `minutes` later. A day moves by whole days; a
// date-time moves its wall time in its own offset (so its instant moves as
// much) and keeps its form.
function shift(value: string, minutes: number): string {
  if (value.length <= 10) return dateAdd(value, Math.round(minutes / DAY));
  const parts = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(.*)$/.exec(value);
  if (!parts) return value;
  const [, y, mo, d, h, mi, rest] = parts;
  const at = new Date(Date.UTC(Number(y), Number(mo) - 1, Number(d), Number(h), Number(mi) + minutes));
  return at.toISOString().slice(0, 16) + rest;
}

// The instant of a day or a date-time; a day, or a date-time without an
// offset, as written (in UTC).
const instant = (value: string): Date =>
  new Date(value.length <= 10 ? `${value}T00:00:00Z` : OFFSET.test(value) ? value : `${value}Z`);

const scrollOf = (bar: HTMLElement): HTMLElement | null => bar.closest<HTMLElement>('[data-part~="scroll"]');
const tipOf = (scroll: HTMLElement): HTMLElement | null => scroll.querySelector<HTMLElement>('[data-part~="tip"]');
const barsOf = (scroll: HTMLElement): HTMLElement[] => Array.from(scroll.querySelectorAll<HTMLElement>('[data-part~="bar"]'));
const dated = (bar: HTMLElement): boolean => (bar.dataset.start ?? "").length <= 10;

// The zone of the bars' date-times: the chart's `time_zone`, else the
// page's (the format's).
const zoneOf = (scroll: HTMLElement, format: Format): string => scroll.dataset.timeZone || format.localZone();

// The minutes of a step of a bar: the scroll's `data-step`, in whole days
// (at least one) for a bar of dates.
function stepOf(scroll: HTMLElement, bar: HTMLElement): number {
  const step = Math.max(1, Number(scroll.dataset.step) || 60);
  return dated(bar) ? Math.max(1, Math.ceil(step / DAY)) * DAY : step;
}

// The minutes of a bar: a bar of dates holds its last day.
const lengthOf = (start: string, end: string): number =>
  Math.round((instant(end).getTime() - instant(start).getTime()) / 60_000) + (end.length <= 10 ? DAY : 0);

interface Span {
  start: string;
  end: string;
}

const spanOf = (bar: HTMLElement): Span => {
  const start = bar.dataset.start ?? "";
  return { start, end: bar.dataset.end ?? start };
};

// How a move of `minutes` snaps: a key goes to the next multiple of the
// step in its direction, a drag to the nearest.
type Snap = "key" | "drag";

// The minutes by which `value` moves for a move of `minutes`, so that it
// lands on a multiple of the step, counted in the local time of its day
// (the minutes since midnight in `zone`). A day, and a step of whole days,
// moves by whole steps (a date-time keeps its time of day).
function snapped(value: string, minutes: number, step: number, snap: Snap, zone: string, format: Format): number {
  const from = value.length <= 10 || step % DAY === 0 ? 0 : format.localMinutes(value, zone);
  const to = from + minutes;
  const multiple = snap === "drag" ? Math.round(to / step) : minutes > 0 ? Math.floor(to / step) : Math.ceil(to / step);
  return multiple * step - from;
}

// The start and the end of a bar moved by `minutes` (or with its start or
// its end moved), snapped to the step; null when it does not move, or
// when it would be shorter than a step (or than it is, when it is
// shorter).
function changed(scroll: HTMLElement, bar: HTMLElement, edge: "start" | "end" | null, minutes: number, snap: Snap, format: Format): Span | null {
  const step = stepOf(scroll, bar);
  const zone = zoneOf(scroll, format);
  const from = spanOf(bar);
  const by = snapped(edge === "end" ? from.end : from.start, minutes, step, snap, zone, format);
  if (by === 0) return null;
  const to = {
    start: edge === "end" ? from.start : shift(from.start, by),
    end: edge === "start" ? from.end : shift(from.end, by),
  };
  if (edge === null) return to;
  const length = lengthOf(to.start, to.end);
  return length < step && length < lengthOf(from.start, from.end) ? null : to;
}

// A start and an end as the tip shows them, in the page's format: the
// dates, with the times when the step is below a day; an instant in the
// chart's zone, a day or a date-time without an offset as written.
function textOf(scroll: HTMLElement, bar: HTMLElement, to: Span, format: Format): string {
  const time = !dated(bar) && stepOf(scroll, bar) < DAY;
  return format.datetimeRange(to.start, to.end, time ? TIMES : DAYS, zoneOf(scroll, format));
}

// The fields of the tip: the days, and the times.
const DAYS = { weekday: "short", month: "short", day: "numeric" } as const;
const TIMES = { ...DAYS, hour: "numeric", minute: "two_digit" } as const;

// The tip with `text`, centered above a point.
function showTip(scroll: HTMLElement, text: string, x: number, y: number): void {
  const tip = tipOf(scroll);
  if (!tip) return;
  if (tip.textContent !== text) tip.textContent = text;
  tip.style.setProperty("left", `${Math.round(x)}px`);
  tip.style.setProperty("top", `${Math.round(y)}px`);
  if (!tip.matches(":popover-open")) tip.showPopover();
}

// The ghost of a bar, where it would go: its start and its end moved by
// the minutes from its own (the CSS places it from the bar's place).
function showGhost(scroll: HTMLElement, bar: HTMLElement, to: Span): void {
  clearGhosts(scroll);
  const ghost = bar.parentElement?.querySelector<HTMLElement>('[data-part~="ghost"]');
  if (!ghost) return;
  const from = spanOf(bar);
  const by = (a: string, b: string): string => String(Math.round((instant(b).getTime() - instant(a).getTime()) / 60_000));
  ghost.style.setProperty("--_by-start", by(from.start, to.start));
  ghost.style.setProperty("--_by-end", by(from.end, to.end));
  ghost.setAttribute("data-on", "");
}

function clearGhosts(scroll: HTMLElement): void {
  for (const ghost of scroll.querySelectorAll<HTMLElement>('[data-part~="ghost"][data-on]')) {
    ghost.removeAttribute("data-on");
    ghost.style.removeProperty("--_by-start");
    ghost.style.removeProperty("--_by-end");
  }
}

// The last change by a key: the bar's id, the text of its tip and where it
// goes, which a render shows again (LiveView's patch empties the tip).
const keyTips = new WeakMap<HTMLElement, { id: string; text: string; to: Span }>();

// Hides the tip and the ghost.
function hideTip(scroll: HTMLElement): void {
  keyTips.delete(scroll);
  clearGhosts(scroll);
  const tip = tipOf(scroll);
  if (tip?.matches(":popover-open")) tip.hidePopover();
}

function tipOver(scroll: HTMLElement, bar: HTMLElement, text: string): void {
  const box = bar.getBoundingClientRect();
  showTip(scroll, text, box.left + box.width / 2, box.top);
}

// The status, for assistive technology: the bar's label, and its new start
// and end (the template's `data-moved` or `data-resized`, a message).
function announce(scroll: HTMLElement, bar: HTMLElement, resized: boolean, text: string): void {
  const status = scroll.querySelector<HTMLElement>('[data-part~="status"]');
  const message = resized ? status?.dataset.resized : status?.dataset.moved;
  if (!status || !message) return;
  const name = bar.querySelector('[data-part~="bar-label"]')?.textContent?.trim() ?? "";
  status.textContent = message.replace(/\{(name|when)\}/g, (_, key: string) => (key === "name" ? name : text));
}

// Sends `move` (no edge) or `resize` for a bar's new start and end, marks
// it pending and says them; returns them as the tip shows them.
function change(scroll: HTMLElement, bar: HTMLElement, edge: "start" | "end" | null, to: Span | null, { emit, js, format }: Context): string | null {
  if (!to) return null;
  js.setAttribute(bar, "data-pending", "");
  emit(edge === null ? "move" : "resize", { id: bar.dataset.id ?? "", start: to.start, end: to.end });
  const text = textOf(scroll, bar, to, format);
  announce(scroll, bar, edge !== null, text);
  return text;
}

// Another user drags the bar (`presence`: the template's `data-moving`): it
// does not move here until they drop it.
const locked = (bar: HTMLElement): boolean => bar.hasAttribute("data-moving");

// With `presence` (the scroll's `data-presence`), the steps of a drag go to
// the caller, which shows them to other users.
function tell(scroll: HTMLElement, emit: Context["emit"], name: "pick-up" | "put-down" | "drop-target", detail: object): void {
  if (scroll.hasAttribute("data-presence")) emit(name, detail);
}

// A change by a key, a step later (1) or earlier (-1): the tip shows by
// the bar while it keeps the focus.
function byKey(bar: HTMLElement, edge: "start" | "end" | null, direction: 1 | -1, context: Context): void {
  const scroll = scrollOf(bar);
  if (!scroll || locked(bar)) return;
  const to = changed(scroll, bar, edge, direction * stepOf(scroll, bar), "key", context.format);
  const text = change(scroll, bar, edge, to, context);
  if (text === null || !to) return;
  keyTips.set(scroll, { id: bar.dataset.id ?? "", text, to });
  tipOver(scroll, bar, text);
  showGhost(scroll, bar, to);
}

// Shift and the arrow after or before a bar, in the writing direction (its
// `:keys`).
export function later(bar: HTMLElement, _event: KeyboardEvent, context: Context): void {
  byKey(bar, null, 1, context);
}

export function earlier(bar: HTMLElement, _event: KeyboardEvent, context: Context): void {
  byKey(bar, null, -1, context);
}

// Alt and the arrows move the end, with Shift the start (the bars' `:keys`).
export function endLater(bar: HTMLElement, _event: KeyboardEvent, context: Context): void {
  byKey(bar, "end", 1, context);
}

export function endEarlier(bar: HTMLElement, _event: KeyboardEvent, context: Context): void {
  byKey(bar, "end", -1, context);
}

export function startLater(bar: HTMLElement, _event: KeyboardEvent, context: Context): void {
  byKey(bar, "start", 1, context);
}

export function startEarlier(bar: HTMLElement, _event: KeyboardEvent, context: Context): void {
  byKey(bar, "start", -1, context);
}

// The focus left a bar: its tip hides.
export function focusOut(scroll: HTMLElement, _event: FocusEvent, _context: Context): void {
  if (keyTips.has(scroll)) hideTip(scroll);
}

// A drag of a bar moves it as far as the pointer moves since the grab, and
// a drag of its edge its start or its end: to the nearest multiple of the
// step (whole days for a bar of dates or a step of whole days, which keep
// the time of day). The ghost and the tip show where it would go, and the
// click after a drag is not a press.
export function pointerDown(scroll: HTMLElement, event: PointerEvent, context: Context): void {
  hideTip(scroll);
  const target = event.target instanceof Element ? event.target : null;
  const bar = target?.closest<HTMLElement>('[data-part~="bar"]');
  if (!target || !bar || event.button !== 0 || locked(bar)) return;
  const id = bar.dataset.id ?? "";
  const edge = target.closest('[data-part~="start-handle"]') ? "start" : target.closest('[data-part~="end-handle"]') ? "end" : null;
  const px = Number(scroll.dataset.px) || 16;
  // The pixels of a minute.
  const perMinute = px / DAY;
  // The minutes follow the writing direction: right to left, later is to the left.
  const dir = getComputedStyle(scroll).direction === "rtl" ? -1 : 1;
  const x0 = event.clientX;
  const step = stepOf(scroll, bar);
  let dragging = false;
  // Where the bar would go, or null where it stays.
  let to: Span | null = null;
  // The place last told to the caller (`presence`).
  let told = "";
  const aim = (span: Span | null): void => {
    const key = span ? `${span.start}/${span.end}` : "";
    if (key === told) return;
    told = key;
    tell(scroll, context.emit, "drop-target", span ? { id, start: span.start, end: span.end } : { id, start: null, end: null });
  };
  // An edge stops where the bar is a step long (or as long as it is).
  const onMove = (e: PointerEvent): void => {
    if (!dragging && Math.abs(e.clientX - x0) < 4) return;
    // While it drags, nothing in the chart is selected (its CSS, by the
    // bar's `data-dragging`, and the selection cleared).
    if (!dragging) {
      bar.setAttribute("data-dragging", "");
      tell(scroll, context.emit, "pick-up", { id });
    }
    dragging = true;
    document.getSelection()?.removeAllRanges();
    let minutes = ((e.clientX - x0) * dir) / perMinute;
    to = changed(scroll, bar, edge, minutes, "drag", context.format);
    while (!to && edge !== null && Math.abs(minutes) >= step) {
      minutes -= Math.sign(minutes) * step;
      to = changed(scroll, bar, edge, minutes, "drag", context.format);
    }
    aim(to);
    if (to) {
      showGhost(scroll, bar, to);
      showTip(scroll, textOf(scroll, bar, to, context.format), e.clientX, e.clientY);
    } else hideTip(scroll);
  };
  const stop = (): void => {
    window.removeEventListener("pointermove", onMove);
    window.removeEventListener("pointerup", onUp);
    window.removeEventListener("pointercancel", stop);
    bar.removeAttribute("data-dragging");
    hideTip(scroll);
    if (dragging) tell(scroll, context.emit, "put-down", { id });
  };
  const onUp = (): void => {
    stop();
    if (!dragging) return;
    window.addEventListener("click", (e) => e.stopPropagation(), { capture: true, once: true });
    change(scroll, bar, edge, to, context);
  };
  window.addEventListener("pointermove", onMove);
  window.addEventListener("pointerup", onUp);
  window.addEventListener("pointercancel", stop);
}

// The tip of a move by a key, again after a render, by the bar while it
// has the focus; else it hides.
function retip(scroll: HTMLElement): void {
  const kept = keyTips.get(scroll);
  if (!kept) return;
  const active = document.activeElement;
  const bar = active instanceof HTMLElement && scroll.contains(active) ? active.closest<HTMLElement>('[data-part~="bar"]') : null;
  if (bar?.dataset.id === kept.id) {
    tipOver(scroll, bar, kept.text);
    showGhost(scroll, bar, kept.to);
  } else hideTip(scroll);
}

// After a render: the moved bars are no longer pending. (The template
// places the bars; the generated roving keeps their tab stop.)
export function update(root: HTMLElement, { js }: Context): void {
  const scroll = root.querySelector<HTMLElement>('[data-part~="scroll"]');
  if (!scroll) return;
  for (const bar of barsOf(scroll)) js.removeAttribute(bar, "data-pending");
  retip(scroll);
}
