// The list values of `~PYRO` templates (PyroManiac.Template.Ash.Lists): the
// values that a component's `:pm-bind` binds and that reads take, each kept
// under its own key in the URL, the flat form:
//
//   ?f[stage]=planned&f[q][by_number]=B-12   a FilterBar's filter (`createFilterValue`)
//   &table[sort]=-brew_date                    a DataTable's sort (`createTableValue`)
//   &table[open]=b1,b2                         a DataTable's open rows (its `<:expansion>`)
//   &pager=2&pager[size]=50                    a Pagination's page (`createPageValue`)
//
// The hidden columns and the saved filters are stored in the browser, under
// the component's module and the `:pm-bind` name (`BreweryWeb.BatchesPage:f`).
//
// A value follows the URL (Back, a link, a reload) and writes it when the
// user changes it; a read takes it (`f.filter()`, `table.sortInput()`,
// `pageOf(pager.value())`), and `followRead` fills the pager's total and
// sends it back to page 1 when the filter or the sort changes.

import { createEffect, createSignal, onCleanup, untrack } from 'solid-js';
import { usePyro, type RouterAdapter } from './context';
import type { Read } from './read';
import { useMessages } from './messages';
import { COMMANDS, commandAttributes, type ShortcutAttributes } from './shortcuts';
import { allOf } from './read';
import { parseSort, encodeSort, sortOf, toggleSort } from './state';
import { setListPager } from './layers';
import { rowView } from './rows';
import { createPresets, type PresetsMenu, type PresetsRpc } from './presets';
import { createConditions, createFieldCounts, type ConditionEditor, type FilterChipView } from './filter_editor';
import type { SelectOption } from './components';

/** A value of a list that the user changes. */
export interface ListValue<T> {
  /** The value (reactive). */
  value(): T;
  /** A change by the user: the URL (or the store) follows, and the subscribers run. */
  set(value: T): void;
  /** Runs `listener` after each change by the user (not one from the URL). */
  subscribe(listener: () => void): void;
}

export interface Owned<T> extends ListValue<T> {
  /** Sets the value without telling the subscribers (a reset). */
  put(value: T): void;
}

function routerOf(given: RouterAdapter | null | undefined): RouterAdapter | null {
  if (given !== undefined) return given;
  return usePyro()?.router ?? null;
}

// The writes of one tick go to the URL at once: a filter and its page reset
// are one navigation.
const pending = new WeakMap<RouterAdapter, URLSearchParams>();

function writeUrl(router: RouterAdapter, update: (params: URLSearchParams) => void): void {
  let params = pending.get(router);
  if (!params) {
    params = new URLSearchParams(untrack(() => router.location().search));
    pending.set(router, params);
    queueMicrotask(() => {
      const next = pending.get(router);
      pending.delete(router);
      if (!next) return;
      const location = untrack(() => router.location());
      const search = next.toString();
      if (search === location.search.replace(/^\?/, '')) return;
      router.navigate(`${location.pathname}${search ? `?${search}` : ''}`, { replace: true });
    });
  }
  update(params);
}

/** Whether a URL param belongs to the value with `key`: `key` or `key[...]`. */
const owns = (key: string, name: string) => name === key || name.startsWith(`${key}[`);

/** The params of a value: those of `key`, as `[name, value]` pairs. */
export function paramsOf(search: string | URLSearchParams, key: string): [string, string][] {
  const params = typeof search === 'string' ? new URLSearchParams(search) : search;
  const out: [string, string][] = [];
  params.forEach((value, name) => {
    if (owns(key, name)) out.push([name, value]);
  });
  return out;
}

export interface UrlValueOptions<T> {
  key: string;
  decode: (params: [string, string][]) => T;
  encode: (value: T) => [string, string][];
  router?: RouterAdapter | null;
}

/** A value kept in the URL under `key`. */
export function createUrlValue<T>(options: UrlValueOptions<T>): Owned<T> {
  const router = routerOf(options.router);
  const fromUrl = () => options.decode(router ? paramsOf(router.location().search, options.key) : []);
  const text = (value: T) => new URLSearchParams(options.encode(value)).toString();
  const [box, setBox] = createSignal<{ v: T }>({ v: untrack(fromUrl) });
  const value = () => box().v;
  const setValue = (next: T) => setBox({ v: next });
  const listeners: (() => void)[] = [];

  // Back, Forward, a link: the URL changed, not by this value.
  if (router) {
    createEffect(
      () => router.location().search,
      () => {
        const next = untrack(fromUrl);
        if (text(next) !== text(untrack(value))) setValue(next);
      },
    );
  }

  const put = (next: T) => {
    setValue(next);
    if (router) {
      writeUrl(router, (params) => {
        for (const name of Array.from(params.keys())) if (owns(options.key, name)) params.delete(name);
        for (const [name, v] of options.encode(next)) params.append(name, v);
      });
    }
  };

  return {
    value,
    put,
    set: (next) => {
      put(next);
      for (const listener of listeners) listener();
    },
    subscribe: (listener) => {
      listeners.push(listener);
    },
  };
}

