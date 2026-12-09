// The adapters of the filters group: FilterBar, FilterEditor, FilterBuilder,
// ValueInput, SortMenu and PresetMenu of the contract, rendered by the
// generated Pyro components. They map the callbacks of the items to events
// with an id, `operators(field)` to the operators of each field, and
// `search(field, text)` to the `search` event and the options of the
// field. An optional callback is passed only when it is set: the Pyro
// component shows its button only when the event has a handler.
//
// The Pyro filter components take the values as text (`value`, or `values`
// for an operator that is `multiple`), and the editor and the builder are
// controlled: the adapters keep their drafts, and give the contract typed
// values (a number field gives a number, a boolean field a boolean).

import { createMemo, createSignal, For } from 'solid-js';
import {
  FilterBar as PyroFilterBar,
  FilterChip as PyroFilterChip,
  FilterBuilder as PyroFilterBuilder,
  FilterEditor as PyroFilterEditor,
  PresetMenu as PyroPresetMenu,
  SortMenu as PyroSortMenu,
  ValueInput as PyroValueInput,
  type FilterBuilderProps as PyroFilterBuilderProps,
} from '@pyro/solid';
import type {
  FilterBarProps,
  FilterBuilderGroup,
  FilterBuilderProps,
  FilterBuilderRow,
  FilterEditorProps,
  FilterField,
  FilterOperator,
  FilterSearch,
  PresetMenuProps,
  PyroComponents,
  SelectOption,
  SortMenuProps,
  ValueInputProps,
} from '../components';

/** A number field gives a number, a boolean field a boolean; the inputs give text. */
export function coerceValue(type: string | undefined, value: unknown): unknown {
  if (Array.isArray(value)) return value.map((v) => coerceValue(type, v));
  if (value === '' || value === null || value === undefined) return null;
  if (type === 'boolean') return value === true || value === 'true' ? true : value === false || value === 'false' ? false : value;
  if (type !== 'integer' && type !== 'float') return value;
  const n = Number(value);
  return Number.isFinite(n) ? n : value;
}

/** A value of the contract as the text of a Pyro input: `value`, or `values` for a list. */
export function valueText(value: unknown): { value: string | undefined; values: string[] } {
  if (Array.isArray(value)) return { value: undefined, values: value.filter((v) => v !== null && v !== undefined).map(String) };
  if (value === null || value === undefined || value === '') return { value: undefined, values: [] };
  return { value: String(value), values: [String(value)] };
}

/** The text of a Pyro input as a value of the contract: the list with `multiple`, else the value. */
function textValue(type: string | undefined, multiple: boolean, detail: { value?: string | undefined; values: string[] }): unknown {
  return multiple ? coerceValue(type, detail.values) : coerceValue(type, detail.value);
}

/** The options of the contract (a `null` description) as the options of a Pyro component. */
const pyroOptions = (options: SelectOption[]) =>
  options.map((option) => ({
    value: option.value,
    label: option.label,
    description: option.description ?? undefined,
    count: option.count ?? undefined,
  }));

/** The options of a field, with the records that a search found before (by value, so the chosen ones keep their labels). */
function mergeOptions(given: SelectOption[] | undefined, found: SelectOption[] | undefined): SelectOption[] {
  const byValue = new Map<string, SelectOption>();
  for (const option of [...(found ?? []), ...(given ?? [])]) byValue.set(String(option.value), option);
  return [...byValue.values()];
}

/**
 * The fields of FilterEditor and FilterBuilder, with their operators, and
 * the relationship search: the `search` event of a field calls the
 * contract's `search`, and the records it finds stay in the options of that
 * field.
 */
function useFields(props: { fields: FilterField[]; operators: (field: FilterField) => FilterOperator[]; search?: FilterSearch }) {
  const [found, setFound] = createSignal<Record<string, SelectOption[]>>({});
  // A memo: the Pyro components render the fields with a `For` by reference,
  // so new objects on each read would replace the inputs of the conditions;
  // a field that did not change (a count of another came in) keeps its object.
  type PyroField = { key: string; label: string; type: string; options: ReturnType<typeof pyroOptions>; operators: { id: string; label: string; valueless?: boolean; multiple?: boolean }[] };
  let last = new Map<string, { text: string; field: PyroField }>();
  const fields = createMemo(() => {
    const next = new Map<string, { text: string; field: PyroField }>();
    const out = props.fields.map((field) => {
      const made: PyroField = {
        key: field.key,
        label: field.label,
        type: field.type,
        options: pyroOptions(mergeOptions(field.options, found()[field.key])),
        operators: props.operators(field).map((o) => ({ id: o.id, label: o.label, valueless: o.valueless, multiple: o.multiple })),
      };
      const text = JSON.stringify(made);
      const kept = last.get(field.key);
      const chosen = kept && kept.text === text ? kept.field : made;
      next.set(field.key, { text, field: chosen });
      return chosen;
    });
    last = next;
    return out;
  });
  const onSearch = (d: { field: string; query: string }) => {
    const field = props.fields.find((f) => f.key === d.field);
    if (!field || !props.search) return;
    void props.search(field, d.query ?? '').then((options) =>
      setFound((current) => ({ ...current, [field.key]: mergeOptions(options, current[field.key]) })),
    );
  };
  const fieldOf = (key: string | null | undefined) => props.fields.find((f) => f.key === key);
  const typeOf = (key: string | null | undefined) => fieldOf(key)?.type;
  /** The operator `operator` of the field `key` takes a list. */
  const multiple = (key: string | null | undefined, operator: string | null | undefined) => {
    const field = fieldOf(key);
    return Boolean(field && props.operators(field).find((o) => o.id === operator)?.multiple);
  };
  return { fields, onSearch, typeOf, multiple };
}

