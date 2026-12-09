// The data group: the adapters of pyro_maniac_solid (List, CardGrid,
// TreeView and DataTable), which map the contract to the generated
// components of `@pyro/solid`. The behaviour of the components themselves
// (the keys, the focus, the reorder) is tested with the library.
import { afterEach, describe, expect, test, vi } from 'vitest';
import { cleanup, fireEvent, render, text } from './support/render';
import { createSignal, flush } from 'solid-js';
import { dataComponents, movedColumns } from '../src/pyro/data'

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));
const settle = async () => {
  flush();
  await tick();
  flush();
};
const key = (el: Element, k: string, init: KeyboardEventInit = {}) => fireEvent.keyDown(el, { key: k, bubbles: true, ...init });

afterEach(() => cleanup());

describe('the List adapter', () => {
  const ROWS = [
    { key: 'h1', name: 'Citra' },
    { key: 'h2', name: 'Mosaic' },
  ];

  test('maps the contract: rows, renderItem, meta, onActivate, selection, menu', async () => {
    const onActivate = vi.fn();
    const onToggle = vi.fn();
    const onEdit = vi.fn();
    const { container } = render(() => (
      <dataComponents.List
        label="Hops"
        items={ROWS}
        itemId={(r) => r.key}
        itemLabel={(r) => r.name}
        renderItem={(r) => <i>{r.name}</i>}
        meta={(r) => <em>{r.key}</em>}
        onActivate={onActivate}
        menu={(r) => [{ id: 'edit', label: 'Edit', onSelect: () => onEdit(r.key) }]}
        selection={{ label: (id) => `Select ${id}`, selected: new Set(['h2']), onToggle }}
      />
    ));
    await settle();
    const ul = container.querySelector('ul[data-part="items"]')!;
    expect(ul.getAttribute('aria-label')).toBe('Hops');
    const lines = container.querySelectorAll('li[data-part="item"]');
    expect(lines.length).toBe(2);
    expect(text(lines[0].querySelector('i')!)).toBe('Citra');
    expect(text(lines[0].querySelector('em')!)).toBe('h1');
    expect(lines[1].querySelector('[data-part="open"]')!.getAttribute('aria-label')).toBe('Mosaic');
    fireEvent.click(lines[1].querySelector('i')!);
    expect(onActivate).toHaveBeenCalledWith(ROWS[1]);
    const box = lines[1].querySelector<HTMLInputElement>('input[data-part="select"]')!;
    expect(box.checked).toBe(true);
    expect(box.getAttribute('aria-label')).toBe('Select h2');
    fireEvent.click(box);
    expect(onToggle).toHaveBeenCalledWith('h2');

    // The menu of the second line: choose Edit.
    const edit = lines[1].querySelector<HTMLElement>('[data-part="menu"] [role="menuitem"]')!;
    expect(text(edit)).toContain('Edit');
    fireEvent.click(edit);
    expect(onEdit).toHaveBeenCalledWith('h2');
    expect(onActivate).toHaveBeenCalledTimes(1);
  });

  test('without onActivate there is no open button; without selection no checkbox', async () => {
    const { container } = render(() => (
      <dataComponents.List label="Hops" items={ROWS} itemId={(r) => r.key} itemLabel={(r) => r.name} renderItem={(r) => r.name} />
    ));
    await settle();
    expect(container.querySelector('[data-part="open"]')).toBeNull();
    expect(container.querySelector('input[data-part="select"]')).toBeNull();
    expect(container.querySelector('[data-part="handle"]')).toBeNull();
  });

  test('the reorder: the handle labels, the disabled note and onEnable', async () => {
    const onEnable = vi.fn();
    const { container } = render(() => (
      <dataComponents.List
        label="Hops"
        items={ROWS}
        itemId={(r) => r.key}
        itemLabel={(r) => r.name}
        renderItem={(r) => r.name}
        reorder={{ enabled: false, disabledReason: 'Sort by rank to reorder', onEnable, handleLabel: (id) => `Move ${id}`, onMove: () => {} }}
      />
    ));
    await settle();
    const handle = container.querySelector<HTMLButtonElement>('li[data-id="h1"] [data-part="handle"]')!;
    expect(handle.getAttribute('aria-label')).toBe('Move h1');
    expect(handle.disabled).toBe(true);
    expect(text(container.querySelector('[data-part="note"]')!)).toContain('Sort by rank to reorder');
    fireEvent.click(container.querySelector('[data-part="note"] button')!);
    expect(onEnable).toHaveBeenCalled();
  });
});

