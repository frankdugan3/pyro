// The runtime of the Ash directives of `~PYRO` templates
// (PyroManiac.Template.Ash): the reads and gets that a generated component
// runs in its setup, and the helpers that its generated code calls.
//
//   const readL4C9 = createRead({
//     action: "listBatches",
//     fields: ["id", "batchNumber", { recipe: ["id", "name"] }],
//     filter: () => allOf([{ stage: { notEq: "dumped" } }, f()]),
//     sort: () => sortInput([s(), "-batchNumber"]),
//     page: () => pageOf(pager(), true),
//   });
//
// A read follows its reactive inputs (filter, sort, page, input): a change
// reads again, and the last rows stay on the screen meanwhile.

import { createEffect, createMemo, createProjection, createSignal, getOwner, onCleanup, runWithOwner, untrack } from 'solid-js';
import { useLocale } from '@pyro/solid';
import { usePyro } from './context';
import { withoutNulls } from './nil';
import { createQuery, type Query } from './query';
import { createStamps, holdRecords, stamp, withChanges } from './optimistic';
import { errorMessage, type ReadArgs, type ReadPage, type RpcResult } from './rpc';
import { layerHref, registerList, pagerOf, useLayerDepth, type LayerOpen } from './layers';
import { followLive } from './live';
import { englishMessages, useMessages, type Messages } from './messages';
import { dismissToast, toast, toastShown } from './pyro';
import { laneKeyOf, lanePagesOf, NIL, type LanePage, type LanePages } from './board';
import type { BulkChange, Change } from './realtime';
import type { Selection } from './types';
import { createDays, zoneDay, createGroups, createItemPresence, createLanes, createTree, groupedRows, itemsOf, rangeFilter, type TreeMove } from './views';

/** The `page` of an AshTypescript read. */
export interface PageInput {
  limit?: number;
  offset?: number;
  after?: string;
  before?: string;
  count?: boolean;
}

/** What reads: the `read` of `Rpc` (the provider's `calls`), or a stand-in in tests. */
export interface ReadCalls {
  read<T = any>(name: string | null, args: ReadArgs): Promise<RpcResult<ReadPage<T>>>;
}

/**
 * Where a record's `label` comes from: `$` is the field of the record whose
 * text is its label (its resource's `default_label`), and each other key a
 * relationship with labels of its own (`{ $: "batchNumber", recipe: { $:
 * "name" } }`).
 */
export interface Labels {
  $?: string;
  [relationship: string]: Labels | string | undefined;
}

export interface ReadOptions {
  /** The AshTypescript RPC function of the action (`listBatches`). */
  action: string;
  /** The resource (`"MyApp.Batch"`): an action on it reads again (`refreshResource`). */
  resource?: string;
  /** The fields to load, in AshTypescript's selection. */
  fields: Selection;
  /** The `label` of each record (`Labels`). */
  labels?: Labels;
  /** The action's arguments. */
  input?: () => Record<string, unknown> | undefined;
  /** The AshTypescript filter (`allOf`, `anyOf`); `undefined` for none. */
  filter?: () => unknown;
  /** Ash's sort input (`"-batchNumber,name"`, `sortInput`). */
  sort?: () => string | undefined;
  /** A page (`pageOf`), or `{ limit: 5 }`. */
  page?: () => PageInput | undefined;
  /** "Load more": the first `pageSize` records, and `pageSize` more on each `loadMore()`. */
  pageSize?: number;
  /** Asks for the count of matching records (with `pageSize`). */
  count?: boolean;
  /** The read waits while it is false (a value it needs is not set yet). */
  enabled?: () => boolean;
  /** The calls; default: the provider's (`usePyro().calls`). */
  calls?: ReadCalls;
  /**
   * The key of the read in its component (`BreweryWeb.BatchesPage:readL34C54`):
   * a layer opened from a link in its rows has Previous and Next in them.
   */
  list?: string;
  /**
   * How the read follows the changes of its resource (`:pm-realtime`), on the
   * channel `channel` (the component's module); needs `resource`.
   */
  realtime?: RealtimeModes;
  /** The channel of the component (`followLive`). */
  channel?: string;
  /**
   * The read of one record (`createGet`): with `notify`, only a change of
   * its record tells the user.
   */
  one?: boolean;
  /** A board (`:pm-lanes`): the rows grouped into lanes, and the move of a card. */
  lanes?: LanesOptions;
  /** A time axis (`:pm-visible-range`): the read limited to the shown days. */
  range?: RangeOptions;
  /** The groups of the items of a time axis (`:pm-group`). */
  group?: GroupOptions;
  /** A tree (a TreeView's read of a resource with a `parent`): its items, and with `move` their moves. */
  tree?: TreeOptions;
  /**
   * Row expansions (a DataTable's `<:expansion>`): the ids of the open rows,
   * which the table's `:pm-bind` value keeps in the URL (`table.open`); each
   * open row is `expanded`. A read in an expansion runs when its row opens
   * (`eager`: for every row at once, `eachItem`).
   */
  expand?: { eager: boolean; open: () => readonly string[] };
}

/**
 * A tree (`PyroManiac.Ordering` with a `parent`): the client names of the
 * parent attribute and of the rank, and with `:pm-reorder` the move action's
 * RPC with the client names of its arguments.
 */
export interface TreeOptions {
  resource: string;
  parent: string;
  /** The rank of an ordered tree; none: the read's sort orders the siblings. */
  rank: string | null;
  move: MoveAction | null;
}

/**
 * The move action of a tree or a board: its RPC function, the client names
 * of its arguments, and for an edit conflict the version attribute
 * (`conflicts version:`) and the read of the record as it is now.
 */
export interface MoveAction {
  rpc: string;
  target: string;
  placement: string;
  version?: string | null;
  read?: string | null;
}

/**
 * The groups of the items of a time axis (`:pm-group={:stage}`): the client
 * name of the attribute that holds an item's group (`field`), and the
 * groups: an enum's `values` in order, or `dynamic` (a `belongs_to`: the
 * related records of the rows, by `relationship`, named by their label).
 */
export interface GroupOptions {
  field: string;
  dynamic: boolean;
  relationship: string | null;
  values: { id: string; label: string }[];
}

/** A group of a time axis's items, as Gantt takes it. */
export interface ItemGroup {
  id: string;
  label: string;
}

/**
 * A board of a resource with `PyroManiac.KanBan` (`:pm-lanes={:stage}`): the
 * client name of the field that holds a card's lane (`field`) and of its
 * rank, the static lanes (`values`) or `dynamic` ones (the companion's
 * `lanes`), and the move action's RPC with the client names of its
 * arguments.
 */
