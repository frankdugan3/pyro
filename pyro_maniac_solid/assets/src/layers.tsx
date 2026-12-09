// The layers of a page: app components that a `:pm-to` with `:pm-open-in="modal"`
// or `:pm-open-in="drawer"` stacks over the page. The URL holds the stack, one
// `layer` param per layer, so Back closes the top layer, Forward opens it
// again, and a reload or a shared link gives the same layers:
//
//   /batches?f[stage]=planned&layer=/batches/b1?tab=quality~modal~0:BreweryWeb.BatchesPage:batches
//
// Each value is the layer's own URL (its route, and its own query: a tab, a
// table's sort), the presentation, and, when the link sat in a list, the
// key of that list's read (the read's own name), for Previous and Next. At most `MAX_LAYERS`; a
// link to a record already in the stack goes back to it. A layer renders
// the component of its route (`LayerHost`, from the app's `routes`), the
// same component as its page; its list values read and write the layer's
// own query (a router of its own, `RouterScope`).

import { createContext, createEffect, createMemo, createSignal, For, onCleanup, Show, untrack, useContext } from 'solid-js';
import { PageAccess } from './pages';
import type { JSX } from '@solidjs/web';
import type { DialogCrumb } from './components';
import { RouterScope, usePyro, type RouterAdapter } from './context';
import type { PageValue } from './list';
import { COMMANDS, commandRef } from './shortcuts';

/** The most layers over a page. A new layer at the limit replaces the top one. */
export const MAX_LAYERS = 3;

/** How a layer shows: a dialog in the middle, or a drawer at the side. */
export type LayerOpen = 'modal' | 'drawer';

export interface LayerEntry {
  /** The layer's URL: the path of its route, and its own query. */
  url: string;
  open: LayerOpen;
  /** The key of the list that the link sat in (`listKey`), for Previous and Next. */
  from?: string;
}

/** A layer from its `layer` param, or null. */
export function parseLayer(value: string): LayerEntry | null {
  const [url, open, from] = value.split('~');
  if (!url || !url.startsWith('/') || (open !== 'modal' && open !== 'drawer')) return null;
  return from ? { url, open, from } : { url, open };
}

/** The `layer` param of a layer; a `~` of its URL is escaped. */
export function formatLayer(entry: LayerEntry): string {
  return [entry.url.replaceAll('~', '%7E'), entry.open, ...(entry.from ? [entry.from] : [])].join('~');
}

/** The layers of a query string. */
export function readLayers(search: string): LayerEntry[] {
  return new URLSearchParams(search)
    .getAll('layer')
    .map(parseLayer)
    .filter((l): l is LayerEntry => l !== null)
    .slice(0, MAX_LAYERS);
}

/** A query string with these layers (the other params stay). */
export function writeLayers(search: string, layers: LayerEntry[]): string {
  const params = new URLSearchParams(search);
  params.delete('layer');
  for (const layer of layers) params.append('layer', formatLayer(layer));
  const out = params.toString();
  return out ? `?${out}` : '';
}

const pathOf = (url: string) => url.split('?')[0];

/**
 * The stack after a link opens `entry`: a layer of the same route path
 * already in the stack is replaced by it, and the layers above it close; at
 * the limit, it replaces the top layer.
 */
export function pushLayer(current: LayerEntry[], entry: LayerEntry): LayerEntry[] {
  const found = current.findIndex((l) => pathOf(l.url) === pathOf(entry.url));
  if (found >= 0) return [...current.slice(0, found), entry];
  if (current.length >= MAX_LAYERS) return [...current.slice(0, MAX_LAYERS - 1), entry];
  return [...current, entry];
}

// The location of the app ------------------------------------------------------------

let appLocation: (() => { pathname: string; search: string }) | null = null;

/** Sets where links read the URL of the app (the provider sets it to its router's location). */
export function setAppLocation(location: (() => { pathname: string; search: string }) | null): void {
  appLocation = location;
}