describe('stable items', () => {
  test('a change of the selection renders no slot again', async () => {
    const [selected, setSelected] = createSignal(new Set<string>());
    const rendered: string[] = [];
    const rows = [
      { key: 'h1', name: 'Citra' },
      { key: 'h2', name: 'Mosaic' },
    ];
    const { container } = render(() => (
      <dataComponents.List
        label="Hops"
        items={rows}
        itemId={(r) => r.key}
        itemLabel={(r) => r.name}
        renderItem={(r) => {
          rendered.push(r.key);
          return r.name;
        }}
        selection={{ label: (id) => `Select ${id}`, get selected() { return selected(); }, onToggle: () => {} }}
      />
    ));
    await settle();
    expect(rendered.sort()).toEqual(['h1', 'h2']);
    rendered.length = 0;
    setSelected(new Set(['h2']));
    await settle();
    expect(rendered).toEqual([]);
    expect(container.querySelector('li[data-id="h2"]')!.hasAttribute('data-selected')).toBe(true);
  });

  test('a record that changes (a new object with its id) updates its slot in place', async () => {
    const [rows, setRows] = createSignal([
      { key: 'h1', name: 'Citra' },
      { key: 'h2', name: 'Mosaic' },
    ]);
    const { container } = render(() => (
      <dataComponents.List
        label="Hops"
        items={rows()}
        itemId={(r) => r.key}
        itemLabel={(r) => r.name}
        renderItem={(r) => <a href={`/hops/${r.key}`}>{r.name}</a>}
      />
    ));
    await settle();
    const link = container.querySelector<HTMLAnchorElement>('li[data-id="h2"] a')!;
    link.focus();
    setRows([
      { key: 'h1', name: 'Citra' },
      { key: 'h2', name: 'Mosaic (late)' },
    ]);
    await settle();
    expect(container.querySelector('li[data-id="h2"] a')).toBe(link);
    expect(link.textContent).toBe('Mosaic (late)');
    expect(document.activeElement).toBe(link);
  });
});

describe('the CardGrid adapter', () => {
  test('renderCard, onActivate, meta and the reorder handle', async () => {
    const onActivate = vi.fn();
    const rows = [
      { id: 1, name: 'Pale' },
      { id: 2, name: 'Stout' },
    ];
    const { container } = render(() => (
      <dataComponents.CardGrid
        label="Recipes"
        items={rows}
        itemId={(r) => String(r.id)}
        itemLabel={(r) => r.name}
        renderCard={(r) => <span class="body">{r.name} body</span>}
        meta={(r) => <em class="meta">{r.id}</em>}
        onActivate={onActivate}
        reorder={{ enabled: true, handleLabel: (id) => `Move recipe ${id}`, onMove: () => {} }}
      />
    ));
    await settle();
    expect(text(container.querySelector('h2[data-part="heading"]')!)).toBe('Recipes');
    const cards = container.querySelectorAll('li[data-part="card"]');
    expect(cards.length).toBe(2);
    expect(text(cards[0].querySelector('h3')!)).toBe('Pale');
    expect(text(container.querySelector('.body')!)).toBe('Pale body');
    expect(text(cards[1].querySelector('.meta')!)).toBe('2');
    fireEvent.click(container.querySelectorAll('.body')[1]);
    expect(onActivate).toHaveBeenCalledWith(rows[1]);
    expect(container.querySelector('li[data-id="2"] [data-part="handle"]')!.getAttribute('aria-label')).toBe('Move recipe 2');
  });

  test('the selection count and "all matching" show in the bar', async () => {
    const { container } = render(() => (
      <dataComponents.CardGrid
        label="Recipes"
        items={[{ id: 1 }, { id: 2 }]}
        itemId={(r) => String(r.id)}
        itemLabel={(r) => `R${r.id}`}
        renderCard={() => 'Body'}
        selection={{ label: (id) => `Select ${id}`, selected: new Set(['1', '2']), onToggle: () => {}, onToggleAll: () => {}, allSelected: true, someSelected: true, allMatching: true, matchingCount: 30 }}
      />
    ));
    await settle();
    expect(text(container)).toContain('All 30 matching selected');
  });

  test('level sets the heading of the grid, and the cards are one level lower', async () => {
    const { container } = render(() => (
      <dataComponents.CardGrid label="Batches" level={3} items={[{ id: 1 }]} itemId={(r) => String(r.id)} itemLabel={() => 'B-1'} renderCard={() => 'Body'} />
    ));
    await settle();
    expect(text(container.querySelector('h3[data-part="heading"]')!)).toBe('Batches');
    expect(text(container.querySelector('li[data-part="card"] h4')!)).toBe('B-1');
  });
});

