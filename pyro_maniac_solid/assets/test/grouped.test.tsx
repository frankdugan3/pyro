import { describe, expect, it, vi } from 'vitest';
import { createRoot, createSignal, flush } from 'solid-js';
import {
  createAggregate,
  createExport,
  importRows,
  isXlsx,
  matchColumns,
  parseCsv,
  pointHref,
  type AggregatePoint,
  type RunCalls,
} from '../src/grouped';
import { createTableValue } from '../src/list';
import type { Read } from '../src/read';

// The export's texts and its toast: no provider.
vi.mock('../src/context', async (original) => ({
  ...(await original<typeof import('../src/context')>()),
  usePyro: () => ({ m: (key: string) => key }),
}));

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

describe('parseCsv', () => {
  it('reads quotes, doubled quotes, CRLF and a BOM, and drops empty lines', () => {
    expect(parseCsv('﻿name,notes\r\n"Pale, malt","say ""hi"""\r\n\r\nHops,\n')).toEqual([
      ['name', 'notes'],
      ['Pale, malt', 'say "hi"'],
      ['Hops', ''],
    ]);
  });

  it('takes a semicolon when the header has more of them', () => {
    expect(parseCsv('name;stock_kg\nMalt;12,5')).toEqual([
      ['name', 'stock_kg'],
      ['Malt', '12,5'],
    ]);
  });
});

describe('matchColumns and importRows', () => {
  const inputs = [
    { name: 'name', label: 'Name', required: true },
    { name: 'stock_kg', label: 'Stock kg', required: false },
  ];

  it('matches a header by the name or the label, in any case', () => {
    expect(matchColumns(['NAME', 'Stock KG', 'stockKg', 'other'], inputs).map((i) => i?.name ?? null)).toEqual([
      'name',
      'stock_kg',
      'stock_kg',
      null,
    ]);
  });

  it('gives each row its inputs by server name, without blank values', () => {
    expect(importRows([['Name', 'Stock kg', 'x'], ['Malt', ' 12 ', 'y'], ['Hops', '', '']], inputs)).toEqual([
      { name: 'Malt', stock_kg: '12' },
      { name: 'Hops' },
    ]);
  });
});

describe('chart links and series of measures', () => {
  const spec = (withValues: unknown[]) =>
    JSON.stringify({
      href: JSON.stringify({ route: '/batches', params: {}, with: withValues, open: 'page' }),
      skip: [['', 'other'], ['']],
    });
  const pivot = spec([
    ['f', 'brewer_id', 'eq', { $: 0 }],
    ['f', 'stage', 'eq', { $: 1 }],
  ]);

  it('links a point to the filtered list, and a header to its own group', () => {
    expect(pointHref(pivot, 'b1', 'brewing')).toBe('/batches?f[brewer_id]=b1&f[stage]=brewing');
    expect(pointHref(pivot, 'b1', undefined, 0)).toBe('/batches?f[brewer_id]=b1');
    expect(pointHref(pivot, undefined, 'brewing', 1)).toBe('/batches?f[stage]=brewing');
    expect(pointHref(spec([['f', 'stage', 'eq', { $: 0 }]]), 'planned')).toBe('/batches?f[stage]=planned');
  });

  it('gives no link to none, Other, or a point that sets nothing', () => {
    expect(pointHref(pivot, '', 'brewing')).toBeUndefined();
    expect(pointHref(pivot, 'other', 'brewing')).toBeUndefined();
    expect(pointHref(pivot, 'b1', '')).toBeUndefined();
    expect(pointHref(spec([['f', 'stage', 'eq', { $: 1 }]]), 'w1', undefined, 0)).toBeUndefined();
    expect(pointHref(undefined, 'b1')).toBeUndefined();
  });

  it('fills series with links, and the series of several measures', async () => {
    const points: AggregatePoint[] = [
      { measure: 'value', row: 'planned', rowLabel: 'Planned', value: 2 },
      { measure: 'value', row: '', rowLabel: 'None', value: 1 },
      { measure: 'value', value: 3 },
      { measure: 'value_0', row: '2026-11-30', rowLabel: '2026-11-30', value: 4.1 },
      { measure: 'value_1', row: '2026-11-30', rowLabel: '2026-11-30', value: 4.4 },
      { measure: 'value_0', value: 4.1 },
    ];
    const run = vi.fn(async () => ({ success: true as const, data: { points } }));
    const [filter, setFilter] = createRoot(() => createSignal<unknown>(undefined));
    const aggregate = createRoot(() =>
      createAggregate({
        action: 'aggregateReadBatches',
        measures: () => [{ name: 'late', kind: 'count', filter: filter() ?? null }],
        calls: { run } as unknown as RunCalls,
      }),
    );
    await settle();

    const link = spec([['f', 'stage', 'eq', { $: 0 }]]);
    expect(aggregate.series('value', link)).toEqual([
      { id: 'planned', label: 'Planned', value: 2, href: '/batches?f[stage]=planned' },
      { id: '', label: 'None', value: 1 },
    ]);
    expect(aggregate.measureHeaders(['value_0', 'value_1'], ['Lowest', 'Highest'])).toEqual([
      { id: 'value_0', label: 'Lowest' },
      { id: 'value_1', label: 'Highest' },
    ]);
    expect(aggregate.measureCells(['value_0', 'value_1'])).toEqual([
      { row: '2026-11-30', column: 'value_0', value: 4.1 },
      { row: '2026-11-30', column: 'value_1', value: 4.4 },
    ]);

    // Measures that are a function ask again when they change (a facet's search).
    expect(run).toHaveBeenCalledTimes(1);
    setFilter({ late: { eq: true } });
    await settle();
    expect(run).toHaveBeenCalledTimes(2);
    expect(run.mock.calls[1]).toEqual([
      'aggregateReadBatches',
      expect.objectContaining({ input: { measures: [{ name: 'late', kind: 'count', filter: { late: { eq: true } } }] } }),
    ]);
  });
});

