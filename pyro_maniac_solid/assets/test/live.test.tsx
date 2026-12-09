import { describe, expect, it, vi } from 'vitest';
import { createRoot, createSignal, flush } from 'solid-js';
import type { Socket } from 'phoenix';
import { createGet, createRead, type ReadCalls } from '../src/read';
import { toast, toastShown } from '../src/pyro';
import { PyroManiacProvider } from '../src/context';
import { render } from './support/render';
import type { ReadArgs } from '../src/rpc';
import {
  followPage,
  followPresence,
  pyroManiacPagePresence,
  pyroManiacPagePresent,
  pyroManiacPresence,
  pyroManiacPresent,
  setLive,
  setRecordPresence,
  trackPresence,
} from '../src/live';
import { appRoot, currentItem, isHotkey, matchEntries, navItems, type NavEntry } from '../src/navigation'

// The notices of `notify`: the real toasts (`toastShown`), and who asked.
vi.mock('../src/pyro', async (original) => {
  const pyro = await original<typeof import('../src/pyro')>();
  return { ...pyro, toast: vi.fn(pyro.toast) };
});

type Row = { id: string; name: string };

// A stand-in for Phoenix's socket: the channels that it joined, the
// handlers of each, and what the client pushed.
function fakeSocket() {
  const channels: {
    topic: string;
    payload: Record<string, unknown>;
    handlers: Map<string, (payload: any) => void>;
    pushes: [string, unknown][];
    left: boolean;
  }[] = [];
  const socket = {
    channel(topic: string, payload: Record<string, unknown>) {
      const entry = { topic, payload, handlers: new Map(), pushes: [] as [string, unknown][], left: false };
      channels.push(entry);
      const receiver = {
        receive(status: string, callback: () => void) {
          if (status === 'ok') queueMicrotask(callback);
          return receiver;
        },
      };
      return {
        on: (event: string, handler: (payload: unknown) => void) => entry.handlers.set(event, handler),
        join: () => receiver,
        push: (event: string, payload: unknown) => entry.pushes.push([event, payload]),
        leave: () => {
          entry.left = true;
        },
      };
    },
  } as unknown as Socket;
  const open = () => channels.filter((c) => !c.left);
  return { socket, channels, open };
}

// The RPC over `db`: a filter on an id reads that record.
function fakeCalls(db: () => Row[]) {
  const calls: ReadArgs[] = [];
  const api: ReadCalls = {
    read: vi.fn(async (_name: string | null, args: ReadArgs) => {
      calls.push(args);
      const filter = JSON.stringify(args.filter ?? {});
      const id = /"id":\{"eq":"([^"]+)"\}/.exec(filter)?.[1];
      const results = id ? db().filter((r) => r.id === id) : db();
      return {
        success: true as const,
        data: { results, count: results.length, hasMore: false, nextPage: null, previousPage: null },
      };
    }) as ReadCalls['read'],
  };
  return { api, calls };
}

const settle = async (ms = 0) => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, ms));
  flush();
};

