// The forms of the Ash directives (`:pm-form`, `:pm-field`, `:pm-run` with inputs,
// `:pm-each-input`): the state of a form of an action, its fields, its submit
// through the RPC, its errors, its draft, and its conflict check.
//
//   const formL12C5 = createForm({
//     resource: "MyApp.Batch", action: "update", rpc: "updateBatch",
//     read: "listBatches", kind: "update", key: "MyApp.BatchPage:update",
//     fields: { notes: { name: "notes", kind: "text", label: "Notes" } },
//   });
//
// `formL12C5.at(batch)` is the form of a record (one per record, for a
// form in a loop) as its current values (`form.notes`), which the template
// reads; `formOf(values)` is the form itself, whose functions fill the
// inputs (`text`, `errors`, `set`) and run the submit.

import { createEffect, createSignal, getOwner, onCleanup, runWithOwner, untrack } from 'solid-js';
import type { JSX } from '@solidjs/web';
import { usePyro } from './context';
import type { SelectOption } from './components';
import { clearDraft, readDraft, writeDraft, draftKey } from './guard';
import { allOf, refreshResource, withoutNulls } from './read';
import { errorMessage, type ReadArgs, type RpcError, type RpcResult } from './rpc';
import type { Selection } from './types';
import { englishMessages, type MessageKey } from './messages';
import { dismissToast, toast } from './pyro';
import { canRun, invalidateCan } from './can';
import { editStart, editStop, followLive, othersEditing } from './live';
import type { UserSummary } from './components';
import { changeRecord, predict, type Prediction } from './optimistic';
import { codeOptions, shiftDecimal, unitName, type CodeKind } from './meaning';
import { formSaveCommand } from './shortcuts';

/** The kind of a field: how its value is kept, shown and sent. */
export type FieldKind =
  | 'string'
  | 'text'
  | 'integer'
  | 'float'
  | 'decimal'
  | 'boolean'
  | 'date'
  | 'datetime'
  | 'time'
  | 'enum'
  | 'id'
  | 'list'
  | 'rows';

/** A field of a form: an accepted attribute or an argument of the action. */
export interface FieldSpec {
  /** The server name (`batch_number`), the input's `name`. */
  name: string;
  kind: FieldKind;
  label: string;
  required?: boolean;
  /** The values of an enum. */
  options?: SelectOption[];
  /** The value of a new record (the attribute's default). */
  default?: unknown;
  /**
   * A `belongs_to` key: its options are the records of `rpc`, by their
   * `label` field; `search` when the read filters by the label (a Combobox
   * searches on the server), `large` when the read is paginated (the
   * default form takes a Combobox).
   */
  relation?: Relation;
  /** The input of the default form: a component of the provider (`TextInput`). */
  input?: string;
  /** The fields of each row (a managed relationship's argument), by client name. */
  rows?: Record<string, FieldSpec>;
  /**
   * A managed argument of one map (`:pm-input`): the field holds one row,
   * always, and sends it as a map.
   */
  one?: boolean;
  /**
   * A managed argument: an update's form reads the record's rows, as
   * `manage_relationship` looks them up, updates them or acts on the
   * missing ones (`PyroManiac.Template.Ash.Actions.manage/3`, as an
   * AshPhoenix form loads them). Without it the form starts with no rows.
   */
  load?: boolean;
  /**
   * What an existing row (with an `id`) sends besides its id: the server
   * names of the inputs of the update of a match (`on_match: :update`); none
   * sends only the id. A new row sends the inputs of the create.
   */
  match?: string[] | null;
  /** A unit (ash_localize): the value is a number in it, shown beside the input (`"liter"`). */
  unit?: string;
  /** A percentage (ash_localize): stored as a fraction (0.052), edited as a percent (5.2). */
  percent?: boolean;
  /** A rating (ash_localize): the top of its scale. */
  outOf?: number;
  /** A code (ash_localize): chosen by its name in the page's locale. */
  display?: CodeKind;
}

export interface FormOptions {
  /** The resource (`"MyApp.Batch"`), whose reads an action refreshes. */
  resource: string;
  /** The action's name. */
  action: string;
  /** The AshTypescript RPC function of the action. */
  rpc: string;
  kind: 'create' | 'update' | 'action';
  /** The fields, by their client names. */
  fields: Record<string, FieldSpec>;
  /** The read (an RPC function) that loads the record of an update form. */
  read?: string;
  /** The client name of the version attribute (`conflicts version:`). */
  version?: string;
  /** What an update sets (`Prediction`): the reads of the resource show it at once, until the form's save answers. */
  prediction?: Prediction;
  /** `recover` keeps a draft, `guard` asks before leaving with unsaved changes. */
  draft?: 'recover' | 'guard' | 'discard';
  /** The key of the drafts: the component and the action. */
  key?: string;
  /** The name of the form, for the guard and the toast ("Batch"). */
  name?: string;
  /** A create whose form starts with the values of a record (`clone(b)`), read with `read`. */
  clone?: boolean;
  /**
   * A form on a Card (`editable`): the Card shows the record (view mode)
   * until Edit, which shows while the actor may run the action. `channel`
   * is the component's channel, which brings the record's changes and,
   * with `presence`, the others who edit it; `idle` the milliseconds
   * without input after which the user is asked whether they still edit
   * (15 minutes by default).
   */
  editable?: { channel: string; presence?: boolean; idle?: number };
  /** After a successful submit. */
  onDone?: (record: Record<string, unknown> | undefined, id: string | null) => void;
  /** The calls; default the provider's. */
  calls?: FormCalls;
}

/** What a form calls: `read` and `run` of `Rpc`. */
export interface FormCalls {
  read<T = any>(name: string | null, args: { fields: Selection; filter?: unknown; page?: Record<string, unknown> | null }): Promise<RpcResult<{ results: T[] }>>;
  run<T = any>(
    name: string | null,
    args: { input?: Record<string, unknown>; identity?: unknown; fields?: Selection },
  ): Promise<RpcResult<T>>;
  /** The server validation of the action (`validate<Rpc>`), or null when it is not generated. */
  validate?(name: string | null, args: { input: Record<string, unknown>; identity?: unknown }): Promise<RpcResult<unknown> | null>;
}

/** A form's current values, as the template reads them (`form.stage`). */
export type FormValues = Record<string, any>;

type Values = Record<string, unknown>;
type Row = Values & { $key: string };

