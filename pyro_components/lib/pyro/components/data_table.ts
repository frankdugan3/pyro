// The controller of Pyro.Components.DataTable: the sort buttons (Shift adds
// a column, Ctrl or Cmd moves the empty values), a double click on an
// editable cell in grid mode (Enter and F2 are the template's keys), the
// end of an edit (Enter or the focus leaving the editor keeps it, Escape
// drops it), the focus into a cell's editor and back, the column panel (`columns_change` with the shown ids in
// order, and the hidden ones). The generated rovings move between the rows (or, in grid mode,
// the cells: the arrow keys, Home, End, Ctrl+Home, Ctrl+End, Page Up and
// Page Down) and open them; the generated reorders of the rows and the
// columns (by the headers' grips and the panel's) and their motion (a
// moved row or column slides to its new place) run beside it.
import type { Context } from "./data-table.context";

// The rows and cells of this table (not of a table inside a cell).
const rowsOf = (table: HTMLElement): HTMLElement[] =>
  Array.from(table.querySelectorAll<HTMLElement>(':scope > tbody > tr[data-id]'));

const cellsOf = (row: HTMLElement): HTMLElement[] =>
  Array.from(row.children).filter((el): el is HTMLElement => el instanceof HTMLElement && el.getAttribute("role") === "gridcell");

const grid = (table: HTMLElement): boolean => table.getAttribute("role") === "grid";

const allCells = (table: HTMLElement): HTMLElement[] => rowsOf(table).flatMap(cellsOf);

function editCell(cell: HTMLElement, emit: Context["emit"]): void {
  const row = cell.closest<HTMLElement>("tr[data-id]");
  if (!row || !cell.hasAttribute("data-editable") || cell.hasAttribute("data-editing")) return;
  emit("edit-cell", { id: row.dataset.id ?? "", column: cell.dataset.column ?? "" });
}

// A sort button sends `sort`; a click on a cell that edits does not open
// its row.
export function clicked(table: HTMLElement, event: MouseEvent, { emit }: Context): void {
  if (!(event.target instanceof Element)) return;
  const sort = event.target.closest<HTMLElement>('[data-part~="sort"]');
  if (sort && table.contains(sort)) {
    emit("sort", { column: sort.dataset.column ?? "", multiple: event.shiftKey, toggle_nil: event.ctrlKey || event.metaKey });
    return;
  }
  const cell = event.target.closest<HTMLElement>('[role="gridcell"]');
  if (cell && grid(table) && allCells(table).includes(cell) && (cell.hasAttribute("data-editable") || cell.hasAttribute("data-editing"))) {
    if (!event.target.closest("a, button, input, select, textarea, label")) event.preventDefault();
  }
}

export function doubleClicked(table: HTMLElement, event: MouseEvent, { emit }: Context): void {
  if (!grid(table) || !(event.target instanceof Element)) return;
  const cell = event.target.closest<HTMLElement>('[role="gridcell"]');
  if (cell && table.contains(cell)) editCell(cell, emit);
}

// The editors that ended with Enter or Escape: the focus that then leaves
// them sends nothing more.
const ended = new WeakSet<HTMLElement>();

function endEdit(editor: HTMLElement, name: "commit-cell" | "cancel-cell", emit: Context["emit"]): void {
  const cell = editor.closest<HTMLElement>("td[data-column]");
  const row = cell?.closest<HTMLElement>("tr[data-id]");
  if (!cell || !row || ended.has(editor)) return;
  ended.add(editor);
  emit(name, { id: row.dataset.id ?? "", column: cell.dataset.column ?? "" });
}

// Enter in a cell's editor (not in a text area, nor with Shift) keeps the
// edit, and Escape drops it; the table's own keys do not see them.
export function editorKey(editor: HTMLElement, event: KeyboardEvent, { emit }: Context): void {
  if (event.isComposing) return;
  if (event.key === "Escape") {
    event.preventDefault();
    event.stopPropagation();
    endEdit(editor, "cancel-cell", emit);
  } else if (event.key === "Enter" && !event.shiftKey && !(event.target instanceof HTMLTextAreaElement)) {
    event.preventDefault();
    event.stopPropagation();
    endEdit(editor, "commit-cell", emit);
  }
}

// The focus left the editor (to another element, or out of the page):
// the edit is kept.
export function editorLeft(editor: HTMLElement, event: FocusEvent, { emit }: Context): void {
  const next = event.relatedTarget;
  if (next instanceof Node && editor.contains(next)) return;
  if (!editor.isConnected) return;
  endEdit(editor, "commit-cell", emit);
}

// The panel's checkboxes: the shown columns, in order, and the hidden ones.
// (Its grips are the generated reorder's.)
export function columnsClicked(panel: HTMLElement, event: MouseEvent, { emit }: Context): void {
  if (!(event.target instanceof Element)) return;
  const check = event.target.closest<HTMLInputElement>('[data-part~="column-check"]');
  if (!check || !panel.contains(check)) return;
  const items = Array.from(panel.querySelectorAll<HTMLElement>('[data-part~="column-item"]'));
  const checked = (el: HTMLElement): boolean => el.querySelector<HTMLInputElement>('[data-part~="column-check"]')?.checked ?? false;
  const ids = (els: HTMLElement[]): string[] => els.map((el) => el.dataset.column ?? "");
  emit("columns-change", { ids: ids(items.filter(checked)), hidden: ids(items.filter((el) => !checked(el))) });
}