function currentLocation(): { pathname: string; search: string } {
  if (appLocation) return appLocation();
  if (typeof window === 'undefined') return { pathname: '/', search: '' };
  return { pathname: window.location.pathname, search: window.location.search };
}

/**
 * The URL that opens `url` as a layer over the current page and its layers
 * (`pyroManiacHref` of a `:pm-to` with `:pm-open-in`). Reactive: it follows the URL.
 */
export function layerHref(url: string, open: LayerOpen, from?: string): string {
  const location = currentLocation();
  const next = pushLayer(readLayers(location.search), from ? { url, open, from } : { url, open });
  return `${location.pathname}${writeLayers(location.search, next)}`;
}

// The lists of the records that layers open ------------------------------------------

/** A list that a layer was opened from: its rows, its count and its pager. */
export interface LayerList {
  rows: () => { id: string }[];
  count: () => number | undefined;
  /** The pager of the list (`followRead`), for Previous and Next across pages. */
  page?: () => PageValue | undefined;
  /** Whether the read is reading. */
  busy?: () => boolean;
}

// Written while a component sets up (its read registers).
const [lists, setLists] = createSignal<Record<string, LayerList>>({}, { ownedWrite: true });

/**
 * Registers a list under its key (a read of a template with links that open
 * layers: `<depth>:<component>:<read>`), while its owner lives.
 */
export function registerList(key: string, list: LayerList): void {
  setLists((current) => ({ ...current, [key]: list }));
  onCleanup(() =>
    setLists((current) => {
      if (current[key] !== list) return current;
      const next = { ...current };
      delete next[key];
      return next;
    }),
  );
}

const pagers = new WeakMap<object, PageValue>();

/** Sets the pager of a read (`followRead`): Previous and Next of its layers turn its pages. */
export function setListPager(read: object, page: PageValue): void {
  pagers.set(read, page);
}

/** The pager of a read, if it has one. */
export function pagerOf(read: object): PageValue | undefined {
  return pagers.get(read);
}

/** The list registered under `key` (reactive). */
export function listOf(key: string): LayerList | undefined {
  return lists()[key];
}

/** The depth of a component: 0 on the page, 1 in the first layer. */
const Depth = createContext<number>(0);

/** Sets the label of the record of the layer around the caller (`titleLayer`). */
// Null outside a layer: Solid 2 throws on a context whose value is undefined.
const LayerLabel = createContext<((label: (() => string | undefined) | null) => void) | null>(null);

/**
 * Makes the label of a record (a route component's `:pm-get`: its resource's
 * `default_label`) the title of the layer that shows it, and its crumb in
 * the trail of the layers above: "Batches › B-2026-040 › IPA". On a page, it
 * does nothing. The first caller of a layer wins, until it goes.
 */
export function titleLayer(label: () => string | undefined): void {
  const set = useContext(LayerLabel);
  if (!set) return;
  set(label);
  onCleanup(() => set(null));
}

export function useLayerDepth(): number {
  return useContext(Depth);
}

/** The layers for code that opens or stacks over them (the forms of `:pm-run`). */
export interface LayersApi {
  /** The depth of the caller: 0 on the page, 1 in the first layer. */
  depth: number;
  /** The number of layers open now (reactive): a dialog over them takes it as its `level`. */
  count(): number;
  /** Opens an app URL as a layer over the page and its layers, after the guard. */
  open(url: string, open?: LayerOpen): Promise<void>;
  /** Closes the caller's layer and the layers above it (nothing on the page). */
  close(): Promise<void>;
}

export function useLayers(): LayersApi {
  const pyro = usePyro();
  const depth = useLayerDepth();
  return {
    depth,
    count: () => readLayers(currentLocation().search).length,
    open: (url, open = 'modal') => pyro.go(layerHref(url, open)),
    close: async () => {
      if (depth === 0) return;
      const here = untrack(currentLocation);
      await pyro.go(here.pathname + writeLayers(here.search, readLayers(here.search).slice(0, depth - 1)));
    },
  };
}

// Record navigation -------------------------------------------------------------------

