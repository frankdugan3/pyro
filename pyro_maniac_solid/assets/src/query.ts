// A read that follows its key: it keeps its last value on the screen while
// a new key reads (the frame of a list view), and it reports the first load,
// a reload, and an error.

import { createEffect, createSignal } from 'solid-js';

export interface Query<T> {
  data: () => T | undefined;
  error: () => unknown;
  /** The first read: no value yet. */
  loading: () => boolean;
  /** A read with a value on the screen. */
  refreshing: () => boolean;
  refetch: () => void;
  /** Sets the value (an optimistic change, a realtime patch). */
  mutate: (update: (value: T | undefined) => T | undefined) => void;
}

/**
 * `key` is tracked; `fetcher` runs for each new key (and on `refetch`). A
 * key of `null` does not read. An older read that lands after a newer one is
 * dropped.
 */
export function createQuery<K, T>(key: () => K | null, fetcher: (key: K) => Promise<T>): Query<T> {
  const [data, setData] = createSignal<T | undefined>(undefined);
  const [error, setError] = createSignal<unknown>(null);
  const [pending, setPending] = createSignal(0);
  const [version, setVersion] = createSignal(0);
  let sequence = 0;

  createEffect(
    () => ({ key: key(), version: version() }),
    ({ key: current }) => {
      if (current === null) return;
      const id = ++sequence;
      setPending((n) => n + 1);
      fetcher(current).then(
        (value) => {
          if (id === sequence) {
            setData(() => value);
            setError(null);
          }
          setPending((n) => n - 1);
        },
        (failure) => {
          if (id === sequence) setError(() => failure);
          setPending((n) => n - 1);
        },
      );
    },
  );

  return {
    data,
    error,
    loading: () => pending() > 0 && data() === undefined,
    refreshing: () => pending() > 0 && data() !== undefined,
    refetch: () => setVersion((v) => v + 1),
    mutate: (update) => setData((value) => update(value)),
  };
}

/** A value that follows `source` after `ms` without a change (a typed search). */
export function createDebounced<T>(source: () => T, ms: number, initial: T) {
  const [box, setBox] = createSignal<{ value: T }>({ value: initial });
  createEffect(source, (next) => {
    const timer = setTimeout(() => setBox({ value: next }), ms);
    return () => clearTimeout(timer);
  });
  return () => box().value;
}
