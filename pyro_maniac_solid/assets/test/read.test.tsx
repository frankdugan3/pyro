import { describe, expect, it, vi } from 'vitest';
import { createRoot, createSignal, flush, For, Show } from 'solid-js';
import { render, screen } from './support/render';
import {
  allOf,
  anyOf,
  createFamily,
  createGet,
  createRead,
  pageOf,
  pyroManiacHref,
  recordOf,
  rowsOf,
  sortInput,
  type ReadCalls,
} from '../src/read';
import type { ReadArgs } from '../src/rpc';

type Row = { id: string; name: string };

// A stand-in for the RPC: records each call, answers with `rows`.
function fakeCalls(rows: Row[] | (() => Row[]), extra: { count?: number; fail?: string } = {}) {
  const calls: { name: string | null; args: ReadArgs }[] = [];
  const api: ReadCalls = {
    read: vi.fn(async (name: string | null, args: ReadArgs) => {
      calls.push({ name, args });
      if (extra.fail) return { success: false as const, errors: [{ type: 'x', message: extra.fail, fields: [], path: [] }] };
      const results = typeof rows === 'function' ? rows() : rows;
      return {
        success: true as const,
        data: { results, count: extra.count ?? results.length, hasMore: false, nextPage: null, previousPage: null },
      };
    }) as ReadCalls['read'],
  };
  return { api, calls };
}

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

describe('createRead', () => {
  it('reads with its fields, filter, sort and page, and gives the rows and the count', async () => {
    const { api, calls } = fakeCalls([{ id: '1', name: 'B-1' }], { count: 12 });
    const read = createRoot(() =>
      createRead<Row>({
        action: 'listBatches',
        fields: ['id', 'name'],
        filter: () => allOf([{ stage: { notEq: 'dumped' } }]),
        sort: () => sortInput(['-batchNumber', 'name']),
        page: () => pageOf({ page: 2, size: 25 }, true),
        input: () => ({ recipeId: 'r1' }),
        calls: api,
      }),
    );
    flush();
    expect(read.loading).toBe(true);
    await settle();
    expect(calls).toEqual([
      {
        name: 'listBatches',
        args: {
          fields: ['id', 'name'],
          input: { recipeId: 'r1' },
          filter: { stage: { notEq: 'dumped' } },
          sort: ['-batchNumber', 'name'],
          page: { limit: 25, offset: 25, count: true },
        },
      },
    ]);
    expect(read.rows).toEqual([{ id: '1', name: 'B-1' }]);
    expect(read.count).toBe(12);
    expect(read.loading).toBe(false);
    expect(read.error).toBeUndefined();
  });

  it('reads again when a reactive input changes, and not for the same value', async () => {
    const { api, calls } = fakeCalls([]);
    const [stage, setStage] = createSignal('planned');
    createRoot(() =>
      createRead({ action: 'listBatches', fields: ['id'], filter: () => ({ stage: { eq: stage() } }), calls: api }),
    );
    await settle();
    setStage('brewing');
    await settle();
    setStage('brewing');
    await settle();
    expect(calls.map((c) => c.args.filter)).toEqual([{ stage: { eq: 'planned' } }, { stage: { eq: 'brewing' } }]);
  });

  it('waits while it is not enabled', async () => {
    const { api, calls } = fakeCalls([]);
    const [id, setId] = createSignal<string | undefined>(undefined);
    createRoot(() =>
      createRead({
        action: 'listTests',
        fields: ['id'],
        filter: () => ({ batchId: { eq: id() } }),
        enabled: () => id() !== undefined,
        calls: api,
      }),
    );
    await settle();
    expect(calls).toEqual([]);
    setId('b1');
    await settle();
    expect(calls.map((c) => c.args.filter)).toEqual([{ batchId: { eq: 'b1' } }]);
  });

  it('gives the error of a failed read', async () => {
    const { api } = fakeCalls([], { fail: 'forbidden' });
    const read = createRoot(() => createRead({ action: 'listBatches', fields: ['id'], calls: api }));
    await settle();
    expect(read.error).toBe('forbidden');
    expect(read.rows).toEqual([]);
  });

  it('asks the server for the first records with a page, and loads more with `pageSize`', async () => {
    const rows = [1, 2].map((i) => ({ id: String(i), name: `B-${i}` }));
    const { api, calls } = fakeCalls(rows);
    const limited = createRoot(() =>
      createRead<Row>({ action: 'list', fields: ['id'], page: () => ({ limit: 2 }), calls: api }),
    );
    const more = createRoot(() => createRead<Row>({ action: 'list', fields: ['id'], pageSize: 25, count: true, calls: api }));
    await settle();
    expect(limited.rows.map((r) => r.id)).toEqual(['1', '2']);
    more.loadMore();
    await settle();
    expect(calls.map((c) => c.args.page)).toEqual([{ limit: 2 }, { limit: 25, count: true }, { limit: 50, count: true }]);
  });

  it('gives each record the `label` of its `labels`, nested records too', async () => {
    const { api } = fakeCalls([
      { id: '1', name: 'B-1', recipe: { id: 'r', title: 'Pale' }, tests: [{ id: 't', summary: null }] } as unknown as Row,
    ]);
    const read = createRoot(() =>
      createRead<Record<string, any>>({
        action: 'list',
        fields: ['id'],
        labels: { $: 'name', recipe: { $: 'title' }, tests: { $: 'summary' } },
        calls: api,
      }),
    );
    await settle();
    expect(read.rows[0].label).toBe('B-1');
    expect(read.rows[0].recipe.label).toBe('Pale');
    expect(read.rows[0].tests[0].label).toBe('');
  });

  it('renders its rows through `rowsOf` in a `<For>`', async () => {
    let rows: Row[] = [{ id: '1', name: 'B-1' }];
    const { api } = fakeCalls(() => rows);
    let refetch = () => {};
    render(() => {
      const read = createRead<Row>({ action: 'list', fields: ['id', 'name'], calls: api });
      refetch = read.refetch;
      const list = rowsOf(read);
      return (
        <ul>
          <For each={list}>{(row) => <li>{row.name}</li>}</For>
        </ul>
      );
    });
    await settle();
    expect(screen.getAllByRole('listitem').map((li) => li.textContent)).toEqual(['B-1']);
    rows = [...rows, { id: '2', name: 'B-2' }];
    refetch();
    await settle();
    expect(screen.getAllByRole('listitem').map((li) => li.textContent)).toEqual(['B-1', 'B-2']);
  });
});

