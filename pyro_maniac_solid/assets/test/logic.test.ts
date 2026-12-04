import { describe, expect, it, vi } from 'vitest';
import { Guard } from '../src/guard';
import { createTranslate, messageTexts } from '../src/messages';
import {
  conjoin,
  conjuncts,
  decode,
  emptyState,
  encode,
  predicate,
  put,
  readParams,
  readPredicate,
  setParams,
  sortOf,
  toggleSort,
  writeParams,
} from '../src/state';
import { evaluate, supported, visible } from '../src/expr';
import { operatorOf, operatorsFor } from '../src/operators';
import { getPath, addToSelection, recordId } from '../src/record';
import { errorMessage, moveInput } from '../src/rpc';
import { fillRoute, openRoute } from '../src/routes';
import { sanitizeHtml } from '../src/sanitize';

describe('the list state (PyroManiac.ListState)', () => {
  it('encodes and decodes the URL params', () => {
    const state = { ...emptyState(), filter: { status: { eq: 'active' } }, sort: '-name', page: 2 };
    expect(encode(state)).toEqual({ f: '{"status":{"eq":"active"}}', p: '2', s: '-name' });
    expect(decode(encode(state))).toEqual(state);
  });

  it('leaves out a value that does not read', () => {
    expect(decode({ s: 'name', p: 'x', f: '{' })).toEqual({ ...emptyState(), sort: 'name' });
    expect(decode({ p: '0', ps: '-3', qi: '[1]' })).toEqual(emptyState());
  });

  it('resets the page on a change of the filter, the sort, the search, or the size', () => {
    const state = { ...emptyState(), page: 3, sort: 'name' };
    expect(put(state, 'sort', '-name')).toEqual({ ...emptyState(), sort: '-name' });
    expect(put(state, 'after', 'g3Q')).toEqual({ ...emptyState(), sort: 'name', after: 'g3Q' });
    expect(put(state, 'filter', {})).toEqual({ ...emptyState(), sort: 'name' });
  });

  it('keeps the params of each list under its key', () => {
    const search = writeParams('?card=7&v[f]=x', 'v', { s: 'name', p: '2' });
    expect(readParams(search, 'v')).toEqual({ s: 'name', p: '2' });
    expect(new URLSearchParams(search).get('card')).toBe('7');
    const nested = writeParams(search, 'v[batches:7]', { f: '{}' });
    expect(readParams(nested, 'v')).toEqual({ s: 'name', p: '2' });
    expect(readParams(nested, 'v[batches:7]')).toEqual({ f: '{}' });
    expect(setParams('?a=1&b=2', { a: null, c: '3' })).toBe('?b=2&c=3');
  });
});

describe('the sort (PyroManiac.Helpers.toggle_sort_param/3)', () => {
  it('cycles a column alone: ascending, descending, off', () => {
    expect(toggleSort(null, 'name')).toBe('name');
    expect(toggleSort('name', 'name')).toBe('-name');
    expect(toggleSort('-name', 'name')).toBe(null);
    expect(toggleSort('name,code', 'name')).toBe('name');
  });

  it('appends or flips with Shift, in place', () => {
    expect(toggleSort('name', 'code', { multiple: true })).toBe('name,code');
    expect(toggleSort('name,code', 'name', { multiple: true })).toBe('-name,code');
    expect(toggleSort('-name,code', 'name', { multiple: true })).toBe('name,code');
  });

  it('cycles the nils with Ctrl/Cmd, in place', () => {
    expect(toggleSort('name,code', 'name', { toggleNil: true })).toBe('++name,code');
    expect(toggleSort('++name,code', 'name', { toggleNil: true })).toBe('name,code');
    expect(toggleSort('-name', 'name', { toggleNil: true })).toBe('--name');
    expect(toggleSort('--name', 'name', { toggleNil: true })).toBe('-name');
  });

  it('gives the direction and the position of a column', () => {
    expect(sortOf('name,-code', 'code')).toEqual({ direction: 'desc', position: 2, nils: undefined });
    expect(sortOf('++name', 'name')).toEqual({ direction: 'asc', position: 1, nils: 'first' });
    expect(sortOf('name', 'code')).toBe(null);
  });
});

