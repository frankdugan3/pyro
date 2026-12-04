// Records of the RPC reads (client field names).

import type { Selection } from './types';

export type Row = Record<string, any>;

/** The value at a client path of a record: `["recipe", "name"]`. A path through a list gives the list of values. */
export function getPath(record: Row | null | undefined, path: string[]): any {
  let value: any = record;
  for (let i = 0; i < path.length; i++) {
    if (value === null || value === undefined) return null;
    if (Array.isArray(value)) {
      const rest = path.slice(i);
      return value.map((item) => getPath(item, rest));
    }
    value = value[path[i]];
  }
  return value === undefined ? null : value;
}

/** The primary key of a record, as a string (a composite key is joined with `,`). */
export function recordId(record: Row, primaryKey: string[] = ['id']): string {
  return primaryKey.map((key) => String(record[key] ?? '')).join(',');
}

/** A selection with more paths (client names): `["recipe", "name"]` adds `{recipe: ["name"]}`. */
export function addToSelection(selection: Selection, paths: string[][]): Selection {
  const out: Selection = [...selection];
  for (const path of paths) {
    if (path.length === 0) continue;
    if (path.length === 1) {
      if (!out.includes(path[0])) out.push(path[0]);
      continue;
    }
    const [head, ...rest] = path;
    const index = out.findIndex((item) => typeof item === 'object' && head in item);
    if (index >= 0) {
      const nested = out[index] as Record<string, Selection>;
      out[index] = { [head]: addToSelection(nested[head], [rest]) };
    } else {
      out.push({ [head]: addToSelection([], [rest]) });
    }
  }
  return out;
}
