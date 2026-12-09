import { describe, expect, it, vi } from 'vitest';
import { createRoot, flush } from 'solid-js';
import { createForm, formOf, lazyForm, pyroField, pyroSteps, type FieldSpec, type FormCalls, type FormOptions } from '../src/form';
import { draftKey, readDraft } from '../src/guard';

// A stand-in for the RPC: records each call, answers with `record` (a read) and `run` (an action).
function fakeCalls(opts: { record?: Record<string, unknown>; run?: unknown; validate?: unknown } = {}) {
  const calls: { kind: string; name: string | null; args: any }[] = [];
  const api: FormCalls = {
    read: vi.fn(async (name: string | null, args: any) => {
      calls.push({ kind: 'read', name, args });
      return { success: true as const, data: { results: opts.record ? [opts.record] : [] } };
    }) as FormCalls['read'],
    run: vi.fn(async (name: string | null, args: any) => {
      calls.push({ kind: 'run', name, args });
      return (opts.run ?? { success: true, data: { id: 'new' } }) as any;
    }) as FormCalls['run'],
    validate: vi.fn(async (name: string | null, args: any) => {
      calls.push({ kind: 'validate', name, args });
      return (opts.validate ?? { success: true, data: null }) as any;
    }) as FormCalls['validate'],
  };
  return { api, calls };
}

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

const fields: Record<string, FieldSpec> = {
  name: { name: 'name', kind: 'string', label: 'Name', required: true },
  notes: { name: 'notes', kind: 'text', label: 'Notes' },
  carrier: {
    name: 'carrier',
    kind: 'enum',
    label: 'Carrier',
    default: 'truck',
    options: [
      { value: 'truck', label: 'Truck' },
      { value: 'pickup', label: 'Pickup' },
    ],
  },
};

const lines: FieldSpec = {
  name: 'lines',
  kind: 'rows',
  label: 'Lines',
  rows: {
    description: { name: 'description', kind: 'text', label: 'Description' },
    kegs: { name: 'kegs', kind: 'integer', label: 'Kegs', default: 0 },
  },
};

const options = (extra: Partial<FormOptions> & { calls: FormCalls }): FormOptions => ({
  resource: 'Brewery.Production.Shipment',
  action: 'create',
  rpc: 'createShipment',
  kind: 'create',
  fields,
  ...extra,
});

describe('lazyForm', () => {
  it('reads the form of the record as it is then, and formOf takes it', async () => {
    const { api, calls } = fakeCalls({ record: { id: 'b1', name: 'B-1', notes: 'log', carrier: 'pickup' } });
    let record: { id: string } | null = null;
    const form = createRoot(() => {
      const family = createForm(options({ calls: api, kind: 'update', rpc: 'updateShipment', action: 'update', read: 'listShipments' }));
      return lazyForm(family, () => record);
    });

    // No record yet: the blank values of the form.
    expect(form.carrier).toBe('truck');
    expect(form.name).toBeUndefined();

    // The record: its form reads it.
    record = { id: 'b1' };
    expect(form.name).toBeUndefined();
    await settle();
    expect(calls[0]).toMatchObject({ kind: 'read', name: 'listShipments', args: { filter: { id: { eq: 'b1' } } } });
    expect(form.name).toBe('B-1');
    expect(form.carrier).toBe('pickup');
    expect(formOf(form).text('notes')).toBe('log');
  });
});

