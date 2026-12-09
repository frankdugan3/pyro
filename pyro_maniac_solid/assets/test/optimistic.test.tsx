// Every interaction is optimistic (`optimistic.ts`, `change.ts`): the change
// shows at once in every read of the resource, stays while the action runs,
// gives way to the answer, or goes back with the error; a conflict shows
// theirs and offers mine again; the answers and the realtime changes of a
// record land in the order they were asked for.
import { afterEach, describe, expect, it, vi } from 'vitest';
import { createRoot, flush } from 'solid-js';
import type { Socket } from 'phoenix';
import { createRead, type ReadCalls } from '../src/read';
import { noteChange, setLive } from '../src/live';
import { changeRecord, createStamps, isConflict, predict, withChanges } from '../src/optimistic';
import { runOnRecord, type RecordRunner } from '../src/change';
import { englishMessages } from '../src/messages';
import type { ReadArgs, RpcResult } from '../src/rpc';
import { toast } from '../src/pyro';

vi.mock('../src/pyro', async (original) => ({ ...(await original<typeof import('../src/pyro')>()), toast: vi.fn() }));

type Row = { id: string; name: string; version: number };

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>((r) => (resolve = r));
  return { promise, resolve };
}

// The RPC over `db`: a filter on an id reads that record; `hold` keeps the
// next reads waiting until `release`.
function fakeCalls(db: () => Row[]) {
  const reads: ReadArgs[] = [];
  let held: (() => void)[] | null = null;
  const answer = (args: ReadArgs) => {
    const id = /"id":\{"eq":"([^"]+)"\}/.exec(JSON.stringify(args.filter ?? {}))?.[1];
    const results = id ? db().filter((r) => r.id === id) : db();
    return { success: true as const, data: { results, count: results.length, hasMore: false, nextPage: null, previousPage: null } };
  };
  const api: ReadCalls = {
    read: vi.fn(async (_name: string | null, args: ReadArgs) => {
      reads.push(args);
      // The record as it is when the read is asked for.
      const result = answer(args);
      if (held) await new Promise<void>((resolve) => held!.push(resolve));
      return result;
    }) as ReadCalls['read'],
  };
  return {
    api,
    reads,
    hold: () => (held = []),
    release: () => {
      const waiting = held ?? [];
      held = null;
      waiting.forEach((resolve) => resolve());
    },
  };
}

// Each read lives until the end of its test.
const disposers: (() => void)[] = [];
const read = (api: ReadCalls, extra: Record<string, unknown> = {}) =>
  createRoot((dispose) => {
    disposers.push(dispose);
    return createRead<Row>({ action: 'listBatches', resource: 'T.Batch', fields: ['id', 'name', 'version'], calls: api, ...extra });
  });

function runner(read: ReadCalls['read'], run: (args: any) => Promise<RpcResult<any>>) {
  const calls = { run: vi.fn((_name: string | null, args: any) => run(args)), read };
  const value: RecordRunner = { calls, m: englishMessages.m };
  return { value, run: calls.run };
}

const rename = { resource: 'T.Batch', rpc: 'renameBatch', kind: 'update' as const, id: '1', version: 'version', read: 'listBatches', failed: 'Rename failed' };
const prediction = { inputs: { name: 'name' }, labels: { name: 'Name' } };

afterEach(() => {
  vi.mocked(toast).mockClear();
  disposers.splice(0).forEach((dispose) => dispose());
});

