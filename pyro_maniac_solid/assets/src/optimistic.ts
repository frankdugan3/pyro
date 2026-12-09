// Every interaction is optimistic: an action's expected change of a record
// shows at once in every read of its resource that holds the record, stays
// while the action runs, and gives way to the server's answer, or goes,
// with the error, when the action fails.
//
//   const answer = await changeRecord({
//     resource: "MyApp.Batch", id: b.id, patch: { brewDate: "2026-12-05" },
//     send: (record) => calls.run("scheduleBatch", { identity: b.id, input: {...}, fields: ["id", "brewDate"] }),
//   });
//
// - A change is a layer over the rows of the reads (`withChanges`), not a
//   write: a read that loads again meanwhile keeps showing it.
// - The actions on one record run one after the other (`runOn`): each sends
//   the version of the record that the one before left.
// - Each record that a read shows has a stamp: the moment it was asked for
//   (the read, the read of a realtime change) or, for an action's answer,
//   the moment the answer came. A record older than the one shown is
//   dropped (`createStamps`): a realtime change asked for after an answer
//   wins over it, and an answer wins over a read that was asked for while
//   the action ran (which may not have its change). The reads read again
//   after each answer, which settles the rest.

import { createSignal, getOwner, onCleanup, untrack } from 'solid-js';
import type { RpcError, RpcResult } from './rpc';

type Fields = Record<string, unknown>;

interface Pending {
  serial: number;
  resource: string;
  id: string;
  patch: Fields;
  remove: boolean;
}

const [pending, setPending] = createSignal<Pending[]>([]);
let serials = 0;

const idOf = (row: unknown): string | undefined => {
  const id = (row as { id?: unknown } | null | undefined)?.id;
  return id === undefined || id === null ? undefined : String(id);
};

const keyOf = (resource: string, id: string): string => `${resource}#${id}`;

/**
 * The rows with the pending changes of `resource`: a changed row has the
 * change's fields (in the order of the changes), a removed row is left out.
 * The same list when no change touches it.
 */
export function withChanges<T>(resource: string | undefined, rows: T[]): T[] {
  if (!resource) return rows;
  const mine = pending().filter((p) => p.resource === resource);
  if (mine.length === 0) return rows;
  let touched = false;
  const out: T[] = [];
  for (const row of rows) {
    const id = idOf(row);
    const changes = id === undefined ? [] : mine.filter((p) => p.id === id);
    if (changes.length === 0) {
      out.push(row);
      continue;
    }
    touched = true;
    if (changes.some((c) => c.remove)) continue;
    out.push(Object.assign({}, row, ...changes.map((c) => c.patch)) as T);
  }
  return touched ? out : rows;
}

/** Whether an action on the record runs now (its row is busy). */
export function isChanging(resource: string, id: string | null | undefined): boolean {
  if (id === null || id === undefined) return false;
  return pending().some((p) => p.resource === resource && p.id === String(id));
}

// Stamps ------------------------------------------------------------------------------

let clock = 0;

/** A new stamp: the moment a read or an action is asked for. */
export function stamp(): number {
  clock += 1;
  return clock;
}

/**
 * The stamps of the records of a read: whether a record asked for at `at`
 * is newer than the one that the read shows (`newer`; then it is the one
 * shown), and the stamp of the read's last full read (`loaded`), which
 * every older record gives way to.
 */
export function createStamps() {
  const seen = new Map<string, number>();
  let floor = 0;
  return {
    newer(id: string, at: number): boolean {
      if (at < floor || (seen.get(id) ?? 0) > at) return false;
      seen.set(id, at);
      return true;
    },
    /** The stamp of the record that the read shows. */
    of(id: string): number {
      return seen.get(id) ?? floor;
    },
    loaded(at: number): void {
      if (at <= floor) return;
      floor = at;
      for (const [id, when] of seen) if (when < at) seen.delete(id);
    },
  };
}

// The reads that hold records -----------------------------------------------------------

/** A read on the screen, for the answers of the actions on its resource. */
export interface Holder {
  /** Takes the fields of a record that an action answered with (`null`: the record is gone), asked for at `at`. */
  patch(id: string, fields: Fields | null, at: number): void;
  /** The record with the id as the read holds it (without the pending changes), and its stamp. */
  find(id: string): { record: Fields; at: number } | undefined;
}

const holders = new Map<string, Set<Holder>>();

/** Gives `holder` the answers of the actions on `resource` while the owner lives. */
export function holdRecords(resource: string, holder: Holder): void {
  const set = holders.get(resource) ?? new Set();
  holders.set(resource, set);
  set.add(holder);
  if (getOwner()) onCleanup(() => set.delete(holder));
}

/** The newest record with the id that a read on the screen holds, without the pending changes. */
export function heldRecord(resource: string, id: string): Fields | undefined {
  let newest: { record: Fields; at: number } | undefined;
  for (const holder of holders.get(resource) ?? []) {
    const found = holder.find(id);
    if (found && (!newest || found.at > newest.at)) newest = found;
  }
  return newest?.record;
}

