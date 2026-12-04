// The filters group: the adapters of FilterBar, SortMenu, PresetMenu,
// ValueInput, FilterEditor and FilterBuilder for pyro_maniac_solid, and the
// value conversions between the contract (typed values, a tree) and the
// Pyro components (text values, a flat list of nodes). The behaviour of
// the generated components themselves is tested in pyro_components.
import { beforeAll, describe, expect, test } from 'vitest';
import { render, fireEvent } from './support/render';
import { createSignal, flush } from 'solid-js';
import { FilterBar, FilterChip } from '@pyro/solid';
import { coerceValue, filtersComponents, valueText } from '../src/pyro/filters';

import type { FilterBuilderGroup, SortItem } from '../src/components';

// jsdom has no `scrollIntoView` (the field list of the editor). (The popover
// API is the polyfill of `test/support/popover.ts`.)
beforeAll(() => {
  if (typeof Element.prototype.scrollIntoView !== 'function') Element.prototype.scrollIntoView = () => {};
});

/** The text of the `<label for>` of a control. */
const labelText = (root: HTMLElement, control: HTMLElement) => root.querySelector(`label[for="${control.id}"]`)?.textContent ?? null;

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));
const settle = async () => {
  flush();
  await tick();
  flush();
};

const filterFields = [
  {
    key: 'status',
    label: 'Status',
    type: 'enum',
    options: [
      { value: 'open', label: 'Open' },
      { value: 'closed', label: 'Closed', description: null },
    ],
    operators: [
      { id: 'eq', label: 'is' },
      { id: 'in', label: 'is any of', multiple: true },
      { id: 'empty', label: 'is empty', valueless: true },
    ],
  },
  { key: 'abv', label: 'ABV', type: 'integer', operators: [{ id: 'gt', label: 'is above' }] },
  {
    key: 'name',
    label: 'Name',
    type: 'string',
    operators: [
      { id: 'contains', label: 'contains' },
      { id: 'is', label: 'is' },
      { id: 'empty', label: 'is empty', valueless: true },
    ],
  },
];
const contractFields = filterFields.map(({ operators: _o, ...f }) => f);
const operators = (field: { key: string }) => filterFields.find((f) => f.key === field.key)!.operators;

/** The native control of the value input of the editor, or of a builder condition. */
const valueControl = (root: ParentNode, node?: string) =>
  root.querySelector<HTMLInputElement>(
    node ? `[data-part="value"][data-node="${node}"] input, [data-part="value"][data-node="${node}"] select` : '[data-part="value"] input, [data-part="value"] select',
  );

describe('the value conversions', () => {
  test('coerceValue: numbers and booleans from text; empty is null', () => {
    expect(coerceValue('integer', '6')).toBe(6);
    expect(coerceValue('float', ['1.5', '2'])).toEqual([1.5, 2]);
    expect(coerceValue('decimal', '5.2')).toBe('5.2');
    expect(coerceValue('boolean', 'true')).toBe(true);
    expect(coerceValue('boolean', 'false')).toBe(false);
    expect(coerceValue('string', '')).toBe(null);
    expect(coerceValue('integer', undefined)).toBe(null);
  });

  test('valueText: the text of a value, or of a list', () => {
    expect(valueText(4)).toEqual({ value: '4', values: ['4'] });
    expect(valueText(true)).toEqual({ value: 'true', values: ['true'] });
    expect(valueText(['a', null, 'b'])).toEqual({ value: undefined, values: ['a', 'b'] });
    expect(valueText(null)).toEqual({ value: undefined, values: [] });
  });
});

