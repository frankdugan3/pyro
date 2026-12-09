// The conditions of a FilterBar with `:pm-bind` (PyroManiac.Template.Ash.Lists):
// the chips of its conditions, and the editor that adds and edits one.
//
//   <FilterBar value={f.value()} onAdd={f.on().add} onChipEdit={f.on().chipEdit} ...
//     editor={<PyroManiacFilterEditor editor={f.editor()} />}>
//     <For each={f.chips()}>{(chip) => <FilterChip value={chip.id} label={chip.label} editable={chip.editable} />}</For>
//   </FilterBar>
//
// The fields of the editor are the read's filter fields that the lowering
// gives a `type` (their `expose`), labelled; the operators are those of the
// flat URL form of the filter (`?f[volume][greater_than]=10`), by the type of
// the field. A condition's id is its field and its operator
// (`volume:greater_than`): a field has one condition per operator, and a new
// condition replaces the one of its field and operator. The editor renders through the app's
// components (`Popover` and `FilterEditor` of `PyroComponents`), and the
// records of a relationship field come from its read, by RPC, with the
// actor's session.

import { createMemo, createSignal, onCleanup, Show, untrack } from 'solid-js';
import { createAggregate } from './grouped';
import type { JSX } from '@solidjs/web';
import { usePyro, type PyroManiacContextValue } from './context';
import { englishMessages, useMessages, type MessageKey } from './messages';
import type { FilterField, FilterOperator, SelectOption } from './components';
import { conditionId, type FilterBarValue, type FilterNode, type ListFilterField } from './list';

/** A chip of the bar: a condition at the top of the filter, or a group of conditions. */
export interface FilterChipView {
  id: string;
  label: string;
  editable: boolean;
  group: boolean;
  error?: string;
}

/** A condition of the editor: its field, its operator and its value (a list for `in`). */
export interface EditedCondition {
  field: string;
  operator: string;
  value: unknown;
}

/** What `PyroManiacFilterEditor` renders: the open editor, its fields, and what it does. */
export interface ConditionEditor {
  /** The open editor: the condition that it edits (none for a new one) and its anchor. */
  editing(): { id?: string; anchor: HTMLElement } | undefined;
  fields(): FilterField[];
  operators(field: FilterField): FilterOperator[];
  /** The condition that the open editor starts from, or null for a new one. */
  current(): EditedCondition | null;
  search(field: FilterField, text: string): Promise<SelectOption[]>;
  /** The editor chose a field (or none): its values are counted, once the choice settles. */
  field(key: string | null): void;
  apply(condition: EditedCondition): void;
  close(): void;
}

/** The counts of the values of the field that the editor has open (`:pm-search-counts`). */
export interface FieldCounts {
  /** Count the values of a field (debounced), or stop (`null`). */
  want(key: string | null): void;
  /** The counts of the field's values by their keys, once the call answered; `labels` names a relationship's records. */
  of(key: string): { counts: Record<string, number>; labels: Record<string, string> } | undefined;
}

/** How long the editor's field must stay chosen before its values are counted. */
const COUNT_DELAY = 150;

/**
 * The facet counts of the condition editor: when a field with a `group`
 * opens, one call of the read's aggregate counts the records of each of
 * its values under the filter without that field's own conditions.
 */
export function createFieldCounts(options: {
  action: string;
  resource: string;
  fields: Record<string, ListFilterField>;
  filter: (except?: string) => unknown;
}): FieldCounts {
  const [wanted, setWanted] = createSignal<string | null>(null);
  let timer: ReturnType<typeof setTimeout> | undefined;
  const group = () => {
    const key = wanted();
    return key ? options.fields[key]?.group : undefined;
  };
  const aggregate = createAggregate({
    action: options.action,
    resource: options.resource,
    enabled: () => group() !== undefined,
    measures: () => {
      const rows = group();
      return rows ? [{ name: 'facet', kind: 'count' as const, rows }] : [];
    },
    filter: () => {
      const key = wanted();
      return key ? options.filter(key) : undefined;
    },
  });
  onCleanup(() => clearTimeout(timer));

  return {
    want: (key) => {
      clearTimeout(timer);
      if (key === null) return void setWanted(null);
      if (!options.fields[key]?.group) return;
      timer = setTimeout(() => setWanted(key), COUNT_DELAY);
    },
    of: (key) => {
      if (wanted() !== key || aggregate.loading) return undefined;
      const counts: Record<string, number> = {};
      const labels: Record<string, string> = {};
      for (const point of aggregate.points) {
        if (point.measure !== 'facet' || point.row === undefined || point.row === '') continue;
        counts[point.row] = point.value ?? 0;
        if (point.rowLabel) labels[point.row] = point.rowLabel;
      }
      return { counts, labels };
    },
  };
}

