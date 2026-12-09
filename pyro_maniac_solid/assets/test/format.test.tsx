// The presentation of a value (`createPresenter`) through the formats of the
// Pyro library, and the messages of the domain `pyro_maniac`.
import { describe, expect, it } from 'vitest';
import { LocaleProvider, useFormat } from '@pyro/solid';
import { render } from './support/render';
import { createPresenter, presentText, type Presenter } from '../src/format';
import { createTranslate, fill } from '../src/messages';
import { codeOptions, shiftDecimal, unitName } from '../src/meaning';

function presenterIn(locale: string, timeZone: string, catalog?: Record<string, Record<string, string>>): Presenter {
  let presenter: Presenter | undefined;
  const Probe = () => {
    presenter = createPresenter(useFormat(), createTranslate(catalog));
    return null;
  };
  render(() => <Probe />, {
    wrapper: (props: { children?: unknown }) => (
      <LocaleProvider locale={locale} timeZone={timeZone}>
        {props.children as never}
      </LocaleProvider>
    ),
  });
  return presenter!;
}

describe('the presentation of a value', () => {
  it('gives the text of `pm_text(value)` by the kind that the compiler gives', () => {
    const p = presenterIn('en', 'Etc/UTC');
    const t = fill;
    expect(presentText(p, t, 'fermenting', 'enum', ['fermenting', 'In the tank'])).toBe('In the tank');
    expect(presentText(p, t, 'dry_hopping', 'enum', [])).toBe('Dry hopping');
    expect(presentText(p, t, '2026-11-12', 'date', [])).toBe('Nov 12, 2026');
    expect(presentText(p, t, false, 'boolean', [])).toBe('No');
    expect(presentText(p, t, { id: '1', label: 'B-1' }, 'record', [])).toBe('B-1');
    expect(presentText(p, t, undefined, 'string', [])).toBe('');
  });

  it('formats enums, booleans, dates, numbers, records, and lists', () => {
    const p = presenterIn('en', 'Etc/UTC');
    expect(p.present('ipa', { enum: [{ value: 'ipa', label: 'IPA' }] })).toBe('IPA');
    expect(p.present(true, { type: 'boolean' })).toBe('Yes');
    expect(p.present('2026-11-12', { type: 'date' })).toBe('Nov 12, 2026');
    expect(p.present('1234.5', { type: 'decimal' })).toBe('1,234.5');
    expect(p.present({ id: '1', name: 'Hazy' }, {})).toBe('Hazy');
    expect(p.present(null)).toBe(null);
    expect(p.present([{ name: 'a' }, { name: 'b' }])).toBe('a, b');
    expect(p.size(1536)).toBe('1.5 KB');
  });

  // A column's number options (`min_fraction`, `max_fraction`): 7.5 hours is `7.50`.
  it('formats a number with the digits after the point that the column gives', () => {
    const p = presenterIn('en', 'Etc/UTC');
    expect(p.present('7.5', { type: 'decimal', minFraction: 2, maxFraction: 2 })).toBe('7.50');
    expect(p.present('7.256', { type: 'decimal', minFraction: 2, maxFraction: 2 })).toBe('7.26');
    expect(p.present('7', { type: 'decimal', minFraction: 2 })).toBe('7.00');
    expect(p.present('7.123456789', { type: 'decimal', minFraction: 2 })).toBe('7.123457');
  });

  it('formats in the locale and the time zone of the LocaleProvider', () => {
    const p = presenterIn('de', 'Europe/Berlin');
    expect(p.present('2026-11-12', { type: 'date' })).toBe('12.11.2026');
    expect(p.present('1234.5', { type: 'decimal' })).toBe('1.234,5');
    expect(p.present('2026-11-12T23:30:00Z', { type: 'datetime' })).toBe('13.11.2026, 00:30');
    expect(p.size(1536)).toBe('1,5 KB');
  });

  it('shows a localized value as given, a date-time in its own offset', () => {
    const p = presenterIn('de', 'America/New_York');
    expect(p.present('vor 3 Tagen', { type: 'string', localized: true })).toBe('vor 3 Tagen');
    expect(p.present('2026-11-12T23:30:00+01:00', { type: 'datetime', localized: true })).toBe('12.11.2026, 23:30');
    expect(p.present('2026-11-12T23:30:00+01:00', { type: 'datetime' })).toBe('12.11.2026, 17:30');
  });

  it('translates Yes, No and enum names through the catalog', () => {
    const p = presenterIn('de', 'Etc/UTC', { '': { Yes: 'Ja', 'Head brewer': 'Braumeister' } });
    expect(p.present(true, { type: 'boolean' })).toBe('Ja');
    expect(p.present(false, { type: 'boolean' })).toBe('No');
    expect(p.present('head_brewer', { type: 'enum' })).toBe('Braumeister');
  });
});

describe('the messages', () => {
  it('fills the variables of a message', () => {
    expect(fill('Back to %{title}', { title: 'Batches' })).toBe('Back to Batches');
    expect(createTranslate({ '': { 'Back to %{title}': 'Zurück zu %{title}' } })('Back to %{title}', { title: 'Sude' })).toBe('Zurück zu Sude');
  });
});

describe('the meanings of ash_localize', () => {
  const plain = (text: string) => text.replace(/[\u00a0\u202f]/g, ' ');

  it('formats percentages, units, ratings and codes in the locale', () => {
    const p = presenterIn('de', 'Europe/Berlin');
    expect(plain(p.present('0.052', { type: 'percent' })!)).toBe('5,2 %');
    expect(p.present('1200', { type: 'unit', unit: 'liter' })).toBe('1.200 l');
    expect(p.present('7', { type: 'unit', unit: 'cubic-furlong' })).toBe('7 cubic-furlong');
    expect(p.present('4.5', { type: 'rating', outOf: 5 })).toBe('4,5 / 5');
    expect(p.present('DE', { type: 'territory' })).toBe('Deutschland');
    expect(p.present('EUR', { type: 'currency_code' })).toBe('Euro');
    expect(p.present('fr', { type: 'locale' })).toBe('Französisch');
  });

  it('gives `pm_text(value)` a unit from its labels', () => {
    const p = presenterIn('en', 'Etc/UTC');
    expect(presentText(p, fill, '1200', 'unit', ['liter'])).toBe('1,200 L');
    expect(presentText(p, fill, '0.25', 'percent', [])).toBe('25%');
  });
});

describe('the inputs of ash_localize', () => {
  it('moves the decimal point exactly', () => {
    expect(shiftDecimal('0.052', 2)).toBe('5.2');
    expect(shiftDecimal('5.2', -2)).toBe('0.052');
    expect(shiftDecimal('-1', -2)).toBe('-0.01');
    expect(shiftDecimal('12', 2)).toBe('1200');
    expect(shiftDecimal('abc', 2)).toBe('abc');
  });

  it('names units and lists codes by their names', () => {
    expect(unitName('liter', 'de')).toBe('l');
    expect(unitName('percent', 'de')).toBe('%');
    const regions = codeOptions('territory', 'de');
    expect(regions.find((o) => o.value === 'DE')?.label).toBe('Deutschland');
    expect(regions.length).toBeGreaterThan(200);
  });
});