describe('pyroField', () => {
  it('gives the props of an input and sets the value', () => {
    const { api } = fakeCalls();
    const form = createRoot(() => createForm(options({ calls: api })).at(null));

    expect(pyroField(form, 'name', 'name')).toBe('name');
    expect(pyroField(form, 'label', 'name')).toBe('Name');
    expect(pyroField(form, 'required', 'name')).toBe(true);
    expect(pyroField(form, 'options', 'carrier')).toEqual([
      { value: 'truck', label: 'Truck' },
      { value: 'pickup', label: 'Pickup' },
    ]);

    pyroField(form, 'set', 'name')({ value: 'S-1' });
    flush();
    expect(pyroField(form, 'text', 'name')).toBe('S-1');
    expect(form.name).toBe('S-1');
    expect(formOf(form).dirty()).toBe(true);
  });

  it('adds and removes rows, and sends them with the server names', async () => {
    const { api, calls } = fakeCalls();
    const form = createRoot(() => createForm(options({ calls: api, fields: { ...fields, lines } })).at(null));

    pyroField(form, 'add', 'lines')();
    pyroField(form, 'add', 'lines')();
    flush();
    const [first, second] = pyroField(form, 'rows', 'lines');
    pyroField(first, 'set', 'description')('Pale');
    pyroField(first, 'set', 'kegs')('2');
    pyroField(second, 'set', 'description')('Stout');
    flush();
    expect(pyroField(first, 'name', 'kegs')).toBe('lines[0][kegs]');

    pyroField(second, 'remove')();
    flush();
    expect(pyroField(form, 'rows', 'lines')).toHaveLength(1);

    pyroField(form, 'set', 'name')('S-1');
    flush();
    expect(await formOf(form).submit()).toBe(true);
    const run = calls.find((c) => c.kind === 'run')!;
    expect(run.name).toBe('createShipment');
    expect(run.args.input).toMatchObject({ name: 'S-1', carrier: 'truck', lines: [{ description: 'Pale', kegs: 2 }] });
  });

  // A list of texts (a tag input) and a list of enum values (a multi-select):
  // the Combobox's chosen options are the values, sent as a list.
  it('keeps the values of a list field from a Combobox and sends them as a list', async () => {
    const tags: FieldSpec = { name: 'tags', kind: 'list', label: 'Tags' };
    const hops: FieldSpec = {
      name: 'hops',
      kind: 'list',
      label: 'Hops',
      options: [
        { value: 'citra', label: 'Citra' },
        { value: 'mosaic', label: 'Mosaic' },
      ],
    };
    const { api, calls } = fakeCalls();
    const form = createRoot(() => createForm(options({ calls: api, fields: { ...fields, tags, hops } })).at(null));
    expect(pyroField(form, 'selected', 'tags')).toEqual([]);
    pyroField(form, 'set', 'tags')({ value: [{ value: 'hazy', label: 'hazy' }, { value: 'new', label: 'new' }] });
    pyroField(form, 'set', 'hops')({ value: [{ value: 'mosaic', label: 'Mosaic' }] });
    pyroField(form, 'set', 'name')('S-1');
    flush();
    expect(pyroField(form, 'selected', 'hops')).toEqual([{ value: 'mosaic', label: 'Mosaic' }]);
    expect(form.tags).toEqual(['hazy', 'new']);
    expect(await formOf(form).submit()).toBe(true);
    const run = calls.find((c) => c.kind === 'run')!;
    expect(run.args.input).toMatchObject({ tags: ['hazy', 'new'], hops: ['mosaic'] });
  });

  // One nested record (`:pm-input`): the form always has its one row, and
  // sends it as a map; an update reads it from the record.
  it('keeps one nested record of a managed map argument, and sends it as a map', async () => {
    const address: FieldSpec = {
      name: 'address',
      kind: 'rows',
      label: 'Address',
      one: true,
      load: true,
      rows: {
        street: { name: 'street', kind: 'string', label: 'Street' },
        city: { name: 'city', kind: 'string', label: 'City' },
      },
    };
    const { api, calls } = fakeCalls();
    const form = createRoot(() => createForm(options({ calls: api, fields: { ...fields, address } })).at(null));
    const [row] = pyroField(form, 'rows', 'address');
    expect(pyroField(form, 'rows', 'address')).toHaveLength(1);
    expect(pyroField(row, 'name', 'street')).toBe('address[street]');
    pyroField(row, 'set', 'street')('Main St 1');
    pyroField(form, 'set', 'name')('S-1');
    flush();
    expect(await formOf(form).submit()).toBe(true);
    const run = calls.find((c) => c.kind === 'run')!;
    expect(run.args.input.address).toEqual({ street: 'Main St 1' });

    const read = fakeCalls({ record: { id: 's1', name: 'S-1', notes: '', carrier: 'truck', address: { id: 'a1', street: 'Old St', city: 'Ulm' } } });
    const edit = createRoot(() =>
      createForm(options({ calls: read.api, kind: 'update', rpc: 'updateShipment', action: 'update', read: 'listShipments', fields: { ...fields, address } })).at({ id: 's1' }),
    );
    await settle();
    const [loaded] = pyroField(edit, 'rows', 'address');
    expect(pyroField(loaded, 'text', 'street')).toBe('Old St');
  });

  describe('the rows of a managed argument, as an AshPhoenix form sends them', () => {

    const record = { id: 's1', name: 'S-1', notes: '', carrier: 'truck', lines: [{ id: 'l1', description: 'Pale', kegs: 2 }] };
    const updateOf = (spec: FieldSpec, api: FormCalls) =>
      createRoot(() =>
        createForm(options({ calls: api, kind: 'update', rpc: 'updateShipment', action: 'update', read: 'listShipments', fields: { ...fields, lines: spec } })).at({
          id: 's1',
        }),
      );

    it('direct_control: reads the rows, sends each existing row with the inputs of its update, and a new one with the create', async () => {
      const { api, calls } = fakeCalls({ record });
      const form = updateOf({ ...lines, load: true, match: ['kegs'] }, api);
      await settle();
      expect(calls[0].args.fields).toContainEqual({ lines: ['id', 'description', 'kegs'] });

      const [first] = pyroField(form, 'rows', 'lines');
      pyroField(first, 'set', 'kegs')('3');
      pyroField(form, 'add', 'lines')();
      flush();
      const [, added] = pyroField(form, 'rows', 'lines');
      pyroField(added, 'set', 'description')('Stout');
      flush();
      expect(await formOf(form).submit()).toBe(true);
      const run = calls.find((c) => c.kind === 'run')!;
      // The existing row keeps its id; `description` is not an input of the match's update.
      expect(run.args.input.lines).toEqual([{ id: 'l1', kegs: 3 }, { description: 'Stout' }]);
    });

    it('a removed row is left out, so `on_missing` applies to it', async () => {
      const { api, calls } = fakeCalls({ record });
      const form = updateOf({ ...lines, load: true, match: ['kegs'] }, api);
      await settle();
      const [first] = pyroField(form, 'rows', 'lines');
      pyroField(first, 'remove')();
      flush();
      expect(await formOf(form).submit()).toBe(true);
      expect(calls.find((c) => c.kind === 'run')!.args.input.lines).toEqual([]);
    });

    it('append and remove: an existing row sends only its key', async () => {
      const { api, calls } = fakeCalls({ record });
      const form = updateOf({ ...lines, load: true, match: null }, api);
      await settle();
      const [first] = pyroField(form, 'rows', 'lines');
      pyroField(first, 'set', 'kegs')('9');
      flush();
      expect(await formOf(form).submit()).toBe(true);
      expect(calls.find((c) => c.kind === 'run')!.args.input.lines).toEqual([{ id: 'l1' }]);
    });

    it('rows that the form never shows are not sent, so the server keeps them', async () => {
      const { api, calls } = fakeCalls({ record });
      const form = updateOf({ ...lines, load: true, match: ['kegs'] }, api);
      await settle();
      pyroField(form, 'set', 'name')('S-2');
      flush();
      expect(await formOf(form).submit()).toBe(true);
      const input = calls.find((c) => c.kind === 'run')!.args.input;
      expect(input.name).toBe('S-2');
      expect('lines' in input).toBe(false);
    });

    it('create: the record\'s rows are not read; the form sends only the new rows', async () => {
      const { api, calls } = fakeCalls({ record });
      const form = updateOf({ ...lines, load: false, match: null }, api);
      await settle();
      expect(calls[0].args.fields).not.toContainEqual({ lines: ['id', 'description', 'kegs'] });
      expect(pyroField(form, 'rows', 'lines')).toHaveLength(0);
      pyroField(form, 'add', 'lines')();
      flush();
      const [added] = pyroField(form, 'rows', 'lines');
      pyroField(added, 'set', 'description')('Stout');
      flush();
      expect(await formOf(form).submit()).toBe(true);
      expect(calls.find((c) => c.kind === 'run')!.args.input.lines).toEqual([{ description: 'Stout' }]);
    });
  });

  it('shows a required input that is empty, and does not run', async () => {
    const { api, calls } = fakeCalls();
    const form = createRoot(() => createForm(options({ calls: api })).at(null));
    expect(await formOf(form).submit()).toBe(false);
    flush();
    expect(pyroField(form, 'errors', 'name')).toHaveLength(1);
    expect(calls.filter((c) => c.kind === 'run')).toEqual([]);
  });
});