/** What a form gives its inputs: one set of functions, for the form or for a row of it. */
export interface FormHandle {
  /** The input's `name`. */
  name(field: string): string;
  /** The value as text, for an input with a `value`. */
  text(field: string): string;
  /** The value as a boolean, for a checkbox. */
  checked(field: string): boolean;
  errors(field: string): string[];
  /** The options of an enum or of a `belongs_to` key. */
  options(field: string): SelectOption[];
  label(field: string): string;
  /** The unit shown inside a unit's or a percentage's input (its `suffix`) ("l", "%"), in the page's locale. */
  unit(field: string): string | undefined;
  required(field: string): boolean;
  /** The handler of an input's change: takes `{ value }` or the value. */
  set(field: string): (detail: unknown) => void;
  /** The chosen option of a Combobox: the value with its label, or none. */
  selected(field: string): SelectOption[];
  /** The options of a Combobox: the results of its last search. */
  searchOptions(field: string): SelectOption[];
  /** The handler of a Combobox's `search`: takes `{ text }` or the text. */
  search(field: string): (detail: unknown) => void;
  /** A Combobox's search is running. */
  loading(field: string): boolean;
  /** Searches the options of a field: what a search function of an adapter's Combobox returns. */
  find(field: string): (text: string) => Promise<SelectOption[]>;
  /** The rows of a field with rows (`:pm-each-input`), each the values of a row. */
  rows(field: string): FormValues[];
  /** Adds a row to a field with rows. */
  add(field: string): () => void;
  /** Removes this row (on a row's handle). */
  remove(): () => void;
  /** The submit handler of a `<form>`: prevents the browser's submit. */
  onSubmit(): (event?: Event) => void;
  submit(): Promise<boolean>;
  /**
   * Save shows: the form has no steps, or its last step is current. Before
   * the last step, the submit (Enter) is Next.
   */
  submittable(): boolean;
  busy(): boolean;
  dirty(): boolean;
  /** The notices of the form: a draft restored, a conflict, an error of the whole form. */
  notice(): JSX.Element;
  /** On a Card (`editable`): whether it edits; always true for another form. */
  editing(): boolean;
  /** On a Card: whether the inputs show their values (view mode). */
  view(): boolean;
  /** On a Card: Edit, while the actor may run the action; undefined hides it. */
  edit(): (() => void) | undefined;
  /** On a Card: Save, which submits and goes back to view mode. */
  save(): () => void;
  /** On a Card: Cancel, which leaves the changes. */
  cancel(): () => void;
  /** On a Card: the errors that are no field's, at its top. */
  formErrors(): string[];
  /** On a Card: its notice (a change by someone else, an edit that ended), or undefined. */
  cardNotice(): string | undefined;
  /** On a Card: Reload, while the record changed during the edit; undefined hides it. */
  reload(): (() => void) | undefined;
  /** On a Card: whether it follows the others who edit the record. */
  presence(): boolean;
  /** On a Card: the others who edit the record. */
  editors(): UserSummary[];
  /** On a Card: its `start_edit` and `stop_edit`, which the form sends itself on Edit, Save and Cancel. */
  startEdit(): () => void;
  stopEdit(): () => void;
  /** The fields of the form (or the row). */
  specs(): Record<string, FieldSpec>;
  /** The read of a key's options from `:pm-options` on its input (`pyroField`'s last argument). */
  relate(field: string, read: RelationRead): void;
  /** The current values. */
  values(): FormValues;
}

interface Conflict {
  theirs: Values;
  version: unknown;
}

/** The forms of one action: one form per record (or one for a create). */
export interface FormFamily {
  /**
   * The values of the form of `record` (an update), or of the create with
   * the fixed `input`; of a `clone` family, the create that starts with
   * `record`'s values.
   */
  at(record?: { id?: string } | null, input?: Values): FormValues;
  /** Forgets the form of `record`, so the next `at` starts again. */
  drop(record?: { id?: string } | null): void;
  options: FormOptions;
}

const handles = new WeakMap<object, FormHandle>();
const lazies = new WeakMap<object, () => FormValues>();

/** The form of a form's values (`formL5C3.at(b)`, `lazyForm(...)`), or of a row of it. */
export function formOf(values: FormValues | undefined | null): FormHandle {
  const lazy = values ? lazies.get(values) : undefined;
  if (lazy) return formOf(lazy());
  const handle = values ? handles.get(values) : undefined;
  if (!handle) throw new Error('PyroManiac.Solid: these values are not the values of a form.');
  return handle;
}

/**
 * The values of the form of a record that may load later (`:pm-form={update(batch)}`
 * under a `:pm-get`): each read goes to `family.at(record())`, the form of the
 * record as it is then. `formOf` takes them.
 */
export function lazyForm(family: FormFamily, record?: () => { id?: string } | null | undefined, input?: () => Values): FormValues {
  const current = () => family.at(record?.() ?? null, input?.());
  const values = new Proxy({} as FormValues, {
    get: (_target, property) => (current() as Record<PropertyKey, unknown>)[property],
    has: (_target, property) => Reflect.has(current(), property),
    ownKeys: () => Reflect.ownKeys(current()),
    getOwnPropertyDescriptor: (_target, property) => {
      const descriptor = Reflect.getOwnPropertyDescriptor(current(), property);
      return descriptor ? { ...descriptor, configurable: true } : undefined;
    },
  });
  lazies.set(values, current);
  return values;
}

/** The methods of a form that take a field. */
export type FieldMethod =
  | 'name'
  | 'text'
  | 'checked'
  | 'errors'
  | 'options'
  | 'label'
  | 'required'
  | 'set'
  | 'selected'
  | 'searchOptions'
  | 'search'
  | 'loading'
  | 'rows'
  | 'add'
  | 'unit';

/**
 * What `:pm-field`, `:pm-form` and `:pm-each-input` read of a form (the lowering's
 * calls): `pyroField(form, "text", "notes")`, `pyroField(form, "rows",
 * "lines")`, `pyroField(line, "remove", "")`.
 */
export function pyroField(values: FormValues, method: FieldMethod, field: string, relation?: RelationRead): any;
export function pyroField(values: FormValues, method: CardMethod | 'onSubmit' | 'notice' | 'remove' | 'submittable' | 'shortcut', field?: string): any;
export function pyroField(values: FormValues, method: string, field = '', relation?: RelationRead): any {
  // The `<form>`'s ref: Mod+S saves the focused form.
  if (method === 'shortcut') return formSaveCommand;
  if (relation) formOf(values).relate(field, relation);
  const handle = formOf(values) as unknown as Record<string, (field: string) => unknown>;
  if (method === 'onSubmit' || method === 'notice' || method === 'remove' || method === 'submittable' || cardMethods.has(method))
    return (handle[method] as () => unknown)();
  return handle[method](field);
}

/** What `:pm-form` on a Card (`editable`) and `view` on its inputs read of the form. */
export type CardMethod =
  | 'editing'
  | 'view'
  | 'edit'
  | 'save'
  | 'cancel'
  | 'formErrors'
  | 'cardNotice'
  | 'reload'
  | 'presence'
  | 'editors'
  | 'startEdit'
  | 'stopEdit'
  | 'busy';

const cardMethods = new Set<string>([
  'editing',
  'view',
  'edit',
  'save',
  'cancel',
  'formErrors',
  'cardNotice',
  'reload',
  'presence',
  'editors',
  'startEdit',
  'stopEdit',
  'busy',
]);

// Values ------------------------------------------------------------------------

const empty = (value: unknown) => value === undefined || value === null || value === '';

/** A value of a record (from the RPC) as the form keeps it: text for inputs, a boolean, rows. */
export function fromRecord(spec: FieldSpec, value: unknown): unknown {
  if (spec.kind === 'boolean') return value === true;
  // A list of texts or of enum values (`list`): a Combobox's chosen values.
  if (spec.kind === 'list') return Array.isArray(value) ? value.filter((v) => v !== null && v !== undefined).map(String) : [];
  if (spec.kind === 'rows' && spec.one) {
    const record = Array.isArray(value) ? value[0] : value;
    return [newRow(spec.rows ?? {}, record && typeof record === 'object' ? (record as Values) : {})];
  }
  if (spec.kind === 'rows') {
    const rows = Array.isArray(value) ? value : [];
    return rows.map((row: Values) => newRow(spec.rows ?? {}, row));
  }
  if (value === undefined || value === null) return '';
  if (spec.kind === 'datetime' && typeof value === 'string') return value.slice(0, 16);
  if (spec.percent) return shiftDecimal(String(value), 2);
  return String(value);
}

let rowCounter = 0;

function newRow(specs: Record<string, FieldSpec>, from: Values = {}): Row {
  rowCounter += 1;
  const row: Row = { $key: `row-${rowCounter}` };
  if (from.id !== undefined) row.id = from.id;
  for (const [client, spec] of Object.entries(specs)) row[client] = fromRecord(spec, from[client]);
  return row;
}

/** A value as the template reads it: numbers for integers and floats, `undefined` for none. */
function forTemplate(spec: FieldSpec, value: unknown): unknown {
  if (spec.kind === 'boolean' || spec.kind === 'rows' || spec.kind === 'list') return value;
  if (empty(value)) return undefined;
  if (spec.kind === 'integer' || spec.kind === 'float') {
    const n = Number(value);
    return Number.isNaN(n) ? undefined : n;
  }
  return value;
}

