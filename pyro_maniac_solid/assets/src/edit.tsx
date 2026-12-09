// The inline edits of a DataTable (`:pm-inline-edit={update(b)}` on a `:pm-column`
// column): a double click (or Enter in a grid) opens the cell's editor, an
// input of the field; Enter or leaving it saves the value through the
// action, Escape cancels.
//
//   const editsL4C9 = createEdits({
//     columns: { stage: { resource: "MyApp.Batch", action: "update", rpc: "updateBatch", client: "stage", spec: {...} } },
//   });
//   <DataTable rows={editsL4C9.rows(read.rows)} onEditCell={editsL4C9.start()} editor={(e) => editsL4C9.editor(e)} />
//
// With `managed`, the table ends the edits (`commit_cell` on Enter or when
// the focus leaves, `cancel_cell` on Escape): `commit()` saves the editor's
// value with the actor's scope, `cancel()` drops it.

import { createSignal, untrack } from 'solid-js';
import type { JSX } from '@solidjs/web';
import { usePyro } from './context';
import { defaultInput, fromRecord, toInput, type FieldSpec } from './form';
import { runOnRecord } from './change';
import { rowView } from './rows';

export interface EditColumn {
  resource: string;
  action: string;
  rpc: string;
  /** The client name of the field. */
  client: string;
  spec: FieldSpec;
  /** The client name of the version attribute (`conflicts version:`), when the update checks it. */
  version?: string | null;
  /** The read (an RPC function) of the record as it is now, for a conflict. */
  read?: string | null;
}

export interface Edits {
  /** The rows with the cell being edited (`editing`). */
  rows<T extends { id: string }>(rows: T[]): (T & { editing?: string[] })[];
  /** The handler of the DataTable's `edit_cell`. */
  start(): (detail: { id: string; column: string }) => void;
  /** The handler of the DataTable's `commit_cell`: saves the cell's edit. */
  commit(): (detail: { id: string; column: string }) => void;
  /** The handler of the DataTable's `cancel_cell`: drops the cell's edit. */
  cancel(): (detail: { id: string; column: string }) => void;
  /** The DataTable's `editor` slot. */
  editor(arg: { row: Record<string, any>; column: string }): JSX.Element;
}

export interface EditsOptions {
  columns: Record<string, EditColumn>;
  /** The table ends the edits (`commit_cell`, `cancel_cell`): the editor leaves Enter, Escape and the focus to it. */
  managed?: boolean;
}

export function createEdits(options: EditsOptions): Edits {
  const pyro = usePyro();
  const [editing, setEditing] = createSignal<{ id: string; column: string } | null>(null);
  // The editor's value and its row, for `commit_cell`.
  let draft: { id: string; column: string; row: Record<string, any>; value: () => unknown } | null = null;

  const stop = () => {
    draft = null;
    setEditing(null);
  };
  const current = (detail: { id: string; column: string }) => {
    const open = untrack(editing);
    return open !== null && open.id === detail.id && open.column === detail.column;
  };

  // Optimistic: the editor closes and the cell shows the value at once,
  // until the action answers; a failure shows the value before, with the
  // error, and a conflict offers to apply the value again.
  const save = async (row: Record<string, any>, column: EditColumn, value: unknown) => {
    stop();
    if (String(value ?? '') === String(fromRecord(column.spec, row[column.client]) ?? '')) return;
    await runOnRecord(pyro, {
      resource: column.resource,
      rpc: column.rpc,
      kind: 'update',
      id: String(row.id),
      input: { [column.client]: toInput(column.spec, value) },
      prediction: { inputs: { [column.client]: column.client }, labels: { [column.client]: column.spec.label } },
      version: column.version ?? null,
      read: column.read ?? null,
      failed: pyro.m('notSaved'),
    });
  };

  // A row with `editing`, the column whose editor is open, read where the
  // table reads it.
  const editable = rowView<Record<string, any>>(['editing'], (row) => {
    const current = editing();
    return current && String(row.id) === current.id ? [current.column] : undefined;
  });

  return {
    rows: <T extends { id: string }>(rows: T[]) => rows.map(editable) as (T & { editing?: string[] })[],
    start: () => (detail) => {
      if (options.columns[detail.column]) setEditing({ id: detail.id, column: detail.column });
    },
    commit: () => (detail) => {
      const column = options.columns[detail.column];
      if (!column || !current(detail) || !draft || draft.id !== detail.id || draft.column !== detail.column) return;
      void save(draft.row, column, draft.value());
    },
    cancel: () => (detail) => {
      if (current(detail)) stop();
    },
    editor: (arg) => {
      const column = options.columns[arg.column];
      if (!column) return null;
      return (
        <CellEditor
          row={arg.row}
          column={column}
          save={save}
          cancel={stop}
          managed={options.managed ?? false}
          track={(value) => {
            draft = { id: String(arg.row.id), column: arg.column, row: arg.row, value };
          }}
        />
      );
    },
  };
}