export interface LanesOptions {
  resource: string;
  field: string;
  rank: string;
  dynamic: boolean;
  /** The static lanes, each with its limit of cards (`null`: none). */
  values: { value: string; label: string; limit?: number | null }[];
  /**
   * The cards that a lane reads at first, and on each Load more (`per_lane`
   * of `PyroManiac.KanBan`): each lane (static, or the companion's and "No
   * lane") reads its first cards in rank order, with its count when the
   * action counts (`count`). Without it (and with `rows`), one read of every
   * card.
   */
  perLane?: number;
  count?: boolean;
  move: MoveAction;
  /**
   * Swimlanes (`:pm-swimlanes`): the client name of the row field (`field`), its
   * attribute (the companion's `options` of a `belongs_to`), and the rows:
   * an enum's `values`, or `dynamic` (the related records, named by
   * `relationship`'s label). A move sends the row's value too.
   */
  rows?: { field: string; attribute: string; dynamic: boolean; relationship: string | null; values: { id: string; label: string }[] };
  /**
   * The moves of other users (`presence`): the move action, whose edit
   * topic on the component's channel carries who moves which card and where
   * it would drop.
   */
  presence?: { action: string; channel: string };
  /**
   * Lane management (dynamic lanes): the lane resource, the RPC functions
   * of its actions (null: none), the client name of a lane's name, and the
   * confirmation of a delete.
   */
  manage?: {
    resource: string;
    channel: string;
    create: string | null;
    update: string | null;
    destroy: string | null;
    move: string | null;
    name: string | null;
    confirm: string | null;
    /** The moves of lanes by other users: the lane resource's move action, whose edit topic carries them. */
    presence?: { action: string };
  };
}

/**
 * A read limited to the days that a component shows (`:pm-visible-range`): the
 * client names of the start and the end fields (`end` null: one field),
 * whether the first days are around today (`window`; else the component
 * asks for them), the keys of the component's item that take the days
 * and the title, and the component's period and day that the read keeps.
 */
export interface RangeOptions {
  start: string;
  end: string | null;
  window: boolean;
  item: { start: string; end?: string; title?: string; allDay?: string };
  /** The fields of `start` and `end` that are date-times: bounded by instants in the page's time zone. */
  datetimes?: string[];
  /** The first value of the component's period (`month`, `week`). */
  period?: string;
  /** The prop of the component's day (a Calendar's `date`), today at first. */
  date?: string;
  /**
   * The drags of other users (`presence`): the action of the component's
   * move, whose edit topic on the component's channel carries who drags
   * which item and where it would go.
   */
  presence?: { action: string; channel: string };
}

/** Days, ISO (`2026-11-12`), first and last included. */
export interface DayRange {
  start: string;
  end: string;
}

/** The detail of a card's move (KanbanBoard's `move_card`). */
export interface CardMove {
  id: string;
  target?: string;
  position: 'before' | 'after' | 'last';
  group?: string;
  /** The row of the lane that the card dropped in (swimlanes). */
  row?: string | null;
}

/** A lane of a board, as KanbanBoard takes it. */
export interface BoardLane<T> {
  id: string;
  label: string;
  decoration?: 'neutral' | 'info' | 'success' | 'warning' | 'danger';
  count: number;
  /** The limit of cards of the lane (a work-in-progress limit). */
  limit?: number;
  cards: T[];
  hasMore: boolean;
  loading: boolean;
}

/** A row of a board's swimlanes, as KanbanBoard takes it: its lanes with the row's cards. */
export interface BoardRow<T> {
  id: string;
  label: string;
  count: number;
  lanes: BoardLane<T>[];
}

/**
 * What each kind of change does to a read's rows (`:pm-realtime="create
 * prepend, update replace, destroy remove"`), or `reload: true` (any change
 * reads again), or `notify: true` (any change keeps the rows, and a notice
 * says that they changed, with Reload). A kind that is not given changes
 * nothing. A record is never pushed: `prepend`, `append` and `replace` read
 * the changed record with the read's own filter (so it shows only when it
 * matches, and as the actor may read it), `remove` drops the row.
 */
export interface RealtimeModes {
  reload?: boolean;
  notify?: boolean;
  create?: 'prepend' | 'append' | 'reload' | 'notify';
  update?: 'replace' | 'reload' | 'notify';
  destroy?: 'remove' | 'reload' | 'notify';
}

