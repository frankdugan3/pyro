// The meanings of ash_localize's types (`PyroManiac.Localize`): the names
// of codes (a territory, a currency, a language, a time zone) and of units
// in the page's locale, the codes to choose from, and percentages as
// their input shows them (5.2 for 0.052).

/** A code type: its values are named by `Intl.DisplayNames` (a time zone by `Intl.DateTimeFormat`). */
export type CodeKind = 'territory' | 'currency_code' | 'locale' | 'timezone';

const displayTypes: Record<Exclude<CodeKind, 'timezone'>, Intl.DisplayNamesType> = {
  territory: 'region',
  currency_code: 'currency',
  locale: 'language',
};

const displays = new Map<string, Intl.DisplayNames>();

function displayNames(locale: string, type: Intl.DisplayNamesType): Intl.DisplayNames | null {
  const key = `${locale}:${type}`;
  let found = displays.get(key);
  if (!found) {
    try {
      found = new Intl.DisplayNames([locale], { type, fallback: 'none' });
    } catch {
      return null;
    }
    displays.set(key, found);
  }
  return found;
}

/** The name of a code in `locale` ("Deutschland" for `DE` in `de`); the code without one. */
export function codeName(kind: CodeKind, code: string, locale: string): string {
  if (kind === 'timezone') return zoneName(code, locale);
  try {
    return displayNames(locale, displayTypes[kind])?.of(code) ?? code;
  } catch {
    return code;
  }
}

function zoneName(zone: string, locale: string): string {
  try {
    const parts = new Intl.DateTimeFormat(locale, { timeZone: zone, timeZoneName: 'longGeneric' }).formatToParts(new Date());
    const name = parts.find((p) => p.type === 'timeZoneName')?.value;
    const city = zone.split('/').pop()?.replace(/_/g, ' ') ?? zone;
    return name ? `${city} (${name})` : city;
  } catch {
    return zone;
  }
}

const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';

// The codes that the browser names: the two-letter regions and languages,
// the currencies and the time zones of `Intl`.
function codes(kind: CodeKind): string[] {
  const supported = (Intl as { supportedValuesOf?: (key: string) => string[] }).supportedValuesOf;
  if (kind === 'currency_code') return supported?.('currency') ?? [];
  if (kind === 'timezone') return supported?.('timeZone') ?? [];
  const names = displayNames('en', displayTypes[kind]);
  const out: string[] = [];
  for (const a of letters) {
    for (const b of letters) {
      const code = kind === 'territory' ? a + b : (a + b).toLowerCase();
      try {
        if (names?.of(code) !== undefined) out.push(code);
      } catch {
        // Not a code.
      }
    }
  }
  return out;
}

const codeLists = new Map<CodeKind, string[]>();
const optionLists = new Map<string, { value: string; label: string }[]>();

/** The options of a code input in `locale`: each code by its name, sorted by the name. */
export function codeOptions(kind: CodeKind, locale: string): { value: string; label: string }[] {
  const key = `${kind}:${locale}`;
  let found = optionLists.get(key);
  if (!found) {
    let list = codeLists.get(kind);
    if (!list) {
      list = codes(kind);
      codeLists.set(kind, list);
    }
    const collator = new Intl.Collator(locale);
    found = list.map((code) => ({ value: code, label: codeName(kind, code, locale) })).sort((a, b) => collator.compare(a.label, b.label));
    optionLists.set(key, found);
  }
  return found;
}

/** The name of a unit in `locale`, as a number input shows it beside the value ("l", "%"). */
export function unitName(unit: string, locale: string): string {
  if (unit === 'percent') return '%';
  try {
    const parts = new Intl.NumberFormat(locale, { style: 'unit', unit, unitDisplay: 'short' }).formatToParts(2);
    return parts.find((p) => p.type === 'unit')?.value ?? unit;
  } catch {
    return unit;
  }
}

/**
 * Moves the decimal point of a decimal string by `places` (2: 0.052 is
 * 5.2; -2: 5.2 is 0.052), exactly, without floating point. A value that is
 * not a decimal is returned as it is.
 */
export function shiftDecimal(value: string, places: number): string {
  const match = /^\s*([+-]?)(\d*)(?:\.(\d*))?\s*$/.exec(value);
  if (!match || (match[2] === '' && (match[3] ?? '') === '')) return value;
  const sign = match[1] === '-' ? '-' : '';
  const int = match[2] ?? '';
  const frac = match[3] ?? '';
  let digits = int + frac;
  let point = int.length + places;
  if (point < 0) {
    digits = '0'.repeat(-point) + digits;
    point = 0;
  }
  if (point > digits.length) digits += '0'.repeat(point - digits.length);
  const whole = digits.slice(0, point).replace(/^0+(?=\d)/, '') || '0';
  const rest = digits.slice(point).replace(/0+$/, '');
  return `${sign}${whole}${rest ? `.${rest}` : ''}`;
}
