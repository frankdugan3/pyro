// The layers of a page (`:pm-to ... :pm-open-in="modal"`): the URL of the stack,
// the routes, record navigation, and the host that renders them.
//
// jsdom has no `showModal`: a stub opens the dialog with the `open`
// attribute. Escape is the native `cancel` event of the dialog.
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { createRoot, createSignal, flush } from 'solid-js';
import { cleanup, fireEvent, render } from './support/render';
import { PyroManiacProvider, usePyro, type RouterAdapter } from '../src/context';
import {
  LayerHost,
  MAX_LAYERS,
  formatLayer,
  layerHref,
  listOf,
  matchRoute,
  parseLayer,
  placeOf,
  pushLayer,
  readLayers,
  setAppLocation,
  useLayers,
  swapRecord,
  titleLayer,
  writeLayers,
  type LayerRoute,
} from '../src/layers';
import { createChoiceValue, createPageValue, followRead } from '../src/list';
import { createRead, pyroManiacHref, type ReadCalls } from '../src/read';
import type { ReadArgs } from '../src/rpc';

beforeAll(() => {
  const proto = HTMLDialogElement.prototype as HTMLDialogElement & { showModal?: () => void; close?: () => void };
  if (typeof proto.showModal !== 'function') {
    proto.showModal = function (this: HTMLDialogElement) {
      this.setAttribute('open', '');
    };
  }
  if (typeof proto.close !== 'function') {
    proto.close = function (this: HTMLDialogElement) {
      this.removeAttribute('open');
    };
  }
});

afterEach(() => {
  cleanup();
  setAppLocation(null);
});

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

// A router of a signal: `navigate` sets the location, as the app's router does.
function fakeRouter(pathname: string, search = '') {
  const [location, setLocation] = createSignal({ pathname, search });
  const navigate = vi.fn((href: string) => {
    const at = href.indexOf('?');
    setLocation({ pathname: at < 0 ? href : href.slice(0, at), search: at < 0 ? '' : href.slice(at) });
  });
  const router: RouterAdapter = { location, navigate };
  return { router, navigate, setLocation };
}

const batch = { url: '/batches/b1', open: 'modal' as const };
const recipe = { url: '/recipes/r1?tab=batches', open: 'modal' as const };
const comments = { url: '/batches/b1/comments', open: 'drawer' as const, from: '0:App.Page:readL1C1' };

describe('the URL of the layers', () => {
  it('reads and writes the layers, with the other params', () => {
    const search = writeLayers('?f[stage]=planned', [batch, recipe, comments]);
    expect(new URLSearchParams(search).get('f[stage]')).toBe('planned');
    expect(new URLSearchParams(search).getAll('layer')).toEqual([
      '/batches/b1~modal',
      '/recipes/r1?tab=batches~modal',
      '/batches/b1/comments~drawer~0:App.Page:readL1C1',
    ]);
    expect(readLayers(search)).toEqual([batch, recipe, comments]);
    expect(writeLayers(search, [])).toBe('?f%5Bstage%5D=planned');
  });

  it('escapes a ~ of the URL, and drops what it cannot read', () => {
    expect(formatLayer({ url: '/tanks/a~b', open: 'modal' })).toBe('/tanks/a%7Eb~modal');
    expect(parseLayer('/batches/b1')).toBeNull();
    expect(parseLayer('/batches/b1~page')).toBeNull();
    expect(parseLayer('batches~modal')).toBeNull();
  });

  it('stacks; a route already in the stack goes back to it; the limit replaces the top', () => {
    expect(pushLayer([batch], recipe)).toEqual([batch, recipe]);
    const b2 = { url: '/batches/b2', open: 'modal' as const };
    expect(pushLayer([batch, recipe], b2)).toEqual([batch, recipe, b2]);
    expect(pushLayer([batch, recipe], { url: '/batches/b1?tab=x', open: 'drawer' })).toEqual([{ url: '/batches/b1?tab=x', open: 'drawer' }]);
    const other = { url: '/tanks/t1', open: 'modal' as const };
    expect(pushLayer([batch, recipe, comments], other)).toEqual([batch, recipe, other]);
    expect(MAX_LAYERS).toBe(3);
  });

  it('opens a link as a layer over the current URL, and follows it', () => {
    const { router, setLocation } = fakeRouter('/batches', '?pager=2');
    setAppLocation(router.location);
    expect(layerHref('/batches/b1', 'modal')).toBe(`/batches?${new URLSearchParams([['pager', '2'], ['layer', '/batches/b1~modal']])}`);
    setLocation({ pathname: '/batches', search: `?${new URLSearchParams([['layer', '/batches/b1~modal']])}` });
    flush();
    const spec = JSON.stringify({ route: '/recipes/:id', params: { id: { $: 0 } }, with: [], open: 'modal' });
    expect(new URLSearchParams(pyroManiacHref(spec, 'r1').split('?')[1]).getAll('layer')).toEqual(['/batches/b1~modal', '/recipes/r1~modal']);
  });
});