/** A value as the RPC takes it. */
export function toInput(spec: FieldSpec, value: unknown): unknown {
  switch (spec.kind) {
    case 'boolean':
      return value === true;
    case 'list':
      return Array.isArray(value) ? value : [];
    case 'rows': {
      // The rows of a managed argument are maps, which AshTypescript passes
      // as they are: their keys are the server's names. As an AshPhoenix
      // form, an existing row sends its key (and the inputs of the match's
      // update), a new row the inputs of the create. One map (`one`) goes
      // as the map.
      const rows = (Array.isArray(value) ? value : []).map((row: Row) => {
        const out: Values = {};
        const existing = row.id !== undefined;
        if (existing) out.id = row.id;
        for (const [client, inner] of Object.entries(spec.rows ?? {})) {
          const name = inner.name ?? client;
          if (existing && !(spec.match ?? []).includes(name)) continue;
          const v = toInput(inner, row[client]);
          if (v !== null && v !== undefined) out[name] = v;
        }
        return out;
      });
      return spec.one ? (rows[0] ?? null) : rows;
    }
    case 'integer': {
      if (empty(value)) return null;
      const n = Number.parseInt(String(value), 10);
      return Number.isNaN(n) ? value : n;
    }
    case 'float': {
      if (empty(value)) return null;
      const n = Number(value);
      return Number.isNaN(n) ? value : n;
    }
    case 'decimal': {
      if (empty(value)) return null;
      const text = String(value).trim();
      // ash_localize's quantities take numbers, not decimal strings.
      if (!spec.percent && !spec.unit && spec.outOf === undefined) return text;
      const n = Number(spec.percent ? shiftDecimal(text, -2) : text);
      return Number.isNaN(n) ? text : n;
    }
    default:
      return empty(value) ? null : value;
  }
}

const detailValue = (detail: unknown): unknown => {
  const value =
    detail !== null && typeof detail === 'object' && !(detail instanceof Event) && 'value' in (detail as object)
      ? (detail as { value: unknown }).value
      : detail;
  // A Combobox sends its chosen options: the value of the first.
  if (Array.isArray(value) && value.every((o) => o !== null && typeof o === 'object' && 'value' in o)) {
    const first = value[0] as SelectOption | undefined;
    if (first) rememberLabel(String(first.value), first.label);
    return first ? String(first.value) : '';
  }
  return value;
};

/** The value of a list field from a Combobox's chosen options (`multiple`): their values. */
const listValue = (detail: unknown): string[] => {
  const value =
    detail !== null && typeof detail === 'object' && !(detail instanceof Event) && 'value' in (detail as object)
      ? (detail as { value: unknown }).value
      : detail;
  if (!Array.isArray(value)) return [];
  return value.map((o) => {
    if (o !== null && typeof o === 'object' && 'value' in o) {
      rememberLabel(String(o.value), (o as SelectOption).label);
      return String(o.value);
    }
    return String(o);
  });
};

/** The value that a field takes from an input's event. */
const valueOf = (spec: FieldSpec | undefined, detail: unknown): unknown => (spec?.kind === 'list' ? listValue(detail) : detailValue(detail));

// The labels of chosen options: a Combobox shows the label of its value.
const [labels, setLabels] = createSignal<Record<string, string>>({});

function rememberLabel(value: string, label: string): void {
  if (untrack(labels)[value] !== label) setLabels((all) => ({ ...all, [value]: label }));
}

// Options of `belongs_to` keys ----------------------------------------------------

/**
 * The options of a `belongs_to` key: the records of `rpc` by their `label`
 * field. `filter`, `sort` and `input` come from `:pm-options` on the input
 * (`<Combobox :pm-field={:brewer_id} :pm-options="b <- Staff.read where active ==
 * true">`, `RelationRead`).
 */
export interface Relation {
  rpc: string;
  label: string;
  search?: boolean;
  large?: boolean;
  filter?: () => unknown;
  sort?: () => string | undefined;
  input?: () => Record<string, unknown> | undefined;
}

/** The read of a key's options that `:pm-options` on its input gives (the lowering's `optionsL12C5`). */
export type RelationRead = Pick<Relation, 'rpc' | 'filter' | 'sort' | 'input'>;

// The arguments of a read of a key's options, with the text that a search adds.
function relationArgs(relation: Relation, limit: number, search?: unknown): ReadArgs {
  const filter = allOf([relation.filter?.(), search]);
  const sort = relation.sort?.();
  const input = relation.input?.();
  return {
    fields: ['id', relation.label],
    ...(filter === undefined ? {} : { filter }),
    ...(sort ? { sort: sort.split(',') } : {}),
    ...(input ? { input } : {}),
    page: { limit },
  };
}

const relationOptions = new Map<string, () => SelectOption[]>();
const readOptions = new WeakMap<Relation, () => SelectOption[]>();

function relationOptionsOf(calls: FormCalls, relation: Relation): SelectOption[] {
  const own = relation.filter !== undefined || relation.sort !== undefined || relation.input !== undefined;
  const key = `${relation.rpc}:${relation.label}`;
  let read = own ? readOptions.get(relation) : relationOptions.get(key);
  if (!read) {
    const [options, setOptions] = createSignal<SelectOption[]>([]);
    read = options;
    if (own) readOptions.set(relation, options);
    else relationOptions.set(key, options);
    queueMicrotask(() => {
      void calls
        .read<Values>(relation.rpc, relationArgs(relation, 200))
        .then((result) => {
          if (!result.success) return;
          setOptions(
            result.data.results.map((record) => ({ value: String(record.id), label: String(record[relation.label] ?? record.id) })),
          );
        });
    });
  }
  return read();
}

// The searches of a Combobox: the first records, or those whose label
// contains the text (on the server when the read filters by the label).
interface Search {
  options: () => SelectOption[];
  loading: () => boolean;
  run: (text: string) => Promise<SelectOption[]>;
}

function createSearch(calls: FormCalls, spec: FieldSpec): Search {
  const [options, setOptions] = createSignal<SelectOption[]>([]);
  const [loading, setLoading] = createSignal(false);
  let token = 0;
  const run = async (text: string): Promise<SelectOption[]> => {
    const query = text.trim().toLowerCase();
    if (!spec.relation) {
      const all = spec.options ?? [];
      const found = query ? all.filter((o) => o.label.toLowerCase().includes(query)) : all;
      setOptions(found);
      return found;
    }
    const relation = spec.relation;
    if (!relation.search && query) {
      const found = relationOptionsOf(calls, relation).filter((o) => o.label.toLowerCase().includes(query));
      setOptions(found);
      return found;
    }
    token += 1;
    const mine = token;
    setLoading(true);
    const filter = query && relation.search ? { [relation.label]: { contains: text.trim() } } : undefined;
    const result = await calls.read<Values>(relation.rpc, relationArgs(relation, 20, filter));
    if (mine === token) setLoading(false);
    if (!result.success) return [];
    const found = result.data.results.map((record) => ({ value: String(record.id), label: String(record[relation.label] ?? record.id) }));
    for (const o of found) rememberLabel(o.value, o.label);
    if (mine === token) setOptions(found);
    return found;
  };
  queueMicrotask(() => void run(''));
  return { options, loading, run };
}

// The label of a key whose record the form did not list: read once.
const labelReads = new Set<string>();

function labelOf(calls: FormCalls, spec: FieldSpec, value: string): string {
  const known = labels()[value];
  if (known !== undefined) return known;
  const fromOptions = spec.options?.find((o) => o.value === value)?.label;
  if (fromOptions !== undefined) return fromOptions;
  const relation = spec.relation;
  if (relation && !labelReads.has(`${relation.rpc}:${value}`)) {
    labelReads.add(`${relation.rpc}:${value}`);
    queueMicrotask(() => {
      void calls
        .read<Values>(relation.rpc, { fields: ['id', relation.label], filter: { id: { eq: value } }, page: { limit: 1 } })
        .then((result) => {
          const record = result.success ? result.data.results[0] : undefined;
          if (record) rememberLabel(value, String(record[relation.label] ?? value));
        });
    });
  }
  return value;
}

// The form ------------------------------------------------------------------------

function callsOf(given: FormCalls | undefined): FormCalls {
  if (given) return given;
  const pyro = usePyro();
  if (!pyro) throw new Error('PyroManiac.Solid: a form needs the PyroManiacProvider (or `calls`).');
  return pyro.calls as unknown as FormCalls;
}

