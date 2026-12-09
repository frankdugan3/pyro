// The controller of Pyro.Components.Calendar: the now line, in the
// calendar's time zone, `range` when the shown days are not all in the
// caller's `range`, and `move` when an event is dragged or moved by Shift
// and an arrow (its `:keys`; it is marked pending until the caller's events
// come back). An event moves by days (to another day, Shift and the left or
// right arrow); a timed event in the hours of the week or the day view also
// moves by the root's `data-step` minutes (a drag up or down, Shift and the
// up or down arrow), to a multiple of the step in the local time of its
// day (9:07 moved by 15 minutes goes to 9:15), and keeps its length. A drag
// puts the event's start where the pointer is: the day under it, and in the
// hours the time under it (the nearest multiple of the step). While it
// moves, a dashed ghost in its shape shows on each day of its new range
// (the template's `preview`s, with `data-on`: a bar of each week of the
// month, a chip of each day's all-day row, or its time in the hours); the
// tip shows its new start and end in the page's format (`context.format`),
// and a move by a key or a drop writes them into the status. The
// generated roving moves between the days, and the days' `:keys` send
// `date_change` for Page Up and Page Down; the template renders everything
// else (the places are CSS); the caller owns the date, the range and the
// events.
import type { Context } from "./calendar.context";
import { dateAdd } from "./calendar.dates";

const DAY = 1440;
const OFFSET = /(Z|[+-]\d{2}:?\d{2})$/;

type Format = Context["format"];

// The instant of a day or a date-time; a day, or a date-time without an
// offset, as written (in UTC).
const instant = (value: string): number =>
  Date.parse(value.length <= 10 ? `${value}T00:00:00Z` : OFFSET.test(value) ? value : `${value}Z`);

// The minutes from one day or date-time to another.
const minutesBetween = (from: string, to: string): number => Math.round((instant(to) - instant(from)) / 60_000);

// A day or a date-time (ISO) `minutes` later. A day moves by whole days; a
// date-time moves its wall time in its own offset (so its instant moves as
// much) and keeps its form, so whole days give the same time on another day.
function shift(value: string, minutes: number): string {
  if (value.length <= 10) return dateAdd(value, Math.round(minutes / DAY));
  const parts = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(.*)$/.exec(value);
  if (!parts) return value;
  const [, y, mo, d, h, mi, rest] = parts;
  const at = new Date(Date.UTC(Number(y), Number(mo) - 1, Number(d), Number(h), Number(mi) + minutes));
  return at.toISOString().slice(0, 16) + rest;
}


// The days from ISO day `from` to `to`.
function daysBetween(from: string, to: string): number {
  const utc = (day: string): number => {
    const [y, m, d] = day.split("-").map(Number);
    return Date.UTC(y, m - 1, d);
  };
  return Math.round((utc(to) - utc(from)) / 86_400_000);
}

const rootOf = (el: HTMLElement): HTMLElement | null => el.closest<HTMLElement>("[data-time-zone]");
const stepOf = (root: HTMLElement): number => Math.max(1, Number(root.dataset.step) || 15);
const tipOf = (root: HTMLElement): HTMLElement | null => root.querySelector<HTMLElement>('[data-part~="tip"]');

// Whether an event moves by its times: a timed event in the hours of the
// week or the day view.
const timed = (event: HTMLElement): boolean =>
  (event.dataset.start ?? "").length > 10 && event.closest('[data-part~="hours"]') !== null;

interface Span {
  start: string;
  end: string;
}

// The start and the end of an event `minutes` later.
function moved(event: HTMLElement, minutes: number): Span | null {
  const start = event.dataset.start;
  if (!start) return null;
  return { start: shift(start, minutes), end: shift(event.dataset.end ?? start, minutes) };
}

// The zone of the events' date-times: the calendar's (its `time_zone`, or
// the page's).
const zoneOf = (root: HTMLElement): string => root.dataset.timeZone || "UTC";

