// The time group: the adapters of pyro_maniac_solid (Calendar, KanbanBoard,
// Timeline and Gantt), which map the contract to the generated components
// of `@pyro/solid`. The behaviour of the components themselves (the keys,
// the layout of the bars and the lanes) is tested with the library.
import { afterEach, describe, expect, test } from 'vitest';
import { cleanup, fireEvent, render, text } from './support/render';
import { createSignal, flush } from 'solid-js';
import { timeComponents } from '../src/pyro/time';
import { LocaleProvider } from '@pyro/solid';
import type { JSX } from '@solidjs/web';

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));
const settle = async () => {
  flush();
  await tick();
  flush();
};
const key = (el: Element, k: string, init: KeyboardEventInit = {}) => fireEvent.keyDown(el, { key: k, bubbles: true, ...init });
const button = (c: Element, label: string) => Array.from(c.querySelectorAll('button')).find((b) => text(b) === label)!;

afterEach(() => {
  cleanup();
});

// The page's zone: the LocaleProvider's.
const berlin = {
  wrapper: (props: { children?: JSX.Element }) => (
    <LocaleProvider locale="en" timeZone="Europe/Berlin">
      {props.children}
    </LocaleProvider>
  ),
};

describe('the Calendar adapter', () => {
  test('maps the callbacks, the first day of the week, the decoration and the time zone', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.Calendar
        label="Brews"
        period="month"
        date="2026-11-12"
        today="2026-11-19"
        weekStartsOn={0}
        events={[
          { id: 'e1', title: 'Stout', start: '2026-11-12', end: '2026-11-13', allDay: true, decoration: 'success', label: 'Stout' },
          { id: 'e2', title: 'Odd', start: '2026-11-20', allDay: true, decoration: 'primary', label: 'Odd' },
        ]}
        onPeriodChange={(p) => log.push(`period ${p}`)}
        onDateChange={(d) => log.push(`date ${d}`)}
        onActivate={(id) => log.push(`activate ${id}`)}
      />
    ), berlin);
    await settle();
    const root = container.querySelector<HTMLElement>('.pyro-calendar')!;
    expect(root.getAttribute('aria-label')).toBe('Brews');
    expect(root.dataset.timeZone).toBe('Europe/Berlin');
    // 0 (Sunday) of the contract is 7 of the Pyro Calendar: the month starts on Sunday Nov 1.
    expect(container.querySelector('[data-part="day"]')!.getAttribute('data-day')).toBe('2026-11-01');
    const stout = container.querySelector<HTMLElement>('[data-part~="event"][data-place="bar"][data-id="e1"]')!;
    expect(stout.dataset.decoration).toBe('success');
    // `primary` is no status of a calendar event.
    expect(container.querySelector<HTMLElement>('[data-part~="event"][data-place="bar"][data-id="e2"]')!.hasAttribute('data-decoration')).toBe(false);
    fireEvent.click(stout);
    fireEvent.click(button(container, 'Day'));
    fireEvent.click(button(container, 'Today'));
    expect(log).toEqual(['activate e1', 'period day', 'date 2026-11-19']);
  });
});