describe(':realtime', () => {
  it('joins the channel of the component with the resource, and applies each kind of change', async () => {
    const { socket, open } = fakeSocket();
    setLive({ socket, actorId: () => 'me' });
    let db: Row[] = [
      { id: '1', name: 'B-1' },
      { id: '2', name: 'B-2' },
    ];
    const { api, calls } = fakeCalls(() => db);
    let read!: ReturnType<typeof createRead<Row>>;
    const dispose = createRoot((dispose) => {
      read = createRead<Row>({
        action: 'listBatches',
        resource: 'Brewery.Batch',
        fields: ['id', 'name'],
        filter: () => ({ stage: { eq: 'brewing' } }),
        realtime: { create: 'prepend', update: 'replace', destroy: 'remove' },
        channel: 'BreweryWeb.BatchesPage',
        calls: api,
      });
      return dispose;
    });
    await settle();
    expect(open().map((c) => [c.topic, c.payload])).toEqual([
      ['pyro_maniac:page:BreweryWeb.BatchesPage', { resources: ['Brewery.Batch'], presence: false }],
    ]);
    const change = open()[0].handlers.get('change')!;

    // A new record: read with the read's own filter, at the start.
    db = [{ id: '3', name: 'B-3' }, ...db];
    change({ resource: 'Brewery.Batch', type: 'create', id: '3' });
    await settle();
    expect(calls.at(-1)!.filter).toEqual({ and: [{ stage: { eq: 'brewing' } }, { id: { eq: '3' } }] });
    expect(read.rows.map((r) => r.id)).toEqual(['3', '1', '2']);
    expect(read.count).toBe(3);

    // An update of a row on the screen: replaced in place.
    db = db.map((r) => (r.id === '1' ? { ...r, name: 'B-1 dry hopped' } : r));
    change({ resource: 'Brewery.Batch', type: 'update', id: '1' });
    await settle();
    expect(read.rows.map((r) => r.name)).toEqual(['B-3', 'B-1 dry hopped', 'B-2']);

    // An update that leaves the read's filter: out.
    db = db.filter((r) => r.id !== '2');
    change({ resource: 'Brewery.Batch', type: 'update', id: '2' });
    await settle();
    expect(read.rows.map((r) => r.id)).toEqual(['3', '1']);

    // A destroy: removed without a read.
    const before = calls.length;
    change({ resource: 'Brewery.Batch', type: 'destroy', id: '3' });
    await settle();
    expect(read.rows.map((r) => r.id)).toEqual(['1']);
    expect(calls.length).toBe(before);

    // Another resource changes nothing.
    change({ resource: 'Brewery.Tank', type: 'destroy', id: '1' });
    await settle();
    expect(read.rows.map((r) => r.id)).toEqual(['1']);

    dispose();
    await settle();
    expect(open()).toEqual([]);
  });

  it('`reload` reads again on any change, once for a burst', async () => {
    const { socket, open } = fakeSocket();
    setLive({ socket });
    const { api, calls } = fakeCalls(() => [{ id: '1', name: 'B-1' }]);
    createRoot(() =>
      createRead<Row>({
        action: 'listBatches',
        resource: 'Brewery.Batch',
        fields: ['id'],
        realtime: { reload: true },
        channel: 'BreweryWeb.TodayPage',
        calls: api,
      }),
    );
    await settle();
    const change = open()[0].handlers.get('change')!;
    change({ resource: 'Brewery.Batch', type: 'update', id: '9' });
    change({ resource: 'Brewery.Batch', type: 'create', id: '8' });
    await settle(80);
    expect(calls.length).toBe(2);
  });

  it('a kind that is not given changes nothing', async () => {
    const { socket, open } = fakeSocket();
    setLive({ socket });
    const { api, calls } = fakeCalls(() => [{ id: '1', name: 'B-1' }]);
    createRoot(() =>
      createRead<Row>({
        action: 'listLate',
        resource: 'Brewery.Batch',
        fields: ['id'],
        realtime: { update: 'replace' },
        channel: 'BreweryWeb.LatePage',
        calls: api,
      }),
    );
    await settle();
    open()[0].handlers.get('change')!({ resource: 'Brewery.Batch', type: 'create', id: '2' });
    await settle(80);
    expect(calls.length).toBe(1);
  });

  it('one channel per component, joined again with a resource that a later read needs', async () => {
    const { socket, channels, open } = fakeSocket();
    setLive({ socket });
    const { api } = fakeCalls(() => []);
    const options = { action: 'list', fields: ['id'], realtime: { reload: true }, channel: 'Page', calls: api };
    createRoot(() => createRead({ ...options, resource: 'A' }));
    createRoot(() => createRead({ ...options, resource: 'A' }));
    await settle();
    expect(channels.length).toBe(1);
    createRoot(() => createRead({ ...options, resource: 'B' }));
    await settle();
    expect(open().map((c) => c.payload.resources)).toEqual([['A', 'B']]);
  });
});

