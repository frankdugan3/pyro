// The board and the time axis of a read (`:lanes`, `:range`): the rows of
// a read grouped into the lanes of a board with the moves that wait for the
// server, and the days that a calendar, a Gantt chart or a timeline shows.
//
//   createRead({ ..., lanes: { field: "stage", rank: "kanbanPriority", values: [...], move: {...} } })
//   <KanbanBoard lanes={read.lanes} onMoveCard={read.onMoveCard()} />
//
//   createRead({ ..., range: { start: "brewDate", end: "packageDate", window: false, item: {...} } })
//   <Calendar events={read.items} range={read.range()} onRange={read.onRange()} />

import { createSignal, untrack } from 'solid-js';
import { usePyro } from './context';
import { askConfirm } from './action';
import { editStart, editStop, followLive, othersEditing } from './live';
import { laneKeyOf, moveCard, NIL, type Board } from './board';
import { errorMessage, type ReadPage } from './rpc';
import { toast } from './pyro';
import { englishMessages, type MessageKey } from './messages';
import type { Query } from './query';
import type { BoardLane, BoardRow, CardMove, DayRange, GroupOptions, ItemGroup, LanesOptions, RangeOptions, TreeOptions } from './read';
import type { Row } from './record';

// Days --------------------------------------------------------------------------------

const pad = (n: number): string => String(n).padStart(2, '0');

/** The ISO day of a date, in the browser's time zone. */
export function isoDay(date: Date): string {
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

/** The ISO day `n` days after `day`. */
export function addDays(day: string, n: number): string {
  const [y, m, d] = day.split('-').map(Number);
  return isoDay(new Date(y, m - 1, d + n));
}

/**
 * The days of a range read: those it asks for (`wanted`: around today with
 * `window`, else none until the component asks), those whose rows came
 * (`loaded`, the component's `range`), and the values of the component
 * that it keeps (its period, a Calendar's day).
 */
export function createDays(options: RangeOptions, today: () => string = () => isoDay(new Date())) {
  const first = untrack(today);
  const [wanted, setWanted] = createSignal<DayRange | undefined>(
    options.window ? { start: addDays(first, -28), end: addDays(first, 56) } : undefined,
  );
  const [loaded, setLoaded] = createSignal<DayRange | undefined>(undefined);
  const [views, setViews] = createSignal<Record<string, unknown>>({
    ...(options.period !== undefined ? { period: options.period } : {}),
    ...(options.date ? { [options.date]: first } : {}),
  });

  return {
    wanted,
    setWanted: (days: DayRange) => setWanted((current) => (current && current.start === days.start && current.end === days.end ? current : days)),
    loaded,
    setLoaded: (days: DayRange) => setLoaded(() => days),
    view: (name: string): any => views()[name === 'zoom' ? 'period' : name] ?? views()[name],
    setView: (name: string, value: unknown) => {
      if (value === undefined) return;
      setViews((current) => ({ ...current, [name === 'zoom' ? 'period' : name]: value }));
    },
  };
}

/**
 * The filter of the rows of some days: one field in the days, or a start
 * and an end that overlap them (a row without an end is its start day).
 */
export function rangeFilter(days: DayRange, options: Pick<RangeOptions, 'start' | 'end'>): unknown {
  const { start, end } = options;
  if (!end) return { and: [{ [start]: { greaterThanOrEqual: days.start } }, { [start]: { lessThanOrEqual: days.end } }] };
  return {
    and: [
      { [start]: { lessThanOrEqual: days.end } },
      {
        or: [
          { [end]: { greaterThanOrEqual: days.start } },
          { and: [{ [end]: { isNil: true } }, { [start]: { greaterThanOrEqual: days.start } }] },
        ],
      },
    ],
  };
}

/**
 * The rows with a start day as the component's items: their days and their
 * title (the label), and with `group` their group (`''`: none).
 */
export function itemsOf(rows: Record<string, unknown>[], options: RangeOptions, group?: GroupOptions): any[] {
  const { item } = options;
  const items: any[] = [];
  for (const row of rows) {
    const start = row[options.start];
    if (start === undefined || start === null || start === '') continue;
    const out: Record<string, unknown> = { ...row, [item.start]: String(start) };
    if (item.end) {
      const end = options.end ? row[options.end] : undefined;
      out[item.end] = end === undefined || end === null || end === '' ? undefined : String(end);
    }
    if (item.title) out[item.title] = String(row.label ?? row.id ?? '');
    if (item.allDay) out.allDay = true;
    if (group) out.group = groupKeyOf(row[group.field]);
    items.push(out);
  }
  return items;
}

// Groups ------------------------------------------------------------------------------

const groupKeyOf = (value: unknown): string => (value === null || value === undefined ? '' : String(value));

/** The rows of a grouped list (a DataTable's `:group`), each with its `group` (`''`: none). */
export function groupedRows(rows: Record<string, unknown>[], group: GroupOptions): Record<string, unknown>[] {
  return rows.map((row) => ({ ...row, group: groupKeyOf(row[group.field]) }));
}

/**
 * The groups of a time axis's items (`:group`): an enum's values in order,
 * or the related records of the rows in the order they first come, named
 * by their label; and the groups that the user closed.
 */
export function createGroups(options: GroupOptions) {
  const [collapsed, setCollapsed] = createSignal<string[]>([]);

  const groups = (rows: Record<string, unknown>[]): ItemGroup[] => {
    if (!options.dynamic) return options.values;
    const seen = new Map<string, string>();
    for (const row of rows) {
      const id = groupKeyOf(row[options.field]);
      if (id === '' || seen.has(id)) continue;
      const related = options.relationship ? (row[options.relationship] as Record<string, unknown> | null | undefined) : undefined;
      seen.set(id, String(related?.label ?? id));
    }
    return [...seen].map(([id, label]) => ({ id, label }));
  };

  const toggle = (id: string) => setCollapsed((list) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]));

  return { groups, collapsed, toggle };
}

