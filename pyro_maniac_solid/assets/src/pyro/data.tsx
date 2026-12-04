// The adapters of the data group: DataTable, CardGrid, List and TreeView.
// Each one takes the contract props and renders the generated Pyro
// component. The functions of the contract that return data (`rowId`,
// `rowLabel`, `selection.selected`, `menu(item)`) become the fields of the
// items; the functions that return JSX (`cell`, `renderCard`, `renderItem`,
// `meta`, `rowActions`, `editor`, `TreeItem.content`) become slots, which
// get the item; the callbacks with positional arguments become events with
// a detail. An optional callback is passed only when it is set: the Pyro
// component shows the feature (a checkbox, a handle, a Load more) only
// when its event has a handler.

import { createMemo } from 'solid-js';
import type { JSX } from '@solidjs/web';
import { CardGrid as PyroCardGrid, DataTable as PyroDataTable, List as PyroList, TreeView as PyroTreeView } from '@pyro/solid';
import type { CardGridProps, DataTableColumn, DataTableProps, ListProps, MenuItem, PyroComponents, ReorderProps, SelectionProps, TreeItem, TreeViewProps } from '../components';

/** The menu items without their callbacks: a Pyro list prop holds data only. */
export function menuData(items: MenuItem[] | undefined) {
  return (items ?? []).map((m) => ({ id: m.id, label: m.label, icon: m.icon, danger: m.danger, disabled: m.disabled, href: m.href }));
}

/** Calls the `onSelect` of the chosen menu item. */
function choose(items: MenuItem[] | undefined, id: string) {
  items?.find((m) => m.id === id)?.onSelect?.();
}

/** The fields of an item that come from the selection and the reorder. */
function itemFields(id: string, selection: SelectionProps | undefined, reorder: ReorderProps | undefined) {
  return {
    selected: selection ? selection.selected.has(id) : false,
    selectLabel: selection ? selection.label(id) : undefined,
    handleLabel: reorder ? reorder.handleLabel(id) : undefined,
  };
}

/**
 * The props of the collection components that come from the selection and
 * the reorder. The handlers are set only when the contract has the feature.
 */
function collectionProps(props: { selection?: SelectionProps; reorder?: ReorderProps; busy?: boolean }) {
  return {
    // Given always: an explicit `undefined` would replace the component's default.
    get allSelected() {
      return Boolean(props.selection?.allSelected);
    },
    get someSelected() {
      return Boolean(props.selection?.someSelected);
    },
    get moreMatching() {
      return Boolean(props.selection?.moreMatching);
    },
    get matchingCount() {
      return props.selection?.matchingCount ?? undefined;
    },
    get allMatching() {
      return Boolean(props.selection?.allMatching);
    },
    get onSelectAllMatching() {
      return props.selection?.onSelectAllMatching ? () => props.selection?.onSelectAllMatching?.() : undefined;
    },
    get reorderEnabled() {
      return props.reorder ? props.reorder.enabled : true;
    },
    get reorderReason() {
      return props.reorder?.disabledReason;
    },
    get busy() {
      return Boolean(props.busy);
    },
    get onSelectionToggle() {
      return props.selection ? (detail: { id: string }) => props.selection?.onToggle(detail.id) : undefined;
    },
    get onSelectionToggleAll() {
      return props.selection?.onToggleAll ? () => props.selection?.onToggleAll?.() : undefined;
    },
    get onMove() {
      return props.reorder
        ? (detail: { id: string; target: string | undefined; position: 'before' | 'after' | 'last' }) =>
            props.reorder?.onMove(detail.id, detail.target ?? null, detail.position)
        : undefined;
    },
    get onReorderEnable() {
      return props.reorder?.onEnable ? () => props.reorder?.onEnable?.() : undefined;
    },
  };
}

function sameValue(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  if (Array.isArray(a) && Array.isArray(b)) return a.length === b.length && a.every((value, i) => sameValue(value, b[i]));
  if (a && b && typeof a === 'object' && typeof b === 'object' && Object.getPrototypeOf(a) === Object.prototype && Object.getPrototypeOf(b) === Object.prototype) {
    return sameFields(a, b);
  }
  return false;
}