// The browser's store -------------------------------------------------------------

const storeKey = (store: string, what: string) => `pyro_maniac:${store}:${what}`;

function readStore<T>(store: string | undefined, what: string): T | undefined {
  if (!store || typeof localStorage === 'undefined') return undefined;
  try {
    const text = localStorage.getItem(storeKey(store, what));
    return text === null ? undefined : (JSON.parse(text) as T);
  } catch {
    return undefined;
  }
}

function writeStore(store: string | undefined, what: string, value: unknown): void {
  if (!store || typeof localStorage === 'undefined') return;
  try {
    if (value === undefined) localStorage.removeItem(storeKey(store, what));
    else localStorage.setItem(storeKey(store, what), JSON.stringify(value));
  } catch {
    // A full or a disabled store keeps the value for the page only.
  }
}

/** A value stored in the browser under the component's module and `:pm-bind` name. */
function createStoredValue<T>(store: string | undefined, what: string, initial: T): Owned<T> {
  const [box, setBox] = createSignal<{ v: T }>({ v: readStore<T>(store, what) ?? initial });
  const value = () => box().v;
  const setValue = (next: T) => setBox({ v: next });
  const listeners: (() => void)[] = [];
  const put = (next: T) => {
    setValue(next);
    writeStore(store, what, next);
  };
  return {
    value,
    put,
    set: (next) => {
      put(next);
      for (const listener of listeners) listener();
    },
    subscribe: (listener) => {
      listeners.push(listener);
    },
  };
}

// The filter ----------------------------------------------------------------------

/** A condition or a group of a filter, as FilterBuilder's and FilterBar's `value` have them. */
export interface FilterNode {
  id: string;
  parent?: string;
  kind: 'group' | 'condition';
  mode?: 'all' | 'any' | 'none' | 'not_all';
  field?: string;
  operator?: string;
  value?: string;
  values: string[];
  error?: string;
}

/** A FilterBar's value: its conditions, and the active searches with their text. */
export interface FilterBarValue {
  conditions: FilterNode[];
  searches: { id: string; query?: string; inputs?: { name: string; value: string }[] }[];
}

/**
 * A field that a filter's URL names: its client name, and its kind
 * (`string`, `number`, `enum`...). A field of the condition editor also has
 * its `label`, its `type` (the value input's: `string`, `integer`, `date`,
 * `enum`, `relationship`...), the `options` of an enum, `nullable` (is
 * empty), and the read of a relationship's records (`relation`).
 */
export interface ListFilterField {
  client: string;
  kind: string;
  label?: string;
  type?: string;
  options?: SelectOption[];
  nullable?: boolean;
  relation?: { rpc: string; label: string; search?: boolean };
  /** The field that groups the field's values in an aggregate (an enum, a boolean, a `belongs_to`): the editor counts its values. */
  group?: string;
}

export interface FilterOptions {
  /** The key in the URL: the `:pm-bind` name. */
  key: string;
  /** The key of the saved filters: the component's module and the `:pm-bind` name. */
  store?: string;
  /** The fields that conditions may name, by their Ash names. */
  fields: Record<string, ListFilterField>;
  /** The searches by name: the filter of each, of the text that the user typed (or of its named inputs). */
  searches: Record<string, ((input: string) => unknown) | ((input: Record<string, string>) => unknown)>;
  /** The searches with named inputs (`{input.from}`): their names, by search. */
  inputs?: Record<string, string[]>;
  /** Saved filters: `client` keeps them in the browser, `server` in the preset resource. */
  presets?: 'client' | 'server';
  /** Server presets: the RPC functions of the preset resource's actions. */
  presetsRpc?: PresetsRpc;
  /** Server presets: the preset resource (`"MyApp.FilterPreset"`). */
  presetsResource?: string;
  /** The FilterBar has the condition editor (`PyroManiacFilterEditor`): its chips are editable. */
  editor?: boolean;
  /**
   * `:pm-search-counts`: the aggregate of the read that takes the filter. The editor
   * counts the values of a field with a `group` when the field opens.
   */
  facets?: { action: string; resource: string };
  router?: RouterAdapter | null;
}

export interface FilterValue extends ListValue<FilterBarValue> {
  /** The filter of the reads (AshTypescript's filter), or `undefined` for none. */
  filter(): unknown;
  /** The filter of a search without input (a quick chip), on or off: its facet count's. */
  searchFilter(id: string): unknown;
  /** The handlers of the FilterBar's events. */
  on(): {
    change: (detail: { value: FilterBarValue }) => void;
    chipRemove: (detail: { id: string }) => void;
    add: (detail: { anchorId: string }) => void;
    chipEdit: (detail: { id: string; anchorId: string }) => void;
  };
  /** The chips of the conditions and groups at the top of the filter, labelled. */
  chips(): FilterChipView[];
  /** The condition editor, for `PyroManiacFilterEditor`. */
  editor(): ConditionEditor;
  /** The saved filters (`presets`). */
  presets: PresetsMenu;
}