// The minutes by which a timed event moves within its day for a move of
// `minutes`, so that its start lands on a multiple of the step, counted in
// the local time of its day (the minutes since midnight in the calendar's
// zone): a key goes to the next multiple in its direction, a drag to the
// nearest.
function snapped(root: HTMLElement, event: HTMLElement, minutes: number, snap: "key" | "drag", format: Format): number {
  const step = stepOf(root);
  const from = format.localMinutes(event.dataset.start ?? "", zoneOf(root));
  const to = from + minutes;
  const multiple = snap === "drag" ? Math.round(to / step) : minutes > 0 ? Math.floor(to / step) : Math.ceil(to / step);
  return multiple * step - from;
}

// A start and an end as the tip shows them, in the page's format: the
// dates, with the times of a timed event in the hours; an instant in the
// calendar's zone, a day or a date-time without an offset as written.
function textOf(root: HTMLElement, event: HTMLElement, to: Span, format: Format): string {
  return format.datetimeRange(to.start, to.end, timed(event) ? TIMES : DAYS, zoneOf(root));
}

// The fields of the tip: the days, and the times.
const DAYS = { weekday: "short", month: "short", day: "numeric" } as const;
const TIMES = { ...DAYS, hour: "numeric", minute: "two_digit" } as const;

// The tip with `text`, centered above a point.
function showTip(root: HTMLElement, text: string, x: number, y: number): void {
  const tip = tipOf(root);
  if (!tip) return;
  if (tip.textContent !== text) tip.textContent = text;
  tip.style.setProperty("left", `${Math.round(x)}px`);
  tip.style.setProperty("top", `${Math.round(y)}px`);
  if (!tip.matches(":popover-open")) tip.showPopover();
}

// The ghosts of the template (`preview`, by `data-place`).
const ghosts = (root: HTMLElement, place: "bar" | "all-day" | "timed"): HTMLElement[] =>
  Array.from(root.querySelectorAll<HTMLElement>(`[data-part~="preview"][data-place="${place}"]`));

// A ghost shown, with its custom properties.
function showGhost(ghost: HTMLElement, props: Record<string, number>): void {
  for (const [name, value] of Object.entries(props)) ghost.style.setProperty(name, String(value));
  ghost.setAttribute("data-on", "");
}

// Where an event would go: a dashed ghost in its shape on each day of its
// new range. Its days are its own (the template's `data-from` and
// `data-to`, in the calendar's zone) moved as far as its start. A timed
// event in the hours shows as the time on each day (the day's `preview`,
// its minutes in `--_top` and `--_len`); any other as a bar of each week
// of the month (`--_col`, `--_span`, and `--_lane`, the lane of the
// event's own bar in that week, else the first), or a chip in the all-day
// row of each day of the week or the day view.
function showPreview(root: HTMLElement, event: HTMLElement, to: Span, format: Format): void {
  clearPreview(root);
  const start = event.dataset.start ?? "";
  const from = event.dataset.from;
  const last = event.dataset.to ?? from;
  if (!start || !from || !last) return;
  const zone = zoneOf(root);
  const local = start.length > 10 ? format.localMinutes(start, zone) : 0;
  const days = Math.floor((local + minutesBetween(start, to.start)) / DAY);
  const first = dateAdd(from, days);
  const end = dateAdd(last, days);
  if (timed(event)) {
    const top = format.localMinutes(to.start, zone);
    const stop = top + Math.max(0, minutesBetween(to.start, to.end));
    for (const ghost of ghosts(root, "timed")) {
      const d = ghost.dataset.day ?? "";
      if (d < first || d > end) continue;
      const offset = daysBetween(first, d) * DAY;
      const low = Math.max(0, top - offset);
      const high = Math.min(DAY, stop - offset);
      if (high > low) showGhost(ghost, { "--_top": low, "--_len": high - low });
    }
    return;
  }
  const id = event.dataset.id ?? "";
  for (const ghost of ghosts(root, "bar")) {
    const week = ghost.dataset.day ?? "";
    const col = Math.max(0, daysBetween(week, first));
    const span = Math.min(6, daysBetween(week, end)) - col + 1;
    if (span <= 0) continue;
    const own = Array.from(ghost.parentElement?.querySelectorAll<HTMLElement>('[data-part~="bar"]') ?? []).find((bar) =>
      Array.from(bar.querySelectorAll<HTMLElement>('[data-part~="event"]')).some((e) => e.dataset.id === id),
    );
    showGhost(ghost, { "--_col": col + 1, "--_span": span, "--_lane": Number(own?.dataset.lane) || 1 });
  }
  for (const ghost of ghosts(root, "all-day")) {
    const d = ghost.dataset.day ?? "";
    if (d >= first && d <= end) showGhost(ghost, {});
  }
}