describe('the predicates of a filter', () => {
  it('builds and reads a predicate', () => {
    const filter = predicate(['recipe', 'style'], 'eq', 'ipa');
    expect(filter).toEqual({ recipe: { style: { eq: 'ipa' } } });
    expect(readPredicate(filter)).toEqual({ path: ['recipe', 'style'], operator: 'eq', value: 'ipa', negated: false });
    expect(readPredicate(predicate(['notes'], 'contains', 'hop', true))).toEqual({ path: ['notes'], operator: 'contains', value: 'hop', negated: true });
    expect(readPredicate({ or: [] })).toBe(null);
  });

  it('splits and joins the top-level conjunction', () => {
    expect(conjuncts({ a: { eq: 1 }, b: { eq: 2 } })).toEqual([{ a: { eq: 1 } }, { b: { eq: 2 } }]);
    expect(conjuncts({ and: [{ a: { eq: 1 } }] })).toEqual([{ a: { eq: 1 } }]);
    expect(conjoin([{ a: { eq: 1 } }])).toEqual({ a: { eq: 1 } });
    expect(conjoin([])).toBe(null);
  });
});

describe('the evaluator of visible?', () => {
  const eq = (ref: string, lit: unknown) => ({ op: '==', args: [{ ref, path: [] }, { lit }] });

  it('evaluates the comparisons and the boolean operators on the values of the form', () => {
    expect(visible(eq('status', 'complete'), { values: { status: 'complete' } })).toBe(true);
    expect(visible(eq('status', 'complete'), { values: { status: 'planned' } })).toBe(false);
    expect(
      visible({ op: 'and', args: [eq('a', 1), { op: 'not', args: [{ op: 'is_nil', args: [{ ref: 'b', path: [] }] }] }] }, { values: { a: '1', b: 'x' } }),
    ).toBe(true);
    expect(visible({ op: '>', args: [{ ref: 'n', path: [] }, { lit: 3 }] }, { values: { n: '4.5' } })).toBe(true);
  });

  it('evaluates parent(...) on the form above, and ^arg', () => {
    const expr = { parent: eq('carrier', 'truck') };
    expect(visible(expr, { values: {}, parent: { carrier: 'truck' } })).toBe(true);
    expect(visible(expr, { values: {} })).toBe(undefined);
    expect(evaluate({ arg: 'x' }, { values: {}, args: { x: 5 } })).toBe(5);
  });

  it('does not know ^actor, relationships, and other functions', () => {
    expect(supported({ actor: ['id'] })).toBe(false);
    expect(visible({ ref: 'name', path: ['recipe'] }, { values: {} })).toBe(undefined);
    expect(visible({ op: 'fragment', args: [] }, { values: {} })).toBe(undefined);
    expect(visible(null, { values: {} })).toBe(true);
  });
});

describe('the operators of a field', () => {
  it('gives the operators of each type, with plain labels', () => {
    expect(operatorsFor('string').map((o) => o.label)).toContain('does not contain');
    expect(operatorsFor('boolean').map((o) => o.id)).toEqual(['eq', 'is_nil', 'not_nil']);
    expect(operatorsFor('map')).toEqual([]);
    expect(operatorsFor('date', false).some((o) => o.ash === 'is_nil')).toBe(false);
    expect(operatorOf('string', 'contains', true)?.label).toBe('does not contain');
  });

  it('translates the labels: each is a msgid of the runtime', () => {
    const t = createTranslate({ '': { 'does not contain': 'enthält nicht', 'is empty': 'ist leer' } });
    expect(operatorsFor('string', true, t).map((o) => o.label)).toEqual(expect.arrayContaining(['enthält nicht', 'ist leer', 'is']));
    expect(operatorOf('string', 'contains', true, t)?.label).toBe('enthält nicht');
    for (const type of ['string', 'integer', 'date', 'boolean', 'enum', 'uuid', 'array']) {
      for (const o of operatorsFor(type)) expect(Object.values(messageTexts)).toContain(o.label);
    }
  });
});