describe('the routes of the layers', () => {
  const page = () => null;
  const routes: LayerRoute[] = [
    { path: '/batches', title: 'Batches', component: page },
    { path: '/batches/:id', title: 'Batch', component: page },
    { path: '/batches/:id/comments', title: 'Comments', component: page },
  ];

  it('matches a path, with its params, and ignores the query', () => {
    expect(matchRoute(routes, '/batches/a%20b?tab=quality')).toEqual({ route: routes[1], params: { id: 'a b' } });
    expect(matchRoute(routes, '/batches/b1/comments')?.route.title).toBe('Comments');
    expect(matchRoute(routes, '/recipes/r1')).toBeNull();
  });
});

describe('record navigation', () => {
  const rows = [{ id: 'a' }, { id: 'b' }, { id: 'c' }];

  it('finds the record of the layer in its list, with the records around it', () => {
    expect(placeOf('/batches/b', rows, { page: 2, size: 3 }, 8)).toEqual({
      index: 1,
      position: 5,
      count: 8,
      previous: { id: 'a' },
      next: { id: 'c' },
      previousPage: false,
      nextPage: false,
    });
    expect(placeOf('/batches/c', rows, { page: 2, size: 3 }, 8)).toMatchObject({ next: null, nextPage: true });
    expect(placeOf('/batches/a', rows, { page: 2, size: 3 }, 8)).toMatchObject({ previous: null, previousPage: true });
    expect(placeOf('/batches/c', rows, { page: 3, size: 3 }, 9)).toMatchObject({ nextPage: false });
    expect(placeOf('/batches/zz', rows, undefined, undefined)).toBeNull();
  });

  it('swaps the record of a URL, keeping its query', () => {
    expect(swapRecord('/batches/a?tab=quality', 'a', 'b c')).toBe('/batches/b%20c?tab=quality');
  });
});

type Row = { id: string; name: string };

function fakeCalls(pages: Record<number, Row[]>, count: number) {
  const calls: ReadArgs[] = [];
  const api: ReadCalls = {
    read: vi.fn(async (_name: string | null, args: ReadArgs) => {
      calls.push(args);
      const offset = (args.page as { offset?: number } | undefined)?.offset ?? 0;
      const results = pages[offset] ?? [];
      return { success: true as const, data: { results, count, hasMore: false, nextPage: null, previousPage: null } };
    }) as ReadCalls['read'],
  };
  return { api, calls };
}