function CellEditor(props: {
  row: Record<string, any>;
  column: EditColumn;
  save: (row: Record<string, any>, column: EditColumn, value: unknown) => Promise<void>;
  cancel: () => void;
  /** The table ends the edit (`commit_cell`, `cancel_cell`). */
  managed: boolean;
  /** Gives the edits the editor's value. */
  track: (value: () => unknown) => void;
}): JSX.Element {
  const ui = usePyro().components as unknown as Record<string, (p: any) => JSX.Element>;
  const spec = props.column.spec;
  const [value, setValue] = createSignal<unknown>(fromRecord(spec, props.row[props.column.client]));
  props.track(value);
  const input = spec.input ?? defaultInput(spec);
  const choice = input === 'Select' || input === 'RadioGroup';
  const Input = choice ? ui.Select : (ui[input] ?? ui.TextInput);
  // Escape cancels: the focus that leaves the closing editor saves nothing.
  let cancelled = false;
  const commit = (next = untrack(value)) => {
    if (!cancelled) void props.save(props.row, props.column, next);
  };
  const common = {
    id: `pyro-edit-${props.row.id}-${props.column.client}`,
    name: spec.name,
    label: spec.label,
    hideLabel: true,
    autofocus: true,
  };
  const numeric = ['integer', 'float', 'decimal'].includes(spec.kind);

  return (
    <div
      data-part="cell-editor"
      onKeyDown={(event: KeyboardEvent) => {
        if (props.managed) return;
        if (event.key === 'Enter') {
          event.preventDefault();
          event.stopPropagation();
          commit();
        } else if (event.key === 'Escape') {
          event.preventDefault();
          event.stopPropagation();
          cancelled = true;
          props.cancel();
        }
      }}
      onFocusOut={(event: FocusEvent) => {
        if (props.managed) return;
        const next = event.relatedTarget as Node | null;
        if (!next || !(event.currentTarget as HTMLElement).contains(next)) commit();
      }}
    >
      {spec.kind === 'boolean' ? (
        <ui.Checkbox {...common} checked={value() === true} onChange={(v: boolean) => commit(v)} />
      ) : spec.kind === 'list' ? (
        // A list of enum values (a multi-select) or of texts (a tag input):
        // the chips change the value; Enter or leaving the cell saves it.
        <ui.Combobox
          {...common}
          multiple
          freeText={!spec.options || undefined}
          selected={((value() as string[]) ?? []).map((v) => ({ value: v, label: spec.options?.find((o) => o.value === v)?.label ?? v }))}
          search={async (text: string) => {
            const query = text.trim().toLowerCase();
            const all = spec.options ?? [];
            return query ? all.filter((o) => o.label.toLowerCase().includes(query)) : all;
          }}
          onChange={(selected: { value: string }[]) => {
            setValue(selected.map((o) => o.value));
            props.track(value);
          }}
        />
      ) : choice ? (
        <Input
          {...common}
          options={spec.options ?? []}
          value={(value() as string) || null}
          onChange={(v: string | null) => {
            setValue(v ?? '');
            commit(v ?? '');
          }}
        />
      ) : (
        <Input
          {...common}
          type={numeric ? 'number' : undefined}
          step={numeric ? (spec.kind === 'integer' ? 1 : 'any') : undefined}
          value={(value() as string) ?? ''}
          onInput={(v: string) => {
            setValue(v);
            // The editor that the user types in is the one that `commit_cell` saves.
            props.track(value);
          }}
        />
      )}
    </div>
  );
}
