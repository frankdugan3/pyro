// A nil of the server is `undefined` in the templates. AshTypescript sends a
// nil field as `null`, but Pyro's Solid code tests a nil as `undefined`
// (`x == nil` is `x === undefined`) and the row types of `createRead<T>`
// say `notes?: string`. The records that the runtime hands to a template
// (the RPC's reads, gets and runs) go through `withoutNulls`.

/** Whether a value is a plain object (a record), not a class instance (a Date, a File). */
function plain(value: object): boolean {
  const proto = Object.getPrototypeOf(value);
  return proto === Object.prototype || proto === null;
}

/**
 * The value with every `null` turned into `undefined`, deeply through the
 * arrays and the plain objects. A value without `null` is returned as it
 * is (the same object), so a record that had none keeps its identity.
 */
export function withoutNulls<T>(value: T): T {
  if (value === null) return undefined as T;
  if (typeof value !== 'object') return value;

  if (Array.isArray(value)) {
    let out: unknown[] | null = null;
    value.forEach((item, i) => {
      const next = withoutNulls(item);
      if (next !== item) {
        out ??= value.slice();
        out[i] = next;
      }
    });
    return (out ?? value) as T;
  }

  if (!plain(value)) return value;

  let out: Record<string, unknown> | null = null;
  for (const [key, item] of Object.entries(value as Record<string, unknown>)) {
    const next = withoutNulls(item);
    if (next !== item) {
      out ??= { ...(value as Record<string, unknown>) };
      out[key] = next;
    }
  }
  return (out ?? value) as T;
}