describe('an optimistic update', () => {
  it('shows at once in every read of the resource, keeps it while a read loads again, then takes the answer', async () => {
    let db: Row[] = [{ id: '1', name: 'B-1', version: 1 }, { id: '2', name: 'B-2', version: 1 }];
    const { api } = fakeCalls(() => db);
    const table = read(api);
    const calendar = read(api, { action: 'listCalendar' });
    await settle();

    const answer = deferred<RpcResult<Row>>();
    const { value, run } = runner(api.read, () => answer.promise);
    const done = runOnRecord(value, { ...rename, input: { name: 'B-1 dry' }, prediction });
    await settle();

    expect(table.rows.map((r) => r.name)).toEqual(['B-1 dry', 'B-2']);
    expect(calendar.rows.map((r) => r.name)).toEqual(['B-1 dry', 'B-2']);
    // It sends the version of the record that the reads show, and asks for what it predicted.
    expect(run).toHaveBeenCalledWith('renameBatch', {
      identity: '1',
      input: { name: 'B-1 dry', expectedVersion: 1 },
      fields: ['id', 'name', 'version'],
    });

    // A read again while the action runs keeps the change.
    table.refetch();
    await settle();
    expect(table.rows[0].name).toBe('B-1 dry');

    db = [{ id: '1', name: 'B-1 Dry', version: 2 }, db[1]];
    answer.resolve({ success: true, data: { id: '1', name: 'B-1 Dry', version: 2 } });
    expect(await done).toBe(true);
    await settle();
    expect(table.rows[0]).toEqual({ id: '1', name: 'B-1 Dry', version: 2 });
    expect(calendar.rows[0].name).toBe('B-1 Dry');
    expect(toast).not.toHaveBeenCalled();
  });

  it('keeps the identity of a changed record: its fields change in place', async () => {
    const db: Row[] = [{ id: '1', name: 'B-1', version: 1 }, { id: '2', name: 'B-2', version: 1 }];
    const { api } = fakeCalls(() => db);
    const table = read(api);
    await settle();
    const [row, other] = table.rows;

    const answer = deferred<RpcResult<Row>>();
    const { value } = runner(api.read, () => answer.promise);
    const done = runOnRecord(value, { ...rename, input: { name: 'B-1 dry' }, prediction });
    await settle();

    // A component that made something for the record (a slot's content)
    // reads the change through the same object.
    const shown = { first: table.rows[0], second: table.rows[1], name: row.name };
    answer.resolve({ success: false, errors: [{ type: 'invalid', message: 'No', fields: [], path: [] }] });
    await done;
    await settle();
    expect(shown.name).toBe('B-1 dry');
    expect(shown.first).toBe(row);
    expect(shown.second).toBe(other);
    expect(table.rows[0]).toBe(row);
    expect(row.name).toBe('B-1');
  });

  it('a failure: the record shows as it was, and the error', async () => {
    const { api } = fakeCalls(() => [{ id: '1', name: 'B-1', version: 1 }]);
    const table = read(api);
    await settle();

    const answer = deferred<RpcResult<Row>>();
    const { value } = runner(api.read, () => answer.promise);
    const done = runOnRecord(value, { ...rename, input: { name: 'B-1 dry' }, prediction });
    await settle();
    expect(table.rows[0].name).toBe('B-1 dry');

    answer.resolve({ success: false, errors: [{ type: 'invalid', message: 'is taken', fields: ['name'], path: [] }] });
    expect(await done).toBe(false);
    await settle();
    expect(table.rows[0].name).toBe('B-1');
    expect(toast).toHaveBeenCalledWith({ decoration: 'danger', title: 'Rename failed', message: 'is taken' });
  });

  it('a destroy: the row goes at once with the count, and comes back when it fails', async () => {
    const { api } = fakeCalls(() => [{ id: '1', name: 'B-1', version: 1 }, { id: '2', name: 'B-2', version: 1 }]);
    const table = read(api, { pageSize: 10, count: true });
    await settle();

    const answer = deferred<RpcResult<unknown>>();
    const { value } = runner(api.read, () => answer.promise);
    const done = runOnRecord(value, { ...rename, kind: 'destroy', failed: 'Delete failed' });
    await settle();
    expect(table.rows.map((r) => r.id)).toEqual(['2']);
    expect(table.count).toBe(1);

    answer.resolve({ success: false, errors: [{ type: 'forbidden', message: 'not yours', fields: [], path: [] }] });
    await done;
    await settle();
    expect(table.rows.map((r) => r.id)).toEqual(['1', '2']);
    expect(table.count).toBe(2);
  });

  it('actions on one record run one after the other: both show, each sends the version the one before left', async () => {
    const { api } = fakeCalls(() => [{ id: '1', name: 'B-1', version: 1 }]);
    const table = read(api);
    await settle();

    const first = deferred<RpcResult<Row>>();
    const answers = [first.promise, Promise.resolve({ success: true as const, data: { id: '1', name: 'Third', version: 3 } })];
    const { value, run } = runner(api.read, () => answers.shift()!);
    const one = runOnRecord(value, { ...rename, input: { name: 'Second' }, prediction, refresh: false });
    const two = runOnRecord(value, {
      ...rename,
      input: { name: 'Third', notes: 'x' },
      prediction: { inputs: { name: 'name', notes: 'notes' } },
      refresh: false,
    });
    await settle();
    expect(run).toHaveBeenCalledTimes(1);
    expect(table.rows[0]).toMatchObject({ name: 'Third', notes: 'x' });

    first.resolve({ success: true, data: { id: '1', name: 'Second', version: 2 } });
    await Promise.all([one, two]);
    await settle();
    expect(run.mock.calls[1][1].input).toEqual({ name: 'Third', notes: 'x', expectedVersion: 2 });
    expect(table.rows[0]).toMatchObject({ name: 'Third', version: 3 });
  });
});