export interface Conditions {
  chips(): FilterChipView[];
  editor: ConditionEditor;
  /** The handlers of the bar's `add` and `chip_edit`. */
  add(detail: { anchorId: string }): void;
  edit(detail: { id: string; anchorId: string }): void;
}

type Op = [id: string, key: MessageKey, extra?: Partial<FilterOperator>];

const TEXT: Op[] = [
  ['contains', 'opContains'],
  ['eq', 'opIs'],
  ['not_eq', 'opIsNot'],
  ['string_starts_with', 'opStartsWith'],
  ['string_ends_with', 'opEndsWith'],
];

const NUMBER: Op[] = [
  ['eq', 'opIs'],
  ['not_eq', 'opIsNot'],
  ['less_than', 'opLessThan'],
  ['greater_than', 'opGreaterThan'],
  ['less_than_or_equal', 'opAtMost'],
  ['greater_than_or_equal', 'opAtLeast'],
];

const DATE: Op[] = [
  ['eq', 'opIs'],
  ['less_than', 'opBefore'],
  ['greater_than', 'opAfter'],
  ['less_than_or_equal', 'opOnOrBefore'],
  ['greater_than_or_equal', 'opOnOrAfter'],
];

const CHOICE: Op[] = [
  ['eq', 'opIs'],
  ['not_eq', 'opIsNot'],
  ['in', 'opIsAnyOf', { multiple: true }],
];

const NIL: Op[] = [
  ['is_nil', 'opIsEmpty', { valueless: true }],
  ['not_nil', 'opIsNotEmpty', { valueless: true }],
];

function opsOf(type: string | undefined): Op[] {
  switch (type) {
    case 'integer':
    case 'float':
    case 'decimal':
      return NUMBER;
    case 'date':
    case 'datetime':
    case 'time':
      return DATE;
    case 'boolean':
      return [['eq', 'opIs']];
    case 'enum':
      return CHOICE;
    case 'relationship':
      return [
        ['eq', 'opIs'],
        ['in', 'opIsAnyOf', { multiple: true }],
      ];
    case undefined:
      return [];
    default:
      return TEXT;
  }
}

/** The operators of a filter field in the flat URL form, by its type; with `nullable`, is empty and is not empty. */
export function filterOperators(
  field: Pick<ListFilterField, 'type' | 'nullable'>,
  m: (key: MessageKey) => string = englishMessages.m,
): FilterOperator[] {
  const ops = [...opsOf(field.type), ...(field.nullable && field.type ? NIL : [])];
  return ops.map(([id, key, extra]) => ({ id, label: m(key), ...extra }));
}

const textOf = (value: unknown): string | undefined =>
  value === null || value === undefined || value === '' ? undefined : String(value);

/** The node of an applied condition: its id is its field and its operator (`conditionId`). */
export function conditionNode(condition: EditedCondition, operators: FilterOperator[]): FilterNode {
  const operator = operators.find((o) => o.id === condition.operator);
  const node: FilterNode = { id: conditionId(condition.field, condition.operator), kind: 'condition', field: condition.field, operator: condition.operator, values: [] };
  if (operator?.valueless) return { ...node, value: '' };
  if (operator?.multiple) {
    const list = Array.isArray(condition.value) ? condition.value : [condition.value];
    return { ...node, values: list.map(textOf).filter((v): v is string => v !== undefined) };
  }
  const value = textOf(Array.isArray(condition.value) ? condition.value[0] : condition.value);
  return value === undefined ? node : { ...node, value };
}

/** The filter with `node` in place of the condition `replaced` (or at the end), and without another condition of its id. */
export function putCondition(current: FilterBarValue, node: FilterNode, replaced?: string): FilterBarValue {
  const conditions: FilterNode[] = [];
  let placed = false;
  for (const c of current.conditions) {
    if (c.id === replaced || c.id === node.id) {
      if (!placed) conditions.push(node);
      placed = true;
    } else conditions.push(c);
  }
  if (!placed) conditions.push(node);
  return { conditions, searches: current.searches };
}