describe('the TreeView adapter', () => {
  const TREE = [
    {
      id: 'cellar',
      label: 'Cellar',
      content: <b>Cellar!</b>,
      expandable: true,
      expanded: true,
      children: [
        { id: 't1', label: 'Tank 1', content: 'Tank 1', expandable: false, expanded: false },
        { id: 't2', label: 'Tank 2', content: 'Tank 2', expandable: true, expanded: false },
      ],
    },
    { id: 'store', label: 'Store', content: 'Store', expandable: true, expanded: false, hasMore: true },
    { id: 'office', label: 'Office', content: 'Office', expandable: false, expanded: false },
  ];

  test('the nested items become the levels of the tree, with their content', async () => {
    const { container } = render(() => <dataComponents.TreeView label="Locations" items={TREE} onToggle={() => {}} />);
    await settle();
    // No item has a menu: a plain tree.
    expect(container.querySelector('[role="treegrid"]')).toBeNull();
    const tree = container.querySelector('[role="tree"]')!;
    expect(tree.getAttribute('aria-label')).toBe('Locations');
    const items = Array.from(tree.querySelectorAll<HTMLElement>('li[data-part="item"]'));
    expect(items.map((i) => i.dataset.id)).toEqual(['cellar', 't1', 't2', 'store', 'office']);
    expect(items[0].getAttribute('aria-level')).toBe('1');
    expect(items[0].getAttribute('aria-expanded')).toBe('true');
    expect(items[0].getAttribute('aria-setsize')).toBe('3');
    expect(items[1].getAttribute('aria-level')).toBe('2');
    expect(items[1].parentElement!.getAttribute('role')).toBe('group');
    expect(text(items[0].querySelector('b')!)).toBe('Cellar!');
  });

  test('onToggle, onActivate, onExpandSiblings, onLoadMore and the menu', async () => {
    const onToggle = vi.fn();
    const onActivate = vi.fn();
    const onSiblings = vi.fn();
    const onLoadMore = vi.fn();
    const onDelete = vi.fn();
    const items = [
      { id: 'x', label: 'X', content: <b>X content</b>, expandable: true, expanded: false, menu: [{ id: 'del', label: 'Delete', onSelect: onDelete }] },
      { id: 'y', label: 'Y', content: 'Y', expandable: true, expanded: true, hasMore: true, children: [{ id: 'y1', label: 'Y1', content: 'Y1', expandable: false, expanded: false }] },
    ];
    const { container } = render(() => (
      <dataComponents.TreeView
        label="T"
        items={items}
        hasMore
        onToggle={onToggle}
        onActivate={onActivate}
        onExpandSiblings={onSiblings}
        onLoadMore={onLoadMore}
      />
    ));
    await settle();
    // An item has a menu: the tree is a tree grid, each item a row.
    expect(container.querySelector('[role="treegrid"]')!.getAttribute('aria-label')).toBe('T');
    const x = container.querySelector<HTMLElement>('[role="row"][data-id="x"]')!;
    x.focus();
    key(x, 'ArrowRight');
    expect(onToggle).toHaveBeenCalledWith('x', true);
    key(x, 'Enter');
    expect(onActivate).toHaveBeenCalledWith('x');
    key(x, '*');
    expect(onSiblings).toHaveBeenCalledWith('x');
    fireEvent.click(x.querySelector<HTMLElement>('[data-part="menu"] [role="menuitem"]')!);
    expect(onDelete).toHaveBeenCalledTimes(1);

    const more = Array.from(container.querySelectorAll<HTMLElement>('[data-part="more"]'));
    expect(more.length).toBe(2);
    key(more[0], 'Enter');
    expect(onLoadMore).toHaveBeenLastCalledWith('y');
    key(more[1], 'Enter');
    // The top level: `null` in the contract.
    expect(onLoadMore).toHaveBeenLastCalledWith(null);
  });
});