const operators = new Set([
  'eq',
  'not_eq',
  'in',
  'less_than',
  'greater_than',
  'less_than_or_equal',
  'greater_than_or_equal',
  'is_nil',
  'not_nil',
  'contains',
  'string_starts_with',
  'string_ends_with',
]);

/** A name of Ash (`greater_than`) in AshTypescript's form (`greaterThan`). */
const camel = (name: string) => name.replace(/_([a-z])/g, (_, c: string) => c.toUpperCase());

/** The empty filter. */
export const emptyFilter = (): FilterBarValue => ({ conditions: [], searches: [] });

/** The id of a condition: its field and its operator, one condition of each on a field (`volume:greater_than`). */
export const conditionId = (field: string, operator: string): string => `${field}:${operator}`;

/**
 * A filter from the params of its key, the flat form: `f[stage]=planned`
 * (equal), `f[stage][]=a&f[stage][]=b` (one of), `f[volume_l][greater_than]=10`
 * (another operator), `f[q][by_number]=B-12` (a search and its text; empty
 * for a toggle), `f[q][brewed][from]=2026-01-01` (a named input of a
 * search). A field has one condition per operator
 * (`f[volume][greater_than]=100&f[volume][less_than]=500`), each with the id
 * `conditionId(field, operator)`. Unknown fields and searches are left out.
 */
export function decodeFilter(
  params: [string, string][],
  key: string,
  fields: Record<string, ListFilterField>,
  searches: Record<string, unknown>,
): FilterBarValue {
  const value = emptyFilter();
  const condition = (field: string, operator: string) => {
    const id = conditionId(field, operator);
    let node = value.conditions.find((c) => c.id === id);
    if (!node) {
      node = { id, kind: 'condition', field, operator, values: [] };
      value.conditions.push(node);
    }
    return node;
  };
  const pattern = new RegExp(`^${key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\[([^\\]]+)\\](?:\\[([^\\]]*)\\])?(?:\\[([^\\]]+)\\])?$`);

  for (const [name, v] of params) {
    const match = pattern.exec(name);
    if (!match) continue;
    const [, first, second, third] = match;
    if (first === 'q' && second !== undefined && second !== '' && third !== undefined) {
      if (second in searches && v !== '') {
        let search = value.searches.find((s) => s.id === second);
        if (!search) {
          search = { id: second, inputs: [] };
          value.searches.push(search);
        }
        if (!search.inputs?.some((i) => i.name === third)) search.inputs = [...(search.inputs ?? []), { name: third, value: v }];
      }
    } else if (third !== undefined) {
      continue;
    } else if (first === 'q' && second !== undefined && second !== '') {
      if (second in searches && !value.searches.some((s) => s.id === second)) {
        value.searches.push(v === '' ? { id: second } : { id: second, query: v });
      }
    } else if (first in fields) {
      if (second === undefined) condition(first, 'eq').value = v;
      else if (second === '') {
        const node = condition(first, 'in');
        node.values = [...node.values, v];
      } else if (operators.has(second)) condition(first, second).value = v;
    }
  }
  return value;
}

/** The params of a filter in the flat form (`decodeFilter`); a group cannot be written, and is left out. */
export function encodeFilter(value: FilterBarValue, key: string): [string, string][] {
  const out: [string, string][] = [];
  for (const c of value.conditions) {
    if (c.kind !== 'condition' || !c.field || !c.operator) continue;
    if (c.parent && value.conditions.some((g) => g.id === c.parent && g.kind === 'group' && g.mode !== 'all')) continue;
    if (c.operator === 'eq') out.push([`${key}[${c.field}]`, c.value ?? '']);
    else if (c.operator === 'in') for (const v of c.values) out.push([`${key}[${c.field}][]`, v]);
    else out.push([`${key}[${c.field}][${c.operator}]`, c.value ?? '']);
  }
  for (const s of value.searches) {
    if (s.inputs?.length) for (const i of s.inputs) out.push([`${key}[q][${s.id}][${i.name}]`, i.value]);
    else out.push([`${key}[q][${s.id}]`, s.query ?? '']);
  }
  return out;
}

function coerce(kind: string | undefined, text: string): unknown {
  if (kind === 'number') {
    const n = Number(text);
    return text.trim() === '' || Number.isNaN(n) ? undefined : n;
  }
  if (kind === 'boolean') return text === 'true';
  return text;
}

/** The AshTypescript filter of a condition, or `undefined` when it cannot be read. */
export function conditionFilter(node: FilterNode, fields: Record<string, ListFilterField>): unknown {
  const field = node.field ? fields[node.field] : undefined;
  if (node.kind !== 'condition' || !field || !node.operator) return undefined;
  let operand: unknown;
  if (node.operator === 'in') {
    const values = node.values.map((v) => coerce(field.kind, v)).filter((v) => v !== undefined);
    if (values.length === 0) return undefined;
    operand = values;
  } else if (node.operator === 'is_nil') {
    operand = node.value !== 'false';
  } else if (node.operator === 'not_nil') {
    return { [field.client]: { isNil: false } };
  } else {
    operand = coerce(field.kind, node.value ?? '');
    if (operand === undefined || operand === '') return undefined;
  }
  return { [field.client]: { [camel(node.operator)]: operand } };
}