describe('the KanbanBoard adapter', () => {
  // `movingBy`: who else moves c1 (a card that another user moves is locked).
  const lanes = (log: string[], movingBy = [{ id: 'u1', name: 'Ana Lee', initials: 'AL' }]) => [
    {
      id: 'a',
      label: 'A',
      count: 1,
      decoration: 'warning',
      movable: true,
      cards: [
        {
          id: 'c1',
          label: 'One',
          content: <p data-x="c1">One body</p>,
          meta: <em>meta</em>,
          movingBy,
          menu: [{ id: 'm', label: 'Do', onSelect: () => log.push('select m') }],
        },
      ],
      menu: [{ id: 'rename', label: 'Edit', onSelect: () => log.push('rename a') }],
    },
    { id: 'b', label: 'B', cards: [], movable: true, hasMore: true },
    { id: 'none', label: 'No lane', cards: [], movable: false },
  ];

  test('content and meta are slots, movingBy shows, menus call onSelect, Load more sends the lane', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.KanbanBoard
        label="Board"
        presence
        lanes={lanes(log)}
        onActivate={(id) => log.push(`activate ${id}`)}
        onMoveCard={(card, lane, target, position) => log.push(`move ${card} ${lane} ${target} ${position}`)}
        onLoadMore={(lane) => log.push(`more ${lane}`)}
      />
    ));
    await settle();
    const card = container.querySelector<HTMLElement>('li[data-part="card"][data-id="c1"]')!;
    expect(text(card.querySelector('[data-x="c1"]')!)).toBe('One body');
    expect(text(card.querySelector('[data-part="card-meta"]')!)).toBe('meta');
    expect(card.hasAttribute('data-moving')).toBe(true);
    expect(text(card.querySelector('[data-part="mover"]')!)).toBe('AL');
    expect(card.querySelector('[data-part="mover-label"]')).toBeNull();
    expect(container.querySelector('section[data-id="a"]')!.getAttribute('data-decoration')).toBe('warning');
    fireEvent.click(card.querySelector('[data-x="c1"]')!);
    expect(log).toContain('activate c1');
    fireEvent.click(card.querySelector<HTMLElement>('[data-part="card-menu"] [role="menuitem"]')!);
    expect(log).toContain('select m');
    fireEvent.click(container.querySelector<HTMLElement>('section[data-id="a"] [data-part="lane-menu"] [role="menuitem"]')!);
    expect(log).toContain('rename a');
    fireEvent.click(button(container, 'Load more'));
    expect(log).toContain('more b');
  });

  test('movingLabel shows beside the initials of the mover', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.KanbanBoard
        label="Board"
        presence
        movingLabel="Moving"
        lanes={lanes(log)}
        onActivate={() => {}}
        onMoveCard={() => {}}
        onLoadMore={() => {}}
      />
    ));
    await settle();
    const mover = container.querySelector('li[data-id="c1"] [data-part="mover"]')!;
    expect(text(mover.querySelector('[data-part="mover-initials"]')!)).toBe('AL');
    expect(text(mover.querySelector('[data-part="mover-label"]')!)).toBe('Moving');
  });

  test('a keyboard move is positional: the card, its lane, the target and the position', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.KanbanBoard
        label="Board"
        presence
        lanes={lanes(log, [])}
        onActivate={() => {}}
        onMoveCard={(card, lane, target, position) => log.push(`move ${card} ${lane} ${target} ${position}`)}
        onLoadMore={() => {}}
        onPickUp={(card) => log.push(`pick ${card}`)}
        onPutDown={(card) => log.push(`put ${card}`)}
        onDropTarget={(card, drop) => log.push(`drop ${card} ${drop ? `${drop.lane} ${drop.target} ${drop.position}` : 'none'}`)}
      />
    ));
    await settle();
    const handle = container.querySelector<HTMLElement>('li[data-id="c1"] [data-part="handle"]')!;
    handle.focus();
    key(handle, ' ');
    key(handle, 'ArrowRight');
    key(handle, ' ');
    await settle();
    expect(log).toEqual(['pick c1', 'drop c1 b null last', 'put c1', 'move c1 b null last']);
  });

  test('without presence, a move shows no movers and sends no pick-up', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.KanbanBoard
        label="Board"
        lanes={lanes(log)}
        onActivate={() => {}}
        onMoveCard={(card, lane, target, position) => log.push(`move ${card} ${lane} ${target} ${position}`)}
        onLoadMore={() => {}}
        onPickUp={(card) => log.push(`pick ${card}`)}
        onPutDown={(card) => log.push(`put ${card}`)}
      />
    ));
    await settle();
    expect(container.querySelector('li[data-id="c1"]')!.hasAttribute('data-moving')).toBe(false);
    expect(container.querySelector('[data-part="mover"]')).toBeNull();
    const handle = container.querySelector<HTMLElement>('li[data-id="c1"] [data-part="handle"]')!;
    handle.focus();
    key(handle, ' ');
    key(handle, 'ArrowRight');
    key(handle, ' ');
    await settle();
    expect(log).toEqual(['move c1 b null last']);
  });

  test('a lane moves by its grip and by the Move items, through onMoveLane; a lane that is not movable has neither', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.KanbanBoard
        label="Board"
        lanes={lanes(log)}
        onActivate={() => {}}
        onMoveCard={() => {}}
        onLoadMore={() => {}}
        onMoveLane={(lane, target, position) => log.push(`lane ${lane} ${target} ${position}`)}
      />
    ));
    await settle();
    const grip = (lane: string) => container.querySelector<HTMLElement>(`section[data-id="${lane}"] [data-part="lane-handle"]`);
    const item = (lane: string, value: string) => container.querySelector<HTMLElement>(`section[data-id="${lane}"] [role="menuitem"][data-value="${value}"]`);
    expect(grip('none')).toBeNull();
    expect(item('none', 'move-lane-before')).toBeNull();
    expect(grip('a')!.getAttribute('aria-label')).toBe('Move lane A');
    grip('a')!.focus();
    key(grip('a')!, ' ');
    expect(container.querySelector('section[data-id="a"]')!.hasAttribute('data-lifted')).toBe(true);
    key(grip('a')!, 'ArrowRight');
    key(grip('a')!, ' ');
    fireEvent.click(item('b', 'move-lane-before')!);
    await settle();
    // One step right: after the lane it passed; Move left: before the previous lane.
    expect(log).toEqual(['lane a b after', 'lane b a before']);
    // Nothing moves past "No lane" at the end: b's Move right is disabled, and the grip stops.
    expect(item('b', 'move-lane-after')!.getAttribute('aria-disabled')).toBe('true');
    expect(item('a', 'move-lane-after')!.getAttribute('aria-disabled')).toBeNull();
    grip('b')!.focus();
    key(grip('b')!, ' ');
    key(grip('b')!, 'ArrowRight');
    key(grip('b')!, ' ');
    await settle();
    expect(log).toEqual(['lane a b after', 'lane b a before']);
  });

  test('a new moved count flashes its card', async () => {
    const [count, setCount] = createSignal(1);
    const { container } = render(() => (
      <timeComponents.KanbanBoard
        label="Board"
        lanes={[{ id: 'a', label: 'A', cards: [{ id: 'c1', label: 'One', content: <p>One</p>, moved: count() }] }]}
        onActivate={() => {}}
        onMoveCard={() => {}}
        onLoadMore={() => {}}
      />
    ));
    await settle();
    const card = () => container.querySelector('li[data-id="c1"]')!;
    expect(card().hasAttribute('data-flash')).toBe(false);
    setCount(2);
    await settle();
    expect(card().hasAttribute('data-flash')).toBe(true);
  });
});