// Lanes -------------------------------------------------------------------------------

type Decoration = 'neutral' | 'info' | 'success' | 'warning' | 'danger';

interface Lane {
  key: string;
  value: unknown;
  label: string;
  decoration?: Decoration;
  limit?: number;
  /** What the user may do to the lane (dynamic lanes, the companion's). */
  can?: { update: boolean; destroy: boolean; move: boolean } | null;
}

/** A user who moves a card, as KanbanBoard shows them. */
interface Mover {
  id: string;
  name: string;
  initials: string;
}

/** An item of a lane's menu. */
interface LaneMenuItem {
  id: string;
  label: string;
  danger?: boolean;
}

const limitOf = (limit: number | null | undefined): number | undefined => (typeof limit === 'number' ? limit : undefined);

interface Pending extends CardMove {
  lane: string;
  value: unknown;
  /** The row's value (`rows`), when the move changes it. */
  rowValue?: unknown;
  serial: number;
}

/** A row of a board's swimlanes: its key, the value of the row field and its label. */
interface BoardRowKey {
  key: string;
  value: unknown;
  label: string;
}

interface RunCalls {
  run(name: string | null, args: { input?: Record<string, unknown>; identity?: unknown; fields?: any }): Promise<any>;
}

const rankOf = (row: Row, rank: string): string | null => {
  const value = row[rank];
  return value === null || value === undefined ? null : String(value);
};

const byRank = (rank: string) => (a: Row, b: Row): number => {
  const x = rankOf(a, rank);
  const y = rankOf(b, rank);
  if (x === y) return 0;
  if (x === null) return 1;
  if (y === null) return -1;
  return x < y ? -1 : 1;
};

let serials = 0;

/**
 * The lanes of a board: the static lanes, or the companion's (dynamic, with
 * "No lane" when a card has none); each with its cards in the order of
 * their rank. A move shows at once and runs the move action; the card takes
 * the lane and the rank that the server gives back, or goes back on an
 * error.
 */
