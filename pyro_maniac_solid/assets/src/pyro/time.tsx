// The adapters of the time group: Calendar, Gantt, Timeline and KanbanBoard.
// Each one takes the contract props and renders the generated Pyro
// component. The positional callbacks of the contract become events with a
// detail; the JSX fields of the items (`GanttRow.cells`, `TimelineEvent.content`,
// `KanbanCard.content` and `meta`) become slots, which get the item and
// find its contract item by id; the optional callbacks that turn a feature
// on (`onMove`, `onMoveLane`, `onAddLane`, `onRenameLane`, `onLoadMore`)
// are passed only when they are set, because the Pyro components show the
// feature only when its event has a handler; the menus of the items become
// one event with the id of the item and of the menu item.
//
// The time zone of the Pyro Calendar and Timeline is the app's (the scope
// of `format.ts`, which `PyroManiacProvider` sets).

import { createMemo, createSignal } from 'solid-js';
import { Calendar as PyroCalendar, Gantt as PyroGantt, KanbanBoard as PyroKanbanBoard, Timeline as PyroTimeline, useLocale } from '@pyro/solid';
import type {
  CalendarProps,
  GanttProps,
  GanttRow,
  KanbanBoardProps,
  KanbanCard,
  KanbanLane,
  MenuItem,
  PyroComponents,
  TimelineEvent,
  TimelineProps,
  UserSummary,
} from '../components';
import { statusOf } from './variant';

type Zoom = 'day' | 'week' | 'month';

/** The menu items without their callbacks: a Pyro list prop holds data only. */
function menuData(items: MenuItem[] | undefined) {
  return (items ?? []).map((m) => ({ id: m.id, label: m.label, icon: m.icon, danger: m.danger, disabled: m.disabled, href: m.href }));
}

/** Calls the `onSelect` of the chosen menu item. */
function choose(items: MenuItem[] | undefined, id: string) {
  items?.find((m) => m.id === id)?.onSelect?.();
}

/** A user as plain data. */
const userData = (u: UserSummary) => ({ id: u.id, name: u.name, initials: u.initials });

// Calendar -------------------------------------------------------------------------

/** The first day of the week of the contract (0 Sunday, 1 Monday, 6 Saturday) as an ISO day (1 Monday … 7 Sunday). */
const isoWeekday = (day: 0 | 1 | 6): number => (day === 0 ? 7 : day);

/** The Pyro Calendar has no menus on the events: `CalendarEvent.menu` is not shown. */
export function Calendar(props: CalendarProps) {
  const page = useLocale();
  const events = createMemo(() =>
    props.events.map((ev) => ({
      id: ev.id,
      title: ev.title,
      start: ev.start,
      end: ev.end ?? undefined,
      allDay: ev.allDay,
      decoration: statusOf(ev.decoration),
      label: ev.label,
    })),
  );
  return (
    <PyroCalendar
      label={props.label}
      period={props.period}
      date={props.date}
      today={props.today}
      weekStartsOn={isoWeekday(props.weekStartsOn)}
      timeZone={page.timeZone()}
      events={events()}
      busy={Boolean(props.busy)}
      onPeriodChange={(d) => props.onPeriodChange(d.period)}
      onDateChange={(d) => props.onDateChange(d.date)}
      onActivate={(d) => props.onActivate(d.id)}
    />
  );
}

// Gantt ------------------------------------------------------------------------------

interface GanttData {
  id: string;
  label: string;
  start?: string;
  end?: string;
  progress?: number;
  decoration?: ReturnType<typeof statusOf>;
  group?: string;
  menu: ReturnType<typeof menuData>;
}

/**
 * The columns of the contract (their headers) are `col` entries, whose
 * cells are the row's `cells` by index. The adapter owns the closed groups
 * (`collapsed`). A row without a start (not scheduled) shows in the table
 * with no bar. `onRange(start, end)` is `onRange({start, end})`. The Pyro
 * Gantt has no `settled` (the bar stays pending until new rows come).
 */