/** The filter of a FilterBar: its conditions, joined by their groups, and its searches. */
export function createFilterValue(options: FilterOptions): FilterValue {
  const value = createUrlValue<FilterBarValue>({
    key: options.key,
    decode: (params) => decodeFilter(params, options.key, options.fields, options.searches),
    encode: (v) => encodeFilter(v, options.key),
    router: options.router,
  });

  const nodeFilter = (node: FilterNode, all: FilterNode[]): unknown => {
    if (node.kind === 'condition') return conditionFilter(node, options.fields);
    const parts = all.filter((c) => c.parent === node.id).map((c) => nodeFilter(c, all));
    const present = parts.filter((p) => p !== undefined);
    if (present.length === 0) return undefined;
    switch (node.mode) {
      case 'any':
        return present.length === 1 ? present[0] : { or: present };
      case 'none':
        return { not: [present.length === 1 ? present[0] : { or: present }] };
      case 'not_all':
        return { not: [allOf(present)] };
      default:
        return allOf(present);
    }
  };

  // The filter; without the conditions on the field `except` (its facet counts).
  const filterOf = (except?: string) => {
    const all = value.value();
    const current = except === undefined ? all : { ...all, conditions: all.conditions.filter((c) => c.field !== except) };
    const ids = new Set(current.conditions.map((c) => c.id));
    const roots = current.conditions.filter((c) => !c.parent || !ids.has(c.parent));
    const searches = current.searches.map((s) => {
      const search = options.searches[s.id] as ((input: unknown) => unknown) | undefined;
      if (!search) return undefined;
      const named = options.inputs?.[s.id];
      if (named) {
        // A search with named inputs applies once each has a value.
        const input: Record<string, string> = {};
        for (const name of named) {
          const text = (s.inputs?.find((i) => i.name === name)?.value ?? '').trim();
          if (text === '') return undefined;
          input[name] = text;
        }
        return search(input);
      }
      if (search.length > 0 && (s.query ?? '').trim() === '') return undefined;
      return search((s.query ?? '').trim());
    });
    return allOf([...roots.map((n) => nodeFilter(n, current.conditions)), ...searches]);
  };
  const filter = () => filterOf();

  const drop = (current: FilterBarValue, id: string): FilterBarValue => {
    const gone = new Set([id]);
    let grew = true;
    while (grew) {
      grew = false;
      for (const c of current.conditions) {
        if (c.parent && gone.has(c.parent) && !gone.has(c.id)) {
          gone.add(c.id);
          grew = true;
        }
      }
    }
    return {
      conditions: current.conditions.filter((c) => !gone.has(c.id)),
      searches: current.searches.filter((s) => s.id !== id),
    };
  };

  const counts =
    options.editor && options.facets ? createFieldCounts({ ...options.facets, fields: options.fields, filter: filterOf }) : undefined;
  const conditions = createConditions(options.fields, value.value, value.set, Boolean(options.editor), counts);

  const handlers = {
    change: (detail: { value: FilterBarValue }) => value.set(detail.value),
    chipRemove: (detail: { id: string }) => value.set(drop(untrack(value.value), detail.id)),
    add: conditions.add,
    chipEdit: conditions.edit,
  };

  const presets = createPresets(
    { mode: options.presets, store: options.store, rpc: options.presetsRpc, resource: options.presetsResource },
    value.value,
    value.set,
  );

  return {
    value: value.value,
    set: value.set,
    subscribe: value.subscribe,
    filter,
    searchFilter: (id) => {
      const search = options.searches[id] as ((input: unknown) => unknown) | undefined;
      if (!search || search.length > 0 || options.inputs?.[id]) return undefined;
      return search('');
    },
    on: () => handlers,
    chips: conditions.chips,
    editor: () => conditions.editor,
    presets,
  };
}

// The table -----------------------------------------------------------------------

/** A selection: the selected ids, or every record that matches the read (`all`), and their count. */
export interface TableSelection {
  ids: string[];
  all: boolean;
  count: number;
}

const noSelection = (): TableSelection => ({ ids: [], all: false, count: 0 });

// The selection of the table that follows a read (`:pm-selectable`), by the read.
const selections = new WeakMap<object, () => TableSelection>();

/**
 * The ids that the user picked in the table of a read (a manual
 * selection), or none: no table, nothing picked, or every matching record.
 */
export function pickedIds(read: object | undefined): string[] {
  const selection = read ? selections.get(read)?.() : undefined;
  return selection && !selection.all ? selection.ids : [];
}