/** The state of a read. Each field is reactive. */
export interface Read<T> {
  readonly rows: T[];
  /** The count of matching records, when the read asked for it. */
  readonly count: number | undefined;
  /** The first read: no rows yet. */
  readonly loading: boolean;
  /** A read again, with the last rows on the screen. */
  readonly refreshing: boolean;
  /** A change came that the rows do not show (`:pm-realtime="notify"`), until the read runs again (`refetch`). */
  readonly stale: boolean;
  readonly error: string | undefined;
  readonly hasMore: boolean;
  /** The keyset of the page's first record (keyset pagination), the `before` of the page before it. */
  readonly previousPage: string | null;
  /** The keyset of the page's last record (keyset pagination), the `after` of the page after it. */
  readonly nextPage: string | null;
  /** The filter that the read sends now (a selection of every matching record reads it). */
  filter(): unknown;
  /** The arguments of the read's action that it sends now (its aggregates and its export send them too). */
  input(): Record<string, unknown> | undefined;
  /** The sort that the read sends now (`"-brewDate,batchNumber"`), for its export. */
  sort(): string | undefined;
  refetch(): void;
  /** One page more (`pageSize`). */
  loadMore(): void;
  /** The key of the list (`list`, with the depth of its layer), for the layers opened from it. */
  readonly key?: string;
  /** The rows in the lanes of the board (`lanes`), with the moves that wait for the server. */
  readonly lanes: BoardLane<T>[];
  /** The handler of a card's move: moves it at once, and runs the board's move action. */
  onMoveCard(): (move: CardMove) => void;
  /** The handler of a lane's Load more (`perLane`): reads the next cards of the lane. */
  onLoadMore(): (detail: { lane: string }) => void;
  /** The swimlanes of the board (`lanes` with `rows`). */
  boardRows(): BoardRow<T>[];
  /** The results of the search for a row to add (`rows` of a `belongs_to`). */
  rowOptions(): { value: string; label: string }[];
  /** The handler of the search for a row to add: searches the related records. */
  onRowSearch(): (detail: { text: string }) => void;
  /** The handler of a row added: an empty row until a card moves into it. */
  onAddRow(): (detail: { value?: string | null; label?: string | null }) => void;
  /** The cards that other users move now, each with the user (a board's `presence`). */
  moving(): { id: string; user: { id: string; name: string; initials: string } }[];
  /** Where the cards that other users move would drop. */
  remoteDrops(): {
    id: string;
    target?: string;
    position: 'before' | 'after' | 'last';
    group?: string;
    row?: string;
    user: { id: string; name: string; initials: string };
  }[];
  /** The handlers of the user's own move: a card picked up, put down, over a drop place. */
  onPickUp(): (detail: { id: string }) => void;
  onPutDown(): (detail: { id: string }) => void;
  onDropTarget(): (detail: { id: string; target?: string | null; position?: string | null; group?: string | null; row?: string | null }) => void;
  /** The lanes that other users move now, each with the user (dynamic lanes, `presence`). */
  movingLanes(): { id: string; user: { id: string; name: string; initials: string } }[];
  /** The handlers of the user's own move of a lane: picked up, put down. */
  onPickUpLane(): (detail: { id: string }) => void;
  onPutDownLane(): (detail: { id: string }) => void;
  /** Where the lanes that other users move would drop: before or after a lane. */
  remoteLaneDrops(): { id: string; target: string; position: 'before' | 'after'; user: { id: string; name: string; initials: string } }[];
  /** The handler of the drop place of the user's own move of a lane. */
  onLaneDropTarget(): (detail: { id: string; target?: string | null; position?: string | null }) => void;
  /** The items of a time axis that other users drag now, each with the user (`range` with `presence`). */
  movingItems(): { id: string; user: { id: string; name: string; initials: string } }[];
  /** Where the items that other users drag would go: their new start and end. */
  itemDrops(): { id: string; start: string; end: string; user: { id: string; name: string; initials: string } }[];
  /** The handlers of the user's own drag of an item: started, ended, over a new place. */
  onPickUpItem(): (detail: { id: string }) => void;
  onPutDownItem(): (detail: { id: string }) => void;
  onItemDropTarget(): (detail: { id: string; start?: string | null; end?: string | null }) => void;
  /** Lane management: add (when the user may), rename, leave the name, move, a lane's menu. */
  onAddLane(): ((detail: { name: string }) => void) | undefined;
  onRenameLane(): (detail: { lane: string; name: string }) => void;
  onCancelRename(): () => void;
  onMoveLane(): ((detail: { id: string; target: string; position: 'before' | 'after' }) => void) | undefined;
  onLaneMenu(): (detail: { lane: string; item: string }) => void;
  /** The handler of a tree item's toggle (`tree`): opens or closes it. */
  onToggle(): (detail: { id: string; expanded: boolean }) => void;
  /** The handler of a tree item's move (`tree` with `:pm-reorder`). */
  onMove(): (move: TreeMove) => void;
  /** The rows as the items of a time axis (`range`): with their days and title. */
  readonly items: any[];
  /** The days whose rows are loaded (`range`). */
  range(): DayRange | undefined;
  /** The handler of the component's `range` event: reads these days. */
  onRange(): (days: DayRange) => void;
  /** A value of the component that the read keeps (`period`, `date`). */
  view(name: string): any;
  /** The handler of the event that changes it: the detail's `key`. */
  onView(name: string, key: string): (detail: any) => void;
  /** The groups of the items (`group`), in order. */
  groups(): ItemGroup[];
  /** The ids of the closed groups. */
  collapsed(): string[];
  /** The handler of a group's toggle: opens or closes it. */
  onGroupToggle(): (detail: { id: string }) => void;
}

export interface GetOptions {
  action: string;
  resource?: string;
  fields: Selection;
  labels?: Labels;
  input?: () => Record<string, unknown> | undefined;
  /** The filter that finds the record (its `get_by` fields). */
  filter?: () => unknown;
  page?: () => PageInput | undefined;
  enabled?: () => boolean;
  calls?: ReadCalls;
  /** How the record follows its changes (`:pm-realtime` beside a `:pm-get`: `update replace`, `destroy remove`, `reload` or `notify`). */
  realtime?: RealtimeModes;
  /** The channel of the component (`followLive`). */
  channel?: string;
}

/** The state of a get. Each field is reactive. */
export interface Get<T> {
  readonly record: T | undefined;
  /** The record is there. */
  readonly found: boolean;
  readonly loading: boolean;
  /** The record changed since it was read (`:pm-realtime="notify"`), until it is read again (`refetch`). */
  readonly stale: boolean;
  readonly error: string | undefined;
  refetch(): void;
}

class ReadError extends Error {}

function callsOf(given: ReadCalls | undefined): ReadCalls {
  if (given) return given;
  const pyro = usePyro();
  if (!pyro) throw new Error('PyroManiac.Solid: a read needs the PyroManiacProvider (or `calls`).');
  return pyro.calls;
}

async function run<T>(calls: ReadCalls, action: string, args: ReadArgs): Promise<ReadPage<T>> {
  const result = await calls.read<T>(action, args);
  if (!result.success) throw new ReadError(result.errors.length ? errorMessage(result.errors[0]) : 'The read failed.');
  return result.data;
}

/** `value` (a record, or a list of them) with the `label` of each record of `labels`. */
export function withLabels(value: unknown, labels: Labels | undefined): unknown {
  if (!labels || value === null || value === undefined) return value;
  if (Array.isArray(value)) return value.map((item) => withLabels(item, labels));
  if (typeof value !== 'object') return value;
  const record = { ...(value as Record<string, unknown>) };
  for (const [key, inner] of Object.entries(labels)) {
    if (key === '$') {
      const text = record[inner as string];
      record.label = text === null || text === undefined ? '' : String(text);
    } else if (inner && typeof inner === 'object') {
      record[key] = withLabels(record[key], inner);
    }
  }
  return record;
}

// A value of AshTypescript with each `null` as `undefined` (`./nil`).
export { withoutNulls };

// The reads of each resource that are on the screen, for `refreshResource`.
const reads = new Map<string, Set<() => void>>();

/** Reads every read and get of `resource` again (after an action changed it). */
export function refreshResource(resource: string): void {
  for (const refetch of reads.get(resource) ?? []) refetch();
}

/** Calls `refetch` on each `refreshResource(resource)` while the owner lives (an aggregate of a read). */
export function onRefresh(resource: string, refetch: () => void): void {
  const set = reads.get(resource) ?? new Set();
  reads.set(resource, set);
  set.add(refetch);
  if (getOwner()) onCleanup(() => set.delete(refetch));
}

// The popovers that the browser opened at least once, by id.
const popovers = new Map<string, { opened: () => boolean; open: () => void }>();
let listening = false;

/**
 * Whether the popover with `id` (a Popover that a button's
 * `popovertarget` opens, without `open`) has opened once: its reads wait
 * for it. The browser's `toggle` event of the popover tells it.
 */
export function popoverOpened(id: string): boolean {
  let entry = popovers.get(id);
  if (!entry) {
    // Owned by no computation: it outlives the read that first asks.
    const [opened, setOpened] = runWithOwner(null, () => createSignal(false));
    entry = { opened, open: () => setOpened(true) };
    popovers.set(id, entry);
  }
  if (!listening && typeof document !== 'undefined') {
    listening = true;
    // `toggle` does not bubble: the document hears it in the capture phase.
    document.addEventListener(
      'toggle',
      (event) => {
        const target = event.target;
        if (!(target instanceof HTMLElement) || !target.id) return;
        if ((event as ToggleEvent).newState === 'open') popovers.get(target.id)?.open();
      },
      true,
    );
  }
  return entry.opened();
}

