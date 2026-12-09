// `:pm-call` of the Ash directives (PyroManiac.Template.Ash.Call): the result
// of a generic action of the app, bound in the template.
//
//   const callL4C9 = createCall({ action: "batchStats", resource: "MyApp.Batch", fields: ["late"] });
//   const callL4C9Value = () => callL4C9.data();
//
// The action runs through RPC with the session's actor; a change of its
// arguments calls again, as does an action on the resource
// (`refreshResource`) and, with `realtime`, any change of it.

import { createMemo } from 'solid-js';
import { usePyro } from './context';
import { followLive } from './live';
import { createQuery } from './query';
import { onRefresh, withoutNulls } from './read';
import { errorMessage, type Rpc, type RpcResult } from './rpc';
import type { Selection } from './types';

export interface CallOptions {
  /** The RPC function of the generic action. */
  action: string;
  /** The resource of the action (`"MyApp.Batch"`): its changes call again. */
  resource: string;
  /** The fields of a map result (AshTypescript selects them); none for a scalar. */
  fields?: Selection;
  input?: () => Record<string, unknown>;
  /** The call waits while this is false (a value it takes is not set yet). */
  enabled?: () => boolean;
  realtime?: boolean;
  channel?: string;
  /** The RPC calls; by default the provider's. */
  calls?: Pick<Rpc, 'run'>;
}

export interface Call<T> {
  /** The result; `undefined` until the call answers. */
  data: () => T | undefined;
  busy: () => boolean;
  error: () => string | undefined;
  refetch: () => void;
}

/** A generic action's result, called again when its input or its resource changes. */
export function createCall<T = unknown>(options: CallOptions): Call<T> {
  const calls = options.calls ?? usePyro()?.calls;
  if (!calls) throw new Error('PyroManiac.Solid: a call needs the PyroManiacProvider (or `calls`).');

  const key = createMemo(() => {
    if (options.enabled && !options.enabled()) return null;
    return JSON.stringify(options.input?.() ?? {});
  });

  const query = createQuery<string, T>(key, async (text) => {
    const input = JSON.parse(text) as Record<string, unknown>;
    const args: Record<string, unknown> = {};
    if (Object.keys(input).length) args.input = input;
    if (options.fields) args.fields = options.fields;
    const result = (await calls.run(options.action, args)) as RpcResult<T>;
    if (!result.success) throw new Error(result.errors.length ? errorMessage(result.errors[0]) : 'The call failed.');
    return withoutNulls(result.data);
  });

  onRefresh(options.resource, () => query.refetch());
  if (options.realtime) {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const reload = () => {
      clearTimeout(timer);
      timer = setTimeout(() => query.refetch(), 50);
    };
    followLive(options.channel ?? 'app', { resource: options.resource, change: reload, bulk: reload });
  }

  return {
    data: query.data,
    busy: query.loading,
    error: () => {
      const failure = query.error();
      if (failure === null || failure === undefined) return undefined;
      return failure instanceof Error ? failure.message : String(failure);
    },
    refetch: query.refetch,
  };
}
