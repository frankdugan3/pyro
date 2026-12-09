import { describe, expect, it, vi } from 'vitest';
import { createRoot, createSignal, flush } from 'solid-js';
import type { RouterAdapter } from '../src/context';
import {
  createFilterValue,
  createPageValue,
  createTableValue,
  decodeFilter,
  encodeFilter,
  followRead,
  movedColumnOrder,
  orderedColumns,
  paramsOf,
} from '../src/list';
import { createRead, pageOf, withoutNulls, type ReadCalls } from '../src/read';
import type { ReadArgs } from '../src/rpc';

// A router of a signal: `navigate` sets the location, as the app's router does.
function fakeRouter(search = '') {
  const [location, setLocation] = createSignal({ pathname: '/batches', search });
  const navigate = vi.fn((href: string) => {
    const at = href.indexOf('?');
    setLocation({ pathname: at < 0 ? href : href.slice(0, at), search: at < 0 ? '' : href.slice(at) });
  });
  const router: RouterAdapter = { location, navigate };
  return { router, navigate, setLocation };
}

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

const query = (router: RouterAdapter) => decodeURIComponent(router.location().search.replace(/\+/g, " "));

const fields = {
  stage: { client: 'stage', kind: 'enum' },
  volume_l: { client: 'volumeL', kind: 'number' },
  batch_id: { client: 'batchId', kind: 'id' },
};

const searches = {
  by_number: (input: string) => ({ batchNumber: { contains: input } }),
  late: () => ({ isLate: { eq: true } }),
};

describe('the flat form of a filter', () => {
  it('reads conditions and searches from the URL, and writes them back', () => {
    const params = paramsOf(
      '?f[stage][]=brewing&f[stage][]=fermenting&f[volume_l][greater_than]=10&f[batch_id]=b1&f[q][by_number]=B-1&f[q][late]=&f[nope]=x&f[q][nope]=y&g[stage]=planned',
      'f',
    );
    const value = decodeFilter(params, 'f', fields, searches);

    expect(value.conditions).toEqual([
      { id: 'stage:in', kind: 'condition', field: 'stage', operator: 'in', values: ['brewing', 'fermenting'] },
      { id: 'volume_l:greater_than', kind: 'condition', field: 'volume_l', operator: 'greater_than', value: '10', values: [] },
      { id: 'batch_id:eq', kind: 'condition', field: 'batch_id', operator: 'eq', value: 'b1', values: [] },
    ]);
    expect(value.searches).toEqual([{ id: 'by_number', query: 'B-1' }, { id: 'late' }]);
    expect(encodeFilter(value, 'f')).toEqual([
      ['f[stage][]', 'brewing'],
      ['f[stage][]', 'fermenting'],
      ['f[volume_l][greater_than]', '10'],
      ['f[batch_id]', 'b1'],
      ['f[q][by_number]', 'B-1'],
      ['f[q][late]', ''],
    ]);
  });
});