describe('FilterBar', () => {
  test('a search landmark with the chips, an error and the end slots', () => {
    const { container } = render(() => (
      <FilterBar id="fb" sort={<button>Sort</button>}>
        <FilterChip value="a" label="Status is Fermenting" editable />
        <FilterChip value="b" label="Style is IPA" error="Unknown style" />
      </FilterBar>
    ));
    expect(container.querySelector('[role="search"]')!.getAttribute('aria-label')).toBe('Filters');
    const bodies = container.querySelectorAll('[data-part="body"]');
    expect(bodies.length).toBe(2);
    expect(bodies[0].tagName).toBe('BUTTON');
    expect(bodies[1].tagName).toBe('SPAN');
    expect(container.querySelector('[data-part="end"]')!.textContent).toContain('Sort');
  });

  test('the adapter: chip callbacks with their anchor, quick chips, + Filter, Advanced and Clear all', () => {
    const log: unknown[] = [];
    const { container } = render(() => (
      <filtersComponents.FilterBar
        chips={[
          { id: 'a', label: 'Status is open', onEdit: (anchor) => log.push(['edit', anchor]), onRemove: () => log.push(['remove', 'a']) },
          { id: 'b', label: 'Fixed', error: null, href: null, onRemove: () => log.push(['remove', 'b']) },
        ]}
        quick={[{ id: 'q', label: 'Mine', active: true, onSelect: (anchor) => log.push(['quick', anchor]) }]}
        onAdd={(anchor) => log.push(['add', anchor])}
        onClearAll={() => log.push(['clear'])}
      />
    ));
    const body = container.querySelector('button[data-part="body"]')!;
    fireEvent.click(body);
    expect(log.at(-1)).toEqual(['edit', body]);
    // A chip without onEdit is not a button.
    expect(container.querySelector('.pyro-filter-chip[data-value="b"] span[data-part="body"]')).not.toBeNull();
    fireEvent.click(container.querySelectorAll('[data-part="remove"]')[1]);
    expect(log.at(-1)).toEqual(['remove', 'b']);
    const quick = container.querySelector('[data-part="quick-chip"]')!;
    expect(quick.getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(quick);
    expect(log.at(-1)).toEqual(['quick', quick]);
    const add = container.querySelector('[data-part="add"]')!;
    fireEvent.click(add);
    expect(log.at(-1)).toEqual(['add', add]);
    expect(container.querySelector('[data-part="advanced"]')).toBeNull();
    fireEvent.click(container.querySelector('[data-part="clear"]')!);
    expect(log.at(-1)).toEqual(['clear']);
  });
});

describe('SortMenu', () => {
  test('the adapter: onChange with the whole sort, and manualOrder', async () => {
    const changes: SortItem[][] = [];
    let manual = 0;
    const { container } = render(() => (
      <filtersComponents.SortMenu
        fields={[
          { key: 'name', label: 'Name' },
          { key: 'abv', label: 'ABV' },
        ]}
        value={[{ key: 'name', direction: 'asc' }]}
        onChange={(v) => changes.push(v)}
        manualOrder={{ active: false, onSelect: () => manual++ }}
      />
    ));
    await settle();
    expect(container.querySelector('[data-part="trigger"]')!.textContent).toContain('Name');
    fireEvent.click(container.querySelector('[data-part="add"]')!);
    expect(changes).toEqual([
      [
        { key: 'name', direction: 'asc' },
        { key: 'abv', direction: 'asc' },
      ],
    ]);
    fireEvent.click(container.querySelector('[data-part="manual"]')!);
    expect(manual).toBe(1);
  });

  test('without manualOrder there is no Manual order', async () => {
    const { container } = render(() => <filtersComponents.SortMenu fields={[{ key: 'name', label: 'Name' }]} value={[]} onChange={() => {}} />);
    await settle();
    expect(container.querySelector('[data-part="manual"]')).toBeNull();
  });
});

describe('PresetMenu', () => {
  test('the adapter: mine and shared presets in their groups; the trigger shows the active one', async () => {
    const mine = [{ id: 'p1', name: 'Mine', active: true, changed: true, canChange: true }];
    const theirs = [{ id: 'p3', name: 'Theirs', active: false, owner: 'Ada' }];
    const { container } = render(() => <filtersComponents.PresetMenu presets={mine} sharedPresets={theirs} onApply={() => {}} />);
    await settle();
    const trigger = container.querySelector('[data-part="trigger"]')!;
    expect(trigger.querySelector('[data-part="summary"]')!.textContent).toContain('Mine');
    expect(trigger.querySelector('[data-part="summary-changed"]')).toBeTruthy();
    const groups = [...container.querySelectorAll('[data-part="group"]')];
    expect(groups.map((g) => g.getAttribute('data-kind'))).toEqual(['mine', 'shared']);
    expect([...groups[0].querySelectorAll('[data-preset]')].map((p) => p.getAttribute('data-preset'))).toEqual(['p1']);
    expect([...groups[1].querySelectorAll('[data-preset]')].map((p) => p.getAttribute('data-preset'))).toEqual(['p3']);
    expect(groups[1].querySelector('[data-part="owner"]')!.textContent).toContain('Ada');
    expect(container.querySelector('[data-preset="p1"] [data-part="apply"]')!.getAttribute('aria-current')).toBe('true');
  });

  test('the adapter: positional callbacks; Save and Manage only with their callbacks', async () => {
    const log: unknown[] = [];
    const presets = [{ id: 'p1', name: 'Mine', active: false, canChange: true }];
    const { container } = render(() => (
      <filtersComponents.PresetMenu
        presets={presets}
        canShare
        onApply={(id) => log.push(['apply', id])}
        onSave={(name, options) => log.push(['save', name, options])}
        onShare={(id, shared) => log.push(['share', id, shared])}
      />
    ));
    await settle();
    expect(container.querySelector('[data-part="rename"]')).toBeNull();
    fireEvent.click(container.querySelector('[data-part="share-toggle"]')!);
    expect(log.at(-1)).toEqual(['share', 'p1', true]);
    fireEvent.click(container.querySelector('[data-part="save-open"]')!);
    flush();
    const input = container.querySelector<HTMLInputElement>('[data-part="name-input"]')!;
    input.value = 'New';
    fireEvent.input(input);
    fireEvent.click(container.querySelector('[data-part="save-button"]')!);
    expect(log.at(-1)).toEqual(['save', 'New', { interactive: true, shared: false }]);

    const other = render(() => <filtersComponents.PresetMenu presets={presets} onApply={() => {}} />);
    await settle();
    expect(other.container.querySelector('[data-part="save-open"]')).toBeNull();
    expect(other.container.querySelector('[data-part="manage"]')).toBeNull();
  });
});

describe('ValueInput', () => {
  test('the adapter: field, operator, value and a typed onChange', async () => {
    const changes: unknown[] = [];
    const [value, setValue] = createSignal<unknown>(2);
    const { container } = render(() => (
      <filtersComponents.ValueInput
        id="v"
        field={{ key: 'abv', label: 'ABV', type: 'integer' }}
        operator={{ id: 'gt', label: 'is above' }}
        value={value()}
        label="Value of ABV"
        onChange={(v) => {
          changes.push(v);
          setValue(v);
        }}
      />
    ));
    await settle();
    const input = container.querySelector<HTMLInputElement>('input')!;
    expect(input.type).toBe('number');
    expect(input.value).toBe('2');
    expect(labelText(container, input)).toBe('Value of ABV');
    input.value = '3';
    fireEvent.input(input);
    flush();
    expect(changes).toEqual([3]);
    expect(container.querySelector('input')).toBe(input);
  });

  test('a multiple operator gives a list', async () => {
    const changes: unknown[] = [];
    const { container } = render(() => (
      <filtersComponents.ValueInput
        field={contractFields[0]}
        operator={{ id: 'in', label: 'is any of', multiple: true }}
        value={['open']}
        label="Value of Status"
        onChange={(v) => changes.push(v)}
      />
    ));
    await settle();
    const boxes = container.querySelectorAll<HTMLInputElement>('input[type="checkbox"]');
    expect([...boxes].map((b) => b.checked)).toEqual([true, false]);
    fireEvent.click(boxes[1]);
    expect(changes.at(-1)).toEqual(['open', 'closed']);
  });
});

describe('FilterEditor', () => {
  test('the adapter: operators(field), the draft, numbers and onApply', async () => {
    const applied: unknown[] = [];
    let cancelled = 0;
    const { container } = render(() => (
      <filtersComponents.FilterEditor
        fields={contractFields}
        operators={operators}
        value={{ field: 'abv', operator: 'gt', value: 4 }}
        error={null}
        onApply={(v) => applied.push(v)}
        onCancel={() => cancelled++}
      />
    ));
    await settle();
    expect(container.querySelector('[data-part="field-name"]')!.textContent).toBe('ABV');
    expect(container.querySelector<HTMLSelectElement>('[data-part="operator"]')!.value).toBe('gt');
    const input = valueControl(container)!;
    expect(input.type).toBe('number');
    expect(input.value).toBe('4');
    input.value = '6';
    fireEvent.input(input);
    flush();
    // The draft is the adapter's: the input keeps its place and its text.
    expect(valueControl(container)).toBe(input);
    expect(input.value).toBe('6');
    fireEvent.click(container.querySelector('[data-part="actions"] [data-part="apply"]')!);
    expect(applied).toEqual([{ field: 'abv', operator: 'gt', value: 6 }]);
    fireEvent.click(container.querySelector('[data-part="actions"] [data-part="cancel"]')!);
    expect(cancelled).toBe(1);
  });

  test('the adapter: a new predicate picks a field and an operator; a list for a multiple operator', async () => {
    const applied: unknown[] = [];
    const { container } = render(() => (
      <filtersComponents.FilterEditor fields={contractFields} operators={operators} onApply={(v) => applied.push(v)} onCancel={() => {}} />
    ));
    await settle();
    expect(container.querySelector<HTMLElement>('[data-part="picker"]')!.hidden).toBe(false);
    fireEvent.click(container.querySelector('[data-part="option"][data-value="status"]')!);
    await settle();
    const operator = container.querySelector<HTMLSelectElement>('[data-part="operator"]')!;
    operator.value = 'in';
    fireEvent.change(operator);
    await settle();
    const boxes = container.querySelectorAll<HTMLInputElement>('[data-part="value"] input[type="checkbox"]');
    expect(boxes.length).toBe(2);
    fireEvent.click(boxes[1]);
    await settle();
    fireEvent.click(container.querySelector('[data-part="actions"] [data-part="apply"]')!);
    expect(applied).toEqual([{ field: 'status', operator: 'in', value: ['closed'] }]);
  });

  test('the adapter: search(field, text) fills the options of a relationship', async () => {
    const searched: unknown[] = [];
    const fields = [{ key: 'brewer', label: 'Brewer', type: 'relationship', options: [{ value: 'u1', label: 'Ada' }] }];
    const { container } = render(() => (
      <filtersComponents.FilterEditor
        fields={fields}
        operators={() => [{ id: 'eq', label: 'is' }]}
        value={{ field: 'brewer', operator: 'eq', value: 'u1' }}
        search={async (field, text) => {
          searched.push([field.key, text]);
          return [{ value: 'u2', label: 'Grace' }];
        }}
        onApply={() => {}}
        onCancel={() => {}}
      />
    ));
    await settle();
    const input = container.querySelector<HTMLInputElement>('[data-part="value"] [role="combobox"]')!;
    input.value = 'gr';
    fireEvent.input(input);
    await new Promise((resolve) => setTimeout(resolve, 400));
    flush();
    expect(searched).toContainEqual(['brewer', 'gr']);
  });
});

describe('FilterBuilder', () => {
  test('the adapter: the tree as nodes; onChange with the new tree and typed values', async () => {
    const [tree, setTree] = createSignal<FilterBuilderGroup>({
      kind: 'group',
      id: 'root',
      operator: 'and',
      negated: false,
      children: [
        { kind: 'row', id: 'r1', field: 'name', operator: 'contains', value: 'ipa' },
        {
          kind: 'group',
          id: 'g1',
          operator: 'or',
          negated: true,
          children: [{ kind: 'row', id: 'r2', field: 'abv', operator: 'gt', value: 5, error: 'Too high' }],
        },
      ],
    });
    let applied = 0;
    const { container } = render(() => (
      <filtersComponents.FilterBuilder
        fields={contractFields}
        operators={operators}
        value={tree()}
        onChange={setTree}
        onApply={() => applied++}
        onCancel={() => {}}
      />
    ));
    await settle();
    expect(container.querySelector('[data-part="group"][data-node="root"]')!.getAttribute('data-mode')).toBe('all');
    expect(container.querySelector('[data-part="group"][data-node="g1"]')!.getAttribute('data-mode')).toBe('none');
    expect(container.querySelector('[data-part="condition"][data-node="r2"]')!.getAttribute('data-invalid')).toBe('true');
    const first = valueControl(container, 'r1')!;
    expect(first.value).toBe('ipa');
    first.value = 'stout';
    fireEvent.input(first);
    await settle();
    expect(tree().children[0]).toMatchObject({ kind: 'row', id: 'r1', field: 'name', operator: 'contains', value: 'stout' });
    // The component renders the conditions again on each change (and
    // restores the focus by id); the values come back from the tree.
    expect(valueControl(container, 'r1')!.value).toBe('stout');
    const second = valueControl(container, 'r2')!;
    expect(second.value).toBe('5');
    second.value = '7';
    fireEvent.input(second);
    await settle();
    const group = tree().children[1] as FilterBuilderGroup;
    expect(group).toMatchObject({ kind: 'group', id: 'g1', operator: 'or', negated: true });
    expect(group.children[0]).toMatchObject({ kind: 'row', id: 'r2', value: 7 });
    expect(valueControl(container, 'r1')!.value).toBe('stout');
    expect(valueControl(container, 'r2')!.value).toBe('7');
    fireEvent.click(container.querySelector('[data-part="actions"] [data-part="apply"]')!);
    expect(applied).toBe(1);
  });
});
