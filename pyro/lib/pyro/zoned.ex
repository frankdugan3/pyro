defmodule Pyro.Zoned do
  @moduledoc """
  A date-time input that keeps a canonical value and lets the browser show
  it (`zoned` in the DSL):

      zoned :canonical do
        value :value          # the canonical prop, a string
        control :control      # the datetime-local part
        time_zone :time_zone  # a string prop; nil: the page's zone (`Pyro.Locale`)
        kind :kind            # an enum prop; :naive: never shifted
        emit [:input, :change]
      end

  The name is a hidden `<input>` part, which carries the canonical value
  under the form's name, so a form submits UTC. The control has no `name`
  and no `value`: it shows the wall time of the value in the zone. A value
  is a UTC instant (`2026-11-22T08:30:00Z`); with `kind` `:naive`, a naive
  date-time (`2026-11-22T09:30:00`), shown as written. An edit of the
  control gives the canonical value: the wall time in the zone, with the
  zone's offset at that instant through `Intl`. A wall time in a DST gap
  moves forward by the gap; an ambiguous one takes the earlier offset (the
  earlier instant), as `DateTime.from_naive/3` gives them.

  It is generated TypeScript (`<file>.zoned.ts`), as `Pyro.ScrollRange`
  is: Solid imports it, gives the control its wall time as `value`, and
  sends the events from its `onInput` and `onChange`; LiveView's
  colocated hook inlines it, fills the control (`phx-update="ignore"`) from
  the hidden input on mount and after each render, and on an edit writes
  the hidden input, fires its `input` or `change` for a `phx-change` form,
  and sends the events.
  """

  @doc "The native event of an emitted event."
  def native(:input), do: "input"
  def native(:change), do: "change"

  @doc "The TypeScript of the conversions."
  def source do
    ~S"""
    // The wall time of a canonical date-time and back (`Pyro.Zoned`).

    const zonedFormats = new Map<string, Intl.DateTimeFormat>();

    function zonedFormat(zone: string): Intl.DateTimeFormat {
      let format = zonedFormats.get(zone);
      if (!format) {
        format = new Intl.DateTimeFormat("en-US", {
          timeZone: zone,
          hourCycle: "h23",
          year: "numeric",
          month: "2-digit",
          day: "2-digit",
          hour: "2-digit",
          minute: "2-digit",
          second: "2-digit",
        });
        zonedFormats.set(zone, format);
      }
      return format;
    }

    function zonedZone(zone: string | undefined): string {
      if (zone) {
        try {
          zonedFormat(zone);
          return zone;
        } catch {}
      }
      return Intl.DateTimeFormat().resolvedOptions().timeZone;
    }

    // The wall time of an instant (ms) in a zone, as ms of a UTC clock.
    function zonedWallMs(at: number, zone: string): number {
      const parts: Record<string, number> = {};
      for (const p of zonedFormat(zone).formatToParts(new Date(at))) {
        if (p.type !== "literal") parts[p.type] = Number(p.value);
      }
      return Date.UTC(parts.year ?? 1970, (parts.month ?? 1) - 1, parts.day ?? 1, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0);
    }

    function zonedOffset(at: number, zone: string): number {
      return zonedWallMs(at, zone) - Math.floor(at / 1000) * 1000;
    }

    const zonedPattern = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?/;

    function zonedPad(n: number, width = 2): string {
      return String(n).padStart(width, "0");
    }

    // `YYYY-MM-DDTHH:MM`, with `:SS` when the seconds are not zero.
    function zonedLocal(ms: number): string {
      const d = new Date(ms);
      const base = `${zonedPad(d.getUTCFullYear(), 4)}-${zonedPad(d.getUTCMonth() + 1)}-${zonedPad(d.getUTCDate())}T${zonedPad(d.getUTCHours())}:${zonedPad(d.getUTCMinutes())}`;
      return d.getUTCSeconds() === 0 ? base : `${base}:${zonedPad(d.getUTCSeconds())}`;
    }

    // The control's value: the wall time of `value` in the zone, or the
    // naive value as written; "" for none.
    export function zonedWall(value: string | null | undefined, zone: string | null | undefined, naive: boolean): string {
      const v = value ?? "";
      const m = zonedPattern.exec(v);
      if (!m) return "";
      const written = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6] ?? 0));
      if (naive) return zonedLocal(written);
      const offset = /(Z|[+-]\d{2}:?\d{2})$/.test(v);
      const at = offset ? Date.parse(v) : written;
      if (Number.isNaN(at)) return "";
      return zonedLocal(zonedWallMs(at, zonedZone(zone ?? undefined)));
    }

    // The canonical value of the control's wall time: a UTC instant
    // (`2026-11-22T08:30:00Z`), or the naive date-time; "" for none.
    export function zonedValue(wall: string, zone: string | null | undefined, naive: boolean): string {
      const m = zonedPattern.exec(wall);
      if (!m) return "";
      const local = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6] ?? 0));
      if (naive) return zonedLocal(local).length === 16 ? `${zonedLocal(local)}:00` : zonedLocal(local);
      const z = zonedZone(zone ?? undefined);
      const day = 86400000;
      const before = zonedOffset(local - day, z);
      const after = zonedOffset(local + day, z);
      // The instants whose wall time it is; the earlier of two.
      const valid = [local - before, local - after].filter((at) => zonedOffset(at, z) === local - at).sort((a, b) => a - b);
      // In a gap: the offset before it, which moves the wall time forward.
      const at = valid[0] ?? local - before;
      return new Date(at).toISOString().replace(/\.\d{3}Z$/, "Z");
    }
    """
  end
end