/** The forms of an action (`:pm-form`, `:pm-run` with inputs). Call it in a component's setup. */
export function createForm(options: FormOptions): FormFamily {
  const calls = callsOf(options.calls);
  const pyro = options.calls ? undefined : usePyro();
  const owner = getOwner();
  const forms = new Map<string, FormValues>();
  const m = (key: MessageKey, values?: Record<string, string | number>) => (pyro?.m ?? englishMessages.m)(key, values);
  const actor = () => pyro?.actorId?.() ?? null;

  // A clone is a create from a record: one form for each record cloned.
  const keyOf = (record?: { id?: string } | null) =>
    options.clone ? (record?.id ? `clone:${record.id}` : 'new') : (record?.id ?? 'new');

  const family: FormFamily = {
    options,
    at(record, input) {
      const key = keyOf(record);
      let values = forms.get(key);
      if (!values) {
        const id = options.clone ? null : (record?.id ?? null);
        const from = options.clone ? (record?.id ?? null) : null;
        const make = () => makeForm(options, calls, m, id, input ?? {}, actor, from);
        values = owner ? runWithOwner(owner, make)! : make();
        forms.set(key, values);
      }
      return values;
    },
    drop(record) {
      forms.delete(keyOf(record));
    },
  };
  return family;
}

function makeForm(
  options: FormOptions,
  calls: FormCalls,
  m: (key: MessageKey, values?: Record<string, string | number>) => string,
  id: string | null,
  fixed: Values,
  actor: () => string | null,
  from: string | null = null,
): FormValues {
  const pyro = untrack(() => {
    try {
      return options.calls ? undefined : usePyro();
    } catch {
      return undefined;
    }
  });
  const specs = options.fields;
  const blank = (): Values => Object.fromEntries(Object.entries(specs).map(([client, spec]) => [client, fromRecord(spec, spec.default)]));
  const storeKey =
    options.draft === 'recover' && options.key ? draftKey(options.key, '', options.action, from ? `clone-${from}` : id, actor()) : null;
  const draft = storeKey ? readDraft(storeKey) : null;

  const [values, setRawValues] = createSignal<Values>(draft ? { ...blank(), ...restoreRows(specs, draft) } : blank());
  // The values with the writes of this tick: a signal shows a write only after the flush.
  let latest = untrack(values);
  const now = (): Values => latest;
  const setValues = (next: Values) => {
    latest = next;
    setRawValues(next);
  };
  const [initial, setInitial] = createSignal<Values>(blank());
  const [errors, setErrors] = createSignal<Record<string, string[]>>({});
  const [base, setBase] = createSignal<string[]>([]);
  const [busy, setBusy] = createSignal(false);
  const [restored, setRestored] = createSignal(draft !== null);
  const [conflict, setConflict] = createSignal<Conflict | null>(null);
  let version: unknown = draft?.[VERSION] ?? undefined;
  let loaded = id === null && from === null;
  let steps: StepsState | null = null;
  // The managed arguments whose rows were shown, added or removed: only
  // these are sent, as an AshPhoenix form sends only its touched forms.
  const touched = new Set<string>();
  const [stepsShown, setStepsShown] = createSignal<StepsState | null>(null, { ownedWrite: true });
  const submittable = () => stepsShown()?.onLast() ?? true;

  const dirty = () => JSON.stringify(strip(values())) !== JSON.stringify(strip(initial()));

  // The values as they are now: a write shows in the reads after the flush.
  const save = (next: Values) => {
    if (storeKey && JSON.stringify(strip(next)) !== JSON.stringify(strip(untrack(initial))))
      writeDraft(storeKey, { ...next, [VERSION]: version }, new Set(), null);
  };

  const update = (next: Values) => {
    setValues(next);
    save(next);
  };

  // The record of an update (its fields and its version), or the record of a clone.
  const load = async (): Promise<Values | null> => {
    const key = id ?? from;
    if (!options.read || key === null) return null;
    const fields = [...new Set(['id', ...readFields(specs, from !== null), ...(options.version ? [options.version] : [])])];
    const result = await calls.read<Values>(options.read, { fields, filter: { id: { eq: key } }, page: { limit: 1 } });
    if (!result.success) return null;
    return (withoutNulls(result.data.results[0]) as Values | undefined) ?? null;
  };

  // The rows of a managed argument that does not load them (`load`) start empty, but a clone's.
  const recordValues = (record: Values): Values =>
    Object.fromEntries(
      Object.entries(specs).map(([client, spec]) => [
        client,
        fromRecord(spec, spec.kind === 'rows' && !spec.load && from === null ? [] : record[client]),
      ]),
    );

  if (id !== null || from !== null) {
    queueMicrotask(() => {
      void load().then((record) => {
        if (!record) return;
        // A clone's rows are new rows: they keep no id, and the create sends them.
        const read = from !== null ? withoutRowIds(specs, recordValues(record)) : recordValues(record);
        if (from !== null) for (const [client, spec] of Object.entries(specs)) if (spec.kind === 'rows') touched.add(client);
        setInitial(read);
        if (!draft) {
          setValues(read);
          if (id !== null) version = options.version ? record[options.version] : undefined;
        }
        loaded = true;
      });
    });
  }

  if (options.draft === 'guard' && pyro) {
    const unregister = pyro.guard.register({ name: options.name ?? m('theForm'), dirty });
    if (getOwner()) onCleanup(unregister);
  }

  const baseSpecOf = (field: string): FieldSpec | undefined =>
    specs[field] ?? Object.values(specs).find((s) => s.name === field);
  const specOf = (field: string): FieldSpec | undefined => related(clientOf(field), baseSpecOf(field));
  const clientOf = (field: string): string =>
    field in specs ? field : (Object.entries(specs).find(([, s]) => s.name === field)?.[0] ?? field);

  // The required inputs that are empty: of every field, or of `only` (the client names of a step).
  const check = (only?: string[]): boolean => {
    const found: Record<string, string[]> = {};
    for (const [client, spec] of Object.entries(specs)) {
      if (only && !only.includes(client)) continue;
      if (spec.required && spec.kind !== 'boolean' && spec.kind !== 'rows' && (spec.kind === 'list' ? (now()[client] as unknown[] | undefined)?.length === 0 : empty(now()[client])) && !(spec.name in fixed)) {
        found[client] = [m('isRequired')];
      }
      if (spec.kind === 'rows') {
        ((now()[client] as Row[] | undefined) ?? []).forEach((row, index) => {
          for (const [inner, innerSpec] of Object.entries(spec.rows ?? {})) {
            if (innerSpec.required && innerSpec.kind !== 'boolean' && empty(row[inner])) found[`${client}.${index}.${inner}`] = [m('isRequired')];
          }
        });
      }
    }
    if (only) {
      const kept = Object.fromEntries(Object.entries(untrack(errors)).filter(([key]) => !only.includes(key.split('.')[0])));
      setErrors({ ...kept, ...found });
    } else {
      setErrors(found);
    }
    return Object.keys(found).length === 0;
  };

  // A step's inputs: the required ones, then the server's validation of
  // the input so far, of which only the errors of the step's fields count.
  const checkStep = async (only: string[]): Promise<boolean> => {
    if (!check(only)) return false;
    if (!calls.validate || only.length === 0) return true;
    const validateName = `validate${options.rpc.charAt(0).toUpperCase()}${options.rpc.slice(1)}`;
    const result = await calls.validate(validateName, id !== null ? { input: input(), identity: id } : { input: input() });
    if (!result || result.success) return true;
    const mine = result.errors.filter((e) => {
      const field = e.fields?.[0];
      return field !== undefined && only.includes(clientOf(field));
    });
    if (mine.length === 0) return true;
    const kept = Object.fromEntries(Object.entries(untrack(errors)).filter(([key]) => !only.includes(key.split('.')[0])));
    const found: Record<string, string[]> = {};
    for (const e of mine) {
      const key = clientOf(e.fields[0]);
      found[key] = [...(found[key] ?? []), errorMessage(e)];
    }
    setErrors({ ...kept, ...found });
    return false;
  };

  const input = (): Values => {
    const out: Values = { ...fixed };
    for (const [client, spec] of Object.entries(specs)) {
      const value = toInput(spec, now()[client]);
      // Rows go only once they were shown, added or removed.
      if (spec.kind === 'rows' && !touched.has(client)) continue;
      // A create leaves out what is empty: the attribute's default applies.
      if (options.kind === 'create' && (value === null || value === undefined)) continue;
      out[client] = value;
    }
    if (options.version && version !== undefined && version !== null) out.expectedVersion = version;
    return out;
  };

  const mapErrors = (list: RpcError[]) => {
    const fieldErrors: Record<string, string[]> = {};
    const general: string[] = [];
    for (const error of list) {
      const path = (error.path ?? []).map(String);
      const field = error.fields?.[0];
      const message = errorMessage(error);
      if (field && (field === 'expectedVersion' || field === 'expected_version')) continue;
      if (field && path.length > 0 && specOf(path[0])?.kind === 'rows') {
        const rowsField = clientOf(path[0]);
        const inner = Object.entries(specOf(path[0])?.rows ?? {}).find(([c, s]) => c === field || s.name === field)?.[0] ?? field;
        const key = `${rowsField}.${path[1]}.${inner}`;
        fieldErrors[key] = [...(fieldErrors[key] ?? []), message];
      } else if (field && specOf(field)) {
        const key = clientOf(field);
        fieldErrors[key] = [...(fieldErrors[key] ?? []), message];
      } else {
        general.push(field ? `${field}: ${message}` : message);
      }
    }
    setErrors(fieldErrors);
    setBase(general);
  };

  const submit = async (): Promise<boolean> => {
    if (untrack(busy)) return false;
    // In steps, the submit of a step before the last is Next.
    if (steps && !steps.last()) {
      await steps.next();
      return false;
    }
    if (!check()) {
      steps?.toErrors(Object.keys(untrack(errors)));
      return false;
    }
    setBusy(true);
    setBase([]);
    const sent = input();
    // An update shows in the reads of its resource at once (the form stays
    // until the answer: its errors are its own).
    const patch = options.kind === 'update' && id !== null ? predict(options.prediction, sent) : {};
    const call = { input: sent, fields: [...new Set(['id', ...Object.keys(patch), ...(options.version ? [options.version] : [])])] as Selection };
    const result =
      options.kind === 'update' && id !== null
        ? await changeRecord({ resource: options.resource, id: String(id), patch, send: () => calls.run<Values>(options.rpc, { ...call, identity: id }) })
        : await calls.run<Values>(options.rpc, call);
    setBusy(false);
    if (!result.success) {
      if (result.errors.some((e) => e.fields?.some((f) => f === 'expectedVersion' || f === 'expected_version'))) {
        const record = await load();
        if (record) setConflict({ theirs: recordValues(record), version: options.version ? record[options.version] : undefined });
        mapErrors(result.errors);
        return false;
      }
      mapErrors(result.errors);
      steps?.toErrors(Object.keys(untrack(errors)));
      return false;
    }
    const data = (withoutNulls(result.data) as Values | undefined) ?? undefined;
    if (storeKey) clearDraft(storeKey);
    setRestored(false);
    setConflict(null);
    setErrors({});
    if (options.version && data && options.version in data) version = data[options.version];
    if (options.kind === 'create') {
      setValues(blank());
      setInitial(blank());
      steps?.reset();
    } else {
      setInitial(now());
    }
    toast({ decoration: 'success', message: m('saved', { name: options.name ?? m('theForm') }) });
    refreshResource(options.resource);
    invalidateCan(options.resource);
    options.onDone?.(data, id);
    return true;
  };

  // A form on a Card (`editable`): view mode until Edit. In view mode the
  // values follow the record; in edit mode a change by someone else shows
  // a notice with Reload. With presence, Edit is blocked while someone
  // else edits the record, and of two who overlap the first keeps editing.
  // An edit without input for `idle` asks whether the user still edits,
  // and ends a minute later. An edit that ends this way keeps its values
  // as a draft, which the next Edit restores (`:pm-draft="recover"`).
  const card = options.editable;
  const [editing, setRawEditing] = createSignal(!card || draft !== null);
  // The mode now: a write shows in the signal only after the flush.
  let editingNow = untrack(editing);
  const setEditing = (next: boolean) => {
    editingNow = next;
    setRawEditing(next);
  };
  const [cardNotice, setCardNotice] = createSignal<string | undefined>(undefined);
  const [stale, setStale] = createSignal(false);
  let kept: Values | null = null;
  let since = 0;
  let idleTimer: ReturnType<typeof setTimeout> | undefined;
  let closeTimer: ReturnType<typeof setTimeout> | undefined;
  const idleToast = `idle:${options.key ?? options.rpc}:${id ?? 'new'}`;
  const watched = card?.presence === true && id !== null;

  const editors = (): (UserSummary & { since?: number })[] =>
    watched
      ? othersEditing(options.resource, options.action)
          .filter((user) => user.ids.includes(String(id)))
          .map((user) => ({ id: user.id, name: user.name, initials: user.initials, since: user.since ?? undefined }))
      : [];

  const reloadRecord = async () => {
    const record = await load();
    if (!record) return;
    const read = recordValues(record);
    setInitial(read);
    setValues(read);
    version = options.version ? record[options.version] : version;
  };

  const clearIdle = () => {
    if (idleTimer) clearTimeout(idleTimer);
    if (closeTimer) clearTimeout(closeTimer);
    idleTimer = closeTimer = undefined;
    dismissToast(idleToast);
  };

  const armIdle = () => {
    clearIdle();
    if (!card || !editingNow) return;
    idleTimer = setTimeout(() => {
      toast({
        id: idleToast,
        decoration: 'warning',
        message: m('stillEditing'),
        action: { label: m('keepEditing'), onClick: armIdle },
        duration: 60_000,
      });
      closeTimer = setTimeout(() => leave(m('editEnded')), 60_000);
    }, card.idle ?? 15 * 60_000);
  };

  const stopEditing = () => {
    clearIdle();
    setEditing(false);
    setStale(false);
    if (watched) editStop(card!.channel, options.resource, options.action);
  };

  // Ends the edit without saving: the values stay as a draft.
  const leave = (why: string) => {
    if (!editingNow) return;
    kept = options.draft === 'recover' && untrack(dirty) ? untrack(values) : null;
    setValues(untrack(initial));
    stopEditing();
    setCardNotice(why);
  };

  // Two who overlap: the one who started first keeps editing.
  const yieldToFirst = (others: (UserSummary & { since?: number })[]) => {
    if (!editingNow || !watched) return;
    const first = others.find((user) => user.since != null && user.since < since);
    if (first) leave(m('editingFirst', { name: first.name }));
  };

  // The edit presence: the server says when the edit started, in its time.
  // Until it does, the edit counts as the latest one, so it yields to whoever
  // started already; with the stamp it checks again.
  const lock = () => {
    since = Number.MAX_SAFE_INTEGER;
    if (!watched) return;
    editStart(card!.channel, options.resource, options.action, [String(id)], null, (stamp) => {
      if (!editingNow) return;
      since = stamp;
      yieldToFirst(untrack(editors));
    });
  };

  const startEditing = () => {
    if (untrack(editors).length > 0) return;
    setCardNotice(undefined);
    if (kept) {
      setValues(kept);
      setRestored(true);
      kept = null;
    }
    setEditing(true);
    lock();
    armIdle();
  };

  if (card && id !== null) {
    followLive(card.channel, {
      resource: options.resource,
      edits: watched,
      change: (change) => {
        if (String(change.id) !== String(id) || change.type === 'destroy') return;
        if (untrack(busy)) return;
        if (editingNow) {
          setStale(true);
          setCardNotice(change.actor?.name ? m('changedWhileEditingBy', { name: change.actor.name }) : m('changedWhileEditing'));
        } else {
          void reloadRecord();
        }
      },
    });
    if (getOwner()) {
      createEffect(() => editors(), yieldToFirst);
      onCleanup(() => {
        clearIdle();
        if (editingNow && watched) editStop(card.channel, options.resource, options.action);
      });
    }
    // A draft restored: the card opens editing, as after Edit.
    if (editingNow) {
      lock();
      armIdle();
    }
  }

  // Edit shows while the actor may run the action on the record.
  const may = (): boolean => (pyro && id !== null ? canRun(pyro.companion, options.resource, options.action, String(id)) === true : id !== null);

  const notice = (): JSX.Element => <FormNotice handle={handle} />;

  // A row's handle: the same functions, on the fields of the row.
  const rowProxies = new Map<string, FormValues>();
  const rowValues = (field: string, row: Row): FormValues => {
    const key = `${field}:${row.$key}`;
    let found = rowProxies.get(key);
    if (!found) {
      found = makeRowValues(field, row.$key);
      rowProxies.set(key, found);
    }
    return found;
  };

  const rowsOf = (field: string): Row[] => (values()[field] as Row[] | undefined) ?? [];
  const rowsNow = (field: string): Row[] => (now()[field] as Row[] | undefined) ?? [];

  const makeRowValues = (field: string, key: string): FormValues => {
    const inner = specs[field]?.rows ?? {};
    const rowSpec = (name: string) => related(`${field}.${name}`, inner[name]);
    const index = () => rowsOf(field).findIndex((row) => row.$key === key);
    const current = () => rowsOf(field).find((row) => row.$key === key) ?? ({ $key: key } as Row);
    const setRow = (name: string, value: unknown) =>
      update({ ...now(), [field]: rowsNow(field).map((row) => (row.$key === key ? { ...row, [name]: value } : row)) });

    const rowHandle: FormHandle = {
      name: (name) =>
        specs[field]?.one
          ? `${specs[field]?.name ?? field}[${inner[name]?.name ?? name}]`
          : `${specs[field]?.name ?? field}[${index()}][${inner[name]?.name ?? name}]`,
      text: (name) => {
        const value = current()[name];
        return typeof value === 'string' ? value : value === undefined || value === null ? '' : String(value);
      },
      checked: (name) => current()[name] === true,
      errors: (name) => errors()[`${field}.${index()}.${name}`] ?? [],
      options: (name) => optionsOf(rowSpec(name)),
      label: (name) => inner[name]?.label ?? name,
      unit: (name) => unitOf(inner[name]),
      required: (name) => inner[name]?.required ?? false,
      set: (name) => (detail) => setRow(name, valueOf(rowSpec(name), detail)),
      selected: (name) => selectedOf(rowSpec(name), current()[name]),
      searchOptions: (name) => searchOf(`${field}.${name}`, rowSpec(name)).options(),
      search: (name) => (detail) => void searchOf(`${field}.${name}`, rowSpec(name)).run(searchText(detail)),
      find: (name) => (text) => searchOf(`${field}.${name}`, rowSpec(name)).run(text),
      loading: (name) => searchOf(`${field}.${name}`, rowSpec(name)).loading(),
      relate: (name, read) => relate(`${field}.${name}`, inner[name], read),
      rows: () => [],
      add: () => () => undefined,
      remove: () => () => {
        touched.add(field);
        update({ ...now(), [field]: rowsNow(field).filter((row) => row.$key !== key) });
      },
      onSubmit: () => handle.onSubmit(),
      submit: () => handle.submit(),
      submittable: () => handle.submittable(),
      busy,
      dirty,
      notice: () => null,
      editing: () => handle.editing(),
      view: () => handle.view(),
      edit: () => handle.edit(),
      save: () => handle.save(),
      cancel: () => handle.cancel(),
      formErrors: () => [],
      cardNotice: () => undefined,
      reload: () => undefined,
      presence: () => false,
      editors: () => [],
      startEdit: () => () => undefined,
      stopEdit: () => () => undefined,
      specs: () => inner,
      values: () => proxy,
    };

    const proxy = new Proxy({} as FormValues, {
      get: (_target, property) => {
        if (typeof property !== 'string') return undefined;
        const spec = inner[property];
        return spec ? forTemplate(spec, current()[property]) : undefined;
      },
    });
    handles.set(proxy, rowHandle);
    return proxy;
  };

  const locale = (): string => pyro?.locale?.() ?? (typeof navigator === 'undefined' ? 'en' : navigator.language);
  const unitOf = (spec: FieldSpec | undefined): string | undefined =>
    spec?.unit ? unitName(spec.unit, locale()) : spec?.percent ? unitName('percent', locale()) : undefined;

  const optionsOf = (spec: FieldSpec | undefined): SelectOption[] => {
    if (!spec) return [];
    if (spec.display) return codeOptions(spec.display, locale());
    if (spec.relation) return relationOptionsOf(calls, spec.relation);
    return spec.options ?? [];
  };

  const searches = new Map<string, Search>();

  // The keys whose options `:pm-options` on their input reads (`relate`), by the
  // key of their search (the client name, or `lines.batchId` in a row).
  const overrides = new Map<string, { read: RelationRead; spec: FieldSpec }>();
  const related = (key: string, base: FieldSpec | undefined): FieldSpec | undefined => overrides.get(key)?.spec ?? base;
  // Another object of the same read (the input's component rendered again,
  // while the old one still shows) replaces the functions only: the search
  // stays, or two inputs would reset each other's search forever.
  const relate = (key: string, base: FieldSpec | undefined, read: RelationRead) => {
    const prior = overrides.get(key);
    if (prior?.read === read || !base?.relation) return;
    if (prior && prior.read.rpc === read.rpc) {
      prior.read = read;
      return;
    }
    const entry = { read, spec: base };
    const relation: Relation = {
      ...base.relation,
      rpc: read.rpc,
      filter: read.filter && (() => entry.read.filter?.()),
      sort: read.sort && (() => entry.read.sort?.()),
      input: read.input && (() => entry.read.input?.()),
    };
    entry.spec = { ...base, relation };
    overrides.set(key, entry);
    searches.delete(key);
  };
  const searchOf = (key: string, spec: FieldSpec | undefined): Search => {
    let found = searches.get(key);
    if (!found) {
      // Its signals belong to the form, not to the input's computation that
      // first reads them (an input that mounts when a Card starts editing).
      const given = spec ?? { name: key, kind: 'string' as const, label: key };
      found = untrack(() => runWithOwner(null, () => createSearch(calls, given)))!;
      searches.set(key, found);
    }
    return found;
  };

  const selectedOf = (spec: FieldSpec | undefined, value: unknown): SelectOption[] => {
    if (spec?.kind === 'list' && Array.isArray(value))
      return value.map((v) => ({ value: String(v), label: spec.options?.find((o) => o.value === String(v))?.label ?? String(v) }));
    if (empty(value) || !spec) return [];
    const text = String(value);
    return [{ value: text, label: labelOf(calls, spec, text) }];
  };

  const handle: FormHandle = {
    name: (field) => specOf(field)?.name ?? field,
    text: (field) => {
      const value = values()[clientOf(field)];
      return typeof value === 'string' ? value : value === undefined || value === null ? '' : String(value);
    },
    checked: (field) => values()[clientOf(field)] === true,
    errors: (field) => errors()[clientOf(field)] ?? [],
    options: (field) => optionsOf(specOf(field)),
    label: (field) => specOf(field)?.label ?? field,
    unit: (field) => unitOf(specOf(field)),
    required: (field) => specOf(field)?.required ?? false,
    set: (field) => (detail) => {
      const client = clientOf(field);
      if (card) armIdle();
      update({ ...now(), [client]: valueOf(specOf(field), detail) });
      if (errors()[client]) {
        const { [client]: _dropped, ...rest } = errors();
        setErrors(rest);
      }
    },
    selected: (field) => selectedOf(specOf(field), values()[clientOf(field)]),
    searchOptions: (field) => searchOf(clientOf(field), specOf(field)).options(),
    search: (field) => (detail) => void searchOf(clientOf(field), specOf(field)).run(searchText(detail)),
    find: (field) => (text) => searchOf(clientOf(field), specOf(field)).run(text),
    loading: (field) => searchOf(clientOf(field), specOf(field)).loading(),
    rows: (field) => {
      touched.add(clientOf(field));
      return rowsOf(clientOf(field)).map((row) => rowValues(clientOf(field), row));
    },
    add: (field) => () => {
      const client = clientOf(field);
      touched.add(client);
      update({ ...now(), [client]: [...rowsNow(client), newRow(specs[client]?.rows ?? {})] });
    },
    remove: () => () => undefined,
    onSubmit: () => (event) => {
      event?.preventDefault();
      void submit();
    },
    submit,
    submittable,
    busy,
    dirty,
    notice,
    editing,
    view: () => card !== undefined && !editing(),
    edit: () => (card && !editing() && may() ? startEditing : undefined),
    save: () => () => {
      void submit().then((done) => {
        if (done && card) stopEditing();
      });
    },
    cancel: () => () => {
      if (storeKey) clearDraft(storeKey);
      kept = null;
      setRestored(false);
      setErrors({});
      setBase([]);
      setValues(untrack(initial));
      stopEditing();
      setCardNotice(undefined);
      if (untrack(stale)) void reloadRecord();
    },
    formErrors: () => base(),
    cardNotice: () => cardNotice(),
    reload: () =>
      stale()
        ? () => {
            setStale(false);
            setCardNotice(undefined);
            void reloadRecord();
          }
        : undefined,
    presence: () => watched,
    editors: () => editors().map(({ id: user, name, initials }) => ({ id: user, name, initials })),
    startEdit: () => () => undefined,
    stopEdit: () => () => undefined,
    specs: () => specs,
    relate: (field, read) => relate(clientOf(field), baseSpecOf(field), read),
    values: () => proxy,
  };

  const proxy = new Proxy({} as FormValues, {
    get: (_target, property) => {
      if (typeof property !== 'string') return undefined;
      const spec = specs[property];
      if (spec) return forTemplate(spec, values()[property]);
      // The form's action (`pm_action_of(form) == :update` in a fragment of
      // several actions): a key that no input has.
      return property === '$action' ? options.action : undefined;
    },
  });
  handles.set(proxy, handle);
  internals.set(handle, {
    card: card !== undefined,
    restored,
    discard: () => {
      if (storeKey) clearDraft(storeKey);
      setRestored(false);
      setValues(loaded ? initial() : blank());
    },
    conflict,
    reload: () => {
      const c = conflict();
      if (!c) return;
      version = c.version;
      setValues(c.theirs);
      setInitial(c.theirs);
      setConflict(null);
      setErrors({});
    },
    keepMine: () => {
      const c = conflict();
      if (!c) return;
      version = c.version;
      setConflict(null);
      void submit();
    },
    base,
    m,
    errors,
    checkStep,
    setSteps: (state) => {
      steps = state;
      setStepsShown(() => state);
    },
  });
  return proxy;
}

