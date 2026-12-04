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

import { createEffect, createMemo, createSignal, getOwner, onCleanup, runWithOwner } from 'solid-js';
import { usePyro } from './context';
import { createQuery } from './query';
import { errorMessage, type ReadArgs, type ReadPage, type RpcResult } from './rpc';
import { layerHref, registerList, pagerOf, useLayerDepth, type LayerOpen } from './layers';
import { followLive } from './live';
import type { Change } from './realtime';
import type { Selection } from './types';
import { createDays, createGroups, createLanes, createTree, groupedRows, itemsOf, rangeFilter, type TreeMove } from './views';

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
   * How the read follows the changes of its resource (`:realtime`), on the
   * channel `channel` (the component's module); needs `resource`.
   */
  realtime?: RealtimeModes;
  /** The channel of the component (`followLive`). */
  channel?: string;
  /** A board (`:lanes`): the rows grouped into lanes, and the move of a card. */
  lanes?: LanesOptions;
  /** A time axis (`:range`): the read limited to the shown days. */
  range?: RangeOptions;
  /** The groups of the items of a time axis (`:group`). */
  group?: GroupOptions;
  /** A tree (a TreeView's read of a resource with a `parent`): its items, and with `move` their moves. */
  tree?: TreeOptions;
  /**
   * Row expansions (a DataTable's `<:expansion>`): the read keeps which rows
   * are open, each `expanded` while open; a read in an expansion runs when
   * its row opens (`eager`: for every row at once, `eachItem`).
   */
  expand?: { eager: boolean };
}

/**
 * A tree (`PyroManiac.Ordering` with a `parent`): the client names of the
 * parent attribute and of the rank, and with `:reorder` the move action's
 * RPC with the client names of its arguments.
 */
export interface TreeOptions {
  resource: string;
  parent: string;
  rank: string;
  move: { rpc: string; target: string; placement: string } | null;
}

/**
 * The groups of the items of a time axis (`:group={:stage}`): the client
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
 * A board of a resource with `PyroManiac.KanBan` (`:lanes={:stage}`): the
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
  move: { rpc: string; target: string; placement: string };
  /**
   * Swimlanes (`:rows`): the client name of the row field (`field`), its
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
 * A read limited to the days that a component shows (`:range`): the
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
  /** The first value of the component's period (`month`, `week`). */
  period?: string;
  /** The prop of the component's day (a Calendar's `date`), today at first. */
  date?: string;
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
 * What each kind of change does to a read's rows (`:realtime="create
 * prepend, update replace, destroy remove"`), or `reload: true` (any change
 * reads again). A kind that is not given changes nothing. A record is never
 * pushed: `prepend`, `append` and `replace` read the changed record with the
 * read's own filter (so it shows only when it matches, and as the actor
 * may read it), `remove` drops the row.
 */