function clearPreview(root: HTMLElement): void {
  for (const ghost of root.querySelectorAll<HTMLElement>('[data-part~="preview"][data-on]')) {
    ghost.removeAttribute("data-on");
    for (const name of ["--_top", "--_len", "--_col", "--_span", "--_lane"]) ghost.style.removeProperty(name);
  }
}

// The last move by a key: the event's id, the text of its tip and where it
// goes, which a render shows again (LiveView's patch empties the tip).
const keyTips = new WeakMap<HTMLElement, { id: string; text: string; to: Span }>();

// Hides the tip and the marks of a move.
function hideTip(root: HTMLElement): void {
  keyTips.delete(root);
  clearPreview(root);
  const tip = tipOf(root);
  if (tip?.matches(":popover-open")) tip.hidePopover();
}

function tipOver(root: HTMLElement, event: HTMLElement, text: string): void {
  const box = event.getBoundingClientRect();
  showTip(root, text, box.left + box.width / 2, box.top);
}

// The status, for assistive technology: the event's title, and its new
// start and end (the template's `data-moved`, a message).
function announce(root: HTMLElement, event: HTMLElement, text: string): void {
  const status = root.querySelector<HTMLElement>('[data-part~="status"]');
  const message = status?.dataset.moved;
  if (!status || !message) return;
  status.textContent = message.replace(/\{(title|when)\}/g, (_, key: string) => (key === "title" ? event.title : text));
}

// Sends `move` for an event `minutes` later, marks it pending and says its
// new start and end; returns them, and the text of the tip.
function move(root: HTMLElement, event: HTMLElement, minutes: number, { emit, js, format }: Context): { to: Span; text: string } | null {
  const to = moved(event, minutes);
  if (minutes === 0 || !to) return null;
  js.setAttribute(event, "data-pending", "");
  emit("move", { id: event.dataset.id ?? "", start: to.start, end: to.end });
  const text = textOf(root, event, to, format);
  announce(root, event, text);
  return { to, text };
}

// Another user drags the event (`presence`: the template's `data-moving`):
// it does not move here until they drop it.
const locked = (event: HTMLElement): boolean => event.hasAttribute("data-moving");

// With `presence` (the root's `data-presence`), the steps of a drag go to
// the caller, which shows them to other users.
function tell(root: HTMLElement, emit: Context["emit"], name: "pick-up" | "put-down" | "drop-target", detail: object): void {
  if (root.hasAttribute("data-presence")) emit(name, detail);
}

// A move by a key: the tip shows by the event, and the marks where it
// goes, while it keeps the focus.
function byKey(event: HTMLElement, minutes: (root: HTMLElement) => number, context: Context): void {
  const root = rootOf(event);
  if (!root || locked(event)) return;
  const done = move(root, event, minutes(root), context);
  if (done === null) return;
  keyTips.set(root, { id: event.dataset.id ?? "", ...done });
  tipOver(root, event, done.text);
  showPreview(root, event, done.to, context.format);
}

// Shift and the arrow after or before an event, in the writing direction
// (its `:keys`): a day, the same time on another day.
export function later(event: HTMLElement, _key: KeyboardEvent, context: Context): void {
  byKey(event, () => DAY, context);
}

export function earlier(event: HTMLElement, _key: KeyboardEvent, context: Context): void {
  byKey(event, () => -DAY, context);
}

// Shift and the down or up arrow on a timed event of the week or the day
// view: to the next multiple of the step, later or earlier. Every event
// binds them (its markup is one); any other event does not move.
export function stepLater(event: HTMLElement, _key: KeyboardEvent, context: Context): void {
  if (timed(event)) byKey(event, (root) => snapped(root, event, stepOf(root), "key", context.format), context);
}

