// The controller of Pyro.Components.Calendar: the now line, in the
// calendar's time zone, and `range` when the shown days are not all in the
// caller's `range`. The generated roving moves between the days, and the
// days' `:keys` send `date_change` for Page Up and Page Down; the template
// renders everything else (the timed events' places are CSS); the caller
// owns the date and the range.
import type { Context } from "./calendar.context";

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

export function update(root: HTMLElement, { emit, js }: Context): void {
  place(root, js);
  request(root, emit);
}

export function unmount(root: HTMLElement): void {
  window.clearInterval(timers.get(root));
  timers.delete(root);
  asked.delete(root);
}
