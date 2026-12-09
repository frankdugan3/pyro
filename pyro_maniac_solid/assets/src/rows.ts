// Rows with fields added for a component (`selected`, `editing`, `group`)
// that stay the records they show. The reads' records are stores,
// reconciled by id (`read.ts`): a record that changes keeps its identity,
// and a component renders a slot's content once for it, untracked, so the
// content reads its fields where it shows them. A copy (`{ ...row,
// selected }`) would break that: the content would keep the copy it was
// made with. A view instead is one object for each record, whose added
// fields are read when they are read (tracked where they are), and whose
// other fields are the record's.

/**
 * The view of a row with the fields `keys` added: `value(row, key)` gives
 * an added field, read each time it is read. The same row gives the same
 * view, so a keyed list keeps its items.
 */
export function rowView<T extends object>(keys: readonly string[], value: (row: T, key: string) => unknown): (row: T) => T {
  const views = new WeakMap<T, T>();
  const added = (key: string | symbol): key is string => typeof key === 'string' && keys.includes(key);
  return (row) => {
    let view = views.get(row);
    if (!view) {
      view = new Proxy({} as T, {
        get: (_, key) => (added(key) ? value(row, key) : Reflect.get(row, key)),
        has: (_, key) => added(key) || Reflect.has(row, key),
        ownKeys: () => [...new Set([...Reflect.ownKeys(row), ...keys])],
        getOwnPropertyDescriptor: (_, key) =>
          added(key) || Reflect.has(row, key)
            ? { value: added(key) ? value(row, key) : Reflect.get(row, key), enumerable: true, configurable: true, writable: false }
            : undefined,
        set: () => false,
      });
      views.set(row, view);
    }
    return view;
  };
}