describe('the Timeline adapter', () => {
  test('renders the content of the events, maps the decoration and the menu; Load more needs onLoadMore', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.Timeline
        label="History"
        orientation="vertical"
        today="2026-11-19"
        hasMore
        events={[
          {
            id: 't1',
            date: '2026-11-05',
            label: 'Brewed',
            content: <span data-c="t1">Brewed!</span>,
            decoration: 'success',
            menu: [{ id: 'undo', label: 'Undo', onSelect: () => log.push('undo') }],
          },
        ]}
        onActivate={(id) => log.push(`activate ${id}`)}
      />
    ));
    await settle();
    expect(text(container.querySelector('[data-c="t1"]')!)).toBe('Brewed!');
    expect(container.querySelector('li[data-id="t1"]')!.getAttribute('data-decoration')).toBe('success');
    expect(Array.from(container.querySelectorAll('button')).some((b) => text(b) === 'Load more')).toBe(false);
    fireEvent.click(container.querySelector('li[data-id="t1"] [data-part="open"]')!);
    fireEvent.click(container.querySelector('li[data-id="t1"] [role="menuitem"]')!);
    expect(log).toEqual(['activate t1', 'undo']);
  });

  test('horizontal: the adapter owns the zoom; Load more calls onLoadMore', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.Timeline
        label="History"
        orientation="horizontal"
        today="2026-11-19"
        hasMore
        events={[{ id: 't1', date: '2026-11-05', end: '2026-11-08', label: 'Fermenting', content: 'Fermenting' }]}
        onActivate={(id) => log.push(`activate ${id}`)}
        onLoadMore={() => log.push('more')}
      />
    ));
    await settle();
    const root = container.querySelector<HTMLElement>('.pyro-timeline')!;
    expect(root.dataset.zoom).toBe('week');
    fireEvent.click(button(container, 'Days'));
    await settle();
    expect(root.dataset.zoom).toBe('day');
    expect(button(container, 'Days').getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(container.querySelector('[data-part="bar"][data-id="t1"] button')!);
    fireEvent.click(button(container, 'Load more'));
    expect(log).toEqual(['activate t1', 'more']);
  });
});