describe(':realtime="notify"', () => {
  it('keeps the rows, shows one notice for several changes, and its Reload reads again on the same page', async () => {
    vi.mocked(toast).mockClear();
    const { socket, open } = fakeSocket();
    setLive({ socket });
    let db: Row[] = [
      { id: '1', name: 'B-1' },
      { id: '2', name: 'B-2' },
    ];
    const { api, calls } = fakeCalls(() => db);
    let read!: ReturnType<typeof createRead<Row>>;
    createRoot(() => {
      read = createRead<Row>({
        action: 'listBatches',
        resource: 'Brewery.Batch',
        fields: ['id', 'name'],
        page: () => ({ limit: 10, offset: 20 }),
        realtime: { notify: true },
        channel: 'BreweryWeb.NotifyPage',
        calls: api,
      });
    });
    await settle();
    expect(read.stale).toBe(false);
    const change = open()[0].handlers.get('change')!;

    // A burst: the rows stay, nothing reads, one notice.
    db = [{ id: '3', name: 'B-3' }, { id: '1', name: 'B-1 dry hopped' }];
    change({ resource: 'Brewery.Batch', type: 'create', id: '3' });
    change({ resource: 'Brewery.Batch', type: 'update', id: '1' });
    change({ resource: 'Brewery.Batch', type: 'destroy', id: '2' });
    await settle(80);
    expect(read.rows.map((r) => r.name)).toEqual(['B-1', 'B-2']);
    expect(calls.length).toBe(1);
    expect(read.stale).toBe(true);
    expect(toast).toHaveBeenCalledTimes(1);
    const notice = vi.mocked(toast).mock.calls[0][0];
    expect(notice).toMatchObject({
      id: 'pyro-realtime-BreweryWeb.NotifyPage-Brewery.Batch',
      decoration: 'info',
      message: 'This list has new changes.',
      action: { label: 'Reload' },
    });
    expect(toastShown(notice.id!)).toBe(true);

    // A change while the notice shows: no second notice.
    change({ resource: 'Brewery.Batch', type: 'update', id: '3' });
    await settle(80);
    expect(toast).toHaveBeenCalledTimes(1);
    expect(read.rows.map((r) => r.id)).toEqual(['1', '2']);

    // Reload: the read again, with its page; the notice closes.
    notice.action!.onClick();
    await settle();
    expect(calls.length).toBe(2);
    expect(calls[1].page).toEqual({ limit: 10, offset: 20 });
    expect(read.rows.map((r) => r.name)).toEqual(['B-3', 'B-1 dry hopped']);
    expect(read.stale).toBe(false);
    expect(toastShown(notice.id!)).toBe(false);
  });

  it('per kind: `create notify` tells, `update replace` replaces', async () => {
    vi.mocked(toast).mockClear();
    const { socket, open } = fakeSocket();
    setLive({ socket });
    let db: Row[] = [{ id: '1', name: 'B-1' }];
    const { api } = fakeCalls(() => db);
    let read!: ReturnType<typeof createRead<Row>>;
    createRoot(() => {
      read = createRead<Row>({
        action: 'listBatches',
        resource: 'Brewery.Batch',
        fields: ['id', 'name'],
        realtime: { create: 'notify', update: 'replace' },
        channel: 'BreweryWeb.KindsPage',
        calls: api,
      });
    });
    await settle();
    const change = open()[0].handlers.get('change')!;
    db = [{ id: '1', name: 'B-1 racked' }];
    change({ resource: 'Brewery.Batch', type: 'update', id: '1' });
    await settle(80);
    expect(read.rows.map((r) => r.name)).toEqual(['B-1 racked']);
    expect(read.stale).toBe(false);
    expect(toast).not.toHaveBeenCalled();

    db = [...db, { id: '2', name: 'B-2' }];
    change({ resource: 'Brewery.Batch', type: 'create', id: '2' });
    await settle(80);
    expect(read.rows.map((r) => r.id)).toEqual(['1']);
    expect(read.stale).toBe(true);
    expect(toast).toHaveBeenCalledTimes(1);
  });

  it('a get tells only of its own record', async () => {
    vi.mocked(toast).mockClear();
    const { socket, open } = fakeSocket();
    setLive({ socket });
    const { api } = fakeCalls(() => [{ id: '1', name: 'B-1' }]);
    let get!: ReturnType<typeof createGet<Row>>;
    createRoot(() => {
      get = createGet<Row>({
        action: 'listBatches',
        resource: 'Brewery.Batch',
        fields: ['id', 'name'],
        filter: () => ({ id: { eq: '1' } }),
        realtime: { notify: true },
        channel: 'BreweryWeb.BatchPage',
        calls: api,
      });
    });
    await settle();
    const change = open()[0].handlers.get('change')!;
    change({ resource: 'Brewery.Batch', type: 'update', id: '2' });
    await settle(80);
    expect(get.stale).toBe(false);
    expect(toast).not.toHaveBeenCalled();

    change({ resource: 'Brewery.Batch', type: 'update', id: '1' });
    await settle(80);
    expect(get.stale).toBe(true);
    expect(vi.mocked(toast).mock.calls[0][0].message).toBe('This record has new changes.');
  });
});