function ValueInput(props: ValueInputProps) {
  const [found, setFound] = createSignal<SelectOption[]>([]);
  return (
    <PyroValueInput
      id={props.id}
      type={props.field.type}
      options={pyroOptions(mergeOptions(props.field.options, found()))}
      multiple={Boolean(props.operator.multiple)}
      value={valueText(props.value).value}
      values={valueText(props.value).values}
      label={props.label}
      onChange={(d) => props.onChange(textValue(props.field.type, Boolean(props.operator.multiple), d))}
      onSearch={(d) => {
        if (props.search) void props.search(d.query ?? '').then((options) => setFound((current) => mergeOptions(options, current)));
      }}
    />
  );
}

/** The element that an event of the bar names as its anchor. */
const anchorOf = (id: string | null | undefined): HTMLElement => document.getElementById(id ?? '') as HTMLElement;

/** The chips become `FilterChip` children; the bar sends their events with the chip's id. */
function FilterBar(props: FilterBarProps) {
  const chip = (id: string) => props.chips.find((c) => c.id === id);
  return (
    <PyroFilterBar
      quick={props.quick.map((q) => ({ id: q.id, label: q.label, active: q.active }))}
      onChipEdit={(d) => chip(d.id)?.onEdit?.(anchorOf(d.anchorId))}
      onChipRemove={(d) => chip(d.id)?.onRemove()}
      onQuickSelect={(d) => props.quick.find((q) => q.id === d.id)?.onSelect(anchorOf(d.anchorId))}
      onAdd={(d) => props.onAdd(anchorOf(d.anchorId))}
      onAdvanced={props.onAdvanced ? () => props.onAdvanced?.() : undefined}
      onClearAll={props.onClearAll ? () => props.onClearAll?.() : undefined}
      presets={props.presets}
      sort={props.sort}
      extra={props.extra}
    >
      <For each={props.chips}>
        {(c) => (
          <PyroFilterChip
            value={c.id}
            label={c.label}
            group={Boolean(c.group)}
            error={c.error ?? undefined}
            href={c.href ?? undefined}
            editable={Boolean(c.onEdit)}
          />
        )}
      </For>
    </PyroFilterBar>
  );
}

interface EditorDraft {
  field: string | undefined;
  operator: string | undefined;
  value: string | undefined;
  values: string[];
}

const draftOf = (value: FilterEditorProps['value']): EditorDraft => ({
  field: value?.field,
  operator: value?.operator,
  ...valueText(value?.value),
});

/** The draft of the predicate is the adapter's: it starts from `value`, and each `change` of the editor replaces it. */
function FilterEditor(props: FilterEditorProps) {
  const fields = useFields(props);
  const [draft, setDraft] = createSignal<EditorDraft>(() => draftOf(props.value));
  // The caller learns the chosen field: when the editor opens, and when it changes.
  let told: string | null | undefined;
  const tell = (field: string | null | undefined) => {
    const next = field || null;
    if (next === told) return;
    told = next;
    props.onField?.(next);
  };
  tell(draftOf(props.value).field);
  return (
    <PyroFilterEditor
      fields={fields.fields()}
      field={draft().field}
      operator={draft().operator}
      value={draft().value}
      values={draft().values}
      error={props.error ?? undefined}
      onSearch={fields.onSearch}
      onChange={(d) => {
        setDraft({ field: d.field, operator: d.operator, value: d.value, values: d.values });
        tell(d.field);
      }}
      onApply={(d) =>
        props.onApply({ field: d.field, operator: d.operator, value: textValue(fields.typeOf(d.field), fields.multiple(d.field, d.operator), d) })
      }
      onCancel={() => props.onCancel()}
    />
  );
}

/** A node of the Pyro FilterBuilder: the tree of the contract as a list, each node with its parent's id. */
type BuilderNode = NonNullable<PyroFilterBuilderProps['value']>[number];

const MODES = {
  and: { plain: 'all', negated: 'not_all' },
  or: { plain: 'any', negated: 'none' },
} as const;

/** The tree of the contract as the nodes of the Pyro FilterBuilder. */
function toNodes(group: FilterBuilderGroup, parent?: string, out: BuilderNode[] = []): BuilderNode[] {
  out.push({ id: group.id, parent, kind: 'group', mode: MODES[group.operator][group.negated ? 'negated' : 'plain'], values: [] });
  for (const child of group.children ?? []) {
    if (child.kind === 'group') toNodes(child, group.id, out);
    else
      out.push({
        id: child.id,
        parent: group.id,
        kind: 'condition',
        field: child.field ?? undefined,
        operator: child.operator ?? undefined,
        ...valueText(child.value),
        error: child.error ?? undefined,
      });
  }
  return out;
}