const searchText = (detail: unknown): string =>
  detail !== null && typeof detail === 'object' && 'text' in (detail as object) ? String((detail as { text: unknown }).text ?? '') : String(detail ?? '');

function withoutRowIds(specs: Record<string, FieldSpec>, values: Values): Values {
  const out: Values = { ...values };
  for (const [client, spec] of Object.entries(specs)) {
    if (spec.kind === 'rows' && Array.isArray(out[client])) {
      out[client] = (out[client] as Row[]).map(({ id: _id, ...row }) => row as Row);
    }
  }
  return out;
}

const VERSION = '$version';

const strip = (values: Values): Values =>
  Object.fromEntries(
    Object.entries(values).map(([k, v]) => [k, Array.isArray(v) ? v.map((row: Row | string) => (typeof row === 'object' ? { ...row, $key: undefined } : row)) : v]),
  );

function restoreRows(specs: Record<string, FieldSpec>, draft: Values): Values {
  const out: Values = {};
  for (const [client, spec] of Object.entries(specs)) {
    if (!(client in draft)) continue;
    out[client] = spec.kind === 'rows' ? (Array.isArray(draft[client]) ? (draft[client] as Values[]).map((row) => ({ ...row, $key: newRow({}).$key })) : []) : draft[client];
  }
  return out;
}