export function Gantt(props: GanttProps) {
  const byId = createMemo(() => new Map<string, GanttRow>(props.rows.map((r) => [r.id, r])));
  const rows = createMemo(() =>
    props.rows.map(
      (r): GanttData => ({
        id: r.id,
        label: r.label,
        start: r.start ?? undefined,
        end: r.end ?? undefined,
        progress: progressPercent(r.progress),
        decoration: statusOf(r.decoration),
        group: r.group ?? undefined,
        menu: menuData(r.menu),
      }),
    ),
  );
  const col = createMemo(() =>
    props.columns.map((label, index) => ({
      id: String(index),
      label,
      children: (row: GanttData) => <>{byId().get(row.id)?.cells[index]}</>,
    })),
  );
  const [collapsed, setCollapsed] = createSignal<string[]>([]);
  return (
    <PyroGantt
      label={props.label}
      col={col()}
      rows={rows()}
      groups={props.groups ?? []}
      collapsed={collapsed()}
      zoom={props.zoom}
      today={props.today}
      weekStartsOn={isoWeekday(props.weekStartsOn ?? 1)}
      busy={Boolean(props.busy)}
      onZoom={(d) => props.onZoom(d.zoom)}
      onGroupToggle={(d) => setCollapsed((ids) => (ids.includes(d.id) ? ids.filter((id) => id !== d.id) : [...ids, d.id]))}
      onActivate={(d) => props.onActivate(d.id)}
      onRange={(d) => props.onRange?.(d.start, d.end)}
      onMove={props.onMove ? (d) => void props.onMove?.(d.id, d.start, d.end) : undefined}
      onRowMenu={(d) => choose(byId().get(d.row)?.menu, d.item)}
    />
  );
}

/** The progress of the contract (a fraction from 0 to 1, or a percent) as a percent from 0 to 100. */
function progressPercent(progress: number | null | undefined): number | undefined {
  if (progress === null || progress === undefined || Number.isNaN(progress)) return undefined;
  const percent = progress > 1 ? progress : progress * 100;
  return Math.min(100, Math.max(0, percent));
}

// Timeline -----------------------------------------------------------------------------

interface TimelineData {
  id: string;
  date: string;
  end?: string;
  label: string;
  decoration?: ReturnType<typeof statusOf>;
  menu: ReturnType<typeof menuData>;
}

/**
 * The adapter owns the zoom of the horizontal axis. The Pyro Timeline has
 * no open span: `TimelineEvent.open` is not shown.
 */
export function Timeline(props: TimelineProps) {
  const page = useLocale();
  const byId = createMemo(() => new Map<string, TimelineEvent>(props.events.map((e) => [e.id, e])));
  const events = createMemo(() =>
    props.events.map(
      (e): TimelineData => ({
        id: e.id,
        date: e.date,
        end: e.end ?? undefined,
        label: e.label,
        decoration: statusOf(e.decoration),
        menu: menuData(e.menu),
      }),
    ),
  );
  const [zoom, setZoom] = createSignal<Zoom>('week');
  return (
    <PyroTimeline
      label={props.label}
      orientation={props.orientation}
      events={events()}
      today={props.today}
      timeZone={page.timeZone()}
      zoom={zoom()}
      weekStartsOn={isoWeekday(props.weekStartsOn ?? 1)}
      hasMore={Boolean(props.hasMore)}
      busy={Boolean(props.busy)}
      content={(ev: TimelineData) => <>{byId().get(ev.id)?.content}</>}
      onActivate={(d) => props.onActivate(d.id)}
      onLoadMore={props.onLoadMore ? () => props.onLoadMore?.() : undefined}
      onZoom={(d) => setZoom(d.zoom)}
      onRange={(d) => props.onRange?.(d.start, d.end)}
      onEventMenu={(d) => choose(byId().get(d.event)?.menu, d.item)}
    />
  );
}

// KanbanBoard ----------------------------------------------------------------------------

interface CardData {
  id: string;
  label: string;
  menu: ReturnType<typeof menuData>;
}

