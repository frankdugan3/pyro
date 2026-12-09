// The presentation of a value as text (the PyroManiac.Presenter of the
// client): dates, times and numbers through the formats of the Pyro library
// (`useFormat`), in the locale and the time zone of the app's
// `LocaleProvider`; booleans and enum names as messages; the labels of
// records.

import { useFormat, type Format } from '@pyro/solid';
import { usePyro } from './context';
import { messageTexts, type Translate } from './messages';
import { codeName, type CodeKind } from './meaning';
import type { DataType, Option } from './types';

export interface FormatOptions {
  type?: DataType | null;
  enum?: Option[] | null;
  /** The field of the label of a related record (the default label of its resource). */
  labelKey?: string | null;
  /**
   * The value is already localized (`localized true`): a string shows as
   * given, a date-time in its own offset (`zone: "keep"`).
   */
  localized?: boolean;
  /** The unit of a `unit` (ash_localize): a CLDR unit, the value is in it (`"liter"`). */
  unit?: string | null;
  /** The top of the scale of a `rating`. */
  outOf?: number | null;
  /** The fewest digits after the decimal point of a number (`format(x, :number, min_fraction: 2)`): `7.50`. */
  minFraction?: number | null;
  /** The most digits after the decimal point of a number. */
  maxFraction?: number | null;
}

/** The formats of the values, in the locale and the zone of the page. */
export interface Presenter {
  /** The text of a value; `null` for no value. */
  present(value: unknown, opts?: FormatOptions): string | null;
  /** A date (`2026-11-12`), or the date of an instant in the zone. */
  date(value: string): string;
  /** A date and a time; an instant in the zone. */
  datetime(value: string): string;
  /** Today in the zone, as `YYYY-MM-DD`. */
  today(): string;
  /** The size of a file ("1.5 KB"). */
  size(bytes: number): string;
}

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

/** The presenter of the formats `f` and the messages `t`. */
export function createPresenter(f: Format, t: Translate): Presenter {
  const yesNo = (yes: boolean) => t(yes ? messageTexts.yes : messageTexts.no);
  const date = (value: string) => f.date(value) || value;
  const datetime = (value: string) => f.datetime(value) || value;

  const present = (value: unknown, opts: FormatOptions = {}): string | null => {
    if (value === null || value === undefined || value === '') return null;
    // The digits after the point: the column's (`min_fraction`, `max_fraction`), else `max` of the kind.
    const fraction = (max: number) => {
      const minFraction = opts.minFraction ?? undefined;
      const maxFraction = opts.maxFraction ?? Math.max(max, minFraction ?? 0);
      return minFraction === undefined ? { maxFraction } : { minFraction, maxFraction };
    };

    if (Array.isArray(value)) {
      const items = value.map((item) => present(item, { ...opts, type: null })).filter((v): v is string => v !== null);
      return items.length ? items.join(', ') : null;
    }

    if (isRecord(value)) return recordText(value, opts.labelKey ?? null);

    if (opts.localized) {
      return opts.type === 'datetime' ? f.datetime(String(value), { zone: 'keep' }) || String(value) : String(value);
    }

    if (opts.enum) {
      const option = opts.enum.find((o) => String(o.value) === String(value));
      if (option) return option.label;
    }

    switch (opts.type) {
      case 'boolean':
        return yesNo(value === true || value === 'true');
      case 'date':
        return date(String(value));
      case 'datetime':
      case 'naive_datetime':
        return datetime(String(value));
      case 'time':
        return f.time(String(value)) || String(value).slice(0, 5);
      case 'integer':
      case 'float':
      case 'decimal': {
        const n = Number(value);
        return Number.isNaN(n) ? String(value) : f.number(n, fraction(6));
      }
      case 'enum':
        return t(humanize(String(value)));
      // The meanings of ash_localize's types (`PyroManiac.Localize`).
      case 'percent':
        return f.number(String(value), { style: 'percent', ...fraction(2) }) || String(value);
      case 'unit': {
        const unit = opts.unit ?? '';
        const text = f.unit(String(value), { unit: unit as Parameters<Format['unit']>[1]['unit'], ...fraction(3) });
        // A CLDR unit that `Intl` does not know: the number and the unit's name.
        return text || `${f.number(String(value), fraction(3))} ${unit}`.trim();
      }
      case 'rating':
        return opts.outOf ? `${f.number(String(value), { maxFraction: 1 })} / ${f.number(opts.outOf)}` : f.number(String(value));
      case 'territory':
      case 'currency_code':
      case 'locale':
      case 'timezone':
        return codeName(opts.type as CodeKind, String(value), f.locale());
      default:
        if (typeof value === 'boolean') return yesNo(value);
        return String(value);
    }
  };

  return {
    present,
    date,
    datetime,
    today: () => f.localDay(new Date().toISOString()),
    size: (bytes) => f.bytes(bytes),
  };
}