describe('the confirmation of the guard without its dialog', () => {
  it('asks window.confirm in the locale given, English by default', async () => {
    const asked: string[] = [];
    vi.stubGlobal('confirm', (text: string) => (asked.push(text), true));
    const entry = { name: 'B-12', dirty: () => true };
    const english = new Guard();
    english.register(entry);
    const german = new Guard((name) => `Änderungen an ${name} verwerfen?`);
    german.register(entry);
    expect(await english.confirmLeave()).toBe(true);
    expect(await german.confirmLeave()).toBe(true);
    expect(asked).toEqual(['Discard the changes to B-12?', 'Änderungen an B-12 verwerfen?']);
    vi.unstubAllGlobals();
  });
});

describe('the records', () => {
  it('reads a path through the relationships', () => {
    expect(getPath({ recipe: { name: 'Hazy' } }, ['recipe', 'name'])).toBe('Hazy');
    expect(getPath({ lines: [{ q: 1 }, { q: 2 }] }, ['lines', 'q'])).toEqual([1, 2]);
    expect(getPath(null, ['a'])).toBe(null);
    expect(addToSelection(['id'], [['recipe', 'name'], ['name']])).toEqual(['id', { recipe: ['name'] }, 'name']);
    expect(recordId({ id: 'b1' })).toBe('b1');
    expect(recordId({ a: 1, b: 2 }, ['a', 'b'])).toBe('1,2');
  });
});

describe('the message of an error of the server', () => {
  it('drops the bread crumbs of Ash, and a required field is "is required"', () => {
    const required = { type: 'required', message: 'Bread Crumbs:\n  > Error returned from: Brewery.Production.CellarTask.create\n\n\nattribute priority is required', shortMessage: 'Required field', vars: { field: 'priority' }, fields: ['priority'], path: [] };
    expect(errorMessage(required as any)).toBe('is required');

    const other = { type: 'invalid', message: 'Bread Crumbs:\n  > Error returned from: X.update\n\nthe tank is busy', shortMessage: 'Invalid', vars: {}, fields: [], path: [] };
    expect(errorMessage(other as any)).toBe('the tank is busy');

    expect(errorMessage({ type: 'invalid_attribute', message: 'must be at least %{min}', vars: { min: 3 }, fields: ['name'], path: [] } as any)).toBe('must be at least 3');
  });
});

describe('the input of a move action', () => {
  it('gives the target and the placement as arguments, with the other inputs', () => {
    const names = { target: 'targetId', placement: 'placement' };
    expect(moveInput(names, 'b', 'before')).toEqual({ targetId: 'b', placement: 'before' });
    expect(moveInput(names, null, 'last', { status: 'brewing' })).toEqual({ status: 'brewing', targetId: null, placement: 'last' });
  });
});

describe('routes', () => {
  it('fills a template from the record, encoded', () => {
    const route = { template: '/gages/history?gage={id}&code={code}', fields: { id: 'id', code: 'code' }, server: false };
    expect(fillRoute(route, { id: 'g1', code: 'A&B' })).toBe('/gages/history?gage=g1&code=A%26B');
    expect(fillRoute(route, null)).toBe('/gages/history?gage=&code=');
    expect(fillRoute({ template: '/manual', fields: {}, server: true }, null)).toBe('/manual');
  });

  it('opens a route of the app with the router, and a route of the server with a page load', () => {
    const go = vi.fn();
    const assign = vi.fn();
    openRoute({ template: '/tools?gage={id}', fields: { id: 'id' }, server: false }, { id: 'g1' }, go, assign);
    expect(go).toHaveBeenCalledWith('/tools?gage=g1');
    openRoute({ template: '/live/{id}', fields: { id: 'id' }, server: true }, { id: 'g1' }, go, assign);
    expect(assign).toHaveBeenCalledWith('/live/g1');
    expect(go).toHaveBeenCalledTimes(1);
  });
});

describe('the sanitizer', () => {
  it('sanitizes the HTML of a preview', () => {
    const html = sanitizeHtml('<p onclick="x()">a <strong>b</strong></p><script>alert(1)</script><a href="javascript:alert(1)">c</a><a href="/ok">d</a><div><em>e</em></div><img src="data:x" alt="f">');
    expect(html).toBe('<p>a <strong>b</strong></p><a rel="noopener noreferrer">c</a><a href="/ok" rel="noopener noreferrer">d</a><em>e</em><img alt="f">');
  });
});
