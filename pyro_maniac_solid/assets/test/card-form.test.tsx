import { describe, expect, it, vi } from 'vitest';
import { createRoot, flush } from 'solid-js';
import { createForm, pyroField, type FieldSpec, type FormCalls } from '../src/form';
import { setEditPresence, setLive } from '../src/live';
import type { Socket } from 'phoenix';
import { draftKey, readDraft } from '../src/guard';

// `:pm-form` on a Card (`editable`): view mode until Edit, Save and
// Cancel go back to it, and the others who edit the record block Edit.

const fields: Record<string, FieldSpec> = {
  name: { name: 'name', kind: 'string', label: 'Name', required: true },
  notes: { name: 'notes', kind: 'text', label: 'Notes' },
};

function fakeCalls(record: Record<string, unknown>) {
  const runs: any[] = [];
  const api: FormCalls = {
    read: vi.fn(async () => ({ success: true as const, data: { results: [record] } })) as FormCalls['read'],
    run: vi.fn(async (_name: string | null, args: any) => {
      runs.push(args);
      return { success: true, data: { id: 'b1', ...args.input } } as any;
    }) as FormCalls['run'],
  };
  return { api, runs };
}

const settle = async () => {
  for (let i = 0; i < 3; i++) {
    flush();
    await new Promise((resolve) => setTimeout(resolve, 0));
  }
  flush();
};

const cardForm = (api: FormCalls, extra: Record<string, unknown> = {}) =>
  createRoot(() =>
    createForm({
      resource: 'Brewery.Production.Supplier',
      action: 'update',
      rpc: 'updateSupplier',
      read: 'listSuppliers',
      kind: 'update',
      key: 'Test:card',
      fields,
      calls: api,
      editable: { channel: 'Test', presence: true },
      ...extra,
    }).at({ id: 'b1' }),
  );