/** The place of a layer's record in its list: its index on the page, and the records around it. */
export interface RecordPlace {
  index: number;
  /** The position in the whole list, from 1. */
  position: number;
  count: number | undefined;
  previous: { id: string } | null;
  next: { id: string } | null;
  /** At the first row of a page after the first: Previous turns the page. */
  previousPage: boolean;
  /** At the last row of a page before the last: Next turns the page. */
  nextPage: boolean;
}

/** The record of `rows` whose id is a segment of `url`'s path. */
export function placeOf(url: string, rows: { id: string }[], page: { page: number; size: number } | undefined, count: number | undefined): RecordPlace | null {
  const segments = pathOf(url).split('/');
  const index = rows.findIndex((row) => segments.includes(encodeURIComponent(row.id)));
  if (index < 0) return null;
  const offset = page ? (page.page - 1) * page.size : 0;
  const position = offset + index + 1;
  const last = index === rows.length - 1;
  return {
    index,
    position,
    count,
    previous: index > 0 ? rows[index - 1] : null,
    next: last ? null : rows[index + 1],
    previousPage: index === 0 && page !== undefined && page.page > 1,
    nextPage: last && page !== undefined && count !== undefined && position < count,
  };
}

/** `url` with the segment of the record `from` replaced by that of `to` (its query stays). */
export function swapRecord(url: string, from: string, to: string): string {
  const [path, query] = url.split('?');
  const segments = path.split('/').map((s) => (s === encodeURIComponent(from) ? encodeURIComponent(to) : s));
  return query ? `${segments.join('/')}?${query}` : segments.join('/');
}

// The routes ---------------------------------------------------------------------------

/** A page of the app (`routes.tsx`, written by `mix compile`). */
export interface LayerRoute {
  path: string;
  title?: string;
  component: (props: { params: Partial<Record<string, string>> }) => JSX.Element;
}

/** The route of a path, with its params, or null. */
export function matchRoute(routes: LayerRoute[], path: string): { route: LayerRoute; params: Record<string, string> } | null {
  const given = pathOf(path).split('/').filter(Boolean);
  for (const route of routes) {
    const parts = route.path.split('/').filter(Boolean);
    if (parts.length !== given.length) continue;
    const params: Record<string, string> = {};
    const ok = parts.every((part, i) => {
      if (part.startsWith(':')) {
        try {
          params[part.slice(1)] = decodeURIComponent(given[i]);
        } catch {
          return false;
        }
        return true;
      }
      return part === given[i];
    });
    if (ok) return { route, params };
  }
  return null;
}

// The host -----------------------------------------------------------------------------

export interface LayerHostProps {
  /** The pages of the app (`routes` of `routes.tsx`). */
  routes: LayerRoute[];
}

/**
 * Renders the layers of the URL over the page: each the component of its
 * route in a Dialog (`modal`) or a Drawer (`drawer`), with the trail of the
 * pages below it, and Previous and Next when it was opened from a list.
 * Closing a layer (×, Escape, Back of the trail) closes the layers above it
 * too, after the guard of an open form; the focus returns to the link that
 * opened it. Render it once, next to the router's pages.
 */