export function stepEarlier(event: HTMLElement, _key: KeyboardEvent, context: Context): void {
  if (timed(event)) byKey(event, (root) => snapped(root, event, -stepOf(root), "key", context.format), context);
}

// The focus left an event: its tip hides.
export function focusOut(root: HTMLElement, _event: FocusEvent, _context: Context): void {
  if (keyTips.has(root)) hideTip(root);
}

// The day (a month's cell or a week's column) under a point, in this
// calendar.
function dayAt(root: HTMLElement, x: number, y: number): HTMLElement | null {
  for (const el of document.elementsFromPoint(x, y)) {
    const day = el.closest<HTMLElement>('[data-part~="day"], [data-part~="column"]');
    if (day && root.contains(day) && day.dataset.day) return day;
  }
  return null;
}

// A drag of an event (not in a day's popover) moves its start to the day
// under the pointer (the same time on that day); a timed event of the week
// or the day view moves its start to the time under the pointer, the
// nearest multiple of the step. Where the grab was on the event does not
// count. While it drags, the days or the time that it would cover are
// marked and the tip shows its new start and end; the click after a drag
// does not open it.
export function pointerDown(root: HTMLElement, event: PointerEvent, context: Context): void {
  hideTip(root);
  const target = event.target instanceof Element ? event.target : null;
  const item = target?.closest<HTMLElement>('[data-part~="event"]');
  if (!item || !root.contains(item) || event.button !== 0 || !item.dataset.start || !item.dataset.from) return;
  if (item.closest('[data-part~="day-events"]') || locked(item)) return;
  const id = item.dataset.id ?? "";
  if (!dayAt(root, event.clientX, event.clientY)) return;
  const from = item.dataset.from;
  const start = item.dataset.start;
  const x0 = event.clientX;
  const y0 = event.clientY;
  // A timed event in the hours: the hours of its day (every day's are as
  // high), and the minutes of its start in the calendar's zone.
  const hours = timed(item) ? item.closest<HTMLElement>('[data-part~="hours"]') : null;
  const local = hours ? context.format.localMinutes(start, zoneOf(root)) : 0;
  // A press on the event's text (not on a control in it, which keeps its
  // focus and its click) starts no text selection.
  if (!target?.closest("a[href], button, input, select, textarea, [tabindex]")) event.preventDefault();
  let dragging = false;
  // The minutes of the move, or null off the days.
  let minutes: number | null = null;
  // The place last told to the caller (`presence`).
  let told = "";
  const aim = (to: Span | null): void => {
    const key = to ? `${to.start}/${to.end}` : "";
    if (key === told) return;
    told = key;
    tell(root, context.emit, "drop-target", to ? { id, start: to.start, end: to.end } : { id, start: null, end: null });
  }
  const onMove = (e: PointerEvent): void => {
    if (!dragging && Math.hypot(e.clientX - x0, e.clientY - y0) < 4) return;
    // While it drags, nothing in the calendar is selected (its CSS, by the
    // event's `data-dragging`, and the selection cleared).
    if (!dragging) {
      item.setAttribute("data-dragging", "");
      tell(root, context.emit, "pick-up", { id });
    }
    dragging = true;
    document.getSelection()?.removeAllRanges();
    // In the hours, the pointer's time (within the day) and the day across
    // from it.
    const box = hours?.getBoundingClientRect();
    const y = box ? Math.min(Math.max(e.clientY, box.top), box.bottom - 1) : e.clientY;
    const day = dayAt(root, e.clientX, y);
    if (!day?.dataset.day) {
      minutes = null;
      hideTip(root);
      aim(null);
      return;
    }
    const time = box ? snapped(root, item, ((y - box.top) / Math.max(1, box.height)) * DAY - local, "drag", context.format) : 0;
    minutes = daysBetween(from, day.dataset.day) * DAY + time;
    const to = moved(item, minutes);
    if (!to) return;
    aim(minutes === 0 ? null : to);
    showPreview(root, item, to, context.format);
    showTip(root, textOf(root, item, to, context.format), e.clientX, e.clientY);
  };
  // A link in the event (the `content` slot's) is not dragged by the
  // browser, which would cancel the pointer.
  const noNativeDrag = (e: DragEvent): void => e.preventDefault();
  const stop = (): void => {
    window.removeEventListener("pointermove", onMove);
    window.removeEventListener("pointerup", onUp);
    window.removeEventListener("pointercancel", stop);
    window.removeEventListener("dragstart", noNativeDrag, true);
    item.removeAttribute("data-dragging");
    hideTip(root);
    if (dragging) tell(root, context.emit, "put-down", { id });
  };
  const onUp = (): void => {
    stop();
    if (!dragging) return;
    window.addEventListener("click", (c) => c.stopPropagation(), { capture: true, once: true });
    if (minutes !== null) move(root, item, minutes, context);
  };
  window.addEventListener("pointermove", onMove);
  window.addEventListener("pointerup", onUp);
  window.addEventListener("pointercancel", stop);
  window.addEventListener("dragstart", noNativeDrag, true);
}