const messageOf = (error: unknown): string | undefined =>
  error === null || error === undefined ? undefined : error instanceof Error ? error.message : String(error);

/** A list of records through an AshTypescript RPC read. */
export function createRead<T = Record<string, any>>(options: ReadOptions): Read<T> {
  const calls = callsOf(options.calls);
  const [size, setSize] = createSignal(options.pageSize ?? 0);
  // The page's time zone: the days of a date-time range start at its
  // midnights, and today is the page's day, not the browser's.
  const zone = options.range ? useLocale().timeZone : undefined;
  const days = options.range ? createDays(options.range, () => zoneDay(new Date(), zone?.())) : null;

  // A board that reads its lanes page by page (`perLane`, without rows): one
  // read of each lane. Its lanes are static, or the companion's (dynamic:
  // the board gives them when they come, and the read waits for them; one
  // more read for "No lane"). A read again of the same arguments reads as
  // many cards of each lane as it shows (Load more), the first read `perLane`.
  const paged = options.lanes?.perLane && !options.lanes.rows ? options.lanes : undefined;
  const [laneValues, setLaneValues] = createSignal<unknown[] | null>(
    paged && !paged.dynamic ? paged.values.map((v) => v.value) : null,
  );

  // The arguments as text: a change of a value reads again, the same value
  // does not. A range read waits for its days, a board for its lanes.
  const key = createMemo(() => {
    if (options.enabled && !options.enabled()) return null;
    if (paged && laneValues() === null) return null;
    const wanted = days?.wanted();
    if (days && !wanted) return null;
    const sort = options.sort?.();
    const page: PageInput | undefined =
      options.pageSize !== undefined ? { limit: size(), ...(options.count ? { count: true } : {}) } : options.page?.();
    const filter = options.filter?.();
    return JSON.stringify({
      input: options.input?.(),
      filter: wanted && options.range ? allOf([filter, rangeFilter(wanted, options.range, zone?.())]) : filter,
      sort: sort ? sort.split(',') : undefined,
      page,
      ...(wanted ? { days: wanted } : {}),
    });
  });

  const stamps = createStamps();
  const labelled = (rows: T[]): T[] => {
    const results = withoutNulls(rows);
    return options.labels ? (withLabels(results, options.labels) as T[]) : results;
  };
  let lastText: string | null = null;
  let shownPage: () => unknown = () => undefined;
  // `notify`: the changes that the rows do not show, until a read that
  // started after the last of them.
  const [stale, setStale] = createSignal(false);
  let changes = 0;
  const fetched = createQuery<string, ReadPage<T>>(key, (text) => {
    const { days: asked, ...args } = JSON.parse(text) as Omit<ReadArgs, 'fields'> & { days?: DayRange };
    const at = stamp();
    const seen = changes;
    const before = text === lastText ? lanePagesOf(untrack(shownPage)) : undefined;
    lastText = text;
    const read = paged
      ? readLanes<T>(paged, untrack(laneValues) ?? [], args, before, (laneArgs) =>
          run<T>(calls, options.action, { ...laneArgs, fields: options.fields }),
        )
      : run<T>(calls, options.action, { ...args, fields: options.fields });
    return read.then((page) => {
      if (asked) days?.setLoaded(asked);
      stamps.loaded(at);
      if (seen === changes && untrack(stale)) setStale(false);
      return { ...page, results: labelled(page.results) };
    });
  });
  shownPage = fetched.data;

  // Load more of a lane (`perLane`): its next cards, after the last that
  // it read, added to the read's rows.
  const [loadingLanes, setLoadingLanes] = createSignal<string[]>([]);
  const loadLane = (lane: string) => {
    const text = untrack(key);
    const page = lanePagesOf(untrack(fetched.data))?.[lane];
    const value = paged?.dynamic && lane === NIL ? null : untrack(laneValues)?.find((v) => laneKeyOf(v) === lane);
    if (!paged || text === null || !page?.hasMore || value === undefined || untrack(loadingLanes).includes(lane)) return;
    const args = JSON.parse(text) as Omit<ReadArgs, 'fields'>;
    setLoadingLanes((list) => [...list, lane]);
    const limit = paged.perLane!;
    void run<T>(calls, options.action, {
      ...args,
      filter: allOf([args.filter, laneFilter(paged.field, value)]),
      page: page.nextPage ? { limit, after: page.nextPage } : { limit, offset: page.ids.length },
      fields: options.fields,
    })
      .then((next) => {
        if (untrack(key) !== text) return;
        fetched.mutate((current) => current && withLanePage(current, lane, labelled(next.results), next, paged.rank));
      })
      .finally(() => setLoadingLanes((list) => list.filter((key) => key !== lane)));
  };

  // The rows on the screen: the read's, with the pending changes of the
  // actions on its resource (`optimistic.ts`).
  const resource = options.resource;
  const shown = createMemo(() => {
    const page = fetched.data();
    if (!page || !resource) return page;
    const results = withChanges(resource, page.results);
    if (results === page.results) return page;
    const removed = page.results.length - results.length;
    const originals = new Set<T>(page.results);
    const relabeled = options.labels ? results.map((row) => (originals.has(row) ? row : (withLabels(row, options.labels) as T))) : results;
    return { ...page, results: relabeled, count: typeof page.count === 'number' ? page.count - removed : page.count };
  });
  const query: Query<ReadPage<T>> = { ...fetched, data: shown };

  if (resource) {
    const refetch = () => query.refetch();
    const set = reads.get(resource) ?? new Set();
    reads.set(resource, set);
    set.add(refetch);
    if (getOwner()) onCleanup(() => set.delete(refetch));

    holdRecords(resource, {
      patch: (id, fields, at) => {
        if (!untrack(fetched.data)?.results.some((row) => idOf(row) === id) || !stamps.newer(id, at)) return;
        fetched.mutate((page) => page && patchPage(page, id, fields, options.labels));
      },
      find: (id) => {
        const record = untrack(fetched.data)?.results.find((row) => idOf(row) === id) as Record<string, unknown> | undefined;
        return record && { record, at: stamps.of(id) };
      },
    });
  }

  if (options.realtime && resource) {
    const notified = () => {
      changes += 1;
      setStale(true);
    };
    const m = (getOwner() ? useMessages() : englishMessages).m;
    followRealtime(options, resource, options.realtime, key, fetched, calls, stamps, { stale, notified, m });
  }

  const listKey = options.list ? `${getOwner() ? useLayerDepth() : 0}:${options.list}` : undefined;

  // A grouped list without a range (a DataTable's `:pm-group`): each row has
  // its `group` (`''`: none).
  const grouped =
    options.group && !options.range
      ? createMemo(() => groupedRows((query.data()?.results ?? []) as Record<string, unknown>[], options.group!) as T[])
      : null;

  // The open rows of the expansions (the table's value): each `expanded`.
  const expand = options.expand;
  const base = (): T[] => (grouped ? grouped() : (query.data()?.results ?? []));
  const withExpanded = expand
    ? createMemo(() => {
        const open = new Set(expand.open());
        const rows = base();
        if (open.size === 0) return rows;
        return rows.map((row) => {
          const id = idOf(row);
          return id !== undefined && open.has(id) ? ({ ...(row as object), expanded: true } as T) : row;
        });
      })
    : null;

  const read: Read<T> = {
    key: listKey,
    get rows() {
      return shownRows;
    },
    get count() {
      return query.data()?.count ?? undefined;
    },
    get loading() {
      return query.loading();
    },
    get refreshing() {
      return query.refreshing();
    },
    get stale() {
      return stale();
    },
    get error() {
      return messageOf(query.error());
    },
    get hasMore() {
      return Boolean(query.data()?.hasMore);
    },
    get previousPage() {
      return query.data()?.previousPage ?? null;
    },
    get nextPage() {
      return query.data()?.nextPage ?? null;
    },
    filter: () => options.filter?.(),
    input: () => options.input?.(),
    sort: () => options.sort?.(),
    refetch: () => query.refetch(),
    loadMore: () => {
      if (options.pageSize) setSize((n) => n + options.pageSize!);
    },
    get lanes() {
      return shownLanes;
    },
    onMoveCard: () => (move) => board?.move(move),
    onLoadMore: () => (detail) => loadLane(detail.lane),
    boardRows: () => shownBoardRows,
    rowOptions: () => board?.rowOptions() ?? [],
    onRowSearch: () => (detail) => board?.searchRows(detail.text),
    onAddRow: () => (detail) => board?.addRow(detail),
    moving: () => board?.moving() ?? [],
    remoteDrops: () => board?.remoteDrops() ?? [],
    onPickUp: () => (detail) => board?.pickUp(detail),
    onPutDown: () => () => board?.putDown(),
    onDropTarget: () => (detail) => board?.dropTarget(detail),
    movingLanes: () => board?.movingLanes() ?? [],
    onPickUpLane: () => (detail) => board?.pickUpLane(detail),
    onPutDownLane: () => () => board?.putDownLane(),
    remoteLaneDrops: () => board?.remoteLaneDrops() ?? [],
    onLaneDropTarget: () => (detail) => board?.laneDropTarget(detail),
    movingItems: () => itemPresence?.moving() ?? [],
    itemDrops: () => itemPresence?.drops() ?? [],
    onPickUpItem: () => (detail) => itemPresence?.pickUp(detail),
    onPutDownItem: () => () => itemPresence?.putDown(),
    onItemDropTarget: () => (detail) => itemPresence?.dropTarget(detail),
    onAddLane: () => (board?.canCreate() ? (detail) => board.addLane(detail) : undefined),
    onRenameLane: () => (detail) => board?.renameLane(detail),
    onCancelRename: () => () => board?.cancelRename(),
    onMoveLane: () => (board?.canMoveLanes() ? (detail) => board.moveLane(detail) : undefined),
    onLaneMenu: () => (detail) => board?.laneMenu(detail),
    get items() {
      return shownItems;
    },
    onToggle: () => (detail) => tree?.toggle(detail),
    onMove: () => (move) => tree?.move(move),
    groups: () => grouping?.groups(read.rows as Record<string, unknown>[]) ?? [],
    collapsed: () => grouping?.collapsed() ?? [],
    onGroupToggle: () => (detail) => grouping?.toggle(detail.id),
    range: () => days?.loaded(),
    onRange: () => (asked) => days?.setWanted({ start: asked.start, end: asked.end }),
    view: (name) => days?.view(name),
    onView: (name, key) => (detail) => days?.setView(name, (detail as Record<string, unknown> | undefined)?.[key]),
  };

  // The companion's lanes of a dynamic board that reads page by page: the
  // first read waits for them; a lane added or gone reads every lane again.
  const lanesKnown = (values: unknown[]) => {
    if (!paged?.dynamic) return;
    const was = untrack(laneValues);
    setLaneValues(values);
    const keys = (list: unknown[]) => list.map(laneKeyOf).sort().join('\n');
    if (was !== null && keys(was) !== keys(values)) fetched.refetch();
  };
  const board = options.lanes
    ? createLanes<T>(options.lanes, query, () => read.loading, calls, { loading: (lane) => loadingLanes().includes(lane), lanes: lanesKnown })
    : null;
  const grouping = options.group ? createGroups(options.group) : null;
  const itemPresence = options.range?.presence ? createItemPresence(options.resource, options.range.presence) : null;
  const tree = options.tree ? createTree<T>(options.tree, query, calls) : null;

  // The records on the screen are stores, reconciled by id: a record that
  // changes (an optimistic change, an action's answer, a realtime change)
  // keeps its identity and its fields change in place. A component renders
  // a slot's content once for its record, untracked, and the content reads
  // the fields where it shows them, so it updates instead of being made
  // again (a link in it keeps the focus).
  const shownRows = createProjection<T[]>(() => (withExpanded ? withExpanded() : base()), [], { key: 'id' });
  const shownItems = createProjection<any[]>(
    () => (tree ? tree.items() : options.range ? itemsOf(shownRows as Record<string, unknown>[], options.range, options.group) : []),
    [],
    { key: 'id' },
  );
  const shownLanes = createProjection<BoardLane<T>[]>(() => (board ? board.lanes() : []), [], { key: 'id' });
  const shownBoardRows = createProjection<BoardRow<T>[]>(() => board?.boardRows() ?? [], [], { key: 'id' });

  if (listKey && getOwner()) {
    registerList(listKey, {
      rows: () => read.rows as unknown as { id: string }[],
      count: () => read.count,
      page: () => pagerOf(read),
      busy: () => read.loading || read.refreshing,
    });
  }

  return read;
}