describe(':presence', () => {
  it('gives the other users on a record, not the actor', () => {
    setLive({ socket: null, actorId: () => 'me' });
    setRecordPresence('Brewery.Batch', [
      { id: 'me', name: 'Me', initials: 'M', ids: ['b1'] },
      { id: 'u2', name: 'Ana Lima', initials: 'AL', ids: ['b1', 'b2'] },
      { id: 'u3', name: 'Ben Ito', initials: 'BI', ids: ['b2'] },
    ]);
    flush();
    expect(pyroManiacPresence('P', 'Brewery.Batch', 'b1')).toEqual({
      users: [{ id: 'u2', name: 'Ana Lima', initials: 'AL' }],
      label: 'Viewing: Ana Lima',
    });
    expect(pyroManiacPresent('P', 'Brewery.Batch', 'b2')).toBe(true);
    expect(pyroManiacPresent('P', 'Brewery.Batch', 'b3')).toBe(false);
    expect(pyroManiacPresent('P', 'Brewery.Batch', undefined)).toBe(false);
  });

  it('joins with the presence, and tells the channel the record that the user is on', async () => {
    const { socket, open } = fakeSocket();
    setLive({ socket, actorId: () => 'me' });
    const [id, setId] = createSignal<string | undefined>('b1');
    const dispose = createRoot((dispose) => {
      trackPresence('BreweryWeb.BatchPage', 'Brewery.Batch', id);
      followPresence('BreweryWeb.BatchPage', 'Brewery.Batch');
      return dispose;
    });
    await settle();
    const [channel] = open();
    expect(channel.payload).toEqual({ resources: ['Brewery.Batch'], presence: true });
    expect(channel.pushes).toEqual([['view:start', { resource: 'Brewery.Batch', ids: ['b1'] }]]);

    channel.handlers.get('presence')!({
      topic: 'pyro_maniac:presence:record:Brewery.Batch',
      users: [{ id: 'u9', name: 'Cleo Park', initials: 'CP', ids: ['b1'] }],
    });
    flush();
    expect(pyroManiacPresence('BreweryWeb.BatchPage', 'Brewery.Batch', 'b1').users.map((u) => u.name)).toEqual(['Cleo Park']);

    setId('b2');
    await settle();
    expect(channel.pushes.at(-1)).toEqual(['view:start', { resource: 'Brewery.Batch', ids: ['b2'] }]);

    dispose();
    await settle();
    expect(channel.left).toBe(true);
  });
});