/**
 * The users who move a card (`movingBy`) are the board's `moving`, and the
 * remote drops its `remoteDrops` (by card and lane: `id` and `group`), both
 * shown only with `presence`; `movingLabel` is the text beside the mover's
 * initials. A card's `moved` counter is the board's
 * `moved` (`[{ id, at }]`): a new value flashes the card.
 *
 * `onMoveLane` goes to the board, which then gives each movable lane a grip,
 * a drag of its header, and Move left and Move right in its menu. The Pyro
 * board has no `orientation` (the lanes are side by side).
 */
export function KanbanBoard(props: KanbanBoardProps) {
  const cards = createMemo(() => {
    const map = new Map<string, KanbanCard>();
    for (const lane of props.lanes) for (const card of lane.cards) map.set(card.id, card);
    return map;
  });
  const laneById = createMemo(() => new Map<string, KanbanLane>(props.lanes.map((l) => [l.id, l])));
  const lanes = createMemo(() =>
    props.lanes.map((l) => ({
      id: l.id,
      label: l.label,
      count: l.count ?? undefined,
      decoration: statusOf(l.decoration),
      hasMore: l.hasMore ?? false,
      loading: l.loading ?? false,
      menu: menuData(l.menu),
      editing: Boolean(l.editing),
      movable: Boolean(l.movable),
      cards: l.cards.map((c): CardData => ({ id: c.id, label: c.label, menu: menuData(c.menu) })),
    })),
  );
  const moving = createMemo(() =>
    props.lanes.flatMap((l) => l.cards.flatMap((c) => (c.movingBy ?? []).map((user) => ({ id: c.id, user: userData(user) })))),
  );
  const moved = createMemo(() =>
    props.lanes.flatMap((l) => l.cards.flatMap((c) => (c.moved === undefined ? [] : [{ id: c.id, at: c.moved }]))),
  );
  return (
    <PyroKanbanBoard
      label={props.label}
      lanes={lanes()}
      presence={Boolean(props.presence)}
      moving={moving()}
      movingLabel={props.movingLabel}
      moved={moved()}
      remoteDrops={(props.remoteDrops ?? []).map((d) => ({
        id: d.card,
        target: d.target ?? undefined,
        position: d.position,
        group: d.lane,
        user: userData(d.user),
      }))}
      busy={Boolean(props.busy)}
      content={(card: CardData) => <>{cards().get(card.id)?.content}</>}
      meta={(card: CardData) => <>{cards().get(card.id)?.meta}</>}
      onActivate={(d) => props.onActivate(d.id)}
      onMoveCard={(d) => {
        const lane = d.group ?? laneOf(d.target);
        if (lane !== undefined) props.onMoveCard(d.id, lane, d.target ?? null, d.position);
      }}
      onLoadMore={(d) => props.onLoadMore(d.lane)}
      onMoveLane={props.onMoveLane ? (d) => props.onMoveLane?.(d.id, d.target, d.position) : undefined}
      onPickUp={(d) => props.onPickUp?.(d.id)}
      onPutDown={(d) => props.onPutDown?.(d.id)}
      onDropTarget={(d) => {
        const lane = d.group ?? laneOf(d.target);
        props.onDropTarget?.(d.id, lane !== undefined && d.position !== undefined ? { lane, target: d.target ?? null, position: d.position } : null);
      }}
      onCardMenu={(d) => choose(cards().get(d.card)?.menu, d.item)}
      onLaneMenu={(d) => choose(laneById().get(d.lane)?.menu, d.item)}
      onAddLane={props.onAddLane ? (d) => props.onAddLane?.(d.name) : undefined}
      onRenameLane={props.onRenameLane ? (d) => props.onRenameLane?.(d.lane, d.name) : undefined}
      onCancelRename={() => props.onCancelRename?.()}
    />
  );

  /** The lane of a card. */
  function laneOf(card: string | undefined): string | undefined {
    if (card === undefined) return undefined;
    return props.lanes.find((l) => l.cards.some((c) => c.id === card))?.id;
  }
}

export const timeComponents = {
  Calendar,
  Gantt,
  Timeline,
  KanbanBoard,
} satisfies Partial<PyroComponents>;
