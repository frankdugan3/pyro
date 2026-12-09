import { createRoot, flush } from 'solid-js';
import { describe, expect, it } from 'vitest';
import { addDays, createDays, createGroups, dayStart, itemsOf, rangeFilter, zoneDay } from '../src/views';
import type { RangeOptions } from '../src/read';

const range: RangeOptions = {
  start: 'brewDate',
  end: 'packageDate',
  window: false,
  item: { start: 'start', end: 'end', title: 'title', allDay: 'allDay' },
};

describe('views', () => {
  it('adds days across a month', () => {
    expect(addDays('2026-01-30', 3)).toBe('2026-02-02');
    expect(addDays('2026-03-01', -1)).toBe('2026-02-28');
  });

  it("today is the page's day, in its time zone", () => {
    // 00:30 in Berlin is still the day before in New York.
    const instant = new Date('2026-12-08T23:30:00Z');
    expect(zoneDay(instant, 'Europe/Berlin')).toBe('2026-12-09');
    expect(zoneDay(instant, 'America/New_York')).toBe('2026-12-08');
  });

  it('one field: the rows of the days', () => {
    expect(rangeFilter({ start: '2026-01-01', end: '2026-01-31' }, { start: 'dueOn', end: null })).toEqual({
      and: [{ dueOn: { greaterThanOrEqual: '2026-01-01' } }, { dueOn: { lessThanOrEqual: '2026-01-31' } }],
    });
  });

  it('a start and an end: the rows that overlap the days, or start in them without an end', () => {
    expect(rangeFilter({ start: '2026-01-01', end: '2026-01-31' }, range)).toEqual({
      and: [
        { brewDate: { lessThanOrEqual: '2026-01-31' } },
        {
          or: [
            { packageDate: { greaterThanOrEqual: '2026-01-01' } },
            { and: [{ packageDate: { isNil: true } }, { brewDate: { greaterThanOrEqual: '2026-01-01' } }] },
          ],
        },
      ],
    });
  });

  it('a date-time field: from the first day to before the day after the last, in the zone', () => {
    const days = { start: '2026-12-28', end: '2027-01-03' };
    expect(rangeFilter(days, { start: 'startsAt', end: null, datetimes: ['startsAt'] }, 'UTC')).toEqual({
      and: [{ startsAt: { greaterThanOrEqual: '2026-12-28T00:00:00+00:00' } }, { startsAt: { lessThan: '2027-01-04T00:00:00+00:00' } }],
    });
    expect(rangeFilter(days, { start: 'startsAt', end: null, datetimes: ['startsAt'] }, 'Europe/Berlin')).toEqual({
      and: [{ startsAt: { greaterThanOrEqual: '2026-12-28T00:00:00+01:00' } }, { startsAt: { lessThan: '2027-01-04T00:00:00+01:00' } }],
    });
  });

  it('a start and an end that are date-times, in a zone west of UTC', () => {
    expect(
      rangeFilter({ start: '2026-07-01', end: '2026-07-31' }, { start: 'startsAt', end: 'endsAt', datetimes: ['startsAt', 'endsAt'] }, 'America/New_York'),
    ).toEqual({
      and: [
        { startsAt: { lessThan: '2026-08-01T00:00:00-04:00' } },
        {
          or: [
            { endsAt: { greaterThanOrEqual: '2026-07-01T00:00:00-04:00' } },
            { and: [{ endsAt: { isNil: true } }, { startsAt: { greaterThanOrEqual: '2026-07-01T00:00:00-04:00' } }] },
          ],
        },
      ],
    });
  });

  it("a day's start across a change of the offset, and where midnight is skipped", () => {
    expect(dayStart('2026-03-29', 'Europe/Berlin')).toBe('2026-03-29T00:00:00+01:00');
    expect(dayStart('2026-03-30', 'Europe/Berlin')).toBe('2026-03-30T00:00:00+02:00');
    expect(dayStart('2026-03-31', 'Asia/Kolkata')).toBe('2026-03-31T00:00:00+05:30');
    // Santiago skips from 00:00 to 01:00 on the first Sunday of September.
    expect(dayStart('2026-09-06', 'America/Santiago')).toBe('2026-09-06T01:00:00-03:00');
    expect(dayStart('2026-01-01', 'Not/AZone')).toBe('2026-01-01T00:00:00+00:00');
  });

  it('the items: their days and title, without the rows that have no start', () => {
    const rows = [
      { id: '1', label: 'B-1', brewDate: '2026-01-02', packageDate: '2026-01-20' },
      { id: '2', label: 'B-2', brewDate: '2026-01-05', packageDate: null },
      { id: '3', label: 'B-3', brewDate: null, packageDate: null },
    ];

    expect(itemsOf(rows, range).map(({ id, start, end, title, allDay }) => ({ id, start, end, title, allDay }))).toEqual([
      { id: '1', start: '2026-01-02', end: '2026-01-20', title: 'B-1', allDay: true },
      { id: '2', start: '2026-01-05', end: undefined, title: 'B-2', allDay: true },
    ]);
  });

  it('the days: a window around today, the period and the day of the component', () => {
    const { days, dispose } = createRoot((dispose) => ({
      days: createDays({ ...range, window: true, period: 'week', date: 'date' }, () => '2026-03-10'),
      dispose,
    }));
    expect(days.wanted()).toEqual({ start: '2026-02-10', end: '2026-05-05' });
    expect(days.view('period')).toBe('week');
    expect(days.view('zoom')).toBe('week');
    expect(days.view('date')).toBe('2026-03-10');

    days.setView('zoom', 'month');
    flush();
    expect(days.view('period')).toBe('month');

    const before = days.wanted();
    days.setWanted({ start: '2026-02-10', end: '2026-05-05' });
    flush();
    expect(days.wanted()).toBe(before);
    dispose();
  });

  it('a day of another name: the prop that the range declaration names', () => {
    const { days, dispose } = createRoot((dispose) => ({ days: createDays({ ...range, date: 'day' }, () => '2026-03-10'), dispose }));
    expect(days.view('day')).toBe('2026-03-10');
    expect(days.view('date')).toBeUndefined();
    dispose();
  });

  it('the groups: an enum in order, or the related records in the order they come', () => {
    const rows = [
      { id: '1', brewDate: '2026-01-02', stage: 'brewing', brewerId: 'b', brewer: { label: 'Bo' } },
      { id: '2', brewDate: '2026-01-03', stage: 'planned', brewerId: 'a', brewer: { label: 'Al' } },
      { id: '3', brewDate: '2026-01-04', stage: 'planned', brewerId: null, brewer: null },
      { id: '4', brewDate: '2026-01-05', stage: 'planned', brewerId: 'b', brewer: { label: 'Bo' } },
    ];
    const values = [
      { id: 'planned', label: 'Planned' },
      { id: 'brewing', label: 'Brewing' },
    ];
    const byStage = { field: 'stage', dynamic: false, relationship: null, values };
    const byBrewer = { field: 'brewerId', dynamic: true, relationship: 'brewer', values: [] };

    expect(itemsOf(rows, range, byStage).map((i) => i.group)).toEqual(['brewing', 'planned', 'planned', 'planned']);
    expect(itemsOf(rows, range, byBrewer).map((i) => i.group)).toEqual(['b', 'a', '', 'b']);

    const { stages, brewers, dispose } = createRoot((dispose) => ({
      stages: createGroups(byStage),
      brewers: createGroups(byBrewer),
      dispose,
    }));
    expect(stages.groups(rows)).toEqual(values);
    expect(brewers.groups(rows)).toEqual([
      { id: 'b', label: 'Bo' },
      { id: 'a', label: 'Al' },
    ]);
    brewers.toggle('b');
    flush();
    expect(brewers.collapsed()).toEqual(['b']);
    brewers.toggle('b');
    flush();
    expect(brewers.collapsed()).toEqual([]);
    dispose();
  });
});
