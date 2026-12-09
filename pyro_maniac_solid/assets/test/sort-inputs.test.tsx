import { describe, expect, it, vi } from 'vitest';
import { createRoot, createSignal, flush } from 'solid-js';
import type { RouterAdapter } from '../src/context';
import { createFilterValue, decodeFilter, encodeFilter, paramsOf } from '../src/list';
import { createSortValue, sortItems, sortText } from '../src/sort';
import { presetValue } from '../src/presets';
import { createShellMenu } from '../src/navigation';

function fakeRouter(search = '') {
  const [location, setLocation] = createSignal({ pathname: '/recipes', search });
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

const query = (router: RouterAdapter) => decodeURIComponent(router.location().search);

describe('createSortValue (a SortMenu with :as)', () => {
  const fields = [
    { key: 'name', client: 'name', label: 'Name' },
    { key: 'brew_date', client: 'brewDate', label: 'Brew date' },
  ];

  it('reads the sort from the URL, without unknown fields, and gives the read its client names', () => {
    const { router } = fakeRouter('?s=-brew_date,nope,name');
    const s = createRoot(() => createSortValue({ key: 's', fields, router }));

    expect(s.value()).toBe('-brew_date,name');
    expect(s.items()).toEqual([
      { key: 'brew_date', direction: 'desc' },
      { key: 'name', direction: 'asc' },
    ]);
    expect(s.sortInput()).toBe('-brewDate,name');
    expect(s.fields()).toEqual([
      { key: 'name', label: 'Name' },
      { key: 'brew_date', label: 'Brew date' },
    ]);
  });

  it('keeps a change of the menu in the URL and tells the subscribers', async () => {
    const { router } = fakeRouter('?pager=2');
    const s = createRoot(() => createSortValue({ key: 's', fields, router }));
    const reset = vi.fn();
    s.subscribe(reset);

    s.on().change({ value: [{ key: 'name', direction: 'desc' }] });
    await settle();

    expect(s.sortInput()).toBe('-name');
    expect(query(router)).toBe('?pager=2&s=-name');
    expect(reset).toHaveBeenCalledTimes(1);

    s.on().change({ value: [] });
    await settle();
    expect(s.sortInput()).toBeUndefined();
    expect(query(router)).toBe('?pager=2');
  });

  it('maps menu items and sort texts both ways', () => {
    expect(sortText([{ key: 'a', direction: 'desc' }, { key: 'b', direction: 'asc' }])).toBe('-a,b');
    expect(sortText([])).toBeUndefined();
    expect(sortItems('--a,++b,a', () => true)).toEqual([
      { key: 'a', direction: 'desc', nils: 'last' },
      { key: 'b', direction: 'asc', nils: 'first' },
    ]);
  });

  it("puts each item's empty values where its `nils` says, in the URL and the read", async () => {
    const { router } = fakeRouter('');
    const s = createRoot(() => createSortValue({ key: 's', fields, router }));

    s.on().change({
      value: [
        { key: 'brew_date', direction: 'asc', nils: 'first' },
        { key: 'name', direction: 'desc', nils: 'last' },
      ],
    });
    await settle();
    expect(query(router)).toBe('?s=++brew_date,--name');
    expect(s.sortInput()).toBe('++brewDate,--name');
    expect(s.items()).toEqual([
      { key: 'brew_date', direction: 'asc', nils: 'first' },
      { key: 'name', direction: 'desc', nils: 'last' },
    ]);

    // The direction's default: ascending puts them last, descending first.
    s.on().change({ value: [{ key: 'brew_date', direction: 'asc', nils: 'last' }, { key: 'name', direction: 'desc', nils: 'first' }] });
    await settle();
    expect(s.sortInput()).toBe('brewDate,-name');
  });
});

describe('named inputs of a search ({input.from})', () => {
  const fields = { stage: { client: 'stage', kind: 'enum' } };
  const searches = {
    brewed: (input: Record<string, string>) => ({ and: [{ brewDate: { greaterThanOrEqual: input.from } }, { brewDate: { lessThanOrEqual: input.to } }] }),
    late: () => ({ isLate: { eq: true } }),
  };

  it('reads and writes each input under the search', () => {
    const params = paramsOf('?f[q][brewed][from]=2026-01-01&f[q][brewed][to]=2026-02-01&f[q][nope][from]=x&f[stage][eq][x]=y', 'f');
    const value = decodeFilter(params, 'f', fields, searches);
    expect(value).toEqual({
      conditions: [],
      searches: [{ id: 'brewed', inputs: [{ name: 'from', value: '2026-01-01' }, { name: 'to', value: '2026-02-01' }] }],
    });
    expect(encodeFilter(value, 'f')).toEqual([
      ['f[q][brewed][from]', '2026-01-01'],
      ['f[q][brewed][to]', '2026-02-01'],
    ]);
  });

  it('filters once every input of the search has a value', async () => {
    const { router } = fakeRouter('');
    const f = createRoot(() => createFilterValue({ key: 'f', fields, searches, inputs: { brewed: ['from', 'to'] }, router }));

    f.on().change({ value: { conditions: [], searches: [{ id: 'brewed', inputs: [{ name: 'from', value: '2026-01-01' }] }] } });
    await settle();
    expect(f.filter()).toBeUndefined();
    expect(query(router)).toBe('?f[q][brewed][from]=2026-01-01');

    f.on().change({
      value: {
        conditions: [],
        searches: [{ id: 'brewed', inputs: [{ name: 'from', value: '2026-01-01' }, { name: 'to', value: ' 2026-02-01 ' }] }],
      },
    });
    await settle();
    expect(f.filter()).toEqual({
      and: [{ brewDate: { greaterThanOrEqual: '2026-01-01' } }, { brewDate: { lessThanOrEqual: '2026-02-01' } }],
    });
  });
});

describe('presets', () => {
  it('updates and renames a preset in the browser', () => {
    localStorage.clear();
    const { router } = fakeRouter('?f[q][late]=');
    const searches = { late: () => ({ isLate: { eq: true } }) };
    const f = createRoot(() => createFilterValue({ key: 'f', fields: {}, searches, router, presets: 'client', store: 'R:f' }));
    flush();

    f.presets.save('Mine');
    f.set({ conditions: [], searches: [] });
    flush();
    f.presets.update('Mine');
    f.presets.rename('Mine', 'Everything');
    flush();

    expect(f.presets.list()).toEqual([{ id: 'Everything', name: 'Everything', value: { conditions: [], searches: [] }, canChange: true }]);
    expect(JSON.parse(localStorage.getItem('pyro_maniac:R:f:presets')!)).toEqual([
      { name: 'Everything', value: { conditions: [], searches: [] } },
    ]);
  });

  it('reads a stored filter of the server as a FilterBar value', () => {
    expect(presetValue({ searches: [{ id: 'late' }] })).toEqual({ conditions: [], searches: [{ id: 'late' }] });
    expect(presetValue(null)).toEqual({ conditions: [], searches: [] });
  });
});

describe('createShellMenu', () => {
  it('opens on open_menu and closes on close_menu', () => {
    const menu = createRoot(() => createShellMenu());
    expect(menu.open()).toBe(false);
    menu.on().open();
    flush();
    expect(menu.open()).toBe(true);
    menu.on().close();
    flush();
    expect(menu.open()).toBe(false);
  });
});