/**
 * The client fields of an update's read: the fields of the form, rows with
 * their own fields when the managed argument loads them (`load`), or for a
 * clone (`allRows`).
 */
function readFields(specs: Record<string, FieldSpec>, allRows = false): Selection {
  return Object.entries(specs).flatMap(([client, spec]): Selection =>
    spec.kind !== 'rows'
      ? [client]
      : spec.load || allRows
        ? [{ [client]: ['id', ...(readFields(spec.rows ?? {}) as string[])] }]
        : [],
  );
}

interface Internals {
  /** A form on a Card, which shows the errors of the whole form itself. */
  card: boolean;
  restored: () => boolean;
  discard: () => void;
  conflict: () => Conflict | null;
  reload: () => void;
  keepMine: () => void;
  base: () => string[];
  m: (key: MessageKey, values?: Record<string, string | number>) => string;
  errors: () => Record<string, string[]>;
  checkStep: (only: string[]) => Promise<boolean>;
  setSteps: (state: StepsState) => void;
}

const internals = new WeakMap<FormHandle, Internals>();

/** The notices of a form: its draft, its conflict and its errors that are no field's. */
function FormNotice(props: { handle: FormHandle }): JSX.Element {
  const pyro = usePyro();
  const ui = pyro.components;
  const inner = internals.get(props.handle)!;
  const changed = () => {
    const c = inner.conflict();
    if (!c) return [];
    const mine = props.handle.values();
    return Object.entries(props.handle.specs())
      .filter(([client, spec]) => spec.kind !== 'rows' && String(c.theirs[client] ?? '') !== String(props.handle.text(client)))
      .map(([client, spec]) => ({ label: spec.label, theirs: String(c.theirs[client] ?? ''), mine: String(mine[client] ?? '') }));
  };
  return (
    <>
      {inner.restored() ? (
        <ui.Notice
          decoration="info"
          title={inner.m('unsavedRestored')}
          actions={<ui.Button label={inner.m('discard')} size="sm" onClick={() => inner.discard()} />}
        />
      ) : null}
      {inner.conflict() ? (
        <ui.Notice
          decoration="warning"
          title={inner.m('changedSince')}
          actions={
            <>
              <ui.Button label={inner.m('reload')} size="sm" onClick={() => inner.reload()} />
              <ui.Button label={inner.m('saveMine')} size="sm" variant="primary" onClick={() => inner.keepMine()} />
            </>
          }
        >
          <ul data-part="conflict">
            {changed().map((field) => (
              <li>{inner.m('theirsMine', { label: field.label, theirs: field.theirs, mine: field.mine })}</li>
            ))}
          </ul>
        </ui.Notice>
      ) : null}
      {inner.base().length > 0 && !inner.card ? (
        <ui.Notice decoration="danger" title={inner.m('notSaved')}>
          {inner.base().join(' ')}
        </ui.Notice>
      ) : null}
    </>
  );
}