describe('a form on a Card', () => {
  it('shows the record until Edit, and Save goes back to view mode', async () => {
    const { api, runs } = fakeCalls({ id: 'b1', name: 'Old Mill', notes: null });
    const form = cardForm(api);
    await settle();

    expect(pyroField(form, 'view')).toBe(true);
    expect(pyroField(form, 'editing')).toBe(false);
    expect(pyroField(form, 'text', 'name')).toBe('Old Mill');

    pyroField(form, 'edit')();
    flush();
    expect(pyroField(form, 'editing')).toBe(true);
    expect(pyroField(form, 'view')).toBe(false);
    expect(pyroField(form, 'edit')).toBeUndefined();

    pyroField(form, 'set', 'name')('New Mill');
    pyroField(form, 'save')();
    await settle();

    expect(runs[0].input).toMatchObject({ name: 'New Mill' });
    expect(pyroField(form, 'view')).toBe(true);
    expect(pyroField(form, 'text', 'name')).toBe('New Mill');
  });

  it('Cancel leaves the changes', async () => {
    const { api, runs } = fakeCalls({ id: 'b1', name: 'Old Mill', notes: null });
    const form = cardForm(api);
    await settle();

    pyroField(form, 'edit')();
    pyroField(form, 'set', 'name')('Changed');
    pyroField(form, 'cancel')();
    flush();

    expect(runs).toEqual([]);
    expect(pyroField(form, 'view')).toBe(true);
    expect(pyroField(form, 'text', 'name')).toBe('Old Mill');
  });

  it('a change by someone else while editing shows a notice that names them', async () => {
    // A stand-in for Phoenix's socket: the `change` handler of the page's channel.
    const handlers = new Map<string, (payload: any) => void>();
    const receiver = { receive: () => receiver };
    setLive({
      socket: {
        channel: () => ({ on: (event: string, h: (p: any) => void) => handlers.set(event, h), join: () => receiver, push: () => {}, leave: () => {} }),
      } as unknown as Socket,
    });
    try {
      const { api } = fakeCalls({ id: 'b1', name: 'Old Mill', notes: null });
      const form = cardForm(api, { editable: { channel: 'TestChange', presence: true } });
      await settle();
      pyroField(form, 'edit')();
      pyroField(form, 'set', 'name')('Mine');
      flush();

      handlers.get('change')!({
        resource: 'Brewery.Production.Supplier',
        type: 'update',
        id: 'b1',
        actor: { id: 'u2', name: 'Ada Lovelace', initials: 'AL' },
      });
      flush();

      expect(pyroField(form, 'cardNotice')).toBe('Ada Lovelace changed this record while you were editing it.');
      // The inputs keep the user's values until Reload.
      expect(pyroField(form, 'text', 'name')).toBe('Mine');
    } finally {
      setLive({ socket: null });
    }
  });

  it('blocks Edit while someone else edits the record, and names them', async () => {
    const { api } = fakeCalls({ id: 'b1', name: 'Old Mill', notes: null });
    const form = cardForm(api);
    await settle();

    setEditPresence('Brewery.Production.Supplier', 'update', [
      { id: 'u2', name: 'Ada', initials: 'A', ids: ['b1'], since: 1 },
    ]);
    flush();

    expect(pyroField(form, 'presence')).toBe(true);
    expect(pyroField(form, 'editors')).toEqual([{ id: 'u2', name: 'Ada', initials: 'A' }]);

    // The Card blocks Edit; the form does not start either.
    pyroField(form, 'edit')();
    flush();
    expect(pyroField(form, 'editing')).toBe(false);

    setEditPresence('Brewery.Production.Supplier', 'update', []);
    flush();
  });

  it('of two who overlap, the later goes back to view mode, with a draft', async () => {
    const { api } = fakeCalls({ id: 'b1', name: 'Old Mill', notes: null });
    const form = cardForm(api, { draft: 'recover' });
    await settle();

    pyroField(form, 'edit')();
    pyroField(form, 'set', 'name')('Mine');
    flush();
    expect(readDraft(draftKey('Test:card', '', 'update', 'b1', null))).toMatchObject({ name: 'Mine' });

    // Ada started a second before.
    setEditPresence('Brewery.Production.Supplier', 'update', [
      { id: 'u2', name: 'Ada', initials: 'A', ids: ['b1'], since: Date.now() - 1000 },
    ]);
    flush();

    expect(pyroField(form, 'editing')).toBe(false);
    expect(pyroField(form, 'cardNotice')).toMatch(/Ada started editing first/);
    expect(pyroField(form, 'text', 'name')).toBe('Old Mill');

    // Once Ada is done, Edit brings the draft back.
    setEditPresence('Brewery.Production.Supplier', 'update', []);
    flush();
    pyroField(form, 'edit')();
    flush();
    expect(pyroField(form, 'text', 'name')).toBe('Mine');
  });

  it('compares the server stamps of the edits, not the clocks of the browsers', async () => {
    // A stand-in for Phoenix's socket: the join succeeds, and `edit:start`
    // gets the server's stamp in its reply.
    const pushed: any[] = [];
    const ok = (payload: unknown) => {
      const receiver: any = { receive: (status: string, h: (p: unknown) => void) => (status === 'ok' && h(payload), receiver) };
      return receiver;
    };
    setLive({
      socket: {
        channel: () => ({
          on: () => {},
          join: () => ok({}),
          push: (event: string, payload: any) => (pushed.push([event, payload]), ok({ since: 5000 })),
          leave: () => {},
        }),
      } as unknown as Socket,
    });
    try {
      const { api } = fakeCalls({ id: 'b1', name: 'Old Mill', notes: null });
      const form = cardForm(api, { editable: { channel: 'TestLock', presence: true } });
      await settle();
      pyroField(form, 'edit')();
      flush();
      expect(pushed.find(([event]) => event === 'edit:start')?.[1]).toMatchObject({ ids: ['b1'], lock: true });

      // Ada's browser clock is behind, but the server stamped her edit later.
      setEditPresence('Brewery.Production.Supplier', 'update', [{ id: 'u2', name: 'Ada', initials: 'A', ids: ['b1'], since: 6000 }]);
      flush();
      expect(pyroField(form, 'editing')).toBe(true);

      setEditPresence('Brewery.Production.Supplier', 'update', [{ id: 'u2', name: 'Ada', initials: 'A', ids: ['b1'], since: 4000 }]);
      flush();
      expect(pyroField(form, 'editing')).toBe(false);
      expect(pyroField(form, 'cardNotice')).toMatch(/Ada started editing first/);
    } finally {
      setEditPresence('Brewery.Production.Supplier', 'update', []);
      setLive({ socket: null });
    }
  });

  it('asks after a while without input, and ends the edit a minute later', async () => {
    vi.useFakeTimers();
    try {
      const { api } = fakeCalls({ id: 'b1', name: 'Old Mill', notes: null });
      const form = cardForm(api, { editable: { channel: 'Test', idle: 1000 } });
      await vi.runAllTimersAsync();
      flush();

      pyroField(form, 'edit')();
      flush();
      vi.advanceTimersByTime(1000);
      expect(pyroField(form, 'editing')).toBe(true);
      vi.advanceTimersByTime(60_000);
      flush();
      expect(pyroField(form, 'editing')).toBe(false);
      expect(pyroField(form, 'cardNotice')).toMatch(/without input/);
    } finally {
      vi.useRealTimers();
    }
  });

  it('a plain form is always editing and never in view mode', async () => {
    const { api } = fakeCalls({ id: 'b1', name: 'Old Mill', notes: null });
    const form = cardForm(api, { editable: undefined });
    await settle();
    expect(pyroField(form, 'view')).toBe(false);
    expect(pyroField(form, 'editing')).toBe(true);
    expect(pyroField(form, 'edit')).toBeUndefined();
  });
});