// The preview of a column that a header's grip drags (the generated
// reorder moves only a copy of the header, and marks the drop place): the
// whole column (the header, the cells, the group rows' and the footer's)
// follows the pointer, and the columns between its place and the drop
// place slide aside by its width, so the table shows the new order before
// the drop. The copy of the header is hidden; the header itself moves.
const previews = new WeakMap<HTMLElement, () => void>();

const headsOf = (table: HTMLElement): HTMLElement[] =>
  Array.from(table.querySelectorAll<HTMLElement>(':scope > thead > tr > th[data-part~="th"]'));

// The cells of a column in this table (not in a table inside a cell).
const columnOf = (table: HTMLElement, id: string): HTMLElement[] =>
  Array.from(table.querySelectorAll<HTMLElement>("th[data-column], td[data-column]")).filter(
    (el) => el.dataset.column === id && el.closest("table") === table,
  );

function previewColumns(root: HTMLElement, event: PointerEvent): void {
  if (event.button !== 0 || !(event.target instanceof Element)) return;
  const table = root.querySelector<HTMLElement>('[data-part~="table"]');
  if (!table || !event.target.closest('[data-part~="column-handle"]')) return;
  previews.get(root)?.();
  let moved: HTMLElement[] = [];
  let released = false;
  let frame = 0;
  const clear = (): void => {
    for (const el of moved) {
      el.style.translate = "";
      el.removeAttribute("data-column-dragging");
      el.removeAttribute("data-column-shifted");
    }
    moved = [];
  };
  const tick = (): void => {
    const heads = headsOf(table);
    const dragged = heads.find((th) => th.hasAttribute("data-dragging"));
    const ghost = root.querySelector<HTMLElement>('[data-ghost][data-part~="th"]');
    if (!dragged || !ghost) {
      clear();
      if (released) return stop();
      frame = requestAnimationFrame(tick);
      return;
    }
    ghost.style.opacity = "0";
    // The copy's move along the row (its `translate` is "x y").
    const dx = Number.parseFloat(ghost.style.translate) || 0;
    const width = dragged.getBoundingClientRect().width;
    const from = heads.indexOf(dragged);
    const rest = heads.filter((th) => th !== dragged);
    const target = rest.find((th) => th.dataset.drop === "before" || th.dataset.drop === "after");
    const to = target ? rest.indexOf(target) + (target.dataset.drop === "after" ? 1 : 0) : from;
    const next: HTMLElement[] = [];
    for (const el of columnOf(table, dragged.dataset.column ?? "")) {
      el.style.translate = `${dx}px 0`;
      el.setAttribute("data-column-dragging", "");
      next.push(el);
    }
    rest.forEach((th, k) => {
      const shift = to > from && k >= from && k < to ? -width : to < from && k >= to && k < from ? width : 0;
      for (const el of columnOf(table, th.dataset.column ?? "")) {
        el.style.translate = shift ? `${shift}px 0` : "";
        el.setAttribute("data-column-shifted", "");
        next.push(el);
      }
    });
    for (const el of moved) {
      if (next.includes(el)) continue;
      el.style.translate = "";
      el.removeAttribute("data-column-dragging");
      el.removeAttribute("data-column-shifted");
    }
    moved = next;
    frame = requestAnimationFrame(tick);
  };
  const release = (): void => {
    released = true;
  };
  const stop = (): void => {
    cancelAnimationFrame(frame);
    clear();
    window.removeEventListener("pointerup", release);
    window.removeEventListener("pointercancel", release);
    previews.delete(root);
  };
  window.addEventListener("pointerup", release);
  window.addEventListener("pointercancel", release);
  previews.set(root, stop);
  frame = requestAnimationFrame(tick);
}

const downs = new WeakMap<HTMLElement, (event: PointerEvent) => void>();

export function mount(root: HTMLElement, _context: Context): void {
  const down = (event: PointerEvent): void => previewColumns(root, event);
  root.addEventListener("pointerdown", down);
  downs.set(root, down);
}

export function unmount(root: HTMLElement): void {
  const down = downs.get(root);
  if (down) root.removeEventListener("pointerdown", down);
  downs.delete(root);
  previews.get(root)?.();
}

// The cell whose editor had the focus, to go back to when it closes.
const editing = new WeakMap<HTMLElement, { row: string; column: string }>();

// After each render (the first too): an editor opens with the focus in it;
// when it closes, the focus goes back to its cell (the generated roving
// makes it the tab stop). The generated reorders, motion and rovings run
// around it.
export function update(root: HTMLElement, _context: Context): void {
  const table = root.querySelector<HTMLElement>('[data-part~="table"]');
  if (!table || !grid(table)) return;
  const active = document.activeElement;
  const open = allCells(table).find((cell) => cell.hasAttribute("data-editing") && (cell === active || cell.tabIndex === 0));
  if (open && !open.contains(active === open ? null : active)) {
    const field = open.querySelector<HTMLElement>("input, select, textarea, [contenteditable], button");
    if (field && (active === open || active === document.body || active === null)) {
      editing.set(root, { row: open.parentElement?.dataset.id ?? "", column: open.dataset.column ?? "" });
      field.focus();
    }
  }
  const last = editing.get(root);
  if (last && (active === document.body || active === null)) {
    const cell = allCells(table).find((c) => c.parentElement?.dataset.id === last.row && c.dataset.column === last.column);
    if (cell && !cell.hasAttribute("data-editing")) {
      editing.delete(root);
      cell.focus();
    }
  }
}