// Steps ------------------------------------------------------------------------------

/** A step of a form (`:pm-steps`): its value, its label, and the server names of its inputs. */
export interface StepSpec {
  value: string;
  label?: string | null;
  optional?: boolean;
  fields: string[];
}

export type StepStatus = 'complete' | 'current' | 'upcoming' | 'error' | 'skipped';

interface StepsState {
  last(): boolean;
  /** The last step is current (reactive). */
  onLast(): boolean;
  next(): Promise<void>;
  toErrors(keys: string[]): void;
  reset(): void;
}

/** The steps of a form, as the lowering of a Steps in a form reads them. */
export interface FormSteps {
  /** The value of the current step (the Steps' `value`). */
  readonly current: string;
  /** The label of the current step (the panel's name). */
  readonly label: string;
  /** Back and Next, under the current step's inputs. */
  readonly actions: JSX.Element;
  status(value: string): StepStatus;
  /** The handler of the Steps' `select`: back to a step that was reached. */
  select(): (detail: unknown) => void;
  /** Checks the current step's inputs (the required ones, then the server's validation), then goes on. */
  next(): Promise<void>;
  back(): void;
}

interface StepsOfForm extends FormSteps, StepsState {}

const formSteps = new WeakMap<FormHandle, StepsOfForm>();