function sameFields(a: object, b: object): boolean {
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length && keys.every((key) => sameValue(Reflect.get(a, key), Reflect.get(b, key)));
}

/**
 * Keeps the item objects of a list stable by their id: an item whose fields
 * did not change (the same record, the same selection, the same menu) is the
 * object of the previous run, so the Pyro component (`<For keyed={id}>`)
 * does not call its slots again. Only the items that changed render again.
 */
export function reconcileById<I extends { id: string }>(): (next: I[]) => I[] {
  let previous = new Map<string, I>();
  return (next) => {
    const kept = next.map((item) => {
      const before = previous.get(item.id);
      return before !== undefined && sameFields(before, item) ? before : item;
    });
    previous = new Map(kept.map((item) => [item.id, item]));
    return kept;
  };
}

interface CollectionItem<T> {
  id: string;
  label: string;
  selected: boolean;
  selectLabel?: string;
  handleLabel?: string;
  menu: ReturnType<typeof menuData>;
  data: T;
}

function collectionItems<T>(props: {
  items: T[];
  itemId: (item: T) => string;
  itemLabel: (item: T) => string;
  menu?: (item: T) => MenuItem[];
  selection?: SelectionProps;
  reorder?: ReorderProps;
}) {
  const reconcile = reconcileById<CollectionItem<T>>();
  const items = createMemo((): CollectionItem<T>[] =>
    reconcile(
      props.items.map((item) => {
        const id = props.itemId(item);
        return {
          id,
          label: props.itemLabel(item),
          ...itemFields(id, props.selection, props.reorder),
          menu: menuData(props.menu?.(item)),
          data: item,
        };
      }),
    ),
  );
  const byId = createMemo(() => new Map(items().map((item) => [item.id, item])));
  return { items, byId };
}

function List<T>(props: ListProps<T>): JSX.Element {
  const { items, byId } = collectionItems(props);
  const data = (id: string): T | undefined => byId().get(id)?.data;

  return (
    <PyroList
      label={props.label}
      items={items()}
      {...collectionProps(props)}
      selectedCount={props.selection?.selected.size}
      item={(item: CollectionItem<T>) => <>{props.renderItem(item.data)}</>}
      meta={props.meta ? (item: CollectionItem<T>) => <>{props.meta?.(item.data)}</> : undefined}
      onActivate={
        props.onActivate
          ? (detail: { id: string }) => {
              const row = data(detail.id);
              if (row !== undefined) props.onActivate?.(row);
            }
          : undefined
      }
      onItemSelect={(detail: { id: string; item: string }) => {
        const row = data(detail.id);
        if (row !== undefined) choose(props.menu?.(row), detail.item);
      }}
    />
  );
}

function CardGrid<T>(props: CardGridProps<T>): JSX.Element {
  const { items, byId } = collectionItems(props);
  const data = (id: string): T | undefined => byId().get(id)?.data;

  return (
    <PyroCardGrid
      label={props.label}
      level={props.level ?? 2}
      items={items()}
      {...collectionProps(props)}
      selectedCount={props.selection?.selected.size}
      card={(item: CollectionItem<T>) => <>{props.renderCard(item.data)}</>}
      meta={props.meta ? (item: CollectionItem<T>) => <>{props.meta?.(item.data)}</> : undefined}
      onActivate={
        props.onActivate
          ? (detail: { id: string }) => {
              const row = data(detail.id);
              if (row !== undefined) props.onActivate?.(row);
            }
          : undefined
      }
      onItemSelect={(detail: { id: string; item: string }) => {
        const row = data(detail.id);
        if (row !== undefined) choose(props.menu?.(row), detail.item);
      }}
    />
  );
}

interface TreeData {
  id: string;
  parent?: string;
  label: string;
  expandable: boolean;
  expanded: boolean;
  loading: boolean;
  dim: boolean;
  hasMore: boolean;
  menu: ReturnType<typeof menuData>;
}

/**
 * The tree of the contract is a flat list for the Pyro TreeView: each item
 * with its parent's id, in order. When an item has a menu, the tree is a
 * tree grid (`grid`), so the arrow keys reach the menus.
 */