describe('createFilterValue', () => {
  it('gives the filter of the reads, and keeps a change in the URL', async () => {
    const { router, navigate } = fakeRouter('?f[stage]=planned&pager=3');
    const f = createRoot(() => createFilterValue({ key: 'f', fields, searches, router }));

    expect(f.filter()).toEqual({ stage: { eq: 'planned' } });

    f.on().change({ value: { conditions: f.value().conditions, searches: [{ id: 'by_number', query: ' B-1 ' }, { id: 'late' }] } });
    await settle();

    expect(f.filter()).toEqual({
      and: [{ stage: { eq: 'planned' } }, { batchNumber: { contains: 'B-1' } }, { isLate: { eq: true } }],
    });
    expect(navigate).toHaveBeenCalledTimes(1);
    expect(query(router)).toBe('?pager=3&f[stage]=planned&f[q][by_number]= B-1 &f[q][late]=');

    // A search box without text does not filter.
    f.set({ conditions: [], searches: [{ id: 'by_number', query: '' }] });
    flush();
    expect(f.filter()).toBeUndefined();
  });

  it('follows the URL (Back, a link)', async () => {
    const { router, setLocation } = fakeRouter('');
    const f = createRoot(() => createFilterValue({ key: 'f', fields, searches, router }));
    expect(f.filter()).toBeUndefined();

    setLocation({ pathname: '/batches', search: '?f[volume_l][greater_than_or_equal]=20' });
    await settle();
    expect(f.filter()).toEqual({ volumeL: { greaterThanOrEqual: 20 } });
  });

  it('removes a chip with its group, and joins groups by their mode', () => {
    const { router } = fakeRouter('');
    const f = createRoot(() => createFilterValue({ key: 'f', fields, searches, router }));
    f.set({
      conditions: [
        { id: 'g', kind: 'group', mode: 'any', values: [] },
        { id: 'a', parent: 'g', kind: 'condition', field: 'stage', operator: 'eq', value: 'planned', values: [] },
        { id: 'b', parent: 'g', kind: 'condition', field: 'volume_l', operator: 'less_than', value: '5', values: [] },
      ],
      searches: [],
    });
    flush();
    expect(f.filter()).toEqual({ or: [{ stage: { eq: 'planned' } }, { volumeL: { lessThan: 5 } }] });

    f.on().chipRemove({ id: 'g' });
    flush();
    expect(f.value()).toEqual({ conditions: [], searches: [] });
  });

  it('saves and applies presets in the browser', () => {
    localStorage.clear();
    const { router } = fakeRouter('?f[q][late]=');
    const f = createRoot(() =>
      createFilterValue({ key: 'f', fields, searches, router, presets: 'client', store: 'Brewery.BatchesPage:f' }),
    );
    f.presets.save('Late ones');
    f.set({ conditions: [], searches: [] });
    flush();
    expect(JSON.parse(localStorage.getItem('pyro_maniac:Brewery.BatchesPage:f:presets')!)).toEqual([
      { name: 'Late ones', value: { conditions: [], searches: [{ id: 'late' }] } },
    ]);

    f.presets.apply('Late ones');
    flush();
    expect(f.filter()).toEqual({ isLate: { eq: true } });
    f.presets.remove('Late ones');
    flush();
    expect(f.presets.list()).toEqual([]);
  });

  it('gives a PresetMenu its presets, the active one, and its events', () => {
    localStorage.clear();
    const { router } = fakeRouter('?f[q][late]=');
    const f = createRoot(() =>
      createFilterValue({ key: 'f', fields, searches, router, presets: 'client', store: 'Brewery.BatchesPage:menu' }),
    );
    const on = f.presets.on();
    expect(f.presets.canShare()).toBe(false);

    on.save({ name: 'Late', interactive: true, shared: true });
    flush();
    expect(f.presets.items()).toEqual([{ id: 'Late', name: 'Late', shared: false, canChange: true }]);
    expect(f.presets.active()).toBe('Late');
    expect(f.presets.changed()).toBe(false);

    f.set({ conditions: [], searches: [] });
    flush();
    expect(f.presets.changed()).toBe(true);

    on.apply({ id: 'Late' });
    flush();
    expect(f.filter()).toEqual({ isLate: { eq: true } });
    expect(f.presets.changed()).toBe(false);

    on.rename({ id: 'Late', name: 'Overdue' });
    flush();
    expect(f.presets.active()).toBe('Overdue');

    on.delete({ id: 'Overdue' });
    flush();
    expect(f.presets.items()).toEqual([]);
    expect(f.presets.active()).toBeUndefined();
  });
});