/** The nodes of the Pyro FilterBuilder as the tree of the contract, with typed values. */
function fromNodes(
  nodes: BuilderNode[],
  fields: { typeOf: (key: string | undefined) => string | undefined; multiple: (key: string | undefined, op: string | undefined) => boolean },
): FilterBuilderGroup {
  const childrenOf = (id: string) => nodes.filter((node) => node.parent === id);
  const group = (node: BuilderNode): FilterBuilderGroup => ({
    kind: 'group',
    id: node.id,
    operator: node.mode === 'any' || node.mode === 'none' ? 'or' : 'and',
    negated: node.mode === 'none' || node.mode === 'not_all',
    children: childrenOf(node.id).map((child) => (child.kind === 'group' ? group(child) : row(child))),
  });
  const row = (node: BuilderNode): FilterBuilderRow => ({
    kind: 'row',
    id: node.id,
    field: node.field ?? null,
    operator: node.operator ?? null,
    value: textValue(fields.typeOf(node.field), fields.multiple(node.field, node.operator), node),
    error: node.error ?? null,
  });
  const root = nodes.find((node) => node.parent === undefined && node.kind === 'group');
  return root ? group(root) : { kind: 'group', id: 'root', operator: 'and', negated: false, children: [] };
}

/** Two nodes with the same content. */
function sameNode(a: BuilderNode, b: BuilderNode): boolean {
  return (
    a.id === b.id &&
    a.parent === b.parent &&
    a.kind === b.kind &&
    a.mode === b.mode &&
    a.field === b.field &&
    a.operator === b.operator &&
    a.value === b.value &&
    a.error === b.error &&
    a.values.length === b.values.length &&
    a.values.every((v, i) => v === b.values[i])
  );
}

/**
 * The tree keeps the nodes that did not change (the Pyro FilterBuilder
 * renders them with a `For` by reference): an edit of one condition leaves
 * the inputs of the others in place, with their focus.
 */
function FilterBuilder(props: FilterBuilderProps) {
  const fields = useFields(props);
  let previous = new Map<string, BuilderNode>();
  const nodes = createMemo(() => {
    const next = new Map<string, BuilderNode>();
    const out = toNodes(props.value).map((node) => {
      const old = previous.get(node.id);
      const kept = old && sameNode(old, node) ? old : node;
      next.set(node.id, kept);
      return kept;
    });
    previous = next;
    return out;
  });
  return (
    <PyroFilterBuilder
      fields={fields.fields()}
      value={nodes()}
      error={props.error ?? undefined}
      onSearch={fields.onSearch}
      onChange={(d) => props.onChange(fromNodes(d.value, fields))}
      onApply={() => props.onApply()}
      onCancel={() => props.onCancel()}
      presets={props.presets}
    />
  );
}

function SortMenu(props: SortMenuProps) {
  return (
    <PyroSortMenu
      fields={props.fields}
      value={props.value}
      manualActive={Boolean(props.manualOrder?.active)}
      onChange={(d) => props.onChange(d.value)}
      onManualSelect={props.manualOrder ? () => props.manualOrder?.onSelect() : undefined}
    />
  );
}

/**
 * The presets of the contract are one list: the user's own have no
 * `owner` (My presets); the shared ones of others have one (an empty owner
 * when the contract gives none, so they stay in the shared group).
 */
function PresetMenu(props: PresetMenuProps) {
  const all = () => [
    ...props.presets.map((p) => ({ id: p.id, name: p.name, shared: Boolean(p.shared), canChange: Boolean(p.canChange) })),
    ...(props.sharedPresets ?? []).map((p) => ({
      id: p.id,
      name: p.name,
      owner: p.owner ?? '',
      shared: true,
      canChange: Boolean(p.canChange),
    })),
  ];
  const active = () => [...props.presets, ...(props.sharedPresets ?? [])].find((p) => p.active);
  return (
    <PyroPresetMenu
      presets={all()}
      active={active()?.id}
      changed={Boolean(active()?.changed)}
      deleteConfirm={props.deleteConfirm ?? undefined}
      canShare={Boolean(props.canShare)}
      onApply={(d) => props.onApply(d.id)}
      onSave={props.onSave ? (d) => props.onSave?.(d.name, { interactive: d.interactive, shared: d.shared }) : undefined}
      onUpdate={props.onUpdate ? (d) => props.onUpdate?.(d.id) : undefined}
      onRename={props.onRename ? (d) => props.onRename?.(d.id, d.name) : undefined}
      onDelete={props.onDelete ? (d) => props.onDelete?.(d.id) : undefined}
      onShare={props.onShare ? (d) => props.onShare?.(d.id, d.shared) : undefined}
    />
  );
}

export const filtersComponents = {
  FilterBar,
  FilterEditor,
  FilterBuilder,
  ValueInput,
  SortMenu,
  PresetMenu,
} satisfies Partial<PyroComponents>;