describe('the Gantt adapter', () => {
  const rows = [
    { id: 'r1', label: 'R1', cells: [<b data-cell="r1">R1</b>, 'IPA'], start: '2026-11-10', end: '2026-11-12', progress: 0.5, group: 'g1', barLabel: 'R1' },
    { id: 'r2', label: 'R2', cells: [<b data-cell="r2">R2</b>, 'Stout'], start: '2026-11-14', end: null, progress: 75, group: 'g1', barLabel: 'R2' },
    { id: 'r3', label: 'R3', cells: ['R3', 'Lager'], start: null, end: null, barLabel: 'R3, not scheduled' },
  ];

  test('the columns and the cells, the progress in percent, the groups the adapter opens and closes', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.Gantt
        label="Schedule"
        columns={['Batch', 'Style']}
        rows={rows}
        groups={[{ id: 'g1', label: 'Fermenting' }]}
        zoom="day"
        today="2026-11-19"
        onZoom={(z) => log.push(`zoom ${z}`)}
        onActivate={(id) => log.push(`activate ${id}`)}
      />
    ));
    await settle();
    expect(Array.from(container.querySelectorAll('[data-part="header"]')).map((h) => text(h))).toEqual(['Batch', 'Style']);
    expect(text(container.querySelector('[data-cell="r1"]')!)).toBe('R1');
    expect(text(container.querySelector('[data-part="row"][data-id="r2"]')!)).toContain('Stout');
    expect(text(container.querySelector('[data-part="bar"][data-id="r1"]')!)).toBe('R1 · 50%');
    expect(text(container.querySelector('[data-part="bar"][data-id="r2"]')!)).toBe('R2 · 75%');
    // A row without a start shows in the table, with no bar.
    expect(text(container.querySelector('[data-part="row"][data-id="r3"]')!)).toContain('Lager');
    expect(container.querySelector('[data-part="bar"][data-id="r3"]')).toBeNull();
    const toggle = container.querySelector<HTMLElement>('[data-part="group-toggle"]')!;
    expect(toggle.getAttribute('aria-expanded')).toBe('true');
    fireEvent.click(toggle);
    await settle();
    expect(toggle.getAttribute('aria-expanded')).toBe('false');
    expect(container.querySelector('[data-part="row"][data-id="r1"]')).toBeNull();
    fireEvent.click(toggle);
    await settle();
    fireEvent.click(container.querySelector('[data-part="bar"][data-id="r1"]')!);
    fireEvent.click(button(container, 'Weeks'));
    expect(log).toEqual(['activate r1', 'zoom week']);
  });

  test('the week zoom starts its weeks on weekStartsOn (Monday by default)', async () => {
    const week = [{ id: 'w', label: 'W', cells: ['W'], start: '2026-11-10', end: '2026-11-25', barLabel: 'W' }];
    const days = (weekStartsOn?: 0 | 1 | 6) => {
      const { container, unmount } = render(() => (
        <timeComponents.Gantt label="Schedule" columns={['Batch']} rows={week} zoom="week" today="2026-11-19" weekStartsOn={weekStartsOn} onZoom={() => {}} onActivate={() => {}} />
      ));
      const ticks = Array.from(container.querySelectorAll('[data-part="tick"]')).map((t) => Number(/\d+/.exec(t.textContent ?? '')?.[0]));
      unmount();
      return ticks;
    };
    const monday = days();
    expect(monday.length).toBeGreaterThan(1);
    expect(days(1)).toEqual(monday);
    expect(days(0)).toEqual(monday.map((day) => day - 1));
  });

  test('onMove gets positional values; a row menu calls onSelect', async () => {
    const log: string[] = [];
    const { container } = render(() => (
      <timeComponents.Gantt
        label="Schedule"
        columns={['Batch']}
        rows={[
          { id: 'r1', label: 'R1', cells: ['R1'], start: '2026-11-10', end: '2026-11-12', barLabel: 'R1', menu: [{ id: 'open', label: 'Open', onSelect: () => log.push('open r1') }] },
        ]}
        zoom="day"
        today="2026-11-19"
        onZoom={() => {}}
        onActivate={() => {}}
        onMove={(id, start, end) => {
          log.push(`move ${id} ${start} ${end}`);
          return Promise.resolve();
        }}
      />
    ));
    await settle();
    const bar = container.querySelector<HTMLElement>('[data-part="bar"]')!;
    bar.focus();
    key(bar, 'ArrowRight', { shiftKey: true });
    expect(log).toEqual(['move r1 2026-11-11 2026-11-13']);
    fireEvent.click(container.querySelector('[data-part="row-menu"] [role="menuitem"]')!);
    expect(log).toContain('open r1');
  });
});