function TreeView(props: TreeViewProps): JSX.Element {
  // The items as data, and the contract items by id (their content and their menu callbacks).
  const reconcile = reconcileById<TreeData>();
  const tree = createMemo(() => {
    const byId = new Map<string, TreeItem>();
    const items: TreeData[] = [];
    const walk = (level: TreeItem[], parent: string | undefined) => {
      for (const item of level) {
        byId.set(item.id, item);
        items.push({
          id: item.id,
          parent,
          label: item.label,
          expandable: item.expandable,
          expanded: item.expanded,
          loading: Boolean(item.loading),
          dim: Boolean(item.dim),
          hasMore: Boolean(item.hasMore),
          menu: menuData(item.menu),
        });
        walk(item.children ?? [], item.id);
      }
    };
    walk(props.items, undefined);
    return { items: reconcile(items), byId };
  });

  return (
    <PyroTreeView
      label={props.label}
      items={tree().items}
      grid={tree().items.some((item) => item.menu.length > 0)}
      hasMore={Boolean(props.hasMore)}
      busy={Boolean(props.busy)}
      content={(item: TreeData) => <>{tree().byId.get(item.id)?.content}</>}
      onToggle={(detail: { id: string; expanded: boolean }) => props.onToggle(detail.id, detail.expanded)}
      onExpandSiblings={(detail: { id: string }) => props.onExpandSiblings?.(detail.id)}
      onActivate={(detail: { id: string }) => props.onActivate?.(detail.id)}
      onLoadMore={props.onLoadMore ? (detail: { parent: string | undefined }) => props.onLoadMore?.(detail.parent ?? null) : undefined}
      onItemSelect={(detail: { id: string; item: string }) => choose(tree().byId.get(detail.id)?.menu, detail.item)}
    />
  );
}

interface TableRow<T> {
  id: string;
  label: string;
  selected: boolean;
  selectLabel?: string;
  handleLabel?: string;
  editing: string[];
  revealed: string[];
  expanded: boolean;
  data: T;
}

/**
 * The shown columns after a `column_move` (by a header's grip or in the
 * column panel): the move applies to every column, then the hidden ones are
 * left out, as `visibleColumns` holds only the shown ones.
 */
export function movedColumns(
  columns: readonly { column: { id: string }; hidden: boolean }[],
  move: { id: string; target?: string | null; position: 'before' | 'after' | 'last' },
): string[] {
  const moved = columns.find((c) => c.column.id === move.id);
  const rest = columns.filter((c) => c.column.id !== move.id);
  if (!moved) return columns.filter((c) => !c.hidden).map((c) => c.column.id);
  const at = rest.findIndex((c) => c.column.id === move.target);
  const index = move.position === 'last' || at < 0 ? rest.length : move.position === 'after' ? at + 1 : at;
  rest.splice(index, 0, moved);
  return rest.filter((c) => !c.hidden).map((c) => c.column.id);
}

/**
 * The columns of the contract are the `col` entries of the Pyro DataTable,
 * each with its cell as `children`. With `visibleColumns`, the entries
 * follow its order, and the others are `hidden` (after them); the column
 * panel sends `columnsChange` with the new ids, and a column's grip (in
 * its header or the panel) `columnMove`, which `movedColumns` turns into
 * the new ids.
 *
 * A column's `headerText` is its `label`, and its `header` element shows
 * through the `header` slot (by the column's id). The contract's `newRow`
 * is the table's `newRow`, a row above the rows.
 */