describe('the conditions of a filter (chips and the editor)', () => {
  const editorFields = {
    stage: {
      client: 'stage',
      kind: 'enum',
      label: 'Stage',
      type: 'enum',
      options: [
        { value: 'planned', label: 'Planned' },
        { value: 'fermenting', label: 'Fermenting' },
      ],
      nullable: false,
    },
    volume_l: { client: 'volumeL', kind: 'number', label: 'Volume', type: 'integer', nullable: true },
    batch_id: { client: 'batchId', kind: 'id' },
  };

  const anchor = () => {
    const button = document.createElement('button');
    button.id = 'f-add';
    document.body.append(button);
    return button;
  };

  it('labels a chip of each condition by its field, operator and value; only the editor fields edit', () => {
    const { router } = fakeRouter('?f[stage][]=planned&f[stage][]=fermenting&f[volume_l][not_nil]=&f[batch_id]=b1');
    const f = createRoot(() => createFilterValue({ key: 'f', fields: editorFields, searches, router, editor: true }));

    expect(f.chips()).toEqual([
      { id: 'stage:in', label: 'Stage is any of Planned, Fermenting', editable: true, group: false },
      { id: 'volume_l:not_nil', label: 'Volume is not empty', editable: true, group: false },
      { id: 'batch_id:eq', label: 'batch_id is b1', editable: false, group: false },
    ]);
    expect(f.filter()).toEqual({
      and: [{ stage: { in: ['planned', 'fermenting'] } }, { volumeL: { isNil: false } }, { batchId: { eq: 'b1' } }],
    });
  });

  it('adds a condition, edits it in place, and keeps it in the URL', async () => {
    const button = anchor();
    const { router } = fakeRouter('?f[stage]=planned');
    const f = createRoot(() => createFilterValue({ key: 'f', fields: editorFields, searches, router, editor: true }));
    const editor = f.editor();

    expect(editor.fields().map((field) => [field.key, field.label, field.type])).toEqual([
      ['stage', 'Stage', 'enum'],
      ['volume_l', 'Volume', 'integer'],
    ]);
    expect(editor.operators(editor.fields()[1]).map((o) => o.id)).toEqual([
      'eq',
      'not_eq',
      'less_than',
      'greater_than',
      'less_than_or_equal',
      'greater_than_or_equal',
      'is_nil',
      'not_nil',
    ]);

    f.on().add({ anchorId: 'f-add' });
    flush();
    expect(editor.editing()?.anchor).toBe(button);
    expect(editor.current()).toBeNull();

    editor.apply({ field: 'volume_l', operator: 'greater_than', value: 10 });
    await settle();
    expect(editor.editing()).toBeUndefined();
    expect(query(router)).toBe('?f[stage]=planned&f[volume_l][greater_than]=10');
    expect(f.chips().map((c) => c.label)).toEqual(['Stage is Planned', 'Volume is greater than 10']);

    // Edit the stage: it stays first, with its new operator and value.
    f.on().chipEdit({ id: 'stage:eq', anchorId: 'f-add' });
    flush();
    expect(editor.current()).toEqual({ field: 'stage', operator: 'eq', value: 'planned' });
    editor.apply({ field: 'stage', operator: 'not_eq', value: 'fermenting' });
    await settle();
    expect(query(router)).toBe('?f[stage][not_eq]=fermenting&f[volume_l][greater_than]=10');
    expect(f.filter()).toEqual({ and: [{ stage: { notEq: 'fermenting' } }, { volumeL: { greaterThan: 10 } }] });

    // Another operator on a field adds a condition (a range); the same
    // operator replaces its condition.
    f.on().add({ anchorId: 'f-add' });
    flush();
    editor.apply({ field: 'volume_l', operator: 'less_than', value: 50 });
    await settle();
    expect(query(router)).toBe('?f[stage][not_eq]=fermenting&f[volume_l][greater_than]=10&f[volume_l][less_than]=50');
    expect(f.filter()).toEqual({
      and: [{ stage: { notEq: 'fermenting' } }, { volumeL: { greaterThan: 10 } }, { volumeL: { lessThan: 50 } }],
    });
    expect(f.chips().map((c) => c.id)).toEqual(['stage:not_eq', 'volume_l:greater_than', 'volume_l:less_than']);
    f.on().add({ anchorId: 'f-add' });
    flush();
    editor.apply({ field: 'volume_l', operator: 'less_than', value: 5 });
    await settle();
    expect(query(router)).toBe('?f[stage][not_eq]=fermenting&f[volume_l][greater_than]=10&f[volume_l][less_than]=5');

    f.on().chipRemove({ id: 'stage:not_eq' });
    await settle();
    expect(query(router)).toBe('?f[volume_l][greater_than]=10&f[volume_l][less_than]=5');
    button.remove();
  });

  it('without the editor, the chips do not edit', () => {
    const { router } = fakeRouter('?f[stage]=planned');
    const f = createRoot(() => createFilterValue({ key: 'f', fields: editorFields, searches, router }));
    expect(f.chips()[0].editable).toBe(false);
    f.on().chipEdit({ id: 'stage', anchorId: 'f-add' });
    expect(f.editor().editing()).toBeUndefined();
  });
});