export interface TableOptions {
  /** The key in the URL: the `:pm-bind` name (`table[sort]=-brew_date`). */
  key: string;
  /** The key of the stored columns: the component's module and the `:pm-bind` name. */
  store?: string;
  /** The sortable columns: the id of each to the client name of its field. */
  sort: Record<string, string>;
  /** The columns hidden until the user shows them (`:pm-visibility="optional"`). */
  optional: string[];
  /** The ids of the columns, in the template's order. */
  columns?: string[];
  /** The rows can be selected (`:pm-selectable`). */
  select?: boolean;
  /** The rows open into their expansion (`<:expansion>`): the open rows are in the URL (`table[open]=b1,b2`). */
  expand?: boolean;
  router?: RouterAdapter | null;
}

/** The selection as the input of a bulk action (`PyroManiac.Bulk.Rpc`): the ids, or the filter of the read (`extra`, in the client names that the server converts). */
export type SelectionInput = { ids: string[] } | { extra: unknown };

export interface TableValue {
  sort: ListValue<string | undefined>;
  columns: ListValue<string[]>;
  selection: ListValue<TableSelection>;
  /** The ids of the rows open into their expansion. */
  open: ListValue<string[]>;
  /** What the template reads: `table.sort`, `table.columns`, `table.selection`, `table.open`. */
  value(): { sort: string | undefined; columns: string[]; selection: TableSelection; open: string[] };
  /** The sort of the read, in client names; only the sortable columns. */
  sortInput(): string | undefined;
  /** The sort of a column, for its entry. */
  col(id: string): { sort?: 'asc' | 'desc'; sortPosition?: number; nils?: 'first' | 'last' };
  /** The hidden columns. */
  hidden(): string[];
  /** The columns in the user's order (`column_move`), every id of the template. */
  order(): string[];
  /** The rows with their `selected`. */
  rows<T extends { id: string }>(rows: T[]): (T & { selected: boolean })[];
  /** More records match than the page shows. */
  moreMatching(): boolean;
  /** The number of matching records, when the read counts them. */
  matchingCount(): number | undefined;
  /** The selection as the input of a bulk action. */
  selectionInput(): SelectionInput;
  /** The handlers of the DataTable's events. */
  on(): {
    sort: (detail: { column: string; multiple: boolean; toggleNil: boolean }) => void;
    columns: (detail: { ids: string[]; hidden: string[] }) => void;
    order: (detail: ColumnMove) => void;
    toggle: (detail: { id: string }) => void;
    toggleAll: () => void;
    allMatching: () => void;
    expand: (detail: { id: string; expanded: boolean }) => void;
  };
  /** The read of the rows (`followRead`). */
  follow(read: Read<{ id: string }>): void;
}

/** A column's move: before or after the target column, or to the end. */
export interface ColumnMove {
  id: string;
  target?: string | null;
  position: 'before' | 'after' | 'last';
}

/**
 * The columns in the user's order: the stored ids that the template still
 * has, in their order, in the places of those columns; the others (a
 * column added since) keep their places in the template's order.
 */
export function orderedColumns(columns: readonly string[], stored: readonly string[]): string[] {
  const known = [...new Set(stored)].filter((id) => columns.includes(id));
  let k = 0;
  return columns.map((id) => (known.includes(id) ? (known[k++] as string) : id));
}

/** The order after a move of one column, by its grip in the header or the column panel. */
export function movedColumnOrder(order: readonly string[], move: ColumnMove): string[] {
  if (!order.includes(move.id) || move.id === move.target) return [...order];
  const rest = order.filter((id) => id !== move.id);
  const at = move.target == null ? -1 : rest.indexOf(move.target);
  const index = move.position === 'last' || at < 0 ? rest.length : move.position === 'after' ? at + 1 : at;
  return [...rest.slice(0, index), move.id, ...rest.slice(index)];
}