const idOf = (row: unknown): string | undefined => {
  const id = (row as { id?: unknown } | null | undefined)?.id;
  return id === undefined || id === null ? undefined : String(id);
};

/**
 * A page with the fields of a record that the server gave (an action's
 * answer): the row with its id takes them; `null` drops it.
 */
function patchPage<T>(page: ReadPage<T>, id: string, fields: Record<string, unknown> | null, labels: Labels | undefined): ReadPage<T> {
  if (fields === null) {
    const results = page.results.filter((row) => idOf(row) !== id);
    const removed = page.results.length - results.length;
    return { ...page, results, count: typeof page.count === 'number' ? page.count - removed : page.count };
  }
  const given = withoutNulls(fields);
  const results = page.results.map((row) => {
    if (idOf(row) !== id) return row;
    const next = { ...(row as Record<string, unknown>), ...given };
    return (labels ? withLabels(next, labels) : next) as T;
  });
  return { ...page, results };
}

const rankText = (row: unknown, rank: string): string | null => {
  const value = (row as Record<string, unknown> | null | undefined)?.[rank];
  return value === null || value === undefined ? null : String(value);
};

/** The filter of a lane's cards: its value, or none ("No lane"). */
const laneFilter = (field: string, value: unknown): Record<string, unknown> =>
  value === null ? { [field]: { isNil: true } } : { [field]: { eq: value } };