describe('createTableValue', () => {
  const sort = { batch_number: 'batchNumber', brew_date: 'brewDate' };

  it('sorts by the headers, in the URL, with the client names', async () => {
    const { router } = fakeRouter('?table[sort]=-brew_date,nope');
    const table = createRoot(() => createTableValue({ key: 'table', sort, optional: [], router }));

    expect(table.value().sort).toBe('-brew_date');
    expect(table.sortInput()).toBe('-brewDate');
    expect(table.col('brew_date')).toEqual({ sort: 'desc', sortPosition: 1 });
    expect(table.col('batch_number')).toEqual({});

    table.on().sort({ column: 'batch_number', multiple: true, toggleNil: false });
    await settle();
    expect(table.sortInput()).toBe('-brewDate,batchNumber');
    expect(query(router)).toBe('?table[sort]=-brew_date,batch_number');

    // A column that does not sort is left alone.
    table.on().sort({ column: 'notes', multiple: false, toggleNil: false });
    flush();
    expect(table.value().sort).toBe('-brew_date,batch_number');
  });

  it('keeps the open rows of the expansions in the URL', async () => {
    const { router } = fakeRouter('?table[open]=b1,b2');
    const table = createRoot(() => createTableValue({ key: 'table', sort, optional: [], expand: true, router }));
    flush();
    expect(table.value().open).toEqual(['b1', 'b2']);

    table.on().expand({ id: 'b1', expanded: false });
    flush();
    table.on().expand({ id: 'b3', expanded: true });
    await settle();
    expect(table.open.value()).toEqual(['b2', 'b3']);
    expect(query(router)).toBe('?table[open]=b2,b3');

    table.on().expand({ id: 'b2', expanded: false });
    flush();
    table.on().expand({ id: 'b3', expanded: false });
    await settle();
    expect(query(router)).toBe('');
  });

  it('keeps the hidden columns in the browser; the optional ones start hidden', () => {
    localStorage.clear();
    const { router } = fakeRouter('');
    const store = 'Brewery.BatchesPage:table';
    const table = createRoot(() => createTableValue({ key: 'table', sort, optional: ['notes'], router, store }));
    expect(table.hidden()).toEqual(['notes']);

    table.on().columns({ ids: ['batch_number', 'notes'], hidden: ['stage'] });
    flush();
    expect(table.hidden()).toEqual(['stage']);

    const again = createRoot(() => createTableValue({ key: 'table', sort, optional: ['notes'], router, store }));
    expect(again.hidden()).toEqual(['stage']);
  });

  it('keeps the order of the columns in the browser, from the moves of their grips', () => {
    localStorage.clear();
    const { router } = fakeRouter('');
    const store = 'Brewery.BatchesPage:table';
    const columns = ['batch_number', 'stage', 'volume'];
    const make = () => createRoot(() => createTableValue({ key: 'table', sort, optional: [], router, store, columns }));
    const table = make();
    expect(table.order()).toEqual(columns);

    table.on().order({ id: 'volume', target: 'batch_number', position: 'before' });
    flush();
    expect(table.order()).toEqual(['volume', 'batch_number', 'stage']);

    table.on().order({ id: 'batch_number', target: null, position: 'last' });
    flush();
    expect(table.order()).toEqual(['volume', 'stage', 'batch_number']);

    expect(make().order()).toEqual(['volume', 'stage', 'batch_number']);
  });

  it('orders the columns: stored ids in their places, a new column where the template has it', () => {
    expect(orderedColumns(['a', 'b', 'c'], ['c', 'a'])).toEqual(['c', 'b', 'a']);
    expect(orderedColumns(['a', 'b', 'c', 'd'], ['c', 'gone', 'a'])).toEqual(['c', 'b', 'a', 'd']);
    expect(orderedColumns(['a', 'b'], [])).toEqual(['a', 'b']);
    expect(movedColumnOrder(['a', 'b', 'c'], { id: 'a', target: 'c', position: 'after' })).toEqual(['b', 'c', 'a']);
    expect(movedColumnOrder(['a', 'b', 'c'], { id: 'x', target: 'a', position: 'before' })).toEqual(['a', 'b', 'c']);
  });

  it('selects rows, the page, and every matching record', async () => {
    const { router } = fakeRouter('');
    const rows = [{ id: 'a' }, { id: 'b' }];
    const calls: ReadCalls = {
      read: vi.fn(async () => ({
        success: true as const,
        data: { results: rows, count: 30, hasMore: true, nextPage: null, previousPage: null },
      })) as ReadCalls['read'],
    };
    const { table, read } = createRoot(() => {
      const table = createTableValue({ key: 'table', sort, optional: [], select: true, router });
      const read = createRead<{ id: string }>({ action: 'listBatches', fields: ['id'], filter: () => ({ stage: { eq: 'planned' } }), page: () => ({ limit: 2 }), calls });
      followRead(read, { selection: table });
      return { table, read };
    });
    await settle();

    table.on().toggle({ id: 'b' });
    flush();
    expect(table.rows(read.rows)).toEqual([
      { id: 'a', selected: false },
      { id: 'b', selected: true },
    ]);
    expect(table.value().selection).toEqual({ ids: ['b'], all: false, count: 1 });
    expect(table.selectionInput()).toEqual({ ids: ['b'] });

    table.on().toggleAll();
    flush();
    expect(table.value().selection.ids).toEqual(['b', 'a']);
    expect(table.moreMatching()).toBe(true);
    expect(table.matchingCount()).toBe(30);

    table.on().allMatching();
    flush();
    expect(table.value().selection).toEqual({ ids: ['b', 'a'], all: true, count: 30 });
    expect(table.selectionInput()).toEqual({ extra: { stage: { eq: 'planned' } } });

    table.on().toggleAll();
    flush();
    expect(table.value().selection.count).toBe(0);
  });
});

