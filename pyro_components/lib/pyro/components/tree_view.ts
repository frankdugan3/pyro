// The controller of Pyro.Components.TreeView: a click on Load more or on an
// item's toggle, and the moves of grid mode that the template's keys call
// (`*` and Enter on Load more are the template's own). The generated
// roving does the rest of the ARIA tree pattern (Up
// and Down between the visible items, Right opens or goes to the first
// child, Left closes or goes to the parent, Home, End, typeahead, the tab
// stop, and Enter or a click that opens an item). The children of a closed
// item do not render, so the visible items are the tree items in the DOM, in
// order. The caller opens and closes the items.
//
// In grid mode (`role="treegrid"`) the rows take the focus, and the roving
// moves between them as between tree items. Right on a row that is not
// closed goes to its menu, Left on a row that is not open goes to its parent
// row (rows are not nested, as tree items are), and Left on the menu goes
// back to the row. The menus' buttons are not Tab stops, so the tree grid is
// one. A row's drag handle (with `move`) sits in its menu cell, before the
// menu: Right from the row goes to the handle, Right again to the menu.
// While an item is picked up, the arrows on its handle are the reorder's.
import type { Context } from "./tree-view.context";

// An item of the caller's: a tree item, or a row in grid mode; Load more is
// one too, without an id.
const ITEM = '[role="treeitem"][data-id], [role="row"][data-id]';

// The tree (or the tree grid) of an element.
const TREE = '[role="tree"], [role="treegrid"]';

/** True when `el` is in this tree (not in a tree inside an item's content). */
const own = (tree: HTMLElement, el: Element): boolean => el.parentElement?.closest(TREE) === tree;

// The controls of a row's menu cell: its drag handle, then its menu button.
const CELL_CONTROLS = '[data-part~="handle"], [data-part~="trigger"]';

// A row's first control, in its menu cell.
const menuOf = (row: HTMLElement): HTMLElement | null =>
  row.querySelector<HTMLElement>(
    ':scope > [data-part~="menu"] [data-part~="handle"], :scope > [data-part~="menu"] [data-part~="trigger"]',
  );

// The row of the parent of a row (or of Load more) in grid mode.
const parentRow = (row: HTMLElement): HTMLElement | null => {
  const item = row.closest<HTMLElement>('[data-part~="item"]');
  const start = row.matches('[data-part~="more"]') ? row : item;
  const parent = start?.parentElement?.closest<HTMLElement>('[data-part~="item"]');
  return parent?.querySelector<HTMLElement>(':scope > [data-part~="row"]') ?? null;
};

// Grid mode, the template's keys: Right on a row to its menu, Left to the
// parent row (the template tests that the row has them).
export function toMenu(row: HTMLElement, _event: KeyboardEvent, _context: Context): void {
  menuOf(row)?.focus();
}

export function toParent(row: HTMLElement, _event: KeyboardEvent, _context: Context): void {
  parentRow(row)?.focus();
}

// In the menu cell, Left goes back (to the handle, then the row), Right on
// to the menu. These keys go on unless they move the focus: the menu
// button keeps its own Up and Down, an open menu its keys, and a
// picked-up handle's arrows move its item.
function cellKey(cell: HTMLElement, event: KeyboardEvent, back: boolean): void {
  const target = event.target;
  if (!(target instanceof HTMLElement) || !cell.contains(target)) return;
  if (target.closest('[role="menu"]') || target.getAttribute("aria-pressed") === "true") return;
  const controls = Array.from(cell.querySelectorAll<HTMLElement>(CELL_CONTROLS)).filter(
    (el) => el.closest('[data-part~="menu"]') === cell,
  );
  const at = controls.findIndex((el) => el.contains(target));
  const row = cell.closest<HTMLElement>('[role="row"]');
  const to = back ? (controls[at - 1] ?? row) : at >= 0 ? controls[at + 1] : null;
  if (to) {
    event.preventDefault();
    to.focus();
  }
}

export function cellBack(cell: HTMLElement, event: KeyboardEvent, _context: Context): void {
  cellKey(cell, event, true);
}

export function cellNext(cell: HTMLElement, event: KeyboardEvent, _context: Context): void {
  cellKey(cell, event, false);
}

// A click on Load more asks for more; a click on a toggle opens or closes
// its item (and keeps the roving from opening it).
export function clicked(tree: HTMLElement, event: MouseEvent, { emit }: Context): void {
  if (!(event.target instanceof Element)) return;
  const more = event.target.closest<HTMLElement>("[data-more]");
  if (more && own(tree, more)) {
    event.preventDefault();
    more.focus();
    emit("load-more", { parent: more.dataset.parent });
    return;
  }
  const item = event.target.closest<HTMLElement>(ITEM);
  if (!item || !own(tree, item) || !event.target.closest('[data-part~="toggle"]')) return;
  event.preventDefault();
  item.focus();
  emit("toggle", { id: item.dataset.id ?? "", expanded: item.getAttribute("aria-expanded") !== "true" });
}

// After each render: in grid mode the menus' buttons and the handles are not
// Tab stops.
export function update(root: HTMLElement, { js }: Context): void {
  const tree = root.querySelector<HTMLElement>('[role="treegrid"]');
  if (!tree) return;
  for (const button of tree.querySelectorAll<HTMLElement>(
    '[data-part~="menu"][role="gridcell"] :is([data-part~="trigger"], [data-part~="handle"])',
  )) {
    if (own(tree, button) && button.getAttribute("tabindex") !== "-1") js.setAttribute(button, "tabindex", "-1");
  }
}
