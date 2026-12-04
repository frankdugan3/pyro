import { describe, expect, it, vi } from 'vitest';
import { bulkInput, listSelection, Rpc } from '../src/rpc';
import { clearDraft, clearDrafts, draftKey, readDraft, writeDraft } from '../src/guard';
import { clearRecovery, DRAFT_PREFIX, readDraft as readPyroDraft, writeDraft as writePyroDraft } from '@pyro/recover';

describe('bulk actions', () => {
  it('selects every matching record by the filter of the list', () => {
    const params = { f: '{"status":{"eq":"full"}}', q: 'ipa', qi: '{"at":"2026-01-01"}', s: 'name', p: '2' };
    expect(listSelection(params, { lane: 'a' })).toEqual({
      filter: { status: { eq: 'full' } },
      extra: { lane: 'a' },
    });
    expect(listSelection({ f: '{', qi: '[1]' }, null)).toEqual({ filter: null, extra: null });
  });

  it('calls the generated bulk function with the selection, the inputs, and the typed fields', async () => {
    const run = vi.fn(async () => ({ success: true, data: { total: 2, ok: 2, errors: [], rolledBack: false } }));
    const confirm = vi.fn(async () => ({ success: true, data: { total: 2, messages: [] } }));
    const rpc = new Rpc({ bulkAdvanceBatches: run, bulkAdvanceBatchesConfirm: confirm, buildCSRFHeaders: () => ({ 'x-csrf-token': 't' }) });

    const result = await rpc.bulk('bulkAdvanceBatches', { selection: { ids: ['a', 'b'] }, input: { brewerId: 'x' } });
    expect(result).toEqual({ success: true, data: { total: 2, ok: 2, errors: [], rolledBack: false } });
    expect(run).toHaveBeenCalledWith({
      input: { selection: { ids: ['a', 'b'] }, input: { brewerId: 'x' } },
      fields: ['total', 'ok', 'rolledBack', { errors: ['id', 'message'] }],
      headers: { 'x-csrf-token': 't' },
    });

    // An action without inputs has no `input` argument.
    await rpc.bulkConfirm('bulkAdvanceBatchesConfirm', { readAction: 'read', selection: { filter: { name: { eq: 'ipa' } } }, input: {} });
    expect(confirm).toHaveBeenCalledWith({
      input: { selection: { filter: { name: { eq: 'ipa' } } }, readAction: 'read' },
      fields: ['total', { messages: ['message', 'count'] }],
      headers: { 'x-csrf-token': 't' },
    });
    expect(bulkInput({ selection: { ids: [] } })).toEqual({ selection: { ids: [] } });
  });
});

describe('the drafts on the recovery store of Pyro', () => {
  it('use the key and the envelope of Pyro, in localStorage', () => {
    localStorage.clear();
    const key = draftKey('BatchesPage', 'read:card', 'update', 'b1', 'u1');
    writeDraft(key, { status: 'brewing', pin: '1234', count: 3 }, new Set(['pin']), null, 1000);
    const raw = JSON.parse(localStorage.getItem(`pyro:form:${key}`)!);
    expect(DRAFT_PREFIX).toBe('pyro:form:');
    expect(raw).toEqual({ v: 1, savedAt: 1000, fields: { status: 'brewing', count: 3 }, version: null });
    expect(readDraft(key, 2000)).toEqual({ status: 'brewing', count: 3 });
  });

  it('expire after a day', () => {
    localStorage.clear();
    writeDraft('k', { a: 1 }, new Set(), null, 0);
    expect(readDraft('k', 25 * 60 * 60 * 1000)).toBeNull();
    expect(localStorage.getItem('pyro:form:k')).toBeNull();
  });

  it('clear one, or all of the store (clearRecovery of Pyro clears the same keys)', () => {
    localStorage.clear();
    localStorage.setItem('other', 'x');
    writeDraft('pyro_maniac:a', { a: 1 }, new Set());
    writeDraft('beer:new', { a: 1 }, new Set());
    clearDraft('beer:new');
    expect(localStorage.getItem('pyro:form:beer:new')).toBeNull();
    writeDraft('beer:new', { a: 1 }, new Set());
    clearDrafts('pyro_maniac:');
    expect(Object.keys(localStorage).sort()).toEqual(['other', 'pyro:form:beer:new']);
    clearDrafts();
    expect(Object.keys(localStorage)).toEqual(['other']);
  });

  it('are typed objects of the store of Pyro, which an HTML form draft shares', () => {
    localStorage.clear();
    writePyroDraft<{ abv: number; hops: string[] }>('beer:typed', { abv: 6.5, hops: ['Citra'] }, '3', undefined, 1000);
    expect(readPyroDraft<{ abv: number; hops: string[] }>('beer:typed', undefined, undefined, 2000)).toEqual({
      v: 1,
      savedAt: 1000,
      fields: { abv: 6.5, hops: ['Citra'] },
      version: '3',
    });
    // The values of a Solid form are read through the same store.
    expect(readDraft('beer:typed', 2000)).toEqual({ abv: 6.5, hops: ['Citra'] });
    // An envelope with fields that are not an object is no draft.
    localStorage.setItem('pyro:form:bad', JSON.stringify({ v: 1, savedAt: 1, fields: [1], version: null }));
    expect(readDraft('bad', 2)).toBeNull();
    clearRecovery('beer:');
    expect(readDraft('beer:typed', 2000)).toBeNull();
  });

  it('keep no draft when the storage is full', () => {
    const full = { getItem: () => null, setItem: () => { throw new Error('QuotaExceededError'); }, removeItem: () => {} };
    expect(() => writePyroDraft('k', { a: 1 }, null, full)).not.toThrow();
  });
});