export function LayerHost(props: LayerHostProps): JSX.Element {
  const pyro = usePyro();
  const location = () => pyro.router.location();
  // A string key: the stack changes only when its layers change.
  const key = createMemo(() => readLayers(location().search).map(formatLayer).join('\n'));
  const layers = createMemo(() => (key() ? key().split('\n').map(parseLayer).filter((l): l is LayerEntry => l !== null) : []));

  const hrefOf = (next: LayerEntry[]) => {
    const here = untrack(location);
    return here.pathname + writeLayers(here.search, next);
  };
  const close = (index: number) => void pyro.go(hrefOf(untrack(layers).slice(0, index)));
  const replace = (index: number, entry: LayerEntry) => {
    const next = [...untrack(layers)];
    next[index] = entry;
    return hrefOf(next);
  };

  // The focus returns to the element that opened a layer when it closes.
  const openers: (Element | null)[] = [];
  createEffect(
    () => layers().length,
    (count, previous) => {
      const before = previous ?? 0;
      if (count > before) {
        for (let i = before; i < count; i += 1) openers[i] = i === count - 1 && typeof document !== 'undefined' ? document.activeElement : null;
      } else if (count < before) {
        const opener = openers[count];
        openers.length = count;
        if (opener instanceof HTMLElement && opener.isConnected) setTimeout(() => opener.focus(), 0);
      }
    },
  );

  const titleOf = (url: string) => matchRoute(props.routes, url)?.route.title ?? '';
  // The label of each layer's record (`titleLayer`), by the layer's place.
  const [labels, setLabels] = createSignal<Record<number, () => string | undefined>>({}, { ownedWrite: true });
  const setLabel = (index: number) => (label: (() => string | undefined) | null) =>
    setLabels((current) => {
      if (label === null) {
        const next = { ...current };
        delete next[index];
        return next;
      }
      return current[index] ? current : { ...current, [index]: label };
    });
  // A layer's title: its record's label, else its route's title.
  const layerTitle = (index: number, entry: LayerEntry) => labels()[index]?.() || titleOf(entry.url);
  const trail = (index: number): DialogCrumb[] => {
    const crumbs: DialogCrumb[] = [];
    const page = titleOf(location().pathname);
    if (page) crumbs.push({ label: page, onSelect: () => close(0) });
    layers()
      .slice(0, index)
      .forEach((entry, q) => {
        const label = layerTitle(q, entry);
        if (label) crumbs.push({ label, onSelect: () => close(q + 1) });
      });
    return crumbs;
  };

  return (
    <For each={layers()} keyed={false}>
      {(entry, index) => (
        <Layer
          entry={entry}
          index={index}
          routes={props.routes}
          title={layerTitle(index, entry())}
          trail={trail(index)}
          setLabel={setLabel(index)}
          close={() => close(index)}
          replace={(next, options) => void pyro.go(replace(index, next), options)}
          navigate={(next, options) => pyro.router.navigate(replace(index, next), options)}
        />
      )}
    </For>
  );
}

interface LayerProps {
  entry: () => LayerEntry;
  index: number;
  routes: LayerRoute[];
  title: string;
  trail: DialogCrumb[];
  /** Sets the label of the layer's record (`titleLayer`). */
  setLabel: (label: (() => string | undefined) | null) => void;
  close: () => void;
  /** Puts another entry in this layer's place, after the guard. */
  replace: (entry: LayerEntry, options?: { replace?: boolean }) => void;
  /** Puts another entry in this layer's place at once (a change of its own query). */
  navigate: (entry: LayerEntry, options?: { replace?: boolean }) => void;
}