describe('a read with a key', () => {
  it('registers its rows, its count and its pager for the layers opened from it', async () => {
    const { router } = fakeRouter('/batches');
    const { api } = fakeCalls({ 0: [{ id: 'a', name: 'A' }] }, 1);
    const dispose = createRoot((dispose) => {
      const pager = createPageValue({ key: 'pager', size: 1, router });
      const read = createRead<Row>({ action: 'listBatches', fields: ['id'], list: 'App.Page:readL1C1', calls: api, page: () => ({ limit: 1 }) });
      followRead(read, { page: pager });
      expect(read.key).toBe('0:App.Page:readL1C1');
      return dispose;
    });
    await settle();
    expect(listOf('0:App.Page:readL1C1')?.rows()).toEqual([{ id: 'a', name: 'A' }]);
    expect(listOf('0:App.Page:readL1C1')?.page?.()?.value().page).toBe(1);
    dispose();
    flush();
    expect(listOf('0:App.Page:readL1C1')).toBeUndefined();
  });
});

describe('createChoiceValue (`:pm-bind`)', () => {
  it('keeps the choice in the URL, and leaves out the first', async () => {
    const { router, navigate } = fakeRouter('/batches/b1', '?tab=activity');
    const tab = createRoot(() => createChoiceValue({ key: 'tab', initial: 'quality', router }));
    expect(tab.value()).toBe('activity');
    tab.from('id')({ id: 'quality' });
    await settle();
    expect(navigate).toHaveBeenLastCalledWith('/batches/b1', { replace: true });
    expect(tab.value()).toBe('quality');
  });
});