/** The sort, the hidden columns, the order of the columns and the selection of a DataTable. */
export function createTableValue(options: TableOptions): TableValue {
  const known = (id: string) => id in options.sort;
  const clean = (sort: string | null | undefined) => encodeSort(parseSort(sort).filter(([id]) => known(id))) ?? undefined;
  const sortKey = `${options.key}[sort]`;

  const sort = createUrlValue<string | undefined>({
    key: sortKey,
    decode: (params) => clean(params.find(([name]) => name === sortKey)?.[1]),
    encode: (v) => (v ? [[sortKey, v]] : []),
    router: options.router,
  });
  const columns = createStoredValue<string[]>(options.store, 'hidden', options.optional);
  const stored = createStoredValue<string[]>(options.store, 'order', []);
  const order = () => orderedColumns(options.columns ?? [], stored.value());
  const selection = createStoredValue<TableSelection>(undefined, 'selection', noSelection());
  // A row with `selected`, read from the selection where the table reads it.
  const selectable = rowView<any>(['selected'], (row) => {
    const s = selection.value();
    return s.all || s.ids.includes(row.id);
  });
  const openKey = `${options.key}[open]`;
  const open = createUrlValue<string[]>({
    key: openKey,
    decode: (params) => (params.find(([name]) => name === openKey)?.[1] ?? '').split(',').filter((id) => id !== ''),
    encode: (ids) => (options.expand && ids.length > 0 ? [[openKey, ids.join(',')]] : []),
    router: options.router,
  });
  // Set once, in the setup of the page (`followRead`), before anything reads it.
  let followed: Read<{ id: string }> | undefined;
  const read = () => followed;

  const count = (s: TableSelection) => (s.all ? (read()?.count ?? s.ids.length) : s.ids.length);
  const withCount = (s: Omit<TableSelection, 'count'>): TableSelection => ({ ...s, count: count({ ...s, count: 0 }) });

  const handlers = {
    sort: (detail: { column: string; multiple: boolean; toggleNil: boolean }) => {
      if (!known(detail.column)) return;
      sort.set(toggleSort(untrack(sort.value) ?? null, detail.column, detail) ?? undefined);
    },
    columns: (detail: { ids: string[]; hidden: string[] }) => columns.set(detail.hidden),
    order: (detail: ColumnMove) => stored.set(movedColumnOrder(untrack(order), detail)),
    toggle: (detail: { id: string }) => {
      const current = untrack(selection.value);
      const ids = current.ids.includes(detail.id) ? current.ids.filter((id) => id !== detail.id) : [...current.ids, detail.id];
      selection.set(withCount({ ids, all: false }));
    },
    toggleAll: () => {
      const current = untrack(selection.value);
      const page = (untrack(read)?.rows ?? []).map((row) => row.id);
      const every = page.length > 0 && page.every((id) => current.all || current.ids.includes(id));
      const ids = every ? current.ids.filter((id) => !page.includes(id)) : [...new Set([...current.ids, ...page])];
      selection.set(withCount({ ids, all: false }));
    },
    allMatching: () => {
      const current = untrack(selection.value);
      selection.set(withCount({ ids: current.ids, all: true }));
    },
    expand: (detail: { id: string; expanded: boolean }) => {
      const ids = untrack(open.value).filter((id) => id !== detail.id);
      open.set(detail.expanded ? [...ids, detail.id] : ids);
    },
  };

  const value = () => {
    const s = selection.value();
    return { sort: sort.value(), columns: columns.value(), selection: { ...s, count: count(s) }, open: open.value() };
  };

  return {
    sort,
    columns,
    selection: { value: () => value().selection, set: selection.set, subscribe: selection.subscribe },
    open,
    value,
    sortInput: () => {
      const parsed = parseSort(sort.value()).filter(([id]) => known(id));
      return encodeSort(parsed.map(([id, order]) => [options.sort[id], order])) ?? undefined;
    },
    col: (id) => {
      const found = sortOf(sort.value() ?? null, id);
      if (!found) return {};
      return { sort: found.direction, sortPosition: found.position, ...(found.nils ? { nils: found.nils } : {}) };
    },
    hidden: columns.value,
    order,
    rows: (rows) => rows.map(selectable),
    moreMatching: () => {
      const r = read();
      return r !== undefined && r.count !== undefined && r.count > r.rows.length;
    },
    matchingCount: () => read()?.count,
    selectionInput: () => {
      const s = untrack(selection.value);
      return s.all ? { extra: untrack(read)?.filter() ?? {} } : { ids: s.ids };
    },
    on: () => handlers,
    follow: (r) => {
      followed = r;
      selections.set(r, () => untrack(selection.value));
    },
  };
}

// The page ------------------------------------------------------------------------

/**
 * A Pagination's value: the page (from 1), its size, and the total of
 * records. A pager of a read with keyset pagination (`keyset`) also has
 * the keyset that its page starts `after` or ends `before`.
 */
export interface Page {
  page: number;
  size: number;
  total: number | undefined;
  keyset?: true;
  after?: string;
  before?: string;
}

export interface PageOptions {
  /** The key in the URL: the `:pm-bind` name (`pager=2`, `pager[size]=50`). */
  key: string;
  /** The size of a page, unless the user chose another. */
  size: number;
  /**
   * The read pages by keyset (it has no offset pagination): the pager turns
   * to the page before or after only (`pager=3&pager[after]=…`), and has no
   * page count.
   */
  keyset?: boolean;
  router?: RouterAdapter | null;
}

/** Where the read's page is in its records: whether there is a page after it, and the keysets of its first and last record. */
export interface PageEnds {
  hasMore: boolean;
  previousPage: string | null | undefined;
  nextPage: string | null | undefined;
}

