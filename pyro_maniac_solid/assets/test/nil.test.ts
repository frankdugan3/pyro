// A nil of the server is `undefined` in the templates: AshTypescript sends
// `null`, and Pyro's Solid code tests a nil as `undefined` (`x == nil` is
// `x === undefined`). The RPC client turns the records' `null`s into
// `undefined`; the page's own fields and the bulk results keep `null`.
import { describe, expect, it } from 'vitest';
import { Rpc, withoutNulls } from '../src';

describe('withoutNulls', () => {
  it('turns null into undefined through arrays and plain objects', () => {
    const at = new Date(0);
    const out = withoutNulls({ a: null, b: [1, null, { c: null }], d: { e: 'x', f: null }, at });

    expect(out).toEqual({ a: undefined, b: [1, undefined, { c: undefined }], d: { e: 'x', f: undefined }, at });
    expect(out.at).toBe(at);
    expect(withoutNulls(null)).toBeUndefined();
  });

  it('keeps a value without null as the same object', () => {
    const row = { id: '1', tags: ['a'], recipe: { id: 'r' } };
    expect(withoutNulls(row)).toBe(row);
  });
});

describe('the RPC client', () => {
  const rpc = (data: unknown) => new Rpc({ fn: async () => ({ success: true, data }) } as never);

  it('a read: the rows without null, the page as it is', async () => {
    const result = await rpc({ results: [{ id: '1', private: null }], count: null, hasMore: false }).read('fn', { fields: ['id'] });

    expect(result).toEqual({
      success: true,
      data: { results: [{ id: '1', private: undefined }], count: null, hasMore: false, nextPage: null, previousPage: null },
    });
  });

  it('a get: the record without null', async () => {
    const result = await rpc({ results: [{ id: '1', terminated: null }] }).get('fn', 'id', '1', ['id']);
    expect(result).toEqual({ success: true, data: { id: '1', terminated: undefined } });
  });

  it('a run: the record that the action gives, without null', async () => {
    const result = await rpc({ id: '1', notes: null }).run('fn', { input: { notes: null } });
    expect(result).toEqual({ success: true, data: { id: '1', notes: undefined } });
  });

  it('a bulk run keeps the null id of an error of the whole run', async () => {
    const data = { total: 1, ok: 0, rolledBack: true, errors: [{ id: null, message: 'no' }] };
    const result = await rpc(data).bulk('fn', { action: 'x' } as never);
    expect(result).toEqual({ success: true, data });
  });
});