describe('createAggregate', () => {
  const points: AggregatePoint[] = [
    { measure: 'value', row: 'brewing', rowLabel: 'Brewing', value: 300 },
    { measure: 'value', row: 'done', rowLabel: 'Done', value: 200 },
    { measure: 'value', value: 500 },
    { measure: 'group_count', row: 'brewing', rowLabel: 'Brewing', value: 2 },
    { measure: 'group_count', row: 'done', rowLabel: 'Done', value: 1 },
    { measure: 'group_volume_l', row: 'brewing', rowLabel: 'Brewing', value: 300 },
  ];

  it('calls the aggregate action once and gives the totals, series and groups', async () => {
    const run = vi.fn(async () => ({ success: true as const, data: { points } }));
    const calls = { run } as unknown as RunCalls;

    const aggregate = createRoot(() =>
      createAggregate({
        action: 'aggregateReadBatches',
        measures: [{ name: 'value', kind: 'sum', field: 'volume_l', rows: 'stage' }],
        filter: () => ({ stage: { eq: 'brewing' } }),
        calls,
      }),
    );
    await settle();

    expect(run).toHaveBeenCalledTimes(1);
    expect(run.mock.calls[0]).toEqual([
      'aggregateReadBatches',
      expect.objectContaining({
        input: {
          measures: [{ name: 'value', kind: 'sum', field: 'volume_l', rows: 'stage' }],
          filter: { stage: { eq: 'brewing' } },
        },
      }),
    ]);
    expect(aggregate.value('value')).toBe(500);
    expect(aggregate.series('value')).toEqual([
      { id: 'brewing', label: 'Brewing', value: 300 },
      { id: 'done', label: 'Done', value: 200 },
    ]);
    const groups = aggregate.tableGroups({ rows: [{ group: 'brewing' }] });
    expect(groups.map((g) => [g.id, g.count])).toEqual([['brewing', 2]]);
    expect(groups[0].summaries?.map((s) => s.column)).toEqual(['volume_l']);
  });

  it('names the unit of a measure that sums a unit, and no other', () => {
    const run = vi.fn(async () => ({ success: true as const, data: { points } }));
    const aggregate = createRoot(() =>
      createAggregate({
        action: 'aggregateReadBatches',
        measures: [{ name: 'value', kind: 'sum', field: 'volume', rows: null }],
        formats: { value: { type: 'unit', unit: 'liter' }, share: { type: 'percent' } },
        calls: { run } as unknown as RunCalls,
      }),
    );

    expect(aggregate.unit('value')).toBe(new Intl.NumberFormat(navigator.language, { style: 'unit', unit: 'liter', unitDisplay: 'short' }).formatToParts(2).find((p) => p.type === 'unit')?.value);
    expect(aggregate.unit('share')).toBeUndefined();
    expect(aggregate.unit('count')).toBeUndefined();
  });
});

describe('isXlsx', () => {
  it('knows a workbook by its type or its name', () => {
    expect(isXlsx({ name: 'stock.XLSX', type: '' })).toBe(true);
    expect(isXlsx({ name: 'x', type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' })).toBe(true);
    expect(isXlsx({ name: 'stock.csv', type: 'text/csv' })).toBe(false);
  });
});

describe('createExport', () => {
  const readOf = () =>
    ({ input: () => undefined, filter: () => ({ stage: { eq: 'done' } }), sort: () => 'number', rows: [], count: 3 }) as unknown as Read<unknown>;

  it('sends the rows picked in the table, and downloads them at once', async () => {
    const run = vi.fn(async () => ({
      success: true as const,
      data: { filename: 'b.csv', contentType: 'text/csv', data: btoa('a'), queued: false },
    }));
    const createUrl = vi.fn(() => 'blob:x');
    URL.createObjectURL = createUrl;
    URL.revokeObjectURL = vi.fn();
    const read = readOf();

    const { table, exporter } = createRoot(() => {
      const table = createTableValue({ key: 'table', sort: {}, optional: [], select: true });
      table.follow(read as unknown as Read<{ id: string }>);
      const exporter = createExport({ action: 'exportReadBatches', format: 'csv', columns: [], read: () => read, calls: { run } as unknown as RunCalls });
      return { table, exporter };
    });
    table.on().toggle({ id: 'b-1' });
    flush();
    exporter.handler()();
    await settle();

    expect(run.mock.calls[0]).toEqual([
      'exportReadBatches',
      expect.objectContaining({ input: expect.objectContaining({ ids: ['b-1'], filter: { stage: { eq: 'done' } } }) }),
    ]);
    expect(createUrl).toHaveBeenCalledTimes(1);
  });

  it('a full export that runs as a job downloads nothing', async () => {
    const run = vi.fn(async () => ({
      success: true as const,
      data: { filename: null, contentType: null, data: null, queued: true },
    }));
    const createUrl = vi.fn(() => 'blob:x');
    URL.createObjectURL = createUrl;
    const read = readOf();

    const exporter = createRoot(() =>
      createExport({ action: 'exportReadBatches', format: 'xlsx', columns: [], read: () => read, calls: { run } as unknown as RunCalls }),
    );
    exporter.handler()();
    await settle();

    expect((run.mock.calls[0] as unknown[])[1]).not.toHaveProperty('input.ids');
    expect(createUrl).not.toHaveBeenCalled();
  });
});