export function createLanes<T>(
  options: LanesOptions,
  query: Query<ReadPage<T>>,
  loading: () => boolean,
  calls: object,
) {
  const pyro = usePyro();
  const m = (key: MessageKey) => (pyro?.m ?? englishMessages.m)(key);
  const [known, setKnown] = createSignal<Lane[]>(
    options.dynamic ? [] : options.values.map((v) => ({ key: laneKeyOf(v.value), value: v.value, label: v.label, limit: limitOf(v.limit) })),
  );
  const [pending, setPending] = createSignal<Pending[]>([]);

  const [canCreate, setCanCreate] = createSignal(false);
  // The order of the lanes that a move of a lane shows until they come back.
  const [laneOrder, setLaneOrder] = createSignal<string[] | null>(null);
  const [editing, setEditing] = createSignal<string | null>(null);

  const loadLanes = () => {
    if (!options.dynamic || !pyro?.companion) return;
    void pyro.companion.lanes(options.resource).then(
      (data) => {
        setKnown(
          data.lanes.map((l) => ({
            key: laneKeyOf(l.value),
            value: l.value,
            label: l.label,
            decoration: (l.decoration ?? undefined) as Decoration | undefined,
            limit: limitOf(l.limit),
            can: l.can,
          })),
        );
        setCanCreate(Boolean(data.canCreate));
        setLaneOrder(null);
      },
      () => setKnown([]),
    );
  };
  loadLanes();

  // The lanes of another user's change (a lane added, renamed, moved).
  const manage = options.manage;
  if (manage) followLive(manage.channel, { resource: manage.resource, change: loadLanes });

  const fields = { idOf: (row: Row) => String(row.id), lane: options.field, rank: options.rank };
  const swim = options.rows;
  const [knownRows] = createSignal<BoardRowKey[]>(
    swim && !swim.dynamic ? swim.values.map((v) => ({ key: laneKeyOf(v.id), value: v.id, label: v.label })) : [],
  );

  // The rows of a `belongs_to` are the records of the cards, and the ones
  // added (Add row): a search of the related resource's own read (the
  // companion's options, with the actor's scope), a row of no cards yet.
  const [addedRows, setAddedRows] = createSignal<BoardRowKey[]>([]);
  const [rowOptions, setRowOptions] = createSignal<{ value: string; label: string }[]>([]);
  let searched = 0;

  const searchRows = (text: string) => {
    if (!swim?.dynamic || !pyro?.companion) return;
    const serial = ++searched;
    void pyro.companion.options(options.resource, swim.attribute, { text }).then(
      (data) => {
        if (serial !== searched) return;
        const shown = new Set(untrack(boardRows).map((r) => r.id));
        setRowOptions(
          data
            .map((o) => ({ value: String(o.value), label: o.label }))
            .filter((o) => !shown.has(laneKeyOf(o.value))),
        );
      },
      () => serial === searched && setRowOptions([]),
    );
  };

  const addRow = (detail: { value?: string | null; label?: string | null }) => {
    if (!swim?.dynamic || detail.value === null || detail.value === undefined) return;
    const key = laneKeyOf(detail.value);
    setAddedRows((list) =>
      list.some((r) => r.key === key) ? list : [...list, { key, value: detail.value, label: detail.label ?? String(detail.value) }],
    );
    setRowOptions([]);
  };

  // The rows of the read, with the row of each pending move (`rows`).
  const cardsOf = (): Row[] => {
    const rows = (query.data()?.results ?? []) as unknown as Row[];
    if (!swim) return rows;
    const moved = new Map(pending().filter((p) => 'rowValue' in p).map((p) => [p.id, p.rowValue]));
    return moved.size === 0 ? rows : rows.map((r) => (moved.has(String(r.id)) ? { ...r, [swim.field]: moved.get(String(r.id)) } : r));
  };

  const ordered = (): Lane[] => {
    const order = laneOrder();
    const list = known();
    if (!order) return [...list];
    return order.map((key) => list.find((l) => l.key === key)).filter((l): l is Lane => l !== undefined);
  };

  // The menu of a dynamic lane: Rename and Delete, as the user may.
  const menuOf = (lane: Lane): LaneMenuItem[] => {
    if (!manage || lane.key === NIL) return [];
    const items: LaneMenuItem[] = [];
    if (manage.update && lane.can?.update) items.push({ id: 'rename', label: m('renameLane') });
    if (manage.destroy && lane.can?.destroy) items.push({ id: 'delete', label: m('deleteLane'), danger: true });
    return items;
  };

  const lanes = (): BoardLane<T>[] => {
    const rows = cardsOf();
    const order = ordered();
    if (options.dynamic && rows.some((row) => laneKeyOf(row[options.field]) === NIL) && !order.some((l) => l.key === NIL)) {
      order.unshift({ key: NIL, value: null, label: m('noLane') });
    }
    let board: Board = {};
    for (const lane of order) {
      const results = rows.filter((row) => laneKeyOf(row[options.field]) === lane.key).sort(byRank(options.rank));
      board[lane.key] = { results, count: results.length, hasMore: false };
    }
    for (const move of pending()) {
      board = moveCard(board, move.id, move.lane, move.target ?? null, move.position, move.value, fields);
    }
    return order.map((lane) => ({
      id: lane.key,
      label: lane.label,
      decoration: lane.decoration,
      count: board[lane.key]?.count ?? 0,
      ...(lane.limit !== undefined ? { limit: lane.limit } : {}),
      cards: (board[lane.key]?.results ?? []) as unknown as T[],
      hasMore: false,
      loading: loading(),
      ...(manage ? { menu: menuOf(lane), editing: editing() === lane.key, movable: lane.key !== NIL && Boolean(manage.move && lane.can?.move) } : {}),
    }));
  };

  const valueOf = (key: string): unknown => (key === NIL ? null : (untrack(known).find((l) => l.key === key)?.value ?? key));

  const rowKeys = (cards: Row[]): BoardRowKey[] => {
    if (!swim) return [];
    const order = [...knownRows()];
    for (const card of cards) {
      const key = laneKeyOf(card[swim.field]);
      if (key === NIL || order.some((r) => r.key === key)) continue;
      const related = swim.relationship ? (card[swim.relationship] as Row | null | undefined) : undefined;
      order.push({ key, value: card[swim.field], label: String(related?.label ?? key) });
    }
    for (const row of addedRows()) if (!order.some((r) => r.key === row.key)) order.push(row);
    // A `belongs_to`'s rows come from the cards: in the order of their labels.
    if (swim.dynamic) order.sort((a, b) => a.label.localeCompare(b.label));
    if (cards.some((card) => laneKeyOf(card[swim.field]) === NIL)) order.push({ key: NIL, value: null, label: m('none') });
    return order;
  };

  /**
   * The swimlanes (`rows`): each row with the lanes, each lane with the
   * row's cards; a lane's count and limit are the whole lane's.
   */
  const boardRows = (): BoardRow<T>[] => {
    if (!swim) return [];
    const all = lanes();
    const keys = rowKeys(all.flatMap((lane) => lane.cards as unknown as Row[]));
    return keys.map((row) => {
      const cells = all.map((lane) => ({
        ...lane,
        cards: (lane.cards as unknown as Row[]).filter((card) => laneKeyOf(card[swim.field]) === row.key) as unknown as T[],
      }));
      return { id: row.key, label: row.label, count: cells.reduce((n, cell) => n + cell.cards.length, 0), lanes: cells };
    });
  };

  const rowValueOf = (key: string): unknown =>
    key === NIL ? null : ([...untrack(knownRows), ...untrack(addedRows)].find((r) => r.key === key)?.value ?? key);

  const move = (detail: CardMove) => {
    const rows = (untrack(query.data)?.results ?? []) as unknown as Row[];
    const row = rows.find((r) => String(r.id) === detail.id);
    const lane = detail.group ?? (row ? laneKeyOf(row[options.field]) : NIL);
    const value = valueOf(lane);
    const serial = ++serials;
    const rowMove = swim && detail.row !== undefined && detail.row !== null ? { rowValue: rowValueOf(detail.row) } : {};
    setPending((list) => [...list, { ...detail, lane, value, ...rowMove, serial }]);
    const done = () => setPending((list) => list.filter((p) => p.serial !== serial));

    const runner: RunCalls | undefined = 'run' in calls ? (calls as RunCalls) : pyro?.calls;
    if (!runner) return done();
    void runner
      .run(options.move.rpc, {
        identity: detail.id,
        input: {
          [options.field]: value,
          [options.move.target]: detail.target ?? null,
          [options.move.placement]: detail.position,
          ...(swim && 'rowValue' in rowMove ? { [swim.field]: rowMove.rowValue } : {}),
        },
        fields: ['id', options.field, options.rank, ...(swim ? [swim.field] : [])],
      })
      .then(
        (result: { success: boolean; data?: Row; errors?: any[] }) => {
          if (result.success && result.data) {
            const saved = result.data;
            query.mutate((page) =>
              page && {
                ...page,
                results: page.results.map((r) =>
                  String((r as Row).id) === detail.id
                    ? ({
                        ...(r as Row),
                        [options.field]: saved[options.field] ?? undefined,
                        [options.rank]: saved[options.rank],
                        ...(swim ? { [swim.field]: saved[swim.field] ?? undefined } : {}),
                      } as T)
                    : r,
                ),
              },
            );
          } else {
            toast({ decoration: 'danger', message: result.errors?.length ? errorMessage(result.errors[0]) : m('moveFailed') });
          }
          done();
        },
        () => {
          toast({ decoration: 'danger', message: m('moveFailed') });
          done();
        },
      );
  };

  // Presence: the moves of other users (the edit topic of the move action),
  // and the user's own steps.
  const presence = options.presence;
  if (presence) followLive(presence.channel, { resource: options.resource, edits: true });

  const userOf = (u: Mover): Mover => ({ id: u.id, name: u.name, initials: u.initials });

  const moving = (): { id: string; user: Mover }[] =>
    presence ? othersEditing(options.resource, presence.action).flatMap((u) => u.ids.map((id) => ({ id, user: userOf(u) }))) : [];

  const remoteDrops = () =>
    presence
      ? othersEditing(options.resource, presence.action).flatMap((u) => {
          const drop = u.drop;
          const id = u.ids[0];
          if (!drop || !id) return [];
          return [
            {
              id,
              position: drop.position,
              ...(drop.target ? { target: drop.target } : {}),
              group: drop.lane,
              ...(drop.row ? { row: drop.row } : {}),
              user: userOf(u),
            },
          ];
        })
      : [];

  const pickUp = (detail: { id: string }) => {
    if (presence) editStart(presence.channel, options.resource, presence.action, [detail.id]);
  };

  const putDown = () => {
    if (presence) editStop(presence.channel, options.resource, presence.action);
  };

  // The moves of lanes by other users (dynamic lanes: the edit topic of the
  // lane resource's move action), and the user's own steps. A lane's key is
  // its id.
  const lanePresence = manage?.presence;
  if (manage && lanePresence) followLive(manage.channel, { resource: manage.resource, edits: true });

  const movingLanes = (): { id: string; user: Mover }[] =>
    manage && lanePresence
      ? othersEditing(manage.resource, lanePresence.action).flatMap((u) => u.ids.map((id) => ({ id, user: userOf(u) })))
      : [];

  const pickUpLane = (detail: { id: string }) => {
    if (manage && lanePresence && detail.id !== NIL) editStart(manage.channel, manage.resource, lanePresence.action, [detail.id]);
  };

  const putDownLane = () => {
    if (manage && lanePresence) editStop(manage.channel, manage.resource, lanePresence.action);
  };

  const dropTarget = (detail: { id: string; target?: string | null; position?: string | null; group?: string | null; row?: string | null }) => {
    if (!presence) return;
    const drop = detail.position && detail.group ? { lane: detail.group, target: detail.target ?? null, position: detail.position, ...(detail.row ? { row: detail.row } : {}) } : null;
    editStart(presence.channel, options.resource, presence.action, [detail.id], drop);
  };

  // Lane management (dynamic lanes): each runs the lane resource's action,
  // then reads the lanes again.
  const runner = (): RunCalls | undefined => ('run' in calls ? (calls as RunCalls) : pyro?.calls);

  const runLane = async (rpc: string | null | undefined, args: { input?: Record<string, unknown>; identity?: unknown }): Promise<boolean> => {
    const run = runner();
    if (!rpc || !run) return false;
    try {
      const result = (await run.run(rpc, { ...args, fields: ['id'] })) as { success: boolean; errors?: any[] };
      if (!result.success) toast({ decoration: 'danger', message: result.errors?.length ? errorMessage(result.errors[0]) : m('laneFailed') });
      return result.success;
    } catch {
      toast({ decoration: 'danger', message: m('laneFailed') });
      return false;
    } finally {
      loadLanes();
    }
  };

  const addLane = (detail: { name: string }) => {
    if (manage?.create && manage.name) void runLane(manage.create, { input: { [manage.name]: detail.name } });
  };

  const renameLane = (detail: { lane: string; name: string }) => {
    setEditing(null);
    const lane = untrack(known).find((l) => l.key === detail.lane);
    if (!lane || !manage?.update || !manage.name) return;
    setKnown((list) => list.map((l) => (l.key === detail.lane ? { ...l, label: detail.name } : l)));
    void runLane(manage.update, { identity: lane.value, input: { [manage.name]: detail.name } });
  };

  const moveLane = (detail: { id: string; target: string; position: 'before' | 'after' }) => {
    const lane = untrack(known).find((l) => l.key === detail.id);
    const target = untrack(known).find((l) => l.key === detail.target);
    if (!lane || !target || !manage?.move) return;
    const keys = untrack(ordered).map((l) => l.key).filter((key) => key !== detail.id);
    const at = keys.indexOf(detail.target) + (detail.position === 'after' ? 1 : 0);
    setLaneOrder([...keys.slice(0, at), detail.id, ...keys.slice(at)]);
    void runLane(manage.move, { identity: lane.value, input: { [options.move.target]: target.value, [options.move.placement]: detail.position } });
  };

  const laneMenu = (detail: { lane: string; item: string }) => {
    const lane = untrack(known).find((l) => l.key === detail.lane);
    if (!lane || !manage) return;
    if (detail.item === 'rename') setEditing(detail.lane);
    else if (detail.item === 'delete' && manage.destroy) {
      void Promise.resolve(manage.confirm ? askConfirm(pyro?.t ? pyro.t(manage.confirm) : manage.confirm, true) : true).then(
        (ok) => ok && runLane(manage.destroy, { identity: lane.value }),
      );
    }
  };

  return {
    lanes,
    boardRows,
    move,
    rowOptions,
    searchRows,
    addRow,
    moving,
    remoteDrops,
    pickUp,
    putDown,
    dropTarget,
    movingLanes,
    pickUpLane,
    putDownLane,
    canCreate,
    canMoveLanes: () => Boolean(manage?.move) && known().some((l) => l.can?.move),
    addLane,
    renameLane,
    cancelRename: () => setEditing(null),
    moveLane,
    laneMenu,
  };
}

