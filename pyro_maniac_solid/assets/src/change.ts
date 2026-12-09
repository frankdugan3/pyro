// An update or a destroy of one record outside a form (`:pm-run`, an event's
// `pm_run(...)`, an inline cell edit): optimistic (`optimistic.ts`), with the
// version of the record that it changes, and on an edit conflict the
// choice of the user: take theirs (the record as it is now, which shows at
// once) or apply mine again.
//
//   void runOnRecord(pyro, {
//     resource: "MyApp.Batch", rpc: "scheduleBatch", kind: "update", id: b.id,
//     input: { brewDate: "2026-12-05" }, prediction: { inputs: { brewDate: "brewDate" } },
//     version: "version", read: "listBatches", failed: "Schedule failed",
//   });

import { invalidateCan } from './can';
import { lastChangedBy } from './live';
import type { MessageKey } from './messages';
import { applyRecord, changeRecord, isConflict, predict, stamp, withVersion, type Prediction } from './optimistic';
import { toast } from './pyro';
import { refreshResource, withoutNulls } from './read';
import { errorMessage, type ReadArgs, type ReadPage, type RpcResult } from './rpc';

type Fields = Record<string, unknown>;

/** What runs an action on a record: the provider's calls and messages. */
export interface RecordRunner {
  calls: {
    run<T = any>(name: string | null, args: { input?: Fields; identity?: unknown; fields?: any }): Promise<RpcResult<T>>;
    read?<T = any>(name: string | null, args: ReadArgs): Promise<RpcResult<ReadPage<T>>>;
  };
  m: (key: MessageKey, values?: Record<string, string | number>) => string;
}

export interface RecordAction {
  /** The resource (`"MyApp.Batch"`). */
  resource: string;
  /** The AshTypescript RPC function. */
  rpc: string;
  kind: 'update' | 'destroy';
  /** The record. */
  id: string;
  /** The inputs (client names). */
  input?: Fields;
  /** What the update sets (`Prediction`); without it, nothing shows before the answer. */
  prediction?: Prediction | null;
  /** The client name of the version attribute (`conflicts version:`), when the update checks it. */
  version?: string | null;
  /** The read (an RPC function) of the record as it is now, for a conflict. */
  read?: string | null;
  /** The title of the toast of a failure ("Schedule failed"). */
  failed: string;
  /** More fields of the answer that the reads take (a card's rank). */
  answer?: string[];
  /** The reads of the resource read again after a success (default); a board's move takes the answer only. */
  refresh?: boolean;
}

/**
 * Runs an update or a destroy on a record optimistically. On a success the
 * reads of the resource read again; on a failure the record shows as it
 * was, and a toast says why; on an edit conflict the toast shows theirs
 * and mine, and offers to apply mine again. Returns whether it succeeded.
 */
export async function runOnRecord(runner: RecordRunner, action: RecordAction): Promise<boolean> {
  const input = action.input ?? {};
  const patch = action.kind === 'update' ? predict(action.prediction, input) : {};
  const fields = ['id', ...new Set([...Object.keys(patch), ...(action.answer ?? []), ...(action.version ? [action.version] : [])])];
  const result = await changeRecord({
    resource: action.resource,
    id: action.id,
    patch,
    remove: action.kind === 'destroy',
    send: (record) => {
      const sent = action.kind === 'update' ? withVersion(input, action.version, record) : input;
      return runner.calls.run(action.rpc, {
        identity: action.id,
        ...(Object.keys(sent).length ? { input: sent } : {}),
        ...(action.kind === 'update' ? { fields } : {}),
      });
    },
  });
  if (result.success) {
    if (action.refresh !== false) refreshResource(action.resource);
    invalidateCan(action.resource);
    return true;
  }
  if (action.kind === 'update' && isConflict(result.errors)) {
    void offerConflict(runner, action, patch);
    return false;
  }
  toast({
    decoration: 'danger',
    title: action.failed,
    message: result.errors.length ? errorMessage(result.errors[0]) : runner.m('actionFailed'),
  });
  return false;
}

const shownValue = (value: unknown): string => (value === null || value === undefined ? '' : String(value));

/**
 * An edit conflict of an update outside a form: the record as it is now
 * (theirs) shows at once, and a toast lists the fields of mine that differ
 * from theirs, with Apply mine again (the update again, with the new
 * version). Closing the toast keeps theirs.
 */
export async function offerConflict(runner: RecordRunner, action: RecordAction, mine: Fields): Promise<void> {
  const at = stamp();
  let theirs: Fields | undefined;
  if (action.read && runner.calls.read) {
    const wanted = ['id', ...new Set([...Object.keys(mine), ...(action.version ? [action.version] : [])])];
    try {
      const result = await runner.calls.read<Fields>(action.read, { fields: wanted, filter: { id: { eq: action.id } } });
      if (result.success) theirs = result.data.results[0] ? withoutNulls(result.data.results[0]) : undefined;
    } catch {
      theirs = undefined;
    }
  }
  if (theirs) applyRecord(action.resource, action.id, theirs, at);
  refreshResource(action.resource);
  const labels = action.prediction?.labels ?? {};
  // Who changed it: the last change event of the record, when the page follows its resource.
  const by = lastChangedBy(action.resource, action.id);
  const changed =Object.entries(mine)
    .filter(([field, value]) => !theirs || shownValue(theirs[field]) !== shownValue(value))
    .map(([field, value]) =>
      runner.m('theirsMine', { label: labels[field] ?? field, theirs: shownValue(theirs?.[field]), mine: shownValue(value) }),
    );
  toast({
    id: `pyro-conflict-${action.resource}-${action.id}`,
    decoration: 'warning',
    title: by ? runner.m('changedMeanwhileBy', { name: by.name }) : runner.m('changedMeanwhile'),
    message: changed.join('\n'),
    action: { label: runner.m('applyMine'), onClick: () => void runOnRecord(runner, action) },
  });
}
