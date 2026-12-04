// The state of a list, in the encoding of PyroManiac.ListState, and the sort
// input strings (PyroManiac.Helpers.toggle_sort_param/3). The server applies
// the state (the companion `/state`); the client only encodes it, so a URL,
// a preset, and a stored filter mean the same list in every renderer.

export type Filter = Record<string, unknown>;

export interface ListState {
  filter: Filter | null;
  sort: string | null;
  search: string | null;
  inputs: Record<string, unknown>;
  page: number | null;
  after: string | null;
  before: string | null;
  limit: number | null;
}

export const emptyState = (): ListState => ({
  filter: null,
  sort: null,
  search: null,
  inputs: {},
  page: null,
  after: null,
  before: null,
  limit: null,
});

/** The URL params of a state (`f`, `s`, `q`, `qi`, `p`, `af`, `bf`, `ps`); the empty values are left out. */
export function encode(state: ListState): Record<string, string> {
  const params: Record<string, string> = {};
  const put = (key: string, value: string | null | undefined) => {
    if (value !== null && value !== undefined && value !== '') params[key] = value;
  };
  put('f', state.filter && Object.keys(state.filter).length > 0 ? JSON.stringify(state.filter) : null);
  put('s', state.sort);
  put('q', state.search);
  put('qi', Object.keys(state.inputs).length > 0 ? JSON.stringify(state.inputs) : null);
  put('p', state.page ? String(state.page) : null);
  put('af', state.after);
  put('bf', state.before);
  put('ps', state.limit ? String(state.limit) : null);
  return params;
}

const json = (value: string | undefined): any => {
  if (!value) return null;
  try {
    const parsed = JSON.parse(value);
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : null;
  } catch {
    return null;
  }
};

const positive = (value: string | undefined): number | null => {
  if (!value || !/^\d+$/.test(value)) return null;
  const n = Number(value);
  return n > 0 ? n : null;
};

const text = (value: string | undefined): string | null => (value && value !== '' ? value : null);

/** The state of URL params; a value that does not read is its default. */
export function decode(params: Record<string, string | undefined>): ListState {
  return {
    filter: json(params.f),
    sort: text(params.s),
    search: text(params.q),
    inputs: json(params.qi) ?? {},
    page: positive(params.p),
    after: text(params.af),
    before: text(params.bf),
    limit: positive(params.ps),
  };
}

const resets = ['filter', 'sort', 'search', 'inputs', 'limit'] as const;
type ResetKey = (typeof resets)[number];

/**
 * Sets a value of the state. A new filter, sort, search, inputs, or page
 * size goes back to the first page. A new page, after, or before clears the
 * two others.
 */
export function put<K extends keyof ListState>(state: ListState, key: K, value: ListState[K]): ListState {
  if ((resets as readonly string[]).includes(key)) {
    let next: any = value;
    if (key === 'filter' && value && Object.keys(value as object).length === 0) next = null;
    if (key === 'inputs' && !value) next = {};
    if (key === 'sort' && value === '') next = null;
    return { ...state, [key as ResetKey]: next, page: null, after: null, before: null };
  }
  return { ...state, page: null, after: null, before: null, [key]: value };
}

// The URL: the params of each list under its key ------------------------------

/** The params of the list with `key` (`v`, or `v[<path>:<id>]`) from a query string. */
export function readParams(search: string, key: string): Record<string, string> {
  const params = new URLSearchParams(search);
  const out: Record<string, string> = {};
  const prefix = `${key}[`;
  params.forEach((value, name) => {
    if (name.startsWith(prefix) && name.endsWith(']')) {
      const sub = name.slice(prefix.length, -1);
      if (!sub.includes('[')) out[sub] = value;
    }
  });
  return out;
}

/** The query string with the params of the list with `key` replaced. */
export function writeParams(search: string, key: string, values: Record<string, string>): string {
  const params = new URLSearchParams(search);
  const prefix = `${key}[`;
  for (const name of Array.from(params.keys())) {
    if (name.startsWith(prefix) && !name.slice(prefix.length, -1).includes('[')) params.delete(name);
  }
  for (const [sub, value] of Object.entries(values)) params.set(`${key}[${sub}]`, value);
  const out = params.toString();
  return out ? `?${out}` : '';
}

/** Sets or removes plain params (`card`, `edit`, `tab`, a view). */
export function setParams(search: string, values: Record<string, string | null | undefined>): string {
  const params = new URLSearchParams(search);
  for (const [name, value] of Object.entries(values)) {
    if (value === null || value === undefined || value === '') params.delete(name);
    else params.set(name, value);
  }
  const out = params.toString();
  return out ? `?${out}` : '';
}

// Sorts -------------------------------------------------------------------------

export type Order = 'asc' | 'desc' | 'asc_nils_first' | 'desc_nils_last' | 'asc_nils_last' | 'desc_nils_first';

export function parseSort(sort: string | null | undefined): [string, Order][] {
  if (!sort) return [];
  return sort
    .split(',')
    .map((part) => part.trim())
    .filter((part) => part !== '')
    .map((part): [string, Order] => {
      if (part.startsWith('--')) return [part.slice(2), 'desc_nils_last'];
      if (part.startsWith('-')) return [part.slice(1), 'desc'];
      if (part.startsWith('++')) return [part.slice(2), 'asc_nils_first'];
      if (part.startsWith('+')) return [part.slice(1), 'asc'];
      return [part, 'asc'];
    });
}

export function encodeSort(sort: [string, Order][]): string | null {
  if (sort.length === 0) return null;
  const prefix: Record<Order, string> = {
    asc: '',
    asc_nils_last: '',
    asc_nils_first: '++',
    desc: '-',
    desc_nils_first: '-',
    desc_nils_last: '--',
  };
  return sort.map(([field, order]) => prefix[order] + field).join(',');
}