/**
 * The steps of the form of `values` (`pyroSteps(form, { steps })`): the
 * current step, which the form's submit goes on from until the last; a
 * failed submit goes back to the first step with an error.
 */
export function pyroSteps(values: FormValues, spec: { steps: StepSpec[] }): FormSteps {
  const pyro = (() => {
    try {
      return usePyro();
    } catch {
      return undefined;
    }
  })();
  const owner = getOwner();
  const of = (): StepsOfForm => {
    const handle = formOf(values);
    let found = formSteps.get(handle);
    if (!found) {
      const make = () => makeSteps(handle, spec.steps, pyro);
      found = owner ? runWithOwner(owner, make)! : make();
      formSteps.set(handle, found);
    }
    return found;
  };
  return {
    get current() {
      return of().current;
    },
    get label() {
      return of().label;
    },
    get actions() {
      return of().actions;
    },
    status: (value) => of().status(value),
    select: () => (detail) => of().select()(detail),
    next: () => of().next(),
    back: () => of().back(),
  };
}

function makeSteps(handle: FormHandle, steps: StepSpec[], pyro: ReturnType<typeof usePyro> | undefined): StepsOfForm {
  const inner = internals.get(handle)!;
  const [index, setIndex] = createSignal(0);
  const [reached, setReached] = createSignal(0);
  const [checking, setChecking] = createSignal(false);
  const clientsOf = (step: StepSpec): string[] => {
    const specs = handle.specs();
    return step.fields.map((name) => (name in specs ? name : (Object.entries(specs).find(([, s]) => s.name === name)?.[0] ?? name)));
  };
  const indexOf = (value: string) => steps.findIndex((step) => step.value === value);
  const go = (i: number) => {
    setIndex(i);
    setReached((r) => Math.max(r, i));
  };

  const state: StepsOfForm = {
    get current() {
      return steps[index()]?.value ?? '';
    },
    get label() {
      const step = steps[index()];
      return step?.label ?? step?.value ?? '';
    },
    get actions() {
      const ui = pyro?.components;
      if (!ui) return null;
      const m = inner.m;
      return (
        <div data-part="step-actions">
          {index() > 0 ? <ui.Button label={m('back')} onClick={() => state.back()} /> : null}
          {index() < steps.length - 1 ? (
            <ui.Button label={m('next')} variant="primary" busy={checking()} onClick={() => void state.next()} />
          ) : null}
        </div>
      );
    },
    status: (value) => {
      const i = indexOf(value);
      const current = index();
      if (i === current) return 'current';
      const step = steps[i];
      if (!step) return 'upcoming';
      const keys = clientsOf(step);
      if (Object.keys(inner.errors()).some((key) => keys.includes(key.split('.')[0]))) return 'error';
      if (i < current && step.optional && keys.every((key) => handle.text(key) === '')) return 'skipped';
      return i <= reached() ? 'complete' : 'upcoming';
    },
    select: () => (detail) => {
      const id = detail !== null && typeof detail === 'object' && 'id' in (detail as object) ? String((detail as { id: unknown }).id) : String(detail);
      const i = indexOf(id);
      if (i >= 0 && i <= reached()) setIndex(i);
    },
    next: async () => {
      const i = untrack(index);
      if (i >= steps.length - 1 || untrack(checking)) return;
      setChecking(true);
      const ok = await inner.checkStep(clientsOf(steps[i]!));
      setChecking(false);
      if (ok) go(i + 1);
    },
    back: () => setIndex((i) => Math.max(0, i - 1)),
    last: () => untrack(index) >= steps.length - 1,
    onLast: () => index() >= steps.length - 1,
    toErrors: (keys) => {
      const i = steps.findIndex((step) => clientsOf(step).some((client) => keys.some((key) => key.split('.')[0] === client)));
      if (i >= 0) setIndex(i);
    },
    reset: () => {
      setIndex(0);
      setReached(0);
    },
  };
  inner.setSteps(state);
  return state;
}

// The default form ------------------------------------------------------------------

let idCounter = 0;

/** The inputs of a form's fields, each by its kind (the form of `:pm-run` without a fragment). */
export function DefaultFields(props: { form: FormValues }): JSX.Element {
  const handle = formOf(props.form);
  return <>{Object.entries(handle.specs()).map(([client, spec]) => <FieldInput handle={handle} field={client} spec={spec} />)}</>;
}

function FieldInput(props: { handle: FormHandle; field: string; spec: FieldSpec }): JSX.Element {
  const ui = usePyro().components as unknown as Record<string, (p: any) => JSX.Element>;
  idCounter += 1;
  const id = `pyro-field-${idCounter}`;
  const h = props.handle;
  const f = props.field;
  const common = {
    id,
    get name() {
      return h.name(f);
    },
    label: props.spec.label,
    required: props.spec.required ?? false,
    get error() {
      return h.errors(f)[0] ?? null;
    },
  };
  const input = props.spec.input ?? defaultInput(props.spec);
  const Input = ui[input] ?? ui.TextInput;

  if (props.spec.kind === 'rows') {
    const m = internals.get(h)?.m ?? englishMessages.m;
    return (
      <fieldset data-part="rows">
        <legend>{props.spec.label}</legend>
        {h.rows(f).map((row) => {
          const rowHandle = formOf(row);
          return (
            <div data-part="row">
              {Object.entries(rowHandle.specs()).map(([client, spec]) => (
                <FieldInput handle={rowHandle} field={client} spec={spec} />
              ))}
              <ui.Button label={m('removeRow')} size="sm" onClick={rowHandle.remove()} />
            </div>
          );
        })}
        <ui.Button label={m('addRow')} size="sm" onClick={h.add(f)} />
      </fieldset>
    );
  }

  if (props.spec.kind === 'boolean') {
    return <Input {...common} checked={h.checked(f)} onChange={h.set(f)} />;
  }
  if (input === 'Combobox') {
    // A list: several values; a list of texts takes the typed text (a tag input).
    const list = props.spec.kind === 'list';
    return (
      <Input
        {...common}
        selected={h.selected(f)}
        search={h.find(f)}
        multiple={list || undefined}
        freeText={(list && !props.spec.options) || undefined}
        onChange={h.set(f)}
      />
    );
  }
  if (input === 'Select' || input === 'RadioGroup') {
    return <Input {...common} options={h.options(f)} value={h.text(f) || null} onChange={h.set(f)} />;
  }
  const numeric = ['integer', 'float', 'decimal'].includes(props.spec.kind);
  return (
    <Input
      {...common}
      type={numeric ? 'number' : undefined}
      step={numeric ? (props.spec.kind === 'integer' ? 1 : 'any') : undefined}
      suffix={h.unit(f)}
      value={h.text(f)}
      onInput={h.set(f)}
    />
  );
}

/** The input of a field without one: by its kind. */
export function defaultInput(spec: FieldSpec): string {
  if (spec.display) return 'Select';
  switch (spec.kind) {
    case 'text':
      return 'Textarea';
    case 'boolean':
      return 'Checkbox';
    case 'date':
      return 'DateInput';
    case 'datetime':
      return 'DateTimeInput';
    case 'time':
      return 'TimeInput';
    case 'enum':
      return (spec.options?.length ?? 0) <= 4 ? 'RadioGroup' : 'Select';
    // A key of a paginated read (it may be large) is a Combobox, which searches; else a Select.
    case 'id':
      return spec.relation ? (spec.relation.large ? 'Combobox' : 'Select') : 'TextInput';
    case 'list':
      return 'Combobox';
    default:
      return 'TextInput';
  }
}