describe(':presence={:page}', () => {
  it('joins the channel of the page with the presence, and gives the other users on it', async () => {
    const { socket, open } = fakeSocket();
    setLive({ socket, actorId: () => 'me' });
    const dispose = createRoot((dispose) => {
      followPage('BreweryWeb.CellarPage');
      return dispose;
    });
    await settle();
    const [channel] = open();
    expect(channel.topic).toBe('pyro_maniac:page:BreweryWeb.CellarPage');
    expect(channel.payload).toEqual({ resources: [], presence: true });
    expect(pyroManiacPagePresent('BreweryWeb.CellarPage')).toBe(false);

    channel.handlers.get('presence')!({
      topic: 'pyro_maniac:presence:page:BreweryWeb.CellarPage',
      users: [
        { id: 'me', name: 'Me', initials: 'M', ids: [] },
        { id: 'u2', name: 'Ana Lima', initials: 'AL', ids: [] },
      ],
    });
    // The view topic of another page is not this page's.
    channel.handlers.get('presence')!({
      topic: 'pyro_maniac:presence:page:BreweryWeb.BatchesPage',
      users: [{ id: 'u3', name: 'Ben Ito', initials: 'BI', ids: [] }],
    });
    flush();
    expect(pyroManiacPagePresence('BreweryWeb.CellarPage')).toEqual({
      users: [{ id: 'u2', name: 'Ana Lima', initials: 'AL' }],
      label: 'Viewing: Ana Lima',
    });
    expect(pyroManiacPagePresent('BreweryWeb.BatchesPage')).toBe(false);

    // The page closes: its channel leaves, and nobody shows.
    dispose();
    await settle();
    expect(channel.left).toBe(true);
    expect(pyroManiacPagePresent('BreweryWeb.CellarPage')).toBe(false);
  });
});

describe('a board', () => {
  it('shows the cards that other users move and where they would drop, and sends the user’s own moves', async () => {
    const { socket, open } = fakeSocket();
    const { api } = fakeCalls(() => [{ id: 'c1', name: 'Mash in' }]);
    let read!: ReturnType<typeof createRead<Row>>;
    function Board() {
      read = createRead<Row>({
        action: 'board',
        resource: 'Brewery.Task',
        fields: ['id', 'name'],
        lanes: {
          resource: 'Brewery.Task',
          field: 'stage',
          rank: 'rank',
          dynamic: false,
          values: [
            { value: 'todo', label: 'To do' },
            { value: 'done', label: 'Done' },
          ],
          move: { rpc: 'moveTask', target: 'targetId', placement: 'placement' },
          presence: { action: 'move_card', channel: 'BreweryWeb.CellarPage' },
        },
        calls: api,
      });
      return null;
    }
    const [location] = createSignal({ pathname: '/cellar', search: '' });
    render(() => (
      <PyroManiacProvider rpc={{} as never} router={{ location, navigate: () => {} }}>
        <Board />
      </PyroManiacProvider>
    ));
    // The provider's socket is none: the fake one joins (after the setup).
    setLive({ socket, actorId: () => 'me' });
    await settle();
    const [channel] = open();
    expect(channel.payload).toEqual({ resources: ['Brewery.Task'], presence: true });

    channel.handlers.get('presence')!({
      topic: 'pyro_maniac:presence:edit:Brewery.Task:move_card',
      users: [
        { id: 'me', name: 'Me', initials: 'M', ids: ['c9'], drop: null },
        { id: 'u2', name: 'Ana Lima', initials: 'AL', ids: ['c1'], drop: { lane: 'done', target: null, position: 'last', row: null } },
      ],
    });
    flush();
    const ana = { id: 'u2', name: 'Ana Lima', initials: 'AL' };
    expect(read.moving()).toEqual([{ id: 'c1', user: ana }]);
    expect(read.remoteDrops()).toEqual([{ id: 'c1', position: 'last', group: 'done', user: ana }]);

    read.onPickUp()({ id: 'c1' });
    read.onDropTarget()({ id: 'c1', target: null, position: 'last', group: 'done' });
    read.onDropTarget()({ id: 'c1', target: null, position: null, group: null });
    read.onPutDown()({ id: 'c1' });
    const edit = { resource: 'Brewery.Task', action: 'move_card' };
    expect(channel.pushes).toEqual([
      ['edit:start', { ...edit, ids: ['c1'] }],
      ['edit:start', { ...edit, ids: ['c1'], drop: { lane: 'done', target: null, position: 'last' } }],
      ['edit:start', { ...edit, ids: ['c1'] }],
      ['edit:stop', edit],
    ]);
  });

  it('shows the lanes that other users move, and sends the user’s own (dynamic lanes)', async () => {
    const { socket, open } = fakeSocket();
    const { api } = fakeCalls(() => []);
    let read!: ReturnType<typeof createRead<Row>>;
    function Board() {
      read = createRead<Row>({
        action: 'board',
        resource: 'Brewery.Task',
        fields: ['id', 'name'],
        lanes: {
          resource: 'Brewery.Task',
          field: 'stageId',
          rank: 'rank',
          dynamic: true,
          values: [],
          move: { rpc: 'moveTask', target: 'targetId', placement: 'placement' },
          manage: {
            resource: 'Brewery.Stage',
            channel: 'BreweryWeb.CellarPage',
            create: null,
            update: null,
            destroy: null,
            move: 'moveStage',
            name: 'name',
            confirm: null,
            presence: { action: 'move' },
          },
        },
        calls: api,
      });
      return null;
    }
    const [location] = createSignal({ pathname: '/cellar', search: '' });
    render(() => (
      <PyroManiacProvider rpc={{} as never} router={{ location, navigate: () => {} }}>
        <Board />
      </PyroManiacProvider>
    ));
    setLive({ socket, actorId: () => 'me' });
    await settle();
    const [channel] = open();
    expect(channel.payload).toEqual({ resources: ['Brewery.Stage', 'Brewery.Task'], presence: true });

    channel.handlers.get('presence')!({
      topic: 'pyro_maniac:presence:edit:Brewery.Stage:move',
      users: [
        { id: 'me', name: 'Me', initials: 'M', ids: ['s9'], drop: null },
        { id: 'u2', name: 'Ana Lima', initials: 'AL', ids: ['s1'], drop: { target: 's3', position: 'after' } },
      ],
    });
    flush();
    const ana = { id: 'u2', name: 'Ana Lima', initials: 'AL' };
    expect(read.movingLanes()).toEqual([{ id: 's1', user: ana }]);
    // Where Ana's lane would drop: after s3.
    expect(read.remoteLaneDrops()).toEqual([{ id: 's1', target: 's3', position: 'after', user: ana }]);

    read.onPickUpLane()({ id: 's2' });
    read.onLaneDropTarget()({ id: 's2', target: 's1', position: 'before' });
    read.onLaneDropTarget()({ id: 's2', target: null, position: null });
    read.onPutDownLane()({ id: 's2' });
    const edit = { resource: 'Brewery.Stage', action: 'move' };
    expect(channel.pushes).toEqual([
      ['edit:start', { ...edit, ids: ['s2'] }],
      ['edit:start', { ...edit, ids: ['s2'], drop: { target: 's1', position: 'before' } }],
      ['edit:start', { ...edit, ids: ['s2'] }],
      ['edit:stop', edit],
    ]);
  });
});