const cyclePlain: Record<Order, Order | null> = {
  asc: 'desc',
  asc_nils_first: 'desc_nils_first',
  asc_nils_last: 'desc_nils_last',
  desc: null,
  desc_nils_first: null,
  desc_nils_last: null,
};

const flip: Record<Order, Order> = {
  asc: 'desc',
  asc_nils_first: 'desc_nils_first',
  asc_nils_last: 'desc_nils_last',
  desc: 'asc',
  desc_nils_first: 'asc_nils_first',
  desc_nils_last: 'asc_nils_last',
};

const cycleNils: Record<Order, Order> = {
  asc: 'asc_nils_first',
  asc_nils_first: 'asc',
  asc_nils_last: 'asc_nils_first',
  desc: 'desc_nils_last',
  desc_nils_first: 'desc_nils_last',
  desc_nils_last: 'desc',
};

/**
 * The sort after a click on the header of `field`: alone (ascending,
 * descending, off), `multiple` (Shift: append, or flip in place), or
 * `toggleNil` (Ctrl/Cmd: where the nils go, in place).
 */
export function toggleSort(
  current: string | null,
  field: string,
  opts: { multiple?: boolean; toggleNil?: boolean } = {},
): string | null {
  const parsed = parseSort(current);
  const index = parsed.findIndex(([name]) => name === field);
  let next: [string, Order][];

  if (opts.toggleNil) {
    next = index < 0 ? [...parsed, [field, 'asc_nils_first']] : parsed.map((s, i) => (i === index ? [s[0], cycleNils[s[1]]] : s));
  } else if (opts.multiple) {
    next = index < 0 ? [...parsed, [field, 'asc']] : parsed.map((s, i) => (i === index ? [s[0], flip[s[1]]] : s));
  } else if (parsed.length === 1 && index === 0) {
    const order = cyclePlain[parsed[0][1]];
    next = order ? [[field, order]] : [];
  } else if (index >= 0) {
    next = [parsed[index]];
  } else {
    next = [[field, 'asc']];
  }

  return encodeSort(next);
}

/** The direction and the position of a field in a sort, for a header. */
export function sortOf(sort: string | null, field: string) {
  const parsed = parseSort(sort);
  const index = parsed.findIndex(([name]) => name === field);
  if (index < 0) return null;
  const order = parsed[index][1];
  return {
    direction: order.startsWith('asc') ? ('asc' as const) : ('desc' as const),
    position: index + 1,
    nils: order.endsWith('nils_first') ? ('first' as const) : order.endsWith('nils_last') ? ('last' as const) : undefined,
  };
}

// Filters -----------------------------------------------------------------------

/** The predicates of the top-level conjunction of a filter. */
export function conjuncts(filter: Filter | null): Filter[] {
  if (!filter || Object.keys(filter).length === 0) return [];
  const keys = Object.keys(filter);
  if (keys.length === 1 && keys[0] === 'and' && Array.isArray(filter.and)) return filter.and as Filter[];
  return keys.map((key) => ({ [key]: filter[key] }));
}

/** A filter of predicates, joined with `and`. */
export function conjoin(predicates: Filter[]): Filter | null {
  const kept = predicates.filter((p) => p && Object.keys(p).length > 0);
  if (kept.length === 0) return null;
  if (kept.length === 1) return kept[0];
  return { and: kept };
}

/** A predicate of a field path and an operator, in the map form (`{recipe: {style: {eq: "ipa"}}}`). */
export function predicate(path: string[], operator: string, value: unknown, negated = false): Filter {
  let node: Filter = { [operator]: value };
  for (let i = path.length - 1; i >= 0; i--) node = { [path[i]]: node };
  return negated ? { not: node } : node;
}

/** The path, the operator, the value, and `not` of a simple predicate, or null. */
export function readPredicate(filter: Filter): { path: string[]; operator: string; value: unknown; negated: boolean } | null {
  let negated = false;
  let node: any = filter;
  if (Object.keys(node).length === 1 && 'not' in node) {
    negated = true;
    node = Array.isArray(node.not) ? (node.not.length === 1 ? node.not[0] : null) : node.not;
    if (!node) return null;
  }
  const path: string[] = [];
  while (node && typeof node === 'object' && !Array.isArray(node)) {
    const keys = Object.keys(node);
    if (keys.length !== 1 || ['and', 'or', 'not'].includes(keys[0])) return null;
    const key = keys[0];
    const value = node[key];
    if (value && typeof value === 'object' && !Array.isArray(value) && Object.keys(value).length === 1 && isOperator(Object.keys(value)[0]) && !isNested(value)) {
      path.push(key);
      const operator = Object.keys(value)[0];
      return { path, operator, value: value[operator], negated };
    }
    path.push(key);
    node = value;
  }
  return null;
}

const operatorNames = new Set([
  'eq',
  'not_eq',
  'in',
  'less_than',
  'greater_than',
  'less_than_or_equal',
  'greater_than_or_equal',
  'is_nil',
  'contains',
  'has',
  'string_starts_with',
  'string_ends_with',
  'ilike',
  'like',
]);

const isOperator = (key: string) => operatorNames.has(key);
const isNested = (value: Record<string, unknown>) => {
  const inner = Object.values(value)[0];
  return inner && typeof inner === 'object' && !Array.isArray(inner);
};

/** A new state with a filter (the page resets). */
export const withFilter = (state: ListState, filter: ListState['filter']) => put(state, 'filter', filter);