describe('createGet', () => {
  it('gives the first record, and `recordOf` reads its fields', async () => {
    const { api, calls } = fakeCalls([{ id: 'b1', name: 'B-1' }]);
    const view = render(() => {
      const get = createGet<Row>({
        action: 'listBatches',
        fields: ['id', 'name'],
        filter: () => allOf([{ id: { eq: 'b1' } }]),
        page: () => ({ limit: 1 }),
        calls: api,
      });
      const batch = recordOf(get);
      return (
        <Show when={get.found} fallback={<p>loading</p>}>
          <p>{batch.name}</p>
        </Show>
      );
    });
    expect(view.getByText('loading')).toBeInTheDocument();
    await settle();
    expect(view.getByText('B-1')).toBeInTheDocument();
    expect(calls[0].args.filter).toEqual({ id: { eq: 'b1' } });
  });
});

describe('the helpers of the generated code', () => {
  it('joins filters', () => {
    expect(allOf([undefined, null])).toBeUndefined();
    expect(allOf([{ a: 1 }, undefined])).toEqual({ a: 1 });
    expect(allOf([{ a: 1 }, { b: 2 }])).toEqual({ and: [{ a: 1 }, { b: 2 }] });
    expect(anyOf([{ a: 1 }, { b: 2 }])).toEqual({ or: [{ a: 1 }, { b: 2 }] });
    expect(anyOf([{ a: 1 }, undefined])).toBeUndefined();
  });

  it('joins sorts', () => {
    expect(sortInput([undefined, '', '-a', ['b', '++c']])).toBe('-a,b,++c');
    expect(sortInput([null])).toBeUndefined();
  });

  it('makes a page', () => {
    expect(pageOf({ page: 3, size: 10 })).toEqual({ limit: 10, offset: 20 });
    expect(pageOf({ limit: 5, offset: 0 }, true)).toEqual({ limit: 5, count: true });
    expect(pageOf(undefined)).toBeUndefined();
  });

  it('makes the URL of a link', () => {
    const spec = JSON.stringify({
      route: '/batches/:id',
      params: { id: { $: 0 } },
      with: [
        ['f', 'stage', 'eq', { $: 1 }],
        ['f', 'recipe_id', 'in', ['r 1', { $: 2 }, { $: 3 }]],
        ['f', 'brewer_id', 'eq', { $: 3 }],
      ],
      open: 'page',
    });
    // The FilterBar's flat form: one key per field, `[]` for each value of
    // a list; a missing value is left out.
    expect(pyroManiacHref(spec, 'a b', 'planned', 'r2', undefined)).toBe(
      '/batches/a%20b?f[stage]=planned&f[recipe_id][]=r%201&f[recipe_id][]=r2',
    );
    const modal = JSON.stringify({ route: '/batches/:id', params: { id: 'x' }, with: [], open: 'modal' });
    window.history.replaceState(null, '', '/today?tab=a');
    expect(pyroManiacHref(modal)).toBe(`/today?${new URLSearchParams({ tab: 'a', layer: '/batches/x~modal' })}`);
  });
});

describe('createFamily', () => {
  it('makes one read for each item, keyed by its id, that follows the item’s newer record', async () => {
    const { api, calls } = fakeCalls([{ id: 't1', name: 'T-1' }]);
    const family = createRoot(() =>
      createFamily((b: any) =>
        createRead<Row>({
          action: 'listTests',
          fields: ['id', 'name'],
          filter: () => allOf([{ batchId: { eq: b.id } }, { stage: { eq: b.stage } }]),
          calls: api,
        }),
      ),
    );

    const first = family.at({ id: 'b1', stage: 'brewing' });
    const second = family.at({ id: 'b2', stage: 'planned' });
    expect(family.at({ id: 'b1', stage: 'brewing' })).toBe(first);
    expect(second).not.toBe(first);
    await settle();
    expect(calls.map((c) => c.args.filter)).toEqual([
      allOf([{ batchId: { eq: 'b1' } }, { stage: { eq: 'brewing' } }]),
      allOf([{ batchId: { eq: 'b2' } }, { stage: { eq: 'planned' } }]),
    ]);
    expect(first.rows).toEqual([{ id: 't1', name: 'T-1' }]);

    // A newer copy of b1's record: the same read, which reads again.
    expect(family.at({ id: 'b1', stage: 'complete' })).toBe(first);
    await settle();
    expect(calls.at(-1)?.args.filter).toEqual(allOf([{ batchId: { eq: 'b1' } }, { stage: { eq: 'complete' } }]));
  });

  it('keys a plain value by itself', () => {
    const made: unknown[] = [];
    const family = createFamily((n: any) => {
      made.push(n);
      return { n };
    });
    expect(family.at(3)).toBe(family.at(3));
    expect(family.at('3')).not.toBe(family.at(3));
    expect(made).toEqual([3, '3']);
  });
});
