import { describe, expect, it, vi } from 'vitest';
import { createRoot, createSignal, flush } from 'solid-js';
import { createCall } from '../src/call';
import type { Rpc } from '../src/rpc';

vi.mock('../src/context', async (original) => ({
  ...(await original<typeof import('../src/context')>()),
  usePyro: () => null,
}));

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

describe('createCall', () => {
  it('calls the action with its input and fields, and again when the input changes', async () => {
    const run = vi.fn(async (_name: string, args: { input?: { days?: number } }) => ({
      success: true as const,
      data: { late: args.input?.days ?? 0, volume: null },
    }));
    const calls = { run } as unknown as Pick<Rpc, 'run'>;
    const [days, setDays] = createSignal<number | undefined>(undefined);

    const call = createRoot(() =>
      createCall<{ late: number; volume?: number }>({
        action: 'batchStats',
        resource: 'MyApp.Batch',
        fields: ['late', 'volume'],
        input: () => ({ days: days() }),
        enabled: () => days() !== undefined,
        calls,
      }),
    );
    await settle();
    expect(run).not.toHaveBeenCalled();
    expect(call.data()).toBeUndefined();

    setDays(7);
    await settle();
    expect(run).toHaveBeenCalledWith('batchStats', { input: { days: 7 }, fields: ['late', 'volume'] });
    expect(call.data()).toEqual({ late: 7 });

    setDays(30);
    await settle();
    expect(call.data()).toEqual({ late: 30 });
  });

  it('a scalar takes no fields; a failure is the error', async () => {
    const run = vi.fn(async () => ({
      success: false as const,
      errors: [{ type: 'forbidden', message: 'You cannot do this.', fields: [], path: [] }],
    }));
    const call = createRoot(() =>
      createCall<number>({ action: 'batchLateCount', resource: 'MyApp.Batch', calls: { run } as unknown as Pick<Rpc, 'run'> }),
    );
    await settle();
    expect(run).toHaveBeenCalledWith('batchLateCount', {});
    expect(call.data()).toBeUndefined();
    expect(call.error()).toBeTruthy();
  });
});