// Trees --------------------------------------------------------------------------------

/** The detail of a tree item's move (TreeView's `move`). */
export interface TreeMove {
  id: string;
  target?: string | null;
  position: 'before' | 'after' | 'inside' | 'last';
}

interface TreePending extends TreeMove {
  serial: number;
}

const parentKeyOf = (value: unknown): string | undefined =>
  value === null || value === undefined || value === '' ? undefined : String(value);

/**
 * The rows of a tree with the moves that wait for the server: each move
 * takes the row out, gives it its new parent (the target's for `before` and
 * `after`, the target for `inside`, none for `last`) and puts it before or
 * after the target, or last. The rows are in the order of the rank, so the
 * order within each parent stays.
 */
export function movedTree(rows: Row[], moves: TreeMove[], parent: string): Row[] {
  let list = rows;
  for (const move of moves) {
    const row = list.find((r) => String(r.id) === move.id);
    if (!row) continue;
    const rest = list.filter((r) => r !== row);
    const target = move.target ? rest.find((r) => String(r.id) === move.target) : undefined;
    if (move.position !== 'last' && !target) continue;
    const newParent =
      move.position === 'inside' ? move.target : move.position === 'last' ? null : (target![parent] ?? null);
    const moved = { ...row, [parent]: newParent };
    const at =
      move.position === 'before' ? rest.indexOf(target!) : move.position === 'after' ? rest.indexOf(target!) + 1 : rest.length;
    list = [...rest.slice(0, at), moved, ...rest.slice(at)];
  }
  return list;
}