describe('createPageValue and followRead', () => {
  function fakeCalls(count: number) {
    const calls: ReadArgs[] = [];
    const api: ReadCalls = {
      read: vi.fn(async (_name: string | null, args: ReadArgs) => {
        calls.push(args);
        return {
          success: true as const,
          data: { results: [{ id: '1', note: null, recipe: { name: 'IPA', style: null } }], count, hasMore: false, nextPage: null, previousPage: null },
        };
      }) as ReadCalls['read'],
    };
    return { api, calls };
  }

  it('turns pages, fills the total from the read, and goes back to page 1 when the filter changes', async () => {
    const { router } = fakeRouter('?pager=2');
    const { api, calls } = fakeCalls(120);
    const { f, pager, read } = createRoot(() => {
      const f = createFilterValue({ key: 'f', fields, searches, router });
      const pager = createPageValue({ key: 'pager', size: 25, router });
      const read = createRead<{ id: string }>({
        action: 'listBatches',
        fields: ['id'],
        filter: () => f.filter(),
        page: () => ({ limit: pager.value().size, offset: (pager.value().page - 1) * pager.value().size, count: true }),
        calls: api,
      });
      followRead(read, { page: pager, resets: [f] });
      return { f, pager, read };
    });
    await settle();

    expect(calls.at(-1)!.page).toEqual({ limit: 25, offset: 25, count: true });
    expect(pager.value()).toEqual({ page: 2, size: 25, total: 120 });
    expect(pager.pageCount()).toBe(5);
    // Nulls come back as `undefined`, as the generated types say.
    expect(read.rows).toEqual([{ id: '1', note: undefined, recipe: { name: 'IPA', style: undefined } }]);

    pager.on().next();
    await settle();
    expect(calls.at(-1)!.page).toEqual({ limit: 25, offset: 50, count: true });
    expect(query(router)).toBe('?pager=3');

    pager.on().page({ page: 9 });
    flush();
    expect(pager.value().page).toBe(5);

    f.set({ conditions: [], searches: [{ id: 'late' }] });
    await settle();
    expect(pager.value().page).toBe(1);
    expect(calls.at(-1)).toMatchObject({ filter: { isLate: { eq: true } }, page: { limit: 25, offset: 0, count: true } });
    expect(query(router)).toBe('?f[q][late]=');

    pager.on().size({ size: 50 });
    await settle();
    expect(query(router)).toBe('?f[q][late]=&pager[size]=50');
    expect(pager.pageCount()).toBe(3);
  });

  it("gives Pagination a page link that keeps the URL's other values, and follows it through the router", async () => {
    const { router, navigate } = fakeRouter('?f[stage]=planned&pg=2');
    // `pg`: the pagers of the tests before still listen for `pager` links.
    const { pager, dispose } = createRoot((dispose) => ({ pager: createPageValue({ key: 'pg', size: 25, router }), dispose }));

    expect(decodeURIComponent(pager.href())).toBe('/batches?f[stage]=planned&pg={page}');

    pager.on().size({ size: 50 });
    await settle();
    expect(decodeURIComponent(pager.href())).toBe('/batches?f[stage]=planned&pg[size]=50&pg={page}');

    const link = document.createElement('a');
    link.href = pager.href().replace('{page}', '3');
    document.body.append(link);
    const click = new MouseEvent('click', { bubbles: true, cancelable: true, button: 0 });
    link.dispatchEvent(click);
    expect(click.defaultPrevented).toBe(true);
    expect(navigate).toHaveBeenLastCalledWith('/batches?f%5Bstage%5D=planned&pg%5Bsize%5D=50&pg=3');
    flush();
    expect(pager.value().page).toBe(3);

    // Another page's link, and a click with a modifier, are the browser's.
    const other = document.createElement('a');
    other.href = '/recipes?pg=2';
    document.body.append(other);
    const away = new MouseEvent('click', { bubbles: true, cancelable: true, button: 0 });
    other.dispatchEvent(away);
    expect(away.defaultPrevented).toBe(false);
    const modified = new MouseEvent('click', { bubbles: true, cancelable: true, button: 0, ctrlKey: true });
    link.dispatchEvent(modified);
    expect(modified.defaultPrevented).toBe(false);

    dispose();
    link.remove();
    other.remove();
  });

  // A read with keyset pagination only: the pager turns to the page before
  // or after by the read's keysets, keeps them in the URL, and has no count.
  it('turns the pages of a keyset read by its keysets', async () => {
    const { router } = fakeRouter('');
    const calls: ReadArgs[] = [];
    const api: ReadCalls = {
      read: vi.fn(async (_name: string | null, args: ReadArgs) => {
        calls.push(args);
        const at = (args.page as { after?: string; before?: string }).after ?? (args.page as { before?: string }).before ?? 'k0';
        return {
          success: true as const,
          data: { results: [{ id: at }], count: 120, hasMore: true, nextPage: `${at}-last`, previousPage: `${at}-first` },
        };
      }) as ReadCalls['read'],
    };
    const { pager } = createRoot(() => {
      const pager = createPageValue({ key: 'kp', size: 25, keyset: true, router });
      const read = createRead<{ id: string }>({ action: 'listBatches', fields: ['id'], page: () => pageOf(pager.value(), true), calls: api });
      followRead(read, { page: pager });
      return { pager, read };
    });
    await settle();

    expect(calls.at(-1)!.page).toEqual({ limit: 25, count: true });
    expect(pager.pageCount()).toBeUndefined();
    expect(pager.hasPrevious()).toBe(false);
    expect(pager.hasNext()).toBe(true);

    pager.on().next();
    await settle();
    expect(calls.at(-1)!.page).toEqual({ limit: 25, after: 'k0-last', count: true });
    expect(query(router)).toBe('?kp=2&kp[after]=k0-last');
    expect(pager.hasPrevious()).toBe(true);

    pager.on().next();
    await settle();
    expect(calls.at(-1)!.page).toEqual({ limit: 25, after: 'k0-last-last', count: true });

    pager.on().previous();
    await settle();
    expect(calls.at(-1)!.page).toEqual({ limit: 25, before: 'k0-last-last-first', count: true });
    expect(pager.value()).toMatchObject({ page: 2, before: 'k0-last-last-first' });

    // Page 1 is read from the start, not before a keyset.
    pager.on().previous();
    await settle();
    expect(calls.at(-1)!.page).toEqual({ limit: 25, count: true });
    expect(query(router)).toBe('');
  });

  it('a keyset pager reads a page past the first without its keyset from the start', () => {
    const { router } = fakeRouter('?kq=4');
    const { pager, dispose } = createRoot((dispose) => ({ pager: createPageValue({ key: 'kq', size: 25, keyset: true, router }), dispose }));
    expect(pager.value()).toEqual({ page: 1, size: 25, total: undefined, keyset: true });
    dispose();
  });

  it('withoutNulls keeps other values', () => {
    expect(withoutNulls({ a: null, b: [null, 1], c: 'x', d: 0, e: false })).toEqual({
      a: undefined,
      b: [undefined, 1],
      c: 'x',
      d: 0,
      e: false,
    });
  });
});
