import { describe, expect, it } from 'vitest';
import { movedTree } from '../src/views';
import { countResources } from '../src/nav_counts';
import type { NavEntry } from '../src/navigation';

const rows = [
  { id: 'a', parentId: null },
  { id: 'b', parentId: null },
  { id: 'c', parentId: 'a' },
];

const ids = (list: { id: string; parentId: string | null }[]) => list.map((r) => `${r.id}:${r.parentId ?? '-'}`);

describe('movedTree', () => {
  it('inside: the target is the new parent', () => {
    expect(ids(movedTree(rows, [{ id: 'b', target: 'a', position: 'inside' }], 'parentId') as typeof rows)).toEqual([
      'a:-',
      'c:a',
      'b:a',
    ]);
  });

  it("before and after: the parent of the target, next to it", () => {
    expect(ids(movedTree(rows, [{ id: 'b', target: 'c', position: 'before' }], 'parentId') as typeof rows)).toEqual([
      'a:-',
      'b:a',
      'c:a',
    ]);
    expect(ids(movedTree(rows, [{ id: 'c', target: 'b', position: 'after' }], 'parentId') as typeof rows)).toEqual([
      'a:-',
      'b:-',
      'c:-',
    ]);
  });

  it('last: the end of the top level; a missing target changes nothing', () => {
    expect(ids(movedTree(rows, [{ id: 'c', position: 'last' }], 'parentId') as typeof rows)).toEqual([
      'a:-',
      'b:-',
      'c:-',
    ]);
    expect(movedTree(rows, [{ id: 'c', target: 'x', position: 'after' }], 'parentId')).toBe(rows);
  });
});

describe('countResources', () => {
  it('the resources of the count badges, groups included, once each', () => {
    const entries = [
      { name: 'batches', count: { resource: 'App.Batch' } },
      { name: 'more', items: [{ name: 'late', count: { resource: 'App.Batch' } }, { name: 'tasks', count: { resource: 'App.Task' } }] },
      { name: 'home' },
    ] as unknown as NavEntry[];

    expect(countResources(entries)).toEqual(['App.Batch', 'App.Task']);
  });
});

describe('paletteKeys', () => {
  it('writes a hotkey as the platform does', async () => {
    const { paletteKeys } = await import('../src/navigation');
    expect(paletteKeys('mod+k', false)).toBe('Ctrl K');
    expect(paletteKeys('mod+k', true)).toBe('⌘ K');
    expect(paletteKeys('ctrl+shift+p', false)).toBe('Ctrl Shift P');
  });
});