/**
 * The read of a board's lanes page by page (`perLane`): each lane's first
 * cards in the read's order (the rank first), with its count when the
 * action counts; a lane of `before` (a read again) reads as many as it read
 * then. `values` are the lanes' values (the static lanes', or the
 * companion's); dynamic lanes read "No lane" too. One page of every card,
 * with the pages of the lanes (`LanePages`).
 */
export async function readLanes<T>(
  lanes: LanesOptions,
  values: unknown[],
  args: Omit<ReadArgs, 'fields'>,
  before: LanePages | undefined,
  read: (args: Omit<ReadArgs, 'fields'>) => Promise<ReadPage<T>>,
): Promise<ReadPage<T> & { lanes: LanePages }> {
  const all = lanes.dynamic ? [...values, null] : values;
  const pages = await Promise.all(
    all.map((value) => {
      const limit = Math.max(lanes.perLane ?? 0, before?.[laneKeyOf(value)]?.ids.length ?? 0);
      return read({
        ...args,
        filter: allOf([args.filter, laneFilter(lanes.field, value)]),
        page: { limit, ...(lanes.count ? { count: true } : {}) },
      });
    }),
  );
  const byLane: LanePages = {};
  all.forEach((value, index) => {
    const page = pages[index];
    byLane[laneKeyOf(value)] = {
      count: typeof page.count === 'number' ? page.count : null,
      hasMore: page.hasMore,
      nextPage: page.nextPage,
      ids: page.results.map((row) => String((row as { id?: unknown }).id)),
      last: rankText(page.results[page.results.length - 1], lanes.rank),
    };
  });
  const results = pages.flatMap((page) => page.results);
  const counted = pages.every((page) => typeof page.count === 'number');
  return {
    results,
    count: counted ? pages.reduce((n, page) => n + (page.count ?? 0), 0) : null,
    hasMore: false,
    nextPage: null,
    previousPage: null,
    lanes: byLane,
  };
}

/** A read's page with the next cards of a lane (Load more): the rows that it has not yet, and the lane's page after them. */
function withLanePage<T>(page: ReadPage<T>, lane: string, rows: T[], next: ReadPage<T>, rank: string): ReadPage<T> & { lanes?: LanePages } {
  const lanes = lanePagesOf(page);
  const before = lanes?.[lane];
  if (!lanes || !before) return page;
  const have = new Set(page.results.map((row) => idOf(row)));
  const added = rows.filter((row) => !have.has(idOf(row)));
  const after: LanePage = {
    ...before,
    hasMore: next.hasMore,
    nextPage: next.nextPage,
    ids: [...before.ids, ...added.map((row) => String(idOf(row)))],
    last: rows.length ? rankText(rows[rows.length - 1], rank) : before.last,
  };
  return { ...page, results: [...page.results, ...added], lanes: { ...lanes, [lane]: after } };
}

// The reads with a notice of `notify` (`:pm-realtime="notify"`), by the
// notice: one notice for the reads of a resource on a component's channel,
// whose Reload reads each of them again.
const notices = new Map<string, Set<() => void>>();

/** Shows the notice `id` for a read that changed (once while it shows); its Reload reads the reads of the notice again. */
function showNotice(id: string, reload: () => void, message: string, label: string): void {
  const reads = notices.get(id) ?? new Set();
  notices.set(id, reads);
  reads.add(reload);
  if (toastShown(id)) return;
  toast({
    id,
    decoration: 'info',
    message,
    action: {
      label,
      onClick: () => {
        notices.delete(id);
        dismissToast(id);
        reads.forEach((again) => again());
      },
    },
  });
}

/** The read no longer needs the notice `id` (it read again, or is gone): the last one closes it. */
function dropNotice(id: string, reload: () => void): void {
  const reads = notices.get(id);
  if (!reads?.delete(reload) || reads.size > 0) return;
  notices.delete(id);
  dismissToast(id);
}

/** The state of `notify`: whether the rows miss a change, the setter, and the messages. */
interface Notify {
  stale: () => boolean;
  notified: () => void;
  m: Messages['m'];
}

/**
 * Applies the changes of a read's resource to its rows (`RealtimeModes`).
 * The reads again of a burst of changes wait a little, as one; so does
 * the notice of `notify`, which keeps the rows and shows one notice with
 * Reload (a change while it shows adds none).
 */