describe('the draft', () => {
  it('saves the values as they change, and a new form starts from it', () => {
    localStorage.clear();
    const { api } = fakeCalls();
    const make = () => createRoot(() => createForm(options({ calls: api, draft: 'recover', key: 'Test:form' })).at(null));

    const form = make();
    pyroField(form, 'set', 'notes')('half done');
    flush();
    const key = draftKey('Test:form', '', 'create', null, null);
    expect(readDraft(key)).toMatchObject({ notes: 'half done' });

    const again = make();
    expect(again.notes).toBe('half done');
  });

  it('is cleared by a submit', async () => {
    localStorage.clear();
    const { api } = fakeCalls();
    const form = createRoot(() => createForm(options({ calls: api, draft: 'recover', key: 'Test:form' })).at(null));
    pyroField(form, 'set', 'name')('S-1');
    flush();
    expect(await formOf(form).submit()).toBe(true);
    expect(readDraft(draftKey('Test:form', '', 'create', null, null))).toBeNull();
  });
});

describe('clone', () => {
  it('starts a create with the values of the record', async () => {
    const { api, calls } = fakeCalls({ record: { id: 'b1', name: 'B-1', notes: 'log', carrier: 'pickup' } });
    const form = createRoot(() => createForm(options({ calls: api, clone: true, read: 'listShipments' })).at({ id: 'b1' }));
    await settle();
    expect(form.name).toBe('B-1');
    expect(await formOf(form).submit()).toBe(true);
    const run = calls.find((c) => c.kind === 'run')!;
    expect(run.args.identity).toBeUndefined();
    expect(run.args.input).toMatchObject({ name: 'B-1', notes: 'log', carrier: 'pickup' });
  });
});