describe('an edit conflict', () => {
  it('shows theirs at once, lists theirs and mine, and applies mine again with their version', async () => {
    let db: Row[] = [{ id: '1', name: 'B-1', version: 1 }];
    const { api } = fakeCalls(() => db);
    const table = read(api);
    await settle();
    // Someone else renamed it; the table does not know yet.
    db = [{ id: '1', name: 'Theirs', version: 4 }];

    const answers: RpcResult<Row>[] = [
      { success: false, errors: [{ type: 'invalid_argument', message: 'was changed', fields: ['expectedVersion'], path: [] }] },
      { success: true, data: { id: '1', name: 'Mine', version: 5 } },
    ];
    const { value, run } = runner(api.read, async () => answers.shift()!);
    expect(await runOnRecord(value, { ...rename, input: { name: 'Mine' }, prediction })).toBe(false);
    await settle();

    expect(table.rows[0]).toEqual({ id: '1', name: 'Theirs', version: 4 });
    const shown = vi.mocked(toast).mock.calls.at(-1)![0];
    expect(shown).toMatchObject({
      decoration: 'warning',
      title: 'Someone else changed this record in the meantime',
      message: 'Name: Theirs now, Mine in your changes',
      action: { label: 'Apply mine again' },
    });

    db = [{ id: '1', name: 'Mine', version: 5 }];
    shown.action!.onClick();
    await settle();
    await settle();
    expect(run.mock.calls[1][1].input).toEqual({ name: 'Mine', expectedVersion: 4 });
    expect(table.rows[0]).toEqual({ id: '1', name: 'Mine', version: 5 });
  });

  it('names who changed the record, when the page saw their change', async () => {
    const db: Row[] = [{ id: '1', name: 'Theirs', version: 4 }];
    const { api } = fakeCalls(() => db);
    read(api);
    await settle();
    noteChange({ resource: rename.resource, type: 'update', id: '1', actor: { id: 'u2', name: 'Ada Lovelace', initials: 'AL' } });

    const conflict: RpcResult<Row> = {
      success: false,
      errors: [{ type: 'invalid_argument', message: 'was changed', fields: ['expectedVersion'], path: [] }],
    };
    const { value } = runner(api.read, async () => conflict);
    await runOnRecord(value, { ...rename, input: { name: 'Mine' }, prediction });
    await settle();

    expect(vi.mocked(toast).mock.calls.at(-1)![0].title).toBe('Ada Lovelace changed this record in the meantime');
  });

  it("Ash's optimistic lock (`stale_record`) and the version check are conflicts; other errors are not", () => {
    expect(isConflict([{ type: 'stale_record', message: '', fields: [], path: [] }])).toBe(true);
    expect(isConflict([{ type: 'invalid_argument', message: '', fields: ['expected_version'], path: [] }])).toBe(true);
    expect(isConflict([{ type: 'invalid_attribute', message: '', fields: ['name'], path: [] }])).toBe(false);
  });
});

describe('the order of answers and realtime changes', () => {
  it('an answer wins over a realtime read asked while the action ran; a realtime read asked after it wins over it', async () => {
    const channels: Map<string, (payload: any) => void>[] = [];
    const socket = {
      channel: () => {
        const handlers = new Map<string, (payload: any) => void>();
        channels.push(handlers);
        const receiver = { receive: () => receiver };
        return { on: (event: string, handler: (payload: any) => void) => handlers.set(event, handler), join: () => receiver, push: () => {}, leave: () => {} };
      },
    } as unknown as Socket;
    setLive({ socket });

    let db: Row[] = [{ id: '1', name: 'B-1', version: 1 }];
    const { api, hold, release } = fakeCalls(() => db);
    const table = read(api, { realtime: { update: 'replace' }, channel: 'T.Page' });
    await settle();
    const change = channels[0].get('change')!;

    const answer = deferred<RpcResult<Row>>();
    const done = changeRecord({ resource: 'T.Batch', id: '1', patch: { name: 'Mine' }, send: () => answer.promise });
    await settle();

    // Another user's change while the action runs: its read waits past the answer.
    db = [{ id: '1', name: 'Other', version: 2 }];
    hold();
    change({ resource: 'T.Batch', type: 'update', id: '1' });
    await settle();
    answer.resolve({ success: true, data: { id: '1', name: 'Mine', version: 3 } });
    await done;
    release();
    await settle();
    expect(table.rows[0]).toEqual({ id: '1', name: 'Mine', version: 3 });

    // A change asked for after the answer wins.
    db = [{ id: '1', name: 'Later', version: 4 }];
    change({ resource: 'T.Batch', type: 'update', id: '1' });
    await settle();
    expect(table.rows[0]).toEqual({ id: '1', name: 'Later', version: 4 });
    setLive({ socket: null });
  });

  it('the stamps of a read: an older record gives way, a full read is the floor', () => {
    const stamps = createStamps();
    expect(stamps.newer('1', 5)).toBe(true);
    expect(stamps.newer('1', 3)).toBe(false);
    stamps.loaded(8);
    expect(stamps.newer('2', 7)).toBe(false);
    expect(stamps.newer('2', 9)).toBe(true);
  });
});

describe('the prediction', () => {
  it('maps the inputs to fields; the fixed values of the action win', () => {
    expect(predict({ inputs: { brewDate: 'brewDate', finish: 'packageDate' }, values: { stage: 'planned' } }, { brewDate: '2026-12-05', finish: null, other: 1 })).toEqual({
      brewDate: '2026-12-05',
      packageDate: undefined,
      stage: 'planned',
    });
    expect(predict(null, { a: 1 })).toEqual({});
  });

  it('the rows with the pending changes: the same list when none touches them', () => {
    const rows = [{ id: '9', name: 'x' }];
    expect(withChanges('T.None', rows)).toBe(rows);
  });
});