function DataTable<T>(props: DataTableProps<T>): JSX.Element {
  const ordered = createMemo((): { column: DataTableColumn<T>; hidden: boolean }[] => {
    const visible = props.visibleColumns;
    if (!visible) return props.columns.map((column) => ({ column, hidden: false }));
    const byId = new Map(props.columns.map((c) => [c.id, c]));
    const shown = visible.map((id) => byId.get(id)).filter((c): c is DataTableColumn<T> => c !== undefined);
    const rest = props.columns.filter((c) => !visible.includes(c.id));
    return [...shown.map((column) => ({ column, hidden: false })), ...rest.map((column) => ({ column, hidden: true }))];
  });
  const col = createMemo(() =>
    ordered().map(({ column, hidden }) => ({
      id: column.id,
      label: column.headerText,
      sortable: Boolean(column.sortable),
      sort: column.sort?.direction,
      sortPosition: column.sort?.position,
      nils: column.sort?.nils,
      align: column.align,
      size: column.size,
      clip: Boolean(column.clip),
      editable: Boolean(column.editable),
      masked: Boolean(column.masked),
      hidden,
      children: (row: TableRow<T>) => <>{column.cell(row.data)}</>,
    })),
  );
  const reconcile = reconcileById<TableRow<T>>();
  const rows = createMemo((): TableRow<T>[] =>
    reconcile(
      props.rows.map((row) => {
        const id = props.rowId(row);
        const editor = props.editor;
        return {
          id,
          label: props.rowLabel(row),
          ...itemFields(id, props.selection, props.reorder),
          editing: editor ? props.columns.filter((c) => editor(row, c.id) != null).map((c) => c.id) : [],
          revealed: props.revealed?.(row) ?? [],
          expanded: Boolean(props.expanded?.(row)),
          data: row,
        };
      }),
    ),
  );
  const byRow = createMemo(() => new Map(rows().map((r) => [r.id, r.data])));
  const byColumn = createMemo(() => new Map(props.columns.map((c) => [c.id, c])));

  return (
    <>
      <PyroDataTable
        label={props.label}
        col={col()}
        rows={rows()}
        grid={Boolean(props.grid)}
        header={(id: string) => {
          const column = byColumn().get(id);
          return <>{column ? (column.header ?? column.headerText) : id}</>;
        }}
        newRow={props.newRow ?? undefined}
        {...collectionProps(props)}
        editor={(detail: { row: TableRow<T>; column: string }) => <>{props.editor?.(detail.row.data, detail.column)}</>}
        rowActions={props.rowActions ? (row: TableRow<T>) => <>{props.rowActions?.(row.data)}</> : undefined}
        rowMeta={props.rowMeta ? (row: TableRow<T>) => <>{props.rowMeta?.(row.data)}</> : undefined}
        expansion={props.expansion ? (row: TableRow<T>) => <>{props.expansion?.(row.data)}</> : undefined}
        onExpand={
          props.onExpand
            ? (detail: { id: string; expanded: boolean }) => {
                const row = byRow().get(detail.id);
                if (row !== undefined) props.onExpand?.(row, detail.expanded);
              }
            : undefined
        }
        onSort={
          props.onSort
            ? (detail: { column: string; multiple: boolean; toggleNil: boolean }) =>
                // The Pyro DataTable sends `toggle_nil` (not `toggleNil`) in this version: a
                // Ctrl/Cmd+click arrives as `false` until the library is fixed.
                props.onSort?.(detail.column, { multiple: Boolean(detail.multiple), toggleNil: Boolean(detail.toggleNil) })
            : undefined
        }
        onActivate={
          props.onActivate
            ? (detail: { id: string }) => {
                const row = byRow().get(detail.id);
                if (row !== undefined) props.onActivate?.(row);
              }
            : undefined
        }
        onReveal={
          props.onReveal
            ? (detail: { id: string; column: string }) => {
                const row = byRow().get(detail.id);
                if (row !== undefined) props.onReveal?.(row, detail.column);
              }
            : undefined
        }
        onEditCell={(detail: { id: string; column: string }) => {
          const row = byRow().get(detail.id);
          if (row !== undefined) props.onEditCell?.(row, detail.column);
        }}
        onColumnsChange={props.onVisibleColumns ? (detail: { ids: string[] }) => props.onVisibleColumns?.(detail.ids) : undefined}
        onColumnMove={
          props.onVisibleColumns
            ? (detail: { id: string; target?: string | null; position: 'before' | 'after' | 'last' }) =>
                props.onVisibleColumns?.(movedColumns(ordered(), detail))
            : undefined
        }
      />
    </>
  );
}

export const dataComponents = {
  DataTable,
  List,
  CardGrid,
  TreeView,
} satisfies Partial<PyroComponents>;