describe('pyroSteps', () => {
  const steps = [
    { value: 'basics', label: 'Basics', fields: ['name'] },
    { value: 'notes', label: 'Notes', optional: true, fields: ['notes'] },
    { value: 'review', label: 'Review', fields: [] },
  ];

  it('checks a step before the next, and the submit creates only on the last', async () => {
    const { api, calls } = fakeCalls();
    const { form, s } = createRoot(() => {
      const form = createForm(options({ calls: api })).at(null);
      return { form, s: pyroSteps(form, { steps }) };
    });

    expect(s.current).toBe('basics');
    expect(s.status('notes')).toBe('upcoming');
    // Save shows only on the last step.
    flush();
    expect(formOf(form).submittable()).toBe(false);

    // The submit of a step before the last is Next: the empty name stops it.
    expect(await formOf(form).submit()).toBe(false);
    flush();
    expect(s.current).toBe('basics');
    expect(s.status('basics')).toBe('current');

    pyroField(form, 'set', 'name')('S-1');
    await s.next();
    flush();
    expect(calls.find((c) => c.kind === 'validate')).toMatchObject({ name: 'validateCreateShipment' });
    expect(s.current).toBe('notes');
    expect(s.status('basics')).toBe('complete');

    await s.next();
    flush();
    expect(s.current).toBe('review');
    expect(s.status('notes')).toBe('skipped');
    expect(formOf(form).submittable()).toBe(true);

    s.select()({ id: 'basics' });
    flush();
    expect(s.current).toBe('basics');
    s.select()({ id: 'review' });
    flush();
    expect(s.current).toBe('review');

    expect(await formOf(form).submit()).toBe(true);
    expect(calls.filter((c) => c.kind === 'run')).toHaveLength(1);
    flush();
    expect(s.current).toBe('basics');
  });

  it("keeps a step when the server's validation fails on its fields", async () => {
    const { api } = fakeCalls({
      validate: { success: false, errors: [{ type: 'invalid', message: 'is taken', fields: ['name'], path: [] }] },
    });
    const { form, s } = createRoot(() => {
      const form = createForm(options({ calls: api })).at(null);
      return { form, s: pyroSteps(form, { steps }) };
    });
    pyroField(form, 'set', 'name')('S-1');
    await s.next();
    flush();
    expect(s.current).toBe('basics');
    expect(pyroField(form, 'errors', 'name')).toEqual(['is taken']);
  });
});

describe('a key whose input has `:pm-options`', () => {
  it('searches its options through the read: its action, filter and sort, and the text', async () => {
    const { api, calls } = fakeCalls();
    const specs: Record<string, FieldSpec> = {
      brewerId: { name: 'brewer_id', kind: 'id', label: 'Brewer', relation: { rpc: 'listStaff', label: 'name', search: true } },
    };
    const form = createRoot(() => createForm(options({ calls: api, fields: specs })).at(null));
    const read = { rpc: 'listActiveStaff', filter: () => ({ active: { eq: true } }), sort: () => 'name' };

    pyroField(form, 'searchOptions', 'brewerId', read);
    await settle();
    expect(calls.at(-1)).toMatchObject({
      kind: 'read',
      name: 'listActiveStaff',
      args: { fields: ['id', 'name'], filter: { active: { eq: true } }, sort: ['name'], page: { limit: 20 } },
    });

    pyroField(form, 'search', 'brewerId', read)({ text: 'Ana' });
    await settle();
    expect(calls.at(-1)?.args.filter).toEqual({ and: [{ active: { eq: true } }, { name: { contains: 'Ana' } }] });
  });
});