export interface PageValue extends ListValue<Page> {
  /** The number of pages, once the read counted the records. */
  pageCount(): number | undefined;
  /** Back to the first page. */
  reset(): void;
  /** The total of records (the read's count). */
  setTotal(total: number | undefined): void;
  /** The read's page: whether there is one after it, and its keysets (`followRead`). */
  setEnds(ends: PageEnds): void;
  /** Pagination's `has_previous`. */
  hasPrevious(): boolean;
  /** Pagination's `has_next`. */
  hasNext(): boolean;
  /**
   * Pagination's `page_href`: the URL of the page with `{page}` for the
   * number, the other values of the URL kept (`/batches?f[stage]=planned&pager={page}`).
   * A click on such a link goes through the app's router.
   */
  href(): string;
  /** The handlers of the Pagination's events. */
  on(): {
    page: (detail: { page: number }) => void;
    previous: () => void;
    next: () => void;
    size: (detail: { size: number }) => void;
  };
}

const positive = (text: string | undefined) => {
  if (!text || !/^\d+$/.test(text)) return undefined;
  const n = Number(text);
  return n > 0 ? n : undefined;
};

/** The page of a Pagination. */
export function createPageValue(options: PageOptions): PageValue {
  const sizeKey = `${options.key}[size]`;
  const afterKey = `${options.key}[after]`;
  const beforeKey = `${options.key}[before]`;
  const keyset = options.keyset === true;
  type Position = { page: number; size: number; after?: string; before?: string };
  const position = createUrlValue<Position>({
    key: options.key,
    decode: (params) => {
      const get = (key: string) => params.find(([name]) => name === key)?.[1];
      const size = positive(get(sizeKey)) ?? options.size;
      const page = positive(get(options.key)) ?? 1;
      if (!keyset) return { page, size };
      const after = get(afterKey) || undefined;
      const before = after ? undefined : get(beforeKey) || undefined;
      // A page past the first is reached by its keyset only.
      return page > 1 && (after || before) ? { page, size, ...(after ? { after } : { before }) } : { page: 1, size };
    },
    encode: (v) => [
      ...(v.page > 1 ? ([[options.key, String(v.page)]] as [string, string][]) : []),
      ...(v.size !== options.size ? ([[sizeKey, String(v.size)]] as [string, string][]) : []),
      ...(v.page > 1 && v.after ? ([[afterKey, v.after]] as [string, string][]) : []),
      ...(v.page > 1 && v.before ? ([[beforeKey, v.before]] as [string, string][]) : []),
    ],
    router: options.router,
  });
  const [total, setTotal] = createSignal<number | undefined>(undefined);
  const [ends, setEnds] = createSignal<PageEnds>({ hasMore: false, previousPage: null, nextPage: null });
  const router = routerOf(options.router);

  // `{page}` stays as it is: URLSearchParams would encode its braces.
  const href = () => {
    const location = router ? router.location() : { pathname: '', search: '' };
    const params = new URLSearchParams(location.search);
    params.delete(options.key);
    const size = position.value().size;
    params.delete(sizeKey);
    if (size !== options.size) params.set(sizeKey, String(size));
    const rest = params.toString();
    return `${location.pathname}?${rest ? `${rest}&` : ''}${encodeURIComponent(options.key)}={page}`;
  };

  if (router && typeof document !== 'undefined' && !keyset) followPageLinks(router, options.key);

  const value = (): Page => {
    const { page, size, after, before } = position.value();
    if (!keyset) return { page, size, total: total() };
    return { page, size, total: total(), keyset: true, ...(after ? { after } : {}), ...(before ? { before } : {}) };
  };
  // A keyset read turns to the page before or after only.
  const pageCount = () => {
    const t = total();
    return keyset || t === undefined ? undefined : Math.max(1, Math.ceil(t / position.value().size));
  };
  const go = (page: number) => {
    const current = untrack(position.value);
    const count = untrack(pageCount);
    const next = Math.max(1, count === undefined ? page : Math.min(page, count));
    if (next !== current.page) position.set({ page: next, size: current.size });
  };
  const turn = (by: 1 | -1) => {
    const current = untrack(position.value);
    if (!keyset) return go(current.page + by);
    const { previousPage, nextPage } = untrack(ends);
    if (by === -1) {
      if (current.page <= 1) return;
      if (current.page === 2 || !previousPage) return position.set({ page: 1, size: current.size });
      return position.set({ page: current.page - 1, size: current.size, before: previousPage });
    }
    if (nextPage && untrack(hasNext)) position.set({ page: current.page + 1, size: current.size, after: nextPage });
  };
  const hasPrevious = () => position.value().page > 1;
  // A page read `before` a keyset has pages after it; `hasMore` is about the pages before it.
  const hasNext = () => {
    const count = pageCount();
    if (count !== undefined) return position.value().page < count;
    return position.value().before !== undefined || ends().hasMore;
  };

  const handlers = {
    page: (detail: { page: number }) => {
      const current = untrack(position.value).page;
      if (!keyset) return go(detail.page);
      if (detail.page === current + 1) turn(1);
      else if (detail.page === current - 1) turn(-1);
      else if (detail.page === 1) go(1);
    },
    previous: () => turn(-1),
    next: () => turn(1),
    size: (detail: { size: number }) => position.set({ page: 1, size: detail.size }),
  };

  return {
    value,
    set: (v) => position.set({ page: v.page, size: v.size, ...(v.after ? { after: v.after } : {}), ...(v.before ? { before: v.before } : {}) }),
    subscribe: position.subscribe,
    pageCount,
    reset: () => {
      const current = untrack(position.value);
      if (current.page !== 1) position.put({ page: 1, size: current.size });
    },
    setTotal: (t) => {
      setTotal(t);
    },
    setEnds: (e) => {
      setEnds(e);
    },
    hasPrevious,
    hasNext,
    href,
    on: () => handlers,
  };
}