/**
 * The fields of a record that the server gave (an action's answer, the
 * record read again) to every read that holds it; a read that shows a
 * newer record keeps it. `null`: the record is gone.
 */
export function applyRecord(resource: string, id: string, fields: Fields | null, at: number): void {
  for (const holder of holders.get(resource) ?? []) holder.patch(id, fields, at);
}

// One record, one action at a time ------------------------------------------------------

const queues = new Map<string, Promise<unknown>>();

/** Runs `task` after the actions on the record that run or wait. */
export function runOn<T>(resource: string, id: string, task: () => Promise<T>): Promise<T> {
  const key = keyOf(resource, id);
  const before = queues.get(key) ?? Promise.resolve();
  const next = before.then(task, task);
  const tail: Promise<unknown> = next.catch(() => undefined);
  queues.set(key, tail);
  void tail.then(() => {
    if (queues.get(key) === tail) queues.delete(key);
  });
  return next;
}

// The change --------------------------------------------------------------------------

export interface ChangeOptions<T> {
  resource: string;
  /** The record. */
  id: string;
  /** The fields that the action is expected to set (client names); none: nothing shows before the answer. */
  patch?: Fields | null;
  /** The action removes the record (a destroy). */
  remove?: boolean;
  /**
   * Runs the action, when the actions before it on the record answered:
   * `record` is the record as the reads hold it then (its version).
   */
  send: (record: Fields | undefined) => Promise<RpcResult<T>>;
}

const failure = (error: unknown): RpcResult<never> => ({
  success: false,
  errors: [{ type: 'network', message: error instanceof Error ? error.message : String(error), fields: [], path: [] }],
});

/**
 * Runs an action on a record optimistically: `patch` (or `remove`) shows at
 * once in every read of `resource` that holds the record, until the action
 * answers. An answer of a record (its fields) goes to those reads, unless a
 * newer record is on the screen; a failure leaves the record as it was.
 * Returns the action's result; the caller shows its error.
 */
export async function changeRecord<T>(options: ChangeOptions<T>): Promise<RpcResult<T>> {
  const { resource, id } = options;
  const serial = ++serials;
  const patch = options.patch ?? {};
  const shows = Boolean(options.remove) || Object.keys(patch).length > 0;
  if (shows) setPending((list) => [...list, { serial, resource, id, patch, remove: Boolean(options.remove) }]);
  try {
    // The answer's stamp is its arrival: a read asked for while the action
    // ran may not have its change; a read asked for after it does. The reads
    // take it before the next action on the record runs (its version).
    const result = await runOn(resource, id, async () => {
      let answer: RpcResult<T>;
      try {
        answer = await options.send(untrack(() => heldRecord(resource, id)));
      } catch (error) {
        answer = failure(error) as RpcResult<T>;
      }
      const at = stamp();
      if (answer.success) {
        if (options.remove) applyRecord(resource, id, null, at);
        else if (answer.data !== null && typeof answer.data === 'object' && !Array.isArray(answer.data)) {
          applyRecord(resource, id, answer.data as Fields, at);
        }
      }
      return answer;
    });
    return result;
  } finally {
    if (shows) setPending((list) => list.filter((p) => p.serial !== serial));
  }
}

/**
 * The fields that an update is expected to set: the input that maps to
 * fields (`inputs`: the input's client name to the field's), and the fixed
 * values of the action (`values`). See `Prediction`.
 */
export function predict(prediction: Prediction | null | undefined, input: Fields | undefined): Fields {
  if (!prediction) return {};
  const out: Fields = {};
  for (const [name, field] of Object.entries(prediction.inputs ?? {})) {
    if (input && name in input) out[field] = input[name] === null ? undefined : input[name];
  }
  // A change of the action runs after its inputs: its value wins.
  return { ...out, ...prediction.values };
}

/**
 * What an update sets, as the lowering knows it from the action (Ash's
 * introspection): the inputs that are fields (an accepted attribute, an
 * argument with an attribute's name, or an input that the template binds
 * to a field, such as the end of a Calendar's moved event), by client
 * name, and the attributes that the action
 * sets to a fixed value (`change set_attribute(:stage, :brewing)`). The
 * labels of the fields name them in a conflict.
 */
export interface Prediction {
  inputs?: Record<string, string>;
  values?: Fields;
  labels?: Record<string, string>;
}

// Conflicts ---------------------------------------------------------------------------

/**
 * Whether an action failed because the record changed since it was shown:
 * the version check of `conflicts` (an error on `expected_version`), or
 * Ash's `optimistic_lock` (`Ash.Error.Changes.StaleRecord`).
 */
export function isConflict(errors: RpcError[]): boolean {
  return errors.some(
    (e) => e.type === 'stale_record' || (e.fields ?? []).some((f) => f === 'expectedVersion' || f === 'expected_version'),
  );
}

/** The input of an update with the version of the record that it changes (`conflicts`). */
export function withVersion(input: Fields, version: string | null | undefined, record: Fields | undefined): Fields {
  if (!version || !record) return input;
  const value = record[version];
  return value === undefined || value === null ? input : { ...input, expectedVersion: value };
}