describe('a time axis', () => {
  it('shows the items that other users drag and where they would go, and sends the user’s own drags', async () => {
    const { socket, open } = fakeSocket();
    const { api } = fakeCalls(() => []);
    let read!: ReturnType<typeof createRead<Row>>;
    function Schedule() {
      read = createRead<Row>({
        action: 'hours',
        resource: 'Brewery.Task',
        fields: ['id', 'name'],
        range: {
          start: 'startsAt',
          end: 'endsAt',
          window: true,
          item: { start: 'start', end: 'end' },
          presence: { action: 'schedule', channel: 'BreweryWeb.SchedulePage' },
        },
        calls: api,
      });
      return null;
    }
    const [location] = createSignal({ pathname: '/cellar', search: '' });
    render(() => (
      <PyroManiacProvider rpc={{} as never} router={{ location, navigate: () => {} }}>
        <Schedule />
      </PyroManiacProvider>
    ));
    setLive({ socket, actorId: () => 'me' });
    await settle();
    const [channel] = open();
    expect(channel.payload).toEqual({ resources: ['Brewery.Task'], presence: true });

    const start = '2026-11-12T13:00:00Z';
    const end = '2026-11-12T15:00:00Z';
    channel.handlers.get('presence')!({
      topic: 'pyro_maniac:presence:edit:Brewery.Task:schedule',
      users: [
        { id: 'me', name: 'Me', initials: 'M', ids: ['t9'], drop: null },
        { id: 'u2', name: 'Ana Lima', initials: 'AL', ids: ['t1'], drop: { start, end } },
        { id: 'u3', name: 'Ben Ito', initials: 'BI', ids: ['t2'], drop: null },
      ],
    });
    flush();
    const ana = { id: 'u2', name: 'Ana Lima', initials: 'AL' };
    const ben = { id: 'u3', name: 'Ben Ito', initials: 'BI' };
    expect(read.movingItems()).toEqual([
      { id: 't1', user: ana },
      { id: 't2', user: ben },
    ]);
    // Ben's drag is over no place yet.
    expect(read.itemDrops()).toEqual([{ id: 't1', start, end, user: ana }]);

    read.onPickUpItem()({ id: 't3' });
    read.onItemDropTarget()({ id: 't3', start, end });
    read.onItemDropTarget()({ id: 't3', start: null, end: null });
    read.onPutDownItem()({ id: 't3' });
    const edit = { resource: 'Brewery.Task', action: 'schedule' };
    expect(channel.pushes).toEqual([
      ['edit:start', { ...edit, ids: ['t3'] }],
      ['edit:start', { ...edit, ids: ['t3'], drop: { start, end } }],
      ['edit:start', { ...edit, ids: ['t3'] }],
      ['edit:stop', edit],
    ]);
  });
});