/**
 * The items of a tree (a TreeView's `:read` of a resource with
 * `PyroManiac.Ordering`'s `parent`): the rows in the order of their rank,
 * each with its parent's id, `expandable` when it has children, and
 * `expanded` until the user closes it. With `move` (`:reorder`), a move
 * shows at once and runs the ordering's move action; the tree reads again
 * after it, or goes back with a toast on an error.
 */
export function createTree<T>(options: TreeOptions, query: Query<ReadPage<T>>, calls: object) {
  const pyro = usePyro();
  const m = (key: MessageKey) => (pyro?.m ?? englishMessages.m)(key);
  const [closed, setClosed] = createSignal<string[]>([]);
  const [pending, setPending] = createSignal<TreePending[]>([]);

  const items = (): any[] => {
    const rows = ((query.data()?.results ?? []) as unknown as Row[]).slice().sort(byRank(options.rank));
    const moved = movedTree(rows, pending(), options.parent);
    const parents = new Set(moved.map((r) => parentKeyOf(r[options.parent])).filter(Boolean));
    return moved.map((row) => {
      const id = String(row.id);
      return {
        ...row,
        parent: parentKeyOf(row[options.parent]),
        expandable: parents.has(id),
        expanded: parents.has(id) && !closed().includes(id),
      };
    });
  };

  const toggle = (detail: { id: string; expanded: boolean }) =>
    setClosed((list) => (detail.expanded ? list.filter((x) => x !== detail.id) : [...list.filter((x) => x !== detail.id), detail.id]));

  const move = (detail: TreeMove) => {
    if (!options.move) return;
    const serial = ++serials;
    setPending((list) => [...list, { ...detail, serial }]);
    // A move inside a closed item opens it, so the item shows where it went.
    if (detail.position === 'inside' && detail.target) toggle({ id: detail.target, expanded: true });
    const done = () => setPending((list) => list.filter((p) => p.serial !== serial));
    const runner: RunCalls | undefined = 'run' in calls ? (calls as RunCalls) : pyro?.calls;
    if (!runner) return done();
    void runner
      .run(options.move.rpc, {
        identity: detail.id,
        input: { [options.move.target]: detail.target ?? null, [options.move.placement]: detail.position },
        fields: ['id', options.parent, options.rank],
      })
      .then(
        (result: { success: boolean; data?: Row; errors?: any[] }) => {
          if (result.success && result.data) {
            const saved = result.data;
            query.mutate((page) =>
              page && {
                ...page,
                results: page.results.map((r) =>
                  String((r as Row).id) === detail.id
                    ? ({ ...(r as Row), [options.parent]: saved[options.parent] ?? undefined, [options.rank]: saved[options.rank] } as T)
                    : r,
                ),
              },
            );
          } else {
            toast({ decoration: 'danger', message: result.errors?.length ? errorMessage(result.errors[0]) : m('moveFailed') });
          }
          done();
        },
        () => {
          toast({ decoration: 'danger', message: m('moveFailed') });
          done();
        },
      );
  };

  return { items, toggle, move };
}