/**
 * Sends a plain click on a link to a page of the pager `key` (the same
 * path, with `key` in its query) through the app's router, while the
 * owner lives: a client navigation, not a page load. Without JavaScript
 * the link loads the page.
 */
function followPageLinks(router: RouterAdapter, key: string): void {
  const listener = (event: MouseEvent) => {
    if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    const link = event.target instanceof Element ? event.target.closest('a[href]') : null;
    if (!(link instanceof HTMLAnchorElement) || (link.target && link.target !== '_self') || link.hasAttribute('download')) return;
    const url = new URL(link.href, window.location.href);
    if (url.origin !== window.location.origin || !url.searchParams.has(key)) return;
    if (url.pathname !== untrack(() => router.location().pathname)) return;
    event.preventDefault();
    router.navigate(`${url.pathname}${url.search}`);
  };
  document.addEventListener('click', listener, true);
  onCleanup(() => document.removeEventListener('click', listener, true));
}

// A choice in the URL (`:pm-bind`) -----------------------------------------------------

export interface ChoiceOptions {
  /** The key in the URL: the `:pm-bind` name (`tab=quality`). */
  key: string;
  /** The value when the URL has none (the first tab); it is left out of the URL. */
  initial: string;
  /** The values in order (the tabs): the next and the previous one are the commands Next view and Previous view. */
  values?: string[];
  router?: RouterAdapter | null;
}

export interface ChoiceValue extends ListValue<string> {
  /** The handler of the component's event: the new value is the detail's `field` (Tabs' `select` has `id`). */
  from(field: string): (detail: Record<string, unknown> | undefined) => void;
  /**
   * The built-in command on the control of `value` (a tab): Next view
   * (`V`) on the one after the chosen value, Previous view (`Shift+V`) on
   * the one before it, around the ends; none on the others.
   */
  shortcut(value: string): ShortcutAttributes;
}

/** A controlled value of a component kept in the URL (`<Tabs :pm-bind="tab">`): the open tab, a view. */
export function createChoiceValue(options: ChoiceOptions): ChoiceValue {
  const value = createUrlValue<string>({
    key: options.key,
    decode: (params) => params.find(([name]) => name === options.key)?.[1] || options.initial,
    encode: (v) => (v === options.initial ? [] : [[options.key, v]]),
    router: options.router,
  });
  const messages = useMessages();
  const values = options.values ?? [];

  return {
    value: value.value,
    set: value.set,
    subscribe: value.subscribe,
    from: (field) => (detail) => {
      const next = detail?.[field];
      if (typeof next === 'string' && next !== untrack(value.value)) value.set(next);
    },
    shortcut: (of) => {
      const at = values.indexOf(value.value());
      const n = values.length;
      if (at < 0 || n < 2) return {};
      if (values[(at + 1) % n] === of) return commandAttributes(COMMANDS.viewNext, messages.m);
      if (values[(at - 1 + n) % n] === of) return commandAttributes(COMMANDS.viewPrevious, messages.m);
      return {};
    },
  };
}

// The reads -----------------------------------------------------------------------

export interface FollowOptions {
  /** The pager whose page the read reads: the read fills its total. */
  page?: PageValue;
  /** The values that the read takes (a filter, a sort): a change sends the pager back to page 1, and clears the selection. */
  resets?: ListValue<unknown>[];
  /** The table whose rows the read fills and selects. */
  selection?: TableValue;
}

/** Links a read to its list values (the lowering of `page {pager}`, `where {f}`, `sort {table.sort}`, `:pm-selectable`). */
export function followRead<T extends { id: string }>(read: Read<T>, options: FollowOptions): void {
  const { page, resets = [], selection } = options;
  if (page) setListPager(read, page);
  if (page) {
    createEffect(
      () => read.count,
      (count) => {
        page.setTotal(count);
      },
    );
    createEffect(
      () => ({ hasMore: read.hasMore, previousPage: read.previousPage, nextPage: read.nextPage }),
      (ends) => {
        page.setEnds(ends);
      },
    );
  }
  if (selection) selection.follow(read as unknown as Read<{ id: string }>);
  for (const value of resets) {
    value.subscribe(() => {
      page?.reset();
      if (selection && untrack(selection.selection.value).ids.length + (untrack(selection.selection.value).all ? 1 : 0) > 0) {
        selection.selection.set(noSelection());
      }
    });
  }
}