// The minutes since midnight now, in a time zone.
function nowMinutes(zone: string): number {
  try {
    const parts = Object.fromEntries(
      new Intl.DateTimeFormat("en-US", { timeZone: zone, hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
        .formatToParts(new Date())
        .map((x) => [x.type, x.value]),
    );
    return Number(parts.hour) * 60 + Number(parts.minute);
  } catch {
    return 0;
  }
}

const percent = (minutes: number): string => `${(minutes / 1440) * 100}%`;

// The now line, by the minutes of now (the timed events are placed by their
// CSS); the style goes through `js`, so it survives a LiveView patch.
function place(root: HTMLElement, js: Context["js"]): void {
  const now = root.querySelector<HTMLElement>('[data-part~="now"]');
  if (now) {
    js.setAttribute(now, "style", `top: ${percent(nowMinutes(root.dataset.timeZone ?? "UTC"))}`);
    js.setAttribute(now, "data-on", "");
  }
}

// The tip of a move by a key, again after a render, by the event while it
// has the focus; else it hides.
function retip(root: HTMLElement, format: Format): void {
  const kept = keyTips.get(root);
  if (!kept) return;
  const active = document.activeElement;
  const event = active instanceof HTMLElement && root.contains(active) ? active.closest<HTMLElement>('[data-part~="event"]') : null;
  if (event?.dataset.id === kept.id) {
    tipOver(root, event, kept.text);
    showPreview(root, event, kept.to, format);
  } else hideTip(root);
}

// The last range that was asked for, so a caller that does not set `range`
// is not asked again for the same days.
const asked = new WeakMap<HTMLElement, string>();

// The shown days (`data-start` and `data-end`, ISO days, which compare as
// text) that are not all in the loaded range send `range`, once.
function request(root: HTMLElement, emit: Context["emit"]): void {
  const { start, end, rangeStart, rangeEnd } = root.dataset;
  if (!start || !end) return;
  if (rangeStart && rangeEnd && rangeStart <= start && end <= rangeEnd) return;
  const key = `${start}/${end}`;
  if (asked.get(root) === key) return;
  asked.set(root, key);
  emit("range", { start, end });
}

const timers = new WeakMap<HTMLElement, number>();

export function mount(root: HTMLElement, { emit, js }: Context): void {
  place(root, js);
  timers.set(root, window.setInterval(() => place(root, js), 60_000));
  request(root, emit);
}

// After a render: the moved events are no longer pending.
export function update(root: HTMLElement, { emit, js, format }: Context): void {
  place(root, js);
  request(root, emit);
  for (const el of root.querySelectorAll<HTMLElement>('[data-part~="event"][data-pending]')) js.removeAttribute(el, "data-pending");
  retip(root, format);
}

export function unmount(root: HTMLElement): void {
  window.clearInterval(timers.get(root));
  timers.delete(root);
  asked.delete(root);
  keyTips.delete(root);
}