function followRealtime<T>(
  options: ReadOptions,
  resource: string,
  modes: RealtimeModes,
  key: () => string | null,
  query: Query<ReadPage<T>>,
  calls: ReadCalls,
  stamps: ReturnType<typeof createStamps>,
  notify: Notify,
): void {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const reload = () => {
    clearTimeout(timer);
    timer = setTimeout(() => query.refetch(), 50);
  };
  if (getOwner()) onCleanup(() => clearTimeout(timer));

  const noticeId = `pyro-realtime-${options.channel ?? 'app'}-${resource}`;
  const again = () => query.refetch();
  let noticeTimer: ReturnType<typeof setTimeout> | undefined;
  const notified = () => {
    notify.notified();
    clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => {
      if (!untrack(notify.stale)) return;
      const message = notify.m(options.one ? 'recordHasChanges' : 'listChanged');
      showNotice(noticeId, again, message, notify.m('reload'));
    }, 50);
  };
  // Read again (Reload, or any other read): the notice is no longer this read's.
  if (getOwner() && (modes.notify || Object.values(modes).includes('notify'))) {
    createEffect(notify.stale, (isStale) => {
      if (!isStale) dropNotice(noticeId, again);
    });
    onCleanup(() => {
      clearTimeout(noticeTimer);
      dropNotice(noticeId, again);
    });
  }

  const has = (id: string) => (query.data()?.results ?? []).some((row) => idOf(row) === id);
  // A board that reads its lanes page by page counts the cards that it
  // does not show: a change of one of them reads again.
  const counted = Boolean(options.lanes?.perLane && !options.lanes.rows);
  const unknown = () => (counted ? reload() : undefined);

  // The changed record as the read reads it: its filter and the id.
  const readOne = async (id: string): Promise<T | undefined> => {
    const text = key();
    if (text === null) return undefined;
    const args = JSON.parse(text) as Omit<ReadArgs, 'fields'>;
    const page = await run<T>(calls, options.action, {
      input: args.input,
      filter: allOf([args.filter, { id: { eq: id } }]),
      page: args.page ? { limit: 1 } : undefined,
      fields: options.fields,
    });
    const rows = withoutNulls(page.results);
    const labeled = options.labels ? (withLabels(rows, options.labels) as T[]) : rows;
    return labeled[0];
  };

  const change = (change: Change) => {
    const id = change.id === null || change.id === undefined ? undefined : String(change.id);
    const mode = modes.reload ? 'reload' : modes.notify ? 'notify' : modes[change.type as 'create' | 'update' | 'destroy'];
    if (!mode) return;
    // A get: a change of another record is not its.
    if (mode === 'notify') return options.one && id !== undefined && !has(id) ? undefined : notified();
    if (mode === 'reload' || id === undefined) return reload();

    if (mode === 'remove') {
      if (!has(id)) return unknown();
      stamps.newer(id, stamp());
      query.mutate((page) =>
        page && {
          ...page,
          results: page.results.filter((row) => idOf(row) !== id),
          count: typeof page.count === 'number' ? page.count - 1 : page.count,
        },
      );
      return;
    }

    if (mode === 'replace') {
      if (!has(id)) return unknown();
      const at = stamp();
      void readOne(id).then(
        (row) =>
          stamps.newer(id, at) &&
          query.mutate((page) => {
            if (!page) return page;
            // No longer in the read (its filter, or the actor's policies): out.
            if (row === undefined) {
              return {
                ...page,
                results: page.results.filter((r) => idOf(r) !== id),
                count: typeof page.count === 'number' ? page.count - 1 : page.count,
              };
            }
            return { ...page, results: page.results.map((r) => (idOf(r) === id ? row : r)) };
          }),
        () => reload(),
      );
      return;
    }

    // `prepend` or `append` a new record that the read matches: at the start
    // of the first page, or at the end of the last; elsewhere only the count.
    if (has(id)) return;
    void readOne(id).then(
      (row) => {
        if (row === undefined) return;
        const text = key();
        const args = text === null ? {} : (JSON.parse(text) as { page?: PageInput });
        query.mutate((page) => {
          if (!page || page.results.some((r) => idOf(r) === id)) return page;
          const count = typeof page.count === 'number' ? page.count + 1 : page.count;
          const limit = args.page?.limit;
          if (mode === 'prepend' && !args.page?.offset && !args.page?.after && !args.page?.before) {
            const results = [row, ...page.results];
            const over = limit !== undefined && results.length > limit;
            return { ...page, count, results: over ? results.slice(0, limit) : results, hasMore: page.hasMore || over };
          }
          if (mode === 'append' && !page.hasMore && (limit === undefined || page.results.length < limit)) {
            return { ...page, count, results: [...page.results, row] };
          }
          return { ...page, count };
        });
      },
      () => reload(),
    );
  };

  const bulk = (bulk: BulkChange) =>
    modes.notify || modes[bulk.type as 'create' | 'update' | 'destroy'] === 'notify' ? notified() : reload();
  followLive(options.channel ?? 'app', { resource, change, bulk });
}

/**
 * One record through an AshTypescript RPC read: the first that the filter
 * matches (its `get_by` fields; the lowering asks for one row when the
 * action paginates).
 */
export function createGet<T = Record<string, any>>(options: GetOptions): Get<T> {
  const read = createRead<T>({ ...options, one: true });
  return {
    get record() {
      return read.rows[0];
    },
    get found() {
      return read.rows.length > 0;
    },
    get loading() {
      return read.loading;
    },
    get stale() {
      return read.stale;
    },
    get error() {
      return read.error;
    },
    refetch: () => read.refetch(),
  };
}

/**
 * The rows of a read as a list that stays the same object: reading it (its
 * length, an item, `map`) reads the current rows, so a `<For each={rows}>`
 * follows the read.
 */
export function rowsOf<T>(read: Read<T>): T[] {
  return new Proxy([] as T[], {
    get(_target, property) {
      const rows = read.rows;
      const value = Reflect.get(rows, property, rows);
      return typeof value === 'function' ? value.bind(rows) : value;
    },
    has: (_target, property) => Reflect.has(read.rows, property),
    ownKeys: () => Reflect.ownKeys(read.rows),
    getOwnPropertyDescriptor: (_target, property) => {
      const descriptor = Reflect.getOwnPropertyDescriptor(read.rows, property);
      return descriptor && property !== 'length' ? { ...descriptor, configurable: true } : descriptor;
    },
  });
}

/**
 * The record of a get as an object that stays the same: each field reads
 * the current record (`undefined` before it is found).
 */
export function recordOf<T extends object>(get: Get<T>): T {
  return new Proxy({} as T, {
    get: (_target, property) => {
      const record = get.record as Record<PropertyKey, unknown> | undefined;
      return record?.[property];
    },
    has: (_target, property) => get.record !== undefined && Reflect.has(get.record as object, property),
    ownKeys: () => (get.record ? Reflect.ownKeys(get.record as object) : []),
    getOwnPropertyDescriptor: (_target, property) => {
      const record = get.record as object | undefined;
      const descriptor = record && Reflect.getOwnPropertyDescriptor(record, property);
      return descriptor ? { ...descriptor, configurable: true } : undefined;
    },
  });
}

/** The reads (or gets) of a read in a loop, one for each item (`createFamily`). */
export interface Family<R> {
  /** The read of an item: made the first time that the item asks for it. */
  at(...items: unknown[]): R;
}

/**
 * A read in a `:for` or a slot's `:let` (`readL3C7.at(b)`): `make` runs once
 * for each item, in the component's owner, keyed by the item's `id` (or the
 * item itself). An object item reaches `make` as a value that reads the
 * item's current record, so a row replaced by a newer copy of its record
 * reads with the new values.
 *
 *   const readL3C7 = createFamily((b: any) => createRead({
 *     action: "listQualityTests",
 *     filter: () => allOf([{ batchId: { eq: b.id } }]),
 *   }));
 */
export function createFamily<R>(make: (...items: any[]) => R): Family<R> {
  const owner = getOwner();
  const entries = new Map<string, { value: R; set: (items: unknown[]) => void }>();
  const identities = new WeakMap<object, number>();
  let next = 0;

  const keyOf = (item: unknown): string => {
    if (item === null || typeof item !== 'object') return `=${JSON.stringify(item ?? null)}`;
    const id = (item as { id?: unknown }).id;
    if (id !== undefined && id !== null) return `#${String(id)}`;
    let n = identities.get(item);
    if (n === undefined) identities.set(item, (n = ++next));
    return `@${n}`;
  };

  return {
    at(...items) {
      const key = items.map(keyOf).join('|');
      const found = entries.get(key);
      if (found) {
        found.set(items);
        return found.value;
      }
      // `at` runs while the rows render: the write is the item's newer record.
      const [current, setCurrent] = createSignal(items, {
        equals: (a, b) => a.length === b.length && a.every((x, i) => x === b[i]),
        ownedWrite: true,
      });
      const values = items.map((item, i) =>
        item !== null && typeof item === 'object' ? following(() => current()[i] as object) : item,
      );
      const build = () => make(...values);
      const value = owner ? runWithOwner(owner, build)! : build();
      entries.set(key, { value, set: setCurrent });
      return value;
    },
  };
}