const isRoot = (node: FilterNode, ids: Set<string>) => !node.parent || !ids.has(node.parent);

// The provider, when there is one: the chips work without it (a test, a
// value made outside a page); the records of a relationship need its RPC.
function optionalPyro(): PyroManiacContextValue | undefined {
  try {
    return usePyro() ?? undefined;
  } catch {
    return undefined;
  }
}

/** The chips and the editor of a filter's conditions. */
export function createConditions(
  fields: Record<string, ListFilterField>,
  value: () => FilterBarValue,
  set: (value: FilterBarValue) => void,
  editable: boolean,
  counts?: FieldCounts,
): Conditions {
  const pyro = optionalPyro();
  const m = useMessages().m;
  const [editing, setEditing] = createSignal<{ id?: string; anchor: HTMLElement } | undefined>(undefined);
  const [labels, setLabels] = createSignal<Record<string, string>>({});
  const asked = new Set<string>();

  const remember = (field: string, options: SelectOption[]) => {
    if (options.length === 0) return;
    setLabels((current) => {
      const next = { ...current };
      for (const o of options) next[`${field}:${o.value}`] = o.label;
      return next;
    });
  };

  // A relationship's record that no search found yet: its label is read once.
  const readLabel = (key: string, value: string) => {
    const relation = fields[key]?.relation;
    if (!relation || !pyro || asked.has(`${key}:${value}`)) return;
    asked.add(`${key}:${value}`);
    queueMicrotask(() => {
      void pyro.calls
        .read<Record<string, unknown>>(relation.rpc, { fields: ['id', relation.label], filter: { id: { eq: value } }, page: { limit: 1 } })
        .then((result) => {
          const record = result.success ? result.data.results[0] : undefined;
          if (record) remember(key, [{ value, label: String(record[relation.label] ?? value) }]);
        })
        .catch(() => {});
    });
  };

  const valueLabel = (key: string, value: string): string => {
    const field = fields[key];
    const option = field?.options?.find((o) => o.value === value);
    if (option) return option.label;
    if (field?.type === 'boolean') return value === 'true' ? m('yes') : value === 'false' ? m('no') : value;
    if (field?.relation) {
      const known = labels()[`${key}:${value}`];
      if (known !== undefined) return known;
      readLabel(key, value);
    }
    return value;
  };

  const operatorsOf = (key: string) => (fields[key] ? filterOperators(fields[key], m) : []);

  const conditionLabel = (node: FilterNode): string => {
    const key = node.field ?? '';
    const field = fields[key];
    const name = field?.label ?? key;
    const operator = operatorsOf(key).find((o) => o.id === node.operator);
    const opLabel = operator?.label ?? (node.operator === 'in' ? m('opIsAnyOf') : node.operator === 'eq' ? m('opIs') : (node.operator ?? ''));
    if (operator?.valueless || node.operator === 'is_nil' || node.operator === 'not_nil') return `${name} ${opLabel}`;
    const values = node.operator === 'in' ? node.values : node.value !== undefined ? [node.value] : [];
    return `${name} ${opLabel} ${values.map((v) => valueLabel(key, v)).join(', ')}`;
  };

  const chips = createMemo((): FilterChipView[] => {
    const all = value().conditions;
    const ids = new Set(all.map((c) => c.id));
    return all
      .filter((node) => isRoot(node, ids))
      .map((node) => {
        if (node.kind === 'group') {
          return { id: node.id, label: m('groupConditions', { label: m('group') }), editable: false, group: true };
        }
        const known = Boolean(node.field && fields[node.field]?.type);
        return {
          id: node.id,
          label: conditionLabel(node),
          editable: editable && known,
          group: false,
          ...(node.error ? { error: node.error } : {}),
        };
      });
  });

  // The fields of the editor, one memo for each opening: the editor renders
  // them by reference, so a search does not replace its inputs. A
  // relationship's options are the records known when it opens (the chosen
  // ones); its searches add theirs.
  const openFields = createMemo((): FilterField[] => {
    editing();
    const known = untrack(labels);
    return Object.entries(fields)
      .filter(([, f]) => f.type !== undefined)
      .map(([key, f]) => {
        const found = Object.entries(known)
          .filter(([k]) => k.startsWith(`${key}:`))
          .map(([k, label]) => ({ value: k.slice(key.length + 1), label }));
        const options = f.relation ? found : f.options;
        return { key, label: f.label ?? key, type: f.type as string, ...(options ? { options } : {}) };
      });
  });

  // The counted field's options with their counts (shown apart from the
  // label); a relationship also gets the records that the counts name, and
  // a boolean its "true" and "false", whose counts Yes and No show. The
  // other fields keep their objects.
  const editorFields = createMemo((): FilterField[] =>
    openFields().map((field) => {
      const counted = counts?.of(field.key);
      if (!counted) return field;
      const options = [...(field.options ?? [])];
      if (field.type === 'boolean') {
        for (const value of ['true', 'false']) {
          if (!options.some((o) => o.value === value)) options.push({ value, label: value });
        }
      }
      for (const [value, label] of Object.entries(counted.labels)) {
        if (!options.some((o) => o.value === value)) options.push({ value, label });
      }
      return { ...field, options: options.map((o) => ({ ...o, count: counted.counts[o.value] ?? 0 })) };
    }),
  );

  const anchorOf = (id: string) => (typeof document === 'undefined' ? null : document.getElementById(id));

  const editor: ConditionEditor = {
    editing,
    fields: editorFields,
    operators: (field) => operatorsOf(field.key),
    current: () => {
      const id = editing()?.id;
      const node = id === undefined ? undefined : untrack(value).conditions.find((c) => c.id === id);
      if (!node || node.kind !== 'condition' || !node.field || !node.operator) return null;
      return { field: node.field, operator: node.operator, value: node.operator === 'in' ? node.values : node.value };
    },
    search: async (field, text) => {
      const relation = fields[field.key]?.relation;
      if (!relation || !pyro) return [];
      const query = text.trim();
      const filter = query && relation.search ? { [relation.label]: { contains: query } } : undefined;
      const result = await pyro.calls.read<Record<string, unknown>>(relation.rpc, {
        fields: ['id', relation.label],
        ...(filter ? { filter } : {}),
        page: { limit: 20 },
      });
      if (!result.success) return [];
      const found = result.data.results.map((record) => ({ value: String(record.id), label: String(record[relation.label] ?? record.id) }));
      const shown = query && !relation.search ? found.filter((o) => o.label.toLowerCase().includes(query.toLowerCase())) : found;
      remember(field.key, shown);
      return shown;
    },
    field: (key) => counts?.want(key),
    apply: (condition) => {
      const node = conditionNode(condition, operatorsOf(condition.field));
      set(putCondition(untrack(value), node, untrack(editing)?.id));
      setEditing(undefined);
      counts?.want(null);
    },
    close: () => {
      setEditing(undefined);
      counts?.want(null);
    },
  };

  return {
    chips,
    editor,
    add: (detail) => {
      const anchor = anchorOf(detail.anchorId);
      if (anchor) setEditing({ anchor });
    },
    edit: (detail) => {
      const anchor = anchorOf(detail.anchorId);
      if (anchor && untrack(chips).some((c) => c.id === detail.id && c.editable)) setEditing({ id: detail.id, anchor });
    },
  };
}

/**
 * The editor of a FilterBar's conditions: the app's `Popover` next to the
 * Filter button or the chip, with its `FilterEditor`. Each opening starts a
 * new draft.
 */
export function PyroManiacFilterEditor(props: { editor: ConditionEditor }): JSX.Element {
  const pyro = usePyro();
  const ui = pyro.components;
  return (
    <ui.Popover
      open={props.editor.editing() !== undefined}
      anchor={props.editor.editing()?.anchor}
      label={pyro.m('filter')}
      onClose={() => props.editor.close()}
    >
      <Show when={props.editor.editing()} keyed>
        {(_open) => (
          <ui.FilterEditor
            fields={props.editor.fields()}
            operators={props.editor.operators}
            value={untrack(props.editor.current)}
            search={props.editor.search}
            onField={(field) => props.editor.field(field)}
            onApply={(condition) => props.editor.apply(condition)}
            onCancel={() => props.editor.close()}
          />
        )}
      </Show>
    </ui.Popover>
  );
}
