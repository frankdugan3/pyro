// The sort of a SortMenu with `:pm-bind` (PyroManiac.Template.Ash.Lists): the
// sort fields in order, each with a direction, kept in the URL under the
// `:pm-bind` name (`?s=-brew_date,batch_number`), the sort input of the reads
// that take it (`sort {s}`).
//
//   const s = createSortValue({ key: "s", fields: [{ key: "brew_date", client: "brewDate", label: "Brew date" }] });
//   <SortMenu value={s.items()} fields={s.fields()} onChange={s.on().change} />

import { createUrlValue, type ListValue } from './list';
import type { RouterAdapter } from './context';
import { encodeSort, parseSort, type Order } from './state';
import type { SortItem } from './components';

/** A field that the menu sorts by: its Ash name (`key`), its client name, and its label. */
export interface SortField {
  key: string;
  client: string;
  label: string;
}

export interface SortOptions {
  /** The key in the URL: the `:pm-bind` name (`s=-brew_date`). */
  key: string;
  /** The fields that the reads may sort by (their `expose`), in order. */
  fields: SortField[];
  router?: RouterAdapter | null;
}

export interface SortValue extends ListValue<string | undefined> {
  /** SortMenu's `value`: the sort fields in order. */
  items(): SortItem[];
  /** SortMenu's `fields`: the fields with their labels. */
  fields(): { key: string; label: string }[];
  /** The sort of the reads, in client names; only the known fields. */
  sortInput(): string | undefined;
  /** The handlers of SortMenu's events. */
  on(): { change: (detail: { value: SortItem[] }) => void };
}

/**
 * The order of a menu item: its direction, and where its empty values go
 * (`nils`). The empty values go last ascending and first descending unless
 * the item says otherwise, so `asc` with `last` is `asc`.
 */
export function itemOrder(item: SortItem): Order {
  if (item.direction === 'asc') return item.nils === 'first' ? 'asc_nils_first' : 'asc';
  return item.nils === 'last' ? 'desc_nils_last' : 'desc';
}

/** The sort text of menu items (`-brew_date,++batch_number`), or `undefined` for none. */
export function sortText(items: SortItem[]): string | undefined {
  return encodeSort(items.map((i) => [i.key, itemOrder(i)])) ?? undefined;
}

/** The menu items of a sort text; a field nobody knows is left out. */
export function sortItems(text: string | undefined, known: (key: string) => boolean): SortItem[] {
  const seen = new Set<string>();
  const items: SortItem[] = [];
  for (const [key, order] of parseSort(text)) {
    if (!known(key) || seen.has(key)) continue;
    seen.add(key);
    const direction = order.startsWith('desc') ? 'desc' : 'asc';
    if (order === 'asc_nils_first') items.push({ key, direction, nils: 'first' });
    else if (order === 'desc_nils_last') items.push({ key, direction, nils: 'last' });
    else items.push({ key, direction });
  }
  return items;
}

/** The sort of a SortMenu. */
export function createSortValue(options: SortOptions): SortValue {
  const clients = new Map(options.fields.map((f) => [f.key, f.client]));
  const known = (key: string) => clients.has(key);
  const clean = (text: string | undefined) => sortText(sortItems(text, known));

  const value = createUrlValue<string | undefined>({
    key: options.key,
    decode: (params) => clean(params.find(([name]) => name === options.key)?.[1]),
    encode: (v) => (v ? [[options.key, v]] : []),
    router: options.router,
  });

  const items = () => sortItems(value.value(), known);
  const fields = options.fields.map(({ key, label }) => ({ key, label }));
  const handlers = { change: (detail: { value: SortItem[] }) => value.set(clean(sortText(detail.value))) };

  return {
    value: value.value,
    set: (v) => value.set(clean(v)),
    subscribe: value.subscribe,
    items,
    fields: () => fields,
    sortInput: () =>
      encodeSort(items().map((i) => [clients.get(i.key) as string, itemOrder(i)])) ?? undefined,
    on: () => handlers,
  };
}