describe('LayerHost', () => {
  const rpc = {};

  function Page(props: { params: Partial<Record<string, string>> }) {
    const pyro = usePyro();
    const layers = useLayers();
    const tab = createChoiceValue({ key: 'tab', initial: 'one' });
    // The record's label titles the layer (a `:pm-get` of a route component).
    titleLayer(() => `Record ${props.params.id}`);
    return (
      <div data-testid={`page-${props.params.id}`} data-depth={layers.depth} data-count={layers.count()}>
        <button data-testid={`close-${props.params.id}`} onClick={() => void layers.close()}>Close</button>
        <span data-testid="where">{pyro.router.location().pathname}</span>
        <span data-testid="tab">{tab.value()}</span>
        <button onClick={() => tab.from('id')({ id: 'two' })}>Two</button>
      </div>
    );
  }

  const routes: LayerRoute[] = [
    { path: '/batches', title: 'Batches', component: () => <p>List</p> },
    { path: '/batches/:id', title: 'Batch', component: (props) => <Page params={props.params} /> },
    { path: '/recipes/:id', title: 'Recipe', component: (props) => <Page params={props.params} /> },
  ];

  function mount(search: string, setup?: () => void) {
    const fake = fakeRouter('/batches', search);
    const view = render(() => (
      <PyroManiacProvider rpc={rpc as never} router={fake.router}>
        {setup?.()}
        <LayerHost routes={routes} />
      </PyroManiacProvider>
    ));
    return { ...fake, ...view };
  }

  const layerParam = (...values: string[]) => `?${new URLSearchParams(values.map((v) => ['layer', v]))}`;

  it('a record on the page, not in a layer: its label titles nothing', async () => {
    const { getByTestId } = mount('', () => <Page params={{ id: 'p1' }} />);
    await settle();
    expect(getByTestId('page-p1').dataset.depth).toBe('0');
  });

  it('renders each layer of the URL in a dialog or a drawer, with its trail, and closes from the top', async () => {
    const { container, getByTestId, navigate } = mount(layerParam('/batches/b1~modal', '/recipes/r1?tab=two~drawer'));
    await settle();
    expect(container.querySelectorAll('.pyro-dialog dialog[open]').length).toBe(1);
    expect(container.querySelectorAll('.pyro-drawer').length).toBe(1);
    expect(getByTestId('page-b1')).toBeTruthy();
    expect(getByTestId('page-r1').querySelector('[data-testid="where"]')!.textContent).toBe('/recipes/r1');
    // Its own query: the tab of the layer.
    expect(getByTestId('page-r1').querySelector('[data-testid="tab"]')!.textContent).toBe('two');
    expect(getByTestId('page-b1').querySelector('[data-testid="tab"]')!.textContent).toBe('one');
    // The trail of the top layer: the page and the batch, by its record's label.
    expect(container.querySelector('.pyro-drawer nav')!.textContent).toContain('Batches');
    expect(container.querySelector('.pyro-drawer nav')!.textContent).toContain('Record b1');
    // A layer's title is its record's label.
    expect(container.querySelector('.pyro-drawer')!.textContent).toContain('Record r1');

    // The API of the layers: the depth of each, and their count.
    expect(getByTestId('page-r1').dataset.depth).toBe('2');
    expect(getByTestId('page-b1').dataset.depth).toBe('1');
    expect(getByTestId('page-b1').dataset.count).toBe('2');

    container.querySelector('.pyro-drawer dialog')!.dispatchEvent(new Event('cancel', { cancelable: true }));
    await settle();
    expect(navigate).toHaveBeenLastCalledWith(`/batches${layerParam('/batches/b1~modal')}`, undefined);
    expect(container.querySelector('.pyro-drawer')).toBeNull();

    fireEvent.click(getByTestId('close-b1'));
    await settle();
    expect(navigate).toHaveBeenLastCalledWith('/batches', undefined);
    expect(container.querySelector('.pyro-dialog')).toBeNull();
  });

  it("writes a layer's own query into its place in the URL", async () => {
    const { getByTestId, navigate } = mount(`?pager=2&${layerParam('/batches/b1~modal').slice(1)}`);
    await settle();
    fireEvent.click(getByTestId('page-b1').querySelector('button:not([data-testid])')!);
    await settle();
    expect(navigate).toHaveBeenLastCalledWith(`/batches?pager=2&${layerParam('/batches/b1?tab=two~modal').slice(1)}`, { replace: true });
    expect(getByTestId('page-b1').querySelector('[data-testid="tab"]')!.textContent).toBe('two');
  });

  it('has Previous and Next in the list the layer was opened from, across its pages', async () => {
    const { api } = fakeCalls({ 0: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }], 2: [{ id: 'c', name: 'C' }] }, 3);
    const { container, navigate, getByTestId } = mount(layerParam('/batches/b~modal~0:App.Page:readL1C1'), () => {
      const pyro = usePyro();
      const pager = createPageValue({ key: 'pager', size: 2, router: pyro.router });
      const read = createRead<Row>({
        action: 'listBatches',
        fields: ['id'],
        list: 'App.Page:readL1C1',
        calls: api,
        page: () => ({ limit: 2, offset: (pager.value().page - 1) * 2, count: true }),
      });
      followRead(read, { page: pager });
      return null;
    });
    await settle();
    await settle();
    expect(getByTestId('page-b')).toBeTruthy();
    expect(container.querySelector('[data-part="record-position"]')!.textContent).toBe('2 of 3');
    const next = container.querySelector('[aria-label="Next record"]') as HTMLButtonElement;
    // Previous and Next are the built-in commands K and J (KeyboardHelp runs them).
    expect(next.getAttribute('data-shortcut')).toBe('PyroManiac:record_next');
    expect(next.getAttribute('data-shortcut-keys')).toBe('J');
    expect(next.getAttribute('aria-keyshortcuts')).toBe('J');
    const previous = container.querySelector('[aria-label="Previous record"]') as HTMLButtonElement;
    expect(previous.getAttribute('data-shortcut')).toBe('PyroManiac:record_previous');
    expect(previous.getAttribute('data-shortcut-keys')).toBe('K');
    fireEvent.click(next);
    await settle();
    await settle();
    // The page turned, then the layer opened its first record.
    const last = navigate.mock.calls.map((call) => call[0] as string).filter((href) => href.includes('layer'));
    expect(new URLSearchParams(last[last.length - 1].split('?')[1]).getAll('layer')).toEqual(['/batches/c~modal~0:App.Page:readL1C1']);
    await settle();
    expect(getByTestId('page-c')).toBeTruthy();
    expect(container.querySelector('[data-part="record-position"]')!.textContent).toBe('3 of 3');
  });
});