describe('the DataTable adapter', () => {
  interface Batch {
    code: string;
    style: string;
    volume: number;
  }
  const batches: Batch[] = [
    { code: 'B-1', style: 'IPA', volume: 10 },
    { code: 'B-2', style: 'Stout', volume: 20 },
  ];
  const columns = [
    { id: 'code', header: <b>Code</b>, headerText: 'Code', cell: (b: Batch) => <span class="c">{b.code}</span>, sortable: true, sort: { direction: 'asc' as const, position: 1 } },
    { id: 'style', header: 'Style', headerText: 'Style', cell: (b: Batch) => b.style, editable: true },
    { id: 'volume', header: 'Volume', headerText: 'Volume', cell: (b: Batch) => String(b.volume), align: 'end' as const },
  ];

  test('maps the columns, the cells, the sort and onSort, onActivate', async () => {
    const onSort = vi.fn();
    const onActivate = vi.fn();
    const { container } = render(() => (
      <dataComponents.DataTable
        label="Batches"
        rows={batches}
        rowId={(b) => b.code}
        rowLabel={(b) => `Batch ${b.code}`}
        columns={columns}
        onSort={onSort}
        onActivate={onActivate}
      />
    ));
    await settle();
    expect(text(container.querySelector('caption')!)).toBe('Batches');
    const ths = Array.from(container.querySelectorAll<HTMLElement>('th[data-part="th"]'));
    expect(ths.map((t) => t.dataset.column)).toEqual(['code', 'style', 'volume']);
    // The header slot renders the contract's header element.
    expect(text(ths[0].querySelector('[data-part="header"] b')!)).toBe('Code');
    expect(text(ths[1].querySelector('[data-part="header"]')!)).toBe('Style');
    expect(ths[0].getAttribute('aria-sort')).toBe('ascending');
    expect(ths[2].getAttribute('data-align')).toBe('end');
    expect(text(container.querySelector('tr[data-id="B-1"] .c')!)).toBe('B-1');
    expect(text(container.querySelector('tr[data-id="B-1"] td[data-column="style"]')!)).toBe('IPA');
    fireEvent.click(container.querySelector('button[data-part="sort"]')!, { shiftKey: true });
    expect(onSort).toHaveBeenCalledWith('code', { multiple: true, toggleNil: false });
    fireEvent.click(container.querySelector('tr[data-id="B-2"] .c')!);
    expect(onActivate).toHaveBeenCalledWith(batches[1]);
  });

  test('visibleColumns orders the columns and hides the others; the panel sends onVisibleColumns', async () => {
    const onVisible = vi.fn();
    const { container } = render(() => (
      <dataComponents.DataTable
        label="Batches"
        rows={batches}
        rowId={(b) => b.code}
        rowLabel={(b) => b.code}
        columns={columns}
        visibleColumns={['volume', 'code']}
        onVisibleColumns={onVisible}
      />
    ));
    await settle();
    expect(Array.from(container.querySelectorAll<HTMLElement>('th[data-part="th"]')).map((t) => t.dataset.column)).toEqual(['volume', 'code']);
    expect(Array.from(container.querySelectorAll<HTMLElement>('tr[data-id="B-1"] td[data-part="cell"]')).map((t) => t.dataset.column)).toEqual([
      'volume',
      'code',
    ]);
    const checks = Array.from(container.querySelectorAll<HTMLInputElement>('input[data-part="column-check"]'));
    expect(checks.map((c) => c.dataset.column)).toEqual(['volume', 'code', 'style']);
    expect(checks.map((c) => c.checked)).toEqual([true, true, false]);
    fireEvent.click(checks[2]);
    expect(onVisible).toHaveBeenLastCalledWith(['volume', 'code', 'style']);
    // The panel's grip of Volume moves it one place down, after Code.
    const grip = container.querySelector<HTMLElement>('li[data-id="volume"] button[data-part="column-grip"]')!;
    grip.focus();
    for (const key of [' ', 'ArrowDown', ' ']) fireEvent.keyDown(grip, { key });
    expect(onVisible).toHaveBeenLastCalledWith(['code', 'volume']);
  });

  test('a masked column hides its cells until the row reveals it; Show sends onReveal', async () => {
    const [revealed, setRevealed] = createSignal<string[]>([]);
    const onReveal = vi.fn((row: Batch, column: string) => setRevealed([`${row.code}:${column}`]));
    const masked = columns.map((c) => (c.id === 'style' ? { ...c, masked: true } : c));
    const { container } = render(() => (
      <dataComponents.DataTable
        label="Batches"
        rows={batches}
        rowId={(b) => b.code}
        rowLabel={(b) => b.code}
        columns={masked}
        revealed={(b) => revealed().filter((key) => key.startsWith(`${b.code}:`)).map((key) => key.split(':')[1])}
        onReveal={onReveal}
      />
    ));
    await settle();
    const style = (code: string) => container.querySelector(`tr[data-id="${code}"] td[data-column="style"]`)!;
    expect(text(style('B-1'))).not.toContain('IPA');
    fireEvent.click(style('B-1').querySelector('button')!);
    expect(onReveal).toHaveBeenCalledWith(batches[0], 'style');
    await settle();
    expect(text(style('B-1'))).toContain('IPA');
    expect(text(style('B-2'))).not.toContain('Stout');
  });

  test('a row expands into its details with onExpand', async () => {
    const [open, setOpen] = createSignal<string[]>([]);
    const onExpand = vi.fn((row: Batch, expanded: boolean) => setOpen(expanded ? [row.code] : []));
    const { container } = render(() => (
      <dataComponents.DataTable
        label="Batches"
        rows={batches}
        rowId={(b) => b.code}
        rowLabel={(b) => b.code}
        columns={columns}
        expansion={(b) => <p class="details">Readings of {b.code}</p>}
        expanded={(b) => open().includes(b.code)}
        onExpand={onExpand}
      />
    ));
    await settle();
    expect(container.querySelector('.details')).toBeNull();
    const toggle = container.querySelector<HTMLElement>('tr[data-id="B-2"] [aria-expanded]')!;
    expect(toggle.getAttribute('aria-expanded')).toBe('false');
    fireEvent.click(toggle);
    expect(onExpand).toHaveBeenCalledWith(batches[1], true);
    await settle();
    expect(text(container.querySelector('tr[data-part="expansion"][data-for="B-2"] .details')!)).toBe('Readings of B-2');
  });

  test('the selection: "select all matching" once the page is selected', async () => {
    const onAll = vi.fn();
    const { container } = render(() => (
      <dataComponents.DataTable
        label="Batches"
        rows={batches}
        rowId={(b) => b.code}
        rowLabel={(b) => b.code}
        columns={columns}
        selection={{
          label: (id) => `Select ${id}`,
          selected: new Set(['B-1', 'B-2']),
          onToggle: () => {},
          onToggleAll: () => {},
          allSelected: true,
          someSelected: true,
          moreMatching: true,
          matchingCount: 12,
          onSelectAllMatching: onAll,
        }}
      />
    ));
    await settle();
    const offer = Array.from(container.querySelectorAll('button')).find((b) => b.textContent?.includes('Select all 12 matching'))!;
    fireEvent.click(offer);
    expect(onAll).toHaveBeenCalledTimes(1);
  });

  test('movedColumns applies a column move to every column and leaves out the hidden ones', () => {
    const cols = [
      { column: { id: 'a' }, hidden: false },
      { column: { id: 'b' }, hidden: false },
      { column: { id: 'c' }, hidden: true },
    ];
    expect(movedColumns(cols, { id: 'a', target: 'b', position: 'after' })).toEqual(['b', 'a']);
    expect(movedColumns(cols, { id: 'b', target: 'a', position: 'before' })).toEqual(['b', 'a']);
    expect(movedColumns(cols, { id: 'a', target: null, position: 'last' })).toEqual(['b', 'a']);
    expect(movedColumns(cols, { id: 'c', target: 'a', position: 'before' })).toEqual(['a', 'b']);
  });

  test('a grid: onEditCell, the editor of the cells in edit mode, selection, rowMeta and rowActions', async () => {
    const onEditCell = vi.fn();
    const onToggle = vi.fn();
    const { container } = render(() => (
      <dataComponents.DataTable
        label="Batches"
        rows={batches}
        rowId={(b) => b.code}
        rowLabel={(b) => `Batch ${b.code}`}
        columns={columns}
        grid
        onEditCell={onEditCell}
        editor={(b, col) => (b.code === 'B-2' && col === 'style' ? <input class="ed" /> : null)}
        rowMeta={(b) => <i class="meta">{b.code}</i>}
        rowActions={(b) => <button class="act">{b.code}</button>}
        selection={{ label: (id) => `Select ${id}`, selected: new Set(['B-1']), onToggle }}
      />
    ));
    await settle();
    expect(container.querySelector('table')!.getAttribute('role')).toBe('grid');
    expect(container.querySelector('tr[data-id="B-2"] td[data-column="style"]')!.hasAttribute('data-editing')).toBe(true);
    expect(container.querySelector('tr[data-id="B-2"] td[data-column="style"] input.ed')).toBeTruthy();
    expect(container.querySelector('tr[data-id="B-1"] td[data-column="style"] input.ed')).toBeNull();
    const box = container.querySelector<HTMLInputElement>('tr[data-id="B-1"] input[data-part="select"]')!;
    expect(box.checked).toBe(true);
    expect(box.getAttribute('aria-label')).toBe('Select B-1');
    fireEvent.click(box);
    expect(onToggle).toHaveBeenCalledWith('B-1');
    expect(text(container.querySelector('tr[data-id="B-2"] td[data-column="code"] .meta')!)).toBe('B-2');
    expect(text(container.querySelector('tr[data-id="B-1"] td[data-part="actions-cell"] .act')!)).toBe('B-1');
    fireEvent.dblClick(container.querySelector('tr[data-id="B-1"] td[data-column="style"]')!);
    expect(onEditCell).toHaveBeenCalledWith(batches[0], 'style');
  });

  test('newRow is a row of the table, above the rows', async () => {
    const { container } = render(() => (
      <dataComponents.DataTable
        label="Batches"
        rows={batches}
        rowId={(b) => b.code}
        rowLabel={(b) => b.code}
        columns={columns}
        newRow={<input class="new" />}
      />
    ));
    await settle();
    const input = container.querySelector('table input.new')!;
    expect(input).toBeTruthy();
    const rows = Array.from(container.querySelectorAll('tbody tr'));
    expect(rows.indexOf(input.closest('tr')!)).toBeLessThan(rows.indexOf(container.querySelector('tr[data-id="B-1"]')!));
  });
});
