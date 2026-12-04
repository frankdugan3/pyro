// The inline edits of a DataTable (`:edit={update(b)}` on a `:field`
// column): a double click (or Enter in a grid) opens the cell's editor, an
// input of the field; Enter or leaving it saves the value through the
// action, Escape cancels.
//
//   const editsL4C9 = createEdits({
//     columns: { stage: { resource: "MyApp.Batch", action: "update", rpc: "updateBatch", client: "stage", spec: {...} } },
//   });
//   <DataTable rows={editsL4C9.rows(read.rows)} onEditCell={editsL4C9.start()} editor={(e) => editsL4C9.editor(e)} />

import { createSignal, untrack } from 'solid-js';
import type { JSX } from '@solidjs/web';
import { usePyro } from './context';
import { defaultInput, fromRecord, toInput, type FieldSpec } from './form';
import { refreshResource } from './read';
import { errorMessage } from './rpc';
import { toast } from './pyro';
import { invalidateCan } from './can';

export interface EditColumn {
  resource: string;
  action: string;
  rpc: string;
  /** The client name of the field. */
  client: string;
  spec: FieldSpec;
}

export interface Edits {
  /** The rows with the cell being edited (`editing`). */
  rows<T extends { id: string }>(rows: T[]): (T & { editing?: string[] })[];
  /** The handler of the DataTable's `edit_cell`. */
  start(): (detail: { id: string; column: string }) => void;
  /** The DataTable's `editor` slot. */
  editor(arg: { row: Record<string, any>; column: string }): JSX.Element;
}

export function createEdits(options: { columns: Record<string, EditColumn> }): Edits {
  const pyro = usePyro();
  const [editing, setEditing] = createSignal<{ id: string; column: string } | null>(null);
  const [saving, setSaving] = createSignal(false);

  const stop = () => setEditing(null);

  const save = async (row: Record<string, any>, column: EditColumn, value: unknown) => {
    if (untrack(saving)) return;
    if (String(value ?? '') === String(fromRecord(column.spec, row[column.client]) ?? '')) {
      stop();
      return;
    }
    setSaving(true);
    const result = await pyro.calls.run(column.rpc, {
      identity: row.id,
      input: { [column.client]: toInput(column.spec, value) },
      fields: ['id'],
    });
    setSaving(false);
    if (!result.success) {
      toast({
        decoration: 'danger',
        title: pyro.m('notSaved'),
        message: result.errors.length ? errorMessage(result.errors[0]) : pyro.m('actionFailed'),
      });
      return;
    }
    stop();
    refreshResource(column.resource);
    invalidateCan(column.resource);
  };

  return {
    rows: (rows) => {
      const current = editing();
      return rows.map((row) => (current && row.id === current.id ? { ...row, editing: [current.column] } : row));
    },
    start: () => (detail) => {
      if (options.columns[detail.column]) setEditing({ id: detail.id, column: detail.column });
    },
    editor: (arg) => {
      const column = options.columns[arg.column];
      if (!column) return null;
      return <CellEditor row={arg.row} column={column} save={save} cancel={stop} busy={saving()} />;
    },
  };
}

function CellEditor(props: {
  row: Record<string, any>;
  column: EditColumn;
  save: (row: Record<string, any>, column: EditColumn, value: unknown) => Promise<void>;
  cancel: () => void;
  busy: boolean;
}): JSX.Element {
  const ui = usePyro().components as unknown as Record<string, (p: any) => JSX.Element>;
  const spec = props.column.spec;
  const [value, setValue] = createSignal<unknown>(fromRecord(spec, props.row[props.column.client]));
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
    disabled: props.busy,
  };
  const numeric = ['integer', 'float', 'decimal'].includes(spec.kind);

  return (
    <div
      data-part="cell-editor"
      onKeyDown={(event: KeyboardEvent) => {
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
        const next = event.relatedTarget as Node | null;
        if (!next || !(event.currentTarget as HTMLElement).contains(next)) commit();
      }}
    >
      {spec.kind === 'boolean' ? (
        <ui.Checkbox {...common} checked={value() === true} onChange={(v: boolean) => commit(v)} />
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
          onInput={(v: string) => setValue(v)}
        />
      )}
    </div>
  );
}