/** The presenter of the page: `useFormat()` and the messages of the provider. */
export function usePresenter(): Presenter {
  const pyro = usePyro();
  return createPresenter(useFormat(), (msgid, values) => pyro.t(msgid, values));
}

/**
 * The text of a value for the template function `pm_text(value)`: its kind
 * and an enum's labels (flat, `["fermenting", "Fermenting", ...]`) come
 * from the compiler (`PyroManiac.Template.Ash.Functions`).
 */
export function presentText(presenter: Presenter, t: Translate, value: unknown, kind: string, labels: string[]): string {
  if (kind === 'record') return presenter.present(value, { labelKey: 'label' }) ?? '';
  const options: Option[] = [];
  if (kind === 'enum') for (let i = 0; i + 1 < labels.length; i += 2) options.push({ value: labels[i], label: t(labels[i + 1]) });
  // A unit or a rating has its unit or its scale in the labels (`["liter"]`).
  const unit = kind === 'unit' ? (labels[0] ?? null) : null;
  const outOf = kind === 'rating' && labels[0] ? Number(labels[0]) : null;
  return presenter.present(value, { type: kind as DataType, enum: kind === 'enum' ? options : null, unit, outOf }) ?? '';
}

/**
 * Makes `pm_text(value)` of the generated components (`functions.ts`, which
 * has no imports) present values with `presenter`: the page's locale, time
 * zone and messages. `PyroManiacProvider` sets it.
 */
export function setTextPresenter(present: ((value: unknown, kind: string, labels: string[]) => string) | null): void {
  (globalThis as { __pyroManiacText?: unknown }).__pyroManiacText = present ?? undefined;
}

/** The label of a record: its default label, else a name, a label, a title. */
export function recordText(record: Record<string, unknown>, labelKey: string | null = null): string {
  const key = labelKey;
  const candidates = [key, 'name', 'label', 'title', 'code', 'id'].filter((k): k is string => Boolean(k));
  for (const candidate of candidates) {
    const value = record[candidate];
    if (value !== null && value !== undefined && value !== '') return String(value);
  }
  return '';
}

/** A snake case name as text: `brew_date` is "Brew date". */
export function humanize(name: string): string {
  const text = name.replace(/_/g, ' ').trim();
  return text.charAt(0).toUpperCase() + text.slice(1);
}

/** A calendar date as a UTC Date. */
export function parseDate(value: string): Date | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(value);
  if (!match) return null;
  return new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
}

/** A UTC Date as `YYYY-MM-DD`. */
export function isoDate(date: Date): string {
  return date.toISOString().slice(0, 10);
}

/** The plural of a label in English: the noun of a list ("batches"). */
export function pluralize(word: string): string {
  if (/(s|x|z|ch|sh)$/i.test(word)) return `${word}es`;
  if (/[^aeiou]y$/i.test(word)) return `${word.slice(0, -1)}ies`;
  return `${word}s`;
}
