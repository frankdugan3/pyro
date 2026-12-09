import { describe, expect, it } from 'vitest';
import { createEffect, createRoot, createSignal, createStore, flush } from 'solid-js';
import { rowView } from '../src/rows';

// A row with fields added for a component stays the record it shows: one
// view for each record, its own fields read through, the added ones read
// when they are read.

describe('rowView', () => {
  it('gives one view for each row, with the added field and the row\'s own', () => {
    const view = rowView<{ id: string; name: string }>(['selected'], (row) => row.id === 'a');
    const a = { id: 'a', name: 'Ale' };
    expect(view(a)).toBe(view(a));
    expect(view(a).name).toBe('Ale');
    expect((view(a) as any).selected).toBe(true);
    expect({ ...view(a) }).toEqual({ id: 'a', name: 'Ale', selected: true });
    expect('selected' in view(a)).toBe(true);
  });

  it('follows a store that changes in place, and the added field\'s signal', () => {
    const [rows, setRows] = createStore([{ id: 'a', name: 'Ale' }]);
    const [selected, setSelected] = createSignal<string[]>([]);
    const view = rowView<{ id: string; name: string }>(['selected'], (row) => selected().includes(row.id));
    const row = view(rows[0]);
    const seen: string[] = [];
    const dispose = createRoot((dispose) => {
      createEffect(
        () => `${row.name}:${(row as any).selected}`,
        (text) => void seen.push(text),
      );
      return dispose;
    });
    flush();
    setRows((draft) => void (draft[0].name = 'Lager'));
    flush();
    setSelected(['a']);
    flush();
    expect(view(rows[0])).toBe(row);
    expect(seen).toEqual(['Ale:false', 'Lager:false', 'Lager:true']);
    dispose();
  });
});