export interface RealtimeModes {
  reload?: boolean;
  create?: 'prepend' | 'append' | 'reload';
  update?: 'replace' | 'reload';
  destroy?: 'remove' | 'reload';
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
  readonly error: string | undefined;
  readonly hasMore: boolean;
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
  /** Lane management: add (when the user may), rename, leave the name, move, a lane's menu. */
  onAddLane(): ((detail: { name: string }) => void) | undefined;
  onRenameLane(): (detail: { lane: string; name: string }) => void;
  onCancelRename(): () => void;
  onMoveLane(): ((detail: { id: string; target: string; position: 'before' | 'after' }) => void) | undefined;
  onLaneMenu(): (detail: { lane: string; item: string }) => void;
  /** The handler of a tree item's toggle (`tree`): opens or closes it. */
  onToggle(): (detail: { id: string; expanded: boolean }) => void;
  /** The handler of a tree item's move (`tree` with `:reorder`). */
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
  /** The handler of a row's expansion toggle (`expand`): the row is `expanded` while open. */
  onExpand(): (detail: { id: string; expanded: boolean }) => void;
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
  /** How the record follows its changes (`:realtime` beside a `:get`: `update replace`, `destroy remove`, or `reload`). */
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

/**
 * A value of AshTypescript with each `null` as `undefined`: a missing field
 * is typed `field?: T`, which TypeScript reads as `undefined`, and the
 * template compares it with `nil` as `undefined`.
 */
export function withoutNulls<T>(value: T): T {
  if (value === null) return undefined as T;
  if (Array.isArray(value)) return value.map((item) => withoutNulls(item)) as T;
  if (typeof value === 'object' && value !== undefined && Object.getPrototypeOf(value) === Object.prototype) {
    const out: Record<string, unknown> = {};
    for (const [key, inner] of Object.entries(value as Record<string, unknown>)) out[key] = withoutNulls(inner);
    return out as T;
  }
  return value;
}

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

const messageOf = (error: unknown): string | undefined =>
  error === null || error === undefined ? undefined : error instanceof Error ? error.message : String(error);

/** A list of records through an AshTypescript RPC read. */
export function createRead<T = Record<string, any>>(options: ReadOptions): Read<T> {
  const calls = callsOf(options.calls);
  const [size, setSize] = createSignal(options.pageSize ?? 0);
  const days = options.range ? createDays(options.range) : null;

  // The arguments as text: a change of a value reads again, the same value
  // does not. A range read waits for its days.
  const key = createMemo(() => {
    if (options.enabled && !options.enabled()) return null;
    const wanted = days?.wanted();
    if (days && !wanted) return null;
    const sort = options.sort?.();
    const page: PageInput | undefined =
      options.pageSize !== undefined ? { limit: size(), ...(options.count ? { count: true } : {}) } : options.page?.();
    const filter = options.filter?.();
    return JSON.stringify({
      input: options.input?.(),
      filter: wanted && options.range ? allOf([filter, rangeFilter(wanted, options.range)]) : filter,
      sort: sort ? sort.split(',') : undefined,
      page,
      ...(wanted ? { days: wanted } : {}),
    });
  });

  const query = createQuery<string, ReadPage<T>>(key, (text) => {
    const { days: asked, ...args } = JSON.parse(text) as Omit<ReadArgs, 'fields'> & { days?: DayRange };
    return run<T>(calls, options.action, { ...args, fields: options.fields }).then((page) => {
      const results = withoutNulls(page.results);
      if (asked) days?.setLoaded(asked);
      return { ...page, results: options.labels ? (withLabels(results, options.labels) as T[]) : results };
    });
  });

  if (options.resource) {
    const refetch = () => query.refetch();
    const set = reads.get(options.resource) ?? new Set();
    reads.set(options.resource, set);
    set.add(refetch);
    if (getOwner()) onCleanup(() => set.delete(refetch));
  }

  if (options.realtime && options.resource) {
    followRealtime(options, options.resource, options.realtime, key, query, calls);
  }

  const listKey = options.list ? `${getOwner() ? useLayerDepth() : 0}:${options.list}` : undefined;

  // A grouped list without a range (a DataTable's `:group`): each row has
  // its `group` (`''`: none).
  const grouped =
    options.group && !options.range
      ? createMemo(() => groupedRows((query.data()?.results ?? []) as Record<string, unknown>[], options.group!) as T[])
      : null;

  // The open rows of the expansions: each `expanded` while open.
  const [expanded, setExpanded] = createSignal<string[]>([]);
  const base = (): T[] => (grouped ? grouped() : (query.data()?.results ?? []));
  const withExpanded = options.expand
    ? createMemo(() => {
        const open = new Set(expanded());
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
      return withExpanded ? withExpanded() : base();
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
    get error() {
      return messageOf(query.error());
    },
    get hasMore() {
      return Boolean(query.data()?.hasMore);
    },
    filter: () => options.filter?.(),
    input: () => options.input?.(),
    sort: () => options.sort?.(),
    refetch: () => query.refetch(),
    loadMore: () => {
      if (options.pageSize) setSize((n) => n + options.pageSize!);
    },
    get lanes() {
      return board ? board.lanes() : [];
    },
    onMoveCard: () => (move) => board?.move(move),
    boardRows: () => board?.boardRows() ?? [],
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
    onAddLane: () => (board?.canCreate() ? (detail) => board.addLane(detail) : undefined),
    onRenameLane: () => (detail) => board?.renameLane(detail),
    onCancelRename: () => () => board?.cancelRename(),
    onMoveLane: () => (board?.canMoveLanes() ? (detail) => board.moveLane(detail) : undefined),
    onLaneMenu: () => (detail) => board?.laneMenu(detail),
    get items() {
      if (tree) return tree.items();
      return options.range ? itemsOf(read.rows as Record<string, unknown>[], options.range, options.group) : [];
    },
    onToggle: () => (detail) => tree?.toggle(detail),
    onMove: () => (move) => tree?.move(move),
    groups: () => grouping?.groups(read.rows as Record<string, unknown>[]) ?? [],
    collapsed: () => grouping?.collapsed() ?? [],
    onGroupToggle: () => (detail) => grouping?.toggle(detail.id),
    onExpand: () => (detail) =>
      setExpanded((ids) => (detail.expanded ? [...ids.filter((id) => id !== detail.id), detail.id] : ids.filter((id) => id !== detail.id))),
    range: () => days?.loaded(),
    onRange: () => (asked) => days?.setWanted({ start: asked.start, end: asked.end }),
    view: (name) => days?.view(name),
    onView: (name, key) => (detail) => days?.setView(name, (detail as Record<string, unknown> | undefined)?.[key]),
  };

  const board = options.lanes ? createLanes<T>(options.lanes, query, () => read.loading, calls) : null;
  const grouping = options.group ? createGroups(options.group) : null;
  const tree = options.tree ? createTree<T>(options.tree, query, calls) : null;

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
 * Applies the changes of a read's resource to its rows (`RealtimeModes`).
 * The reads again of a burst of changes wait a little, as one.
 */
function followRealtime<T>(
  options: ReadOptions,
  resource: string,
  modes: RealtimeModes,
  key: () => string | null,
  query: ReturnType<typeof createQuery<string, ReadPage<T>>>,
  calls: ReadCalls,
): void {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const reload = () => {
    clearTimeout(timer);
    timer = setTimeout(() => query.refetch(), 50);
  };
  if (getOwner()) onCleanup(() => clearTimeout(timer));

  const has = (id: string) => (query.data()?.results ?? []).some((row) => idOf(row) === id);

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
    const mode = modes.reload ? 'reload' : modes[change.type as 'create' | 'update' | 'destroy'];
    if (!mode) return;
    if (mode === 'reload' || id === undefined) return reload();

    if (mode === 'remove') {
      if (!has(id)) return;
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
      if (!has(id)) return;
      void readOne(id).then(
        (row) =>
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

  followLive(options.channel ?? 'app', { resource, change, bulk: reload });
}

/**
 * One record through an AshTypescript RPC read: the first that the filter
 * matches (its `get_by` fields; the lowering asks for one row when the
 * action paginates).
 */
export function createGet<T = Record<string, any>>(options: GetOptions): Get<T> {
  const read = createRead<T>(options);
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
 * Makes the read of each item ahead (`:eager` on a row expansion): every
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

/** A page of a Pagination's value (`{ page, size }`, from 1) or `{ limit, offset }`. */
export function pageOf(
  value: { page?: number; size?: number; limit?: number; offset?: number } | null | undefined,
  count = false,
): PageInput | undefined {
  if (!value) return undefined;
  const extra = count ? { count: true } : {};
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
 * The URL of a `:to` link: `spec` (JSON, written by the template's
 * lowering) holds the route, its params, the values of the target's
 * components by their `:as` names (`withQuery`), the presentation, and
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