function Layer(props: LayerProps): JSX.Element {
  const pyro = usePyro();
  const ui = pyro.components;
  const path = createMemo(() => pathOf(props.entry().url));

  // The layer's own URL: its list values (a tab, a sort) read and write it.
  const router: RouterAdapter = {
    location: () => {
      const [pathname, query] = props.entry().url.split('?');
      return { pathname, search: query ? `?${query}` : '' };
    },
    navigate: (href, options) => {
      if (pathOf(href) === untrack(path)) props.navigate({ ...untrack(props.entry), url: href }, options);
      else pyro.router.navigate(href, options);
    },
  };

  const place = createMemo(() => {
    const from = props.entry().from;
    const list = from ? listOf(from) : undefined;
    if (!list) return null;
    const pager = list.page?.()?.value();
    return placeOf(props.entry().url, list.rows(), pager ? { page: pager.page, size: pager.size } : undefined, list.count());
  });

  // Next at the end of a page turns the page of the list, then opens its
  // first record (Previous: the last record of the page before).
  const [turning, setTurning] = createSignal<'first' | 'last' | null>(null);
  const open = (id: string) => {
    const current = untrack(place);
    const list = untrack(() => listOf(props.entry().from ?? ''));
    if (!current || !list) return;
    const row = list.rows()[current.index];
    props.replace({ ...untrack(props.entry), url: swapRecord(untrack(props.entry).url, row.id, id) }, { replace: true });
  };
  // The page before the turn: the record of this layer, and the ids of the
  // rows, which must change before the layer opens the new page's record
  // (the rows are a store: the list keeps its identity).
  let turned: { from: string; ids: string } | null = null;
  const idsOf = (rows: { id: string }[]): string => rows.map((row) => row.id).join('\n');
  const turn = (to: 'first' | 'last') => {
    const list = untrack(() => listOf(props.entry().from ?? ''));
    const pager = list?.page?.();
    const current = untrack(place);
    if (!list || !pager || !current) return;
    const value = untrack(pager.value);
    const rows = untrack(list.rows);
    turned = { from: rows[current.index].id, ids: idsOf(rows) };
    setTurning(to);
    pager.set({ ...value, page: value.page + (to === 'first' ? 1 : -1) });
  };
  createEffect(
    () => {
      const to = turning();
      const list = props.entry().from ? listOf(props.entry().from!) : undefined;
      if (!to || !list || list.busy?.()) return null;
      const rows = list.rows();
      if (!turned || idsOf(rows) === turned.ids) return null;
      const row = to === 'first' ? rows[0] : rows[rows.length - 1];
      return row ? row.id : null;
    },
    (id) => {
      if (!id || !turned) return;
      const from = turned.from;
      turned = null;
      setTurning(null);
      props.replace({ ...untrack(props.entry), url: swapRecord(untrack(props.entry).url, from, id) }, { replace: true });
    },
  );

  const previous = () => {
    const p = untrack(place);
    if (p?.previous) open(p.previous.id);
    else if (p?.previousPage) turn('last');
  };
  const next = () => {
    const p = untrack(place);
    if (p?.next) open(p.next.id);
    else if (p?.nextPage) turn('first');
  };

  const navigation = (
    <Show when={place()}>
      {(p) => (
        <span role="group" aria-label={pyro.m('recordNavigation')} data-part="record-navigation">
          <ui.IconButton
            icon="chevron-up"
            label={pyro.m('previousRecord')}
            size="sm"
            disabled={!p().previous && !p().previousPage}
            busy={turning() === 'last'}
            onClick={previous}
            ref={commandRef(COMMANDS.recordPrevious)}
          />
          <Show when={p().count !== undefined}>
            <span data-part="record-position">{pyro.m('recordPosition', { position: p().position, count: p().count ?? 0 })}</span>
          </Show>
          <ui.IconButton
            icon="chevron-down"
            label={pyro.m('nextRecord')}
            size="sm"
            disabled={!p().next && !p().nextPage}
            busy={turning() === 'first'}
            onClick={next}
            ref={commandRef(COMMANDS.recordNext)}
          />
        </span>
      )}
    </Show>
  );

  // The component of the route, again when the path changes (Previous and
  // Next), not when the layer's own query does.
  const content = (
    <Show when={path()} keyed>
      {(current) => {
        const found = matchRoute(props.routes, current);
        return found ? (
          <Depth value={props.index + 1}>
            <LayerLabel value={props.setLabel}>
              <RouterScope router={router}>
                {/* A layer opens a page by its URL too: the same check as the page. */}
                <PageAccess route={found.route.path}>{found.route.component({ params: found.params })}</PageAccess>
              </RouterScope>
            </LayerLabel>
          </Depth>
        ) : null;
      }}
    </Show>
  );

  const shared = {
    open: true,
    get title() {
      return props.title;
    },
    get trail() {
      return props.trail;
    },
    level: props.index,
    onClose: () => props.close(),
    headerActions: navigation,
  };

  return (
    <Show when={props.entry().open === 'drawer'} fallback={<ui.Dialog {...shared} width="record">{content}</ui.Dialog>}>
      <ui.Drawer {...shared}>{content}</ui.Drawer>
    </Show>
  );
}
