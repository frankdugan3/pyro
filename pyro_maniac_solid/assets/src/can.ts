// What the actor may run (`:pm-run` hides what cannot run, `:pm-if-can`): the
// companion's `can`, asked once per resource for the checks that the page
// renders in one tick, and kept until an action changes the resource.

import { createSignal } from 'solid-js';
import { canKey, type CanCheck, type Companion } from './companion';

interface Batch {
  answers: () => Record<string, boolean>;
  setAnswers: (update: (current: Record<string, boolean>) => Record<string, boolean>) => void;
  asked: Set<string>;
  pending: Map<string, CanCheck>;
  scheduled: boolean;
}

const batches = new Map<string, Batch>();
// The companion that asks, set by the first check (one provider per page).
let asker: Companion | null = null;

function batchOf(resource: string): Batch {
  let batch = batches.get(resource);
  if (!batch) {
    const [answers, setAnswers] = createSignal<Record<string, boolean>>({});
    batch = { answers, setAnswers, asked: new Set(), pending: new Map(), scheduled: false };
    batches.set(resource, batch);
  }
  return batch;
}

function schedule(resource: string, batch: Batch) {
  if (batch.scheduled) return;
  batch.scheduled = true;
  queueMicrotask(() => {
    batch.scheduled = false;
    const checks = [...batch.pending.values()];
    batch.pending.clear();
    if (checks.length === 0 || !asker) return;
    asker.can(resource, checks).then(
      (result) => batch.setAnswers((current) => ({ ...current, ...result })),
      () => batch.setAnswers((current) => ({ ...current, ...Object.fromEntries(checks.map((c) => [canKey(c), false])) })),
    );
  });
}

/**
 * Whether the actor may run `action` of `resource` (on the record `id`):
 * `undefined` until the companion answers. Reactive.
 */
export function canRun(companion: Companion, resource: string, action: string, id?: string | null): boolean | undefined {
  asker = companion;
  const batch = batchOf(resource);
  const check: CanCheck = { action, id: id ?? null };
  const key = canKey(check);
  const known = batch.answers()[key];
  if (!batch.asked.has(key)) {
    batch.asked.add(key);
    batch.pending.set(key, check);
    schedule(resource, batch);
  }
  return known;
}

/**
 * Asks again for every answer of `resource` (an action changed a record:
 * its state, its owner). The old answers stay until the new ones come.
 */
export function invalidateCan(resource: string): void {
  const batch = batches.get(resource);
  if (!batch) return;
  for (const key of batch.asked) {
    const [action, ...rest] = key.split(':');
    batch.pending.set(key, { action, id: rest.length ? rest.join(':') : null });
  }
  schedule(resource, batch);
}