describe('the navigation', () => {
  const tree: NavEntry[] = [
    { kind: 'item', name: 'dashboard', label: 'Dashboard', href: '/' },
    {
      kind: 'group',
      name: 'production',
      label: 'Production',
      items: [
        { kind: 'item', name: 'batches', label: 'Batches', href: '/batches' },
        { kind: 'item', name: 'batches_new', label: 'New batch', href: '/batches/new' },
      ],
    },
    { kind: 'item', name: 'docs', label: 'Docs', href: 'https://example.com', external: true },
  ];

  it('flattens the groups, and finds the current item by the longest route', () => {
    expect(navItems(tree).map((i) => i.name)).toEqual(['dashboard', 'batches', 'batches_new', 'docs']);
    expect(currentItem(tree, '/')).toBe('dashboard');
    expect(currentItem(tree, '/batches/b1')).toBe('batches');
    expect(currentItem(tree, '/batches/new')).toBe('batches_new');
    expect(currentItem(tree, '/batchesx')).toBeUndefined();
  });

  it('matches the palette by each word, and knows its hotkey', () => {
    const entries = [{ words: 'quality tests' }, { words: 'new batch brew' }];
    expect(matchEntries(entries, 'Bat BR')).toEqual([{ words: 'new batch brew' }]);
    expect(matchEntries(entries, '')).toEqual(entries);
    // The best first: the start of the label, then the start of a word.
    const pages = [{ words: 'quality tests' }, { words: 'ingredients by recipe' }, { words: 'recipes' }, { words: 'precipitation' }];
    expect(matchEntries(pages, 'recip').map((e) => e.words)).toEqual(['recipes', 'ingredients by recipe', 'precipitation']);
    const key = (init: KeyboardEventInit) => new KeyboardEvent('keydown', init);
    expect(isHotkey(key({ key: 'k', ctrlKey: true }), 'mod+k')).toBe(true);
    expect(isHotkey(key({ key: 'K', metaKey: true }), 'mod+k')).toBe(true);
    expect(isHotkey(key({ key: 'k' }), 'mod+k')).toBe(false);
    expect(isHotkey(key({ key: 'k', ctrlKey: true, shiftKey: true }), 'mod+k')).toBe(false);
  });

  it('puts the palette at the root of the app, where Solid delegates its events', () => {
    const app = document.createElement('div');
    app.innerHTML = '<main><nav><span></span></nav></main>';
    document.body.append(app);
    expect(appRoot(app.querySelector('span')!)).toBe(app);
    app.remove();
  });
});