/**
 * Makes the read of each item ahead (`:pm-preload` on a row expansion): every
 * row of `rows` asks `family` for its read, before its expansion opens.
 *
 *   eachItem(readL9C11, () => readL4C9.rows);
 */
export function eachItem<R>(family: Family<R>, rows: () => readonly unknown[]): void {
  createEffect(
    () => [...rows()],
    (items) => {
      for (const item of items) family.at(item);
    },
  );
}

// An object whose fields read the current value of `get`.
function following(get: () => object): object {
  return new Proxy(Array.isArray(get()) ? [] : {}, {
    get: (_target, property) => {
      const value = get();
      const field = Reflect.get(value, property, value);
      return typeof field === 'function' ? field.bind(value) : field;
    },
    has: (_target, property) => Reflect.has(get(), property),
    ownKeys: () => Reflect.ownKeys(get()),
    getOwnPropertyDescriptor: (_target, property) => {
      const descriptor = Reflect.getOwnPropertyDescriptor(get(), property);
      return descriptor && property !== 'length' ? { ...descriptor, configurable: true } : descriptor;
    },
  });
}

const present = (filter: unknown): boolean => filter !== undefined && filter !== null;

/** The filters joined by `and`, without the missing ones; `undefined` when none is left. */
export function allOf(filters: unknown[]): unknown {
  const given = filters.filter(present);
  if (given.length === 0) return undefined;
  return given.length === 1 ? given[0] : { and: given };
}

/** The filters joined by `or`; a missing one matches every record, so the whole is `undefined`. */
export function anyOf(filters: unknown[]): unknown {
  if (filters.length === 0 || !filters.every(present)) return undefined;
  return filters.length === 1 ? filters[0] : { or: filters };
}

/** Ash's sort input of sort texts and lists of them, without the empty ones. */
export function sortInput(items: (string | string[] | null | undefined)[]): string | undefined {
  const parts = items
    .flatMap((item) => (Array.isArray(item) ? item : item ? item.split(',') : []))
    .map((part) => part.trim())
    .filter((part) => part !== '');
  return parts.length ? parts.join(',') : undefined;
}

/**
 * A page of a Pagination's value (`{ page, size }`, from 1) or `{ limit,
 * offset }`. A keyset pager's value (`keyset`) gives the keyset of its page
 * (`{ limit, after }`), and no offset.
 */
export function pageOf(
  value:
    | { page?: number; size?: number; limit?: number; offset?: number; keyset?: boolean; after?: string; before?: string }
    | null
    | undefined,
  count = false,
): PageInput | undefined {
  if (!value) return undefined;
  const extra = count ? { count: true } : {};
  if (value.keyset && value.size !== undefined) {
    const at = value.after ? { after: value.after } : value.before ? { before: value.before } : {};
    return { limit: value.size, ...at, ...extra };
  }
  if (value.size !== undefined) {
    const page = Math.max(1, value.page ?? 1);
    return { limit: value.size, offset: (page - 1) * value.size, ...extra };
  }
  if (value.limit !== undefined) return { limit: value.limit, ...(value.offset ? { offset: value.offset } : {}), ...extra };
  return undefined;
}

/** A value of the target that the link sets: `[as, field, "eq" | "in", value]`. */
type WithValue = [string, string, 'eq' | 'in', unknown];

interface HrefSpec {
  route: string;
  params: Record<string, unknown>;
  with: WithValue[];
  open: 'page' | LayerOpen;
  /** The read whose rows the link sits in (`{"$": i}`): the layer's Previous and Next. */
  from?: unknown;
}

const text = (value: unknown): string | undefined =>
  value === null || value === undefined ? undefined : String(value);

/**
 * The query of a link's values, in the flat form of a FilterBar's value in
 * the URL: `f[batch_id]=b1` for `f.batch_id == ...`, and one
 * `f[stage][]=...` for each value of `f.stage in [...]`. A missing value
 * is left out.
 */
function withQuery(values: WithValue[]): string {
  const pairs: string[] = [];
  const pair = (key: string, value: unknown) => {
    const t = text(value);
    if (t !== undefined) pairs.push(`${key}=${encodeURIComponent(t)}`);
  };
  for (const [as, field, op, value] of values) {
    const key = `${encodeURIComponent(as)}[${encodeURIComponent(field)}]`;
    if (op === 'in') for (const item of Array.isArray(value) ? value : []) pair(`${key}[]`, item);
    else pair(key, value);
  }
  return pairs.join('&');
}

const specs = new Map<string, HrefSpec>();

function fill(value: unknown, values: unknown[]): unknown {
  if (Array.isArray(value)) return value.map((v) => fill(v, values));
  if (value && typeof value === 'object') {
    const object = value as Record<string, unknown>;
    if (Object.keys(object).length === 1 && typeof object.$ === 'number') return values[object.$];
    return Object.fromEntries(Object.entries(object).map(([k, v]) => [k, fill(v, values)]));
  }
  return value;
}

/**
 * The URL of a `:pm-to` link: `spec` (JSON, written by the template's
 * lowering) holds the route, its params, the values of the target's
 * components by their `:pm-bind` names (`withQuery`), the presentation, and
 * the read whose rows the link sits in; `{"$": i}` in it is the i-th of
 * `values`. A `modal` or `drawer` stacks the target over the current page
 * and its layers (`layer=<url>~modal`, `layerHref`), and follows the URL.
 */
export function pyroManiacHref(spec: string, ...values: unknown[]): string {
  let parsed = specs.get(spec);
  if (!parsed) {
    parsed = JSON.parse(spec) as HrefSpec;
    specs.set(spec, parsed);
  }
  const params = fill(parsed.params, values) as Record<string, unknown>;
  const path = parsed.route.replace(/:([a-z_][a-z0-9_]*)/g, (_, name: string) =>
    encodeURIComponent(String(params[name] ?? '')),
  );
  const query = withQuery(fill(parsed.with, values) as WithValue[]);
  const url = query ? `${path}?${query}` : path;
  if (parsed.open === 'page') return url;
  const from = parsed.from === undefined ? undefined : (fill(parsed.from, values) as Read<unknown> | undefined)?.key;
  return layerHref(url, parsed.open, from);
}
