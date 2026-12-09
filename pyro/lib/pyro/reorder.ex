defmodule Pyro.Reorder do
  @moduledoc """
  Reordering (`reorder` in the DSL): moving an item of a list, or of one of
  several lists (Kanban's lanes), by its handle, with the keyboard or the
  pointer. A component may have several (KanbanBoard moves its cards and
  its lanes); one generated module runs them all, beside the controller,
  whose `emits:` hold its events:

      reorder :items do
        items :item
        handle :handle
        emit :move
        status :status
      end

  It is generated TypeScript, as `Pyro.Roving` is: Solid writes it as
  `<file>.reorder.ts`, LiveView's colocated hook inlines it before the
  controller. Both call `reorderMount`, `reorderUpdate` and
  `reorderUnmount` with the controller's context, before the controller's
  own `mount`, `update` and `unmount`; a controller may import
  `reorderLanding` from it. It changes no structure, only attributes,
  through the context's `js` (so they survive a LiveView patch):

  - **Items** are the elements of the part `items` with a `data-id`, in
    order; `data-label` names one in the status. With `groups`, an item
    belongs to the nearest element of that part (a lane), which has a
    `data-id` too.
  - **The keyboard,** on a handle (the part `handle` in an item): Space or
    Enter picks the item up (`data-picked`, `data-lifted`,
    `aria-pressed="true"`); the arrows, Home and End move the drop place,
    shown as `data-drop="before"` or `"after"` on the target item (or
    `"last"` on an empty group); Space or Enter drops; Escape cancels; Tab
    cancels without a word. With groups, the arrows across the axis move
    to the next group. A step forward puts the drop place after the item
    it passed, a step back before it (one step sends the neighbor: `after`
    the next item, `before` the previous one).
  - **Fixed items:** an item without a handle does not move. A run of them
    at the start or the end of a list (a group) stays there: no drop place
    is offered before or past it, by the pointer or the keyboard, and the
    keyboard stops at it.
  - **Rows,** with `rows` (and `groups`): the groups sit in rows (swimlanes,
    the nearest element of that part, with a `data-id`). A drop sends `row`
    too, and the arrows across the axis go through the groups of every row
    in order; a step along the axis past the end of a group goes on in the
    same group (by its `data-id`) of the next row, or the previous one.
  - **Nesting,** with `nest` (not with `groups`): items nest, a tree; an
    item's children are the items inside its element. A drop may also go
    `inside` an item (as its last child). While an item is picked up, the
    arrows along the axis move the drop place between the visible items
    (the moved item and its descendants are left out), and the arrows
    across it change its depth: one level deeper is `inside` the item above
    the place, one level up `after` its parent; a place `before` the item
    below it is at that item's depth. The pointer drops `inside` an item in
    the middle of its first child (its line), before or after it at the
    edges. A drop is never offered inside the item itself or its
    descendants. The status's `data-place` (and `data-place-top` at the top
    level), when present, says each new place, with `{name}`, `{position}`,
    `{count}` and `{parent}` (the label of the new parent).
  - **Full groups:** a group with `data-full` (a lane at its limit) takes
    no item from another group: no drop place is offered in it, and the
    keyboard passes over it to the next group that takes the item. Its
    own items still move in it, and with `rows` an item moves into the
    same group (by its `data-id`) of another row: a move to another row of
    the same lane does not add to the lane.
  - **The pointer,** on a handle; with `drag :item` anywhere on an item
    that has a handle but on its controls (buttons, inputs,
    `data-no-activate`; a link drags, and a press on it without a move
    follows it, and it has no native drag); with `drag :a_part` anywhere on
    that part of the item but its controls. A press on an item of another reorder inside
    the item (a card in a lane) belongs to that reorder, and a press
    without a move stays a click: after 4px the item gets `data-dragging`
    and a copy of it (`data-ghost` and `data-lifted`, appended to the root
    so the component's styles reach it, or to the open popover the item is
    in, so the top layer does not cover it) follows the pointer; after a drop,
    `reorderLanding(root, items)` gives the copy's last box once, for a
    slide of the item from there (`Pyro.Motion`); the drop place follows
    the item under the pointer (its half along the axis); the edges of the
    scroll container scroll, and the drop place follows the items that the
    scroll brings under a still pointer; Escape cancels; the click after a drop (in
    the task of the pointerup) is swallowed, and a link's does not open.
  - **A drop** that changes the order sends `emit` with `{id, target,
    position}` (`position` is `before`, `after` or `last`, `target` nil for
    `last`), and `group` with groups. The item keeps `data-pending` until
    the caller's items come back (`reorderUpdate`): moves are controlled.
  - **The status,** with `status`: a `role="status"` part whose
    `data-picked`, `data-moved`, `data-dropped` and `data-cancelled` hold
    the messages, with `{name}`, `{position}` and `{count}` in them; the
    status shows the one for each step.
  - **Presence,** with `presence`: while its prop is true (the latest
    value, from `reorderUpdate`), a move sends `pick_up {id}`, `put_down
    {id}` and `drop_target {id, target, position}` (and `group`) as it
    happens, so the caller can show it to other users. An item with
    `data-moving` (another user moves it, as the caller marks it) does not
    move: neither the pointer nor the keyboard picks it up.
  """

  @keys [:items, :handle, :groups, :rows, :status, :axis, :event, :drag, :nest, :presence]

  @doc """
  The TypeScript. `root_class` finds the component's own items (not those
  of a nested one); `reorders` are the configurations, each a map with the
  selectors `items`, `handle`, `groups`, `rows` and `status`, `axis` (`"x"` or
  `"y"`), `event` (kebab-case), `drag` (`"handle"`, `"item"` or a part's
  selector), `nest` (a boolean) and `presence` (nil, or `%{prop:, pickUp:, putDown:,
  dropTarget:}` with the prop's camelCase key and kebab-case events).
  """
  def source(opts) do
    root = "." <> Keyword.fetch!(opts, :root_class)

    configs =
      opts
      |> Keyword.fetch!(:reorders)
      |> Enum.map_join("\n", fn c -> "  " <> config(c) <> "," end)

    """
    // Reordering by a handle, with the keyboard or the pointer (`Pyro.Reorder`).
    // It sets attributes only; the caller moves the items.
    interface ReorderJs {
      setAttribute(el: Element, name: string, value: string): void;
      removeAttribute(el: Element, name: string): void;
    }

    interface ReorderContext {
      props?: object;
      emit?: (name: string, detail?: object) => void;
      js: ReorderJs;
    }

    interface ReorderConfig {
      items: string;
      handle: string;
      groups: string | null;
      rows: string | null;
      status: string | null;
      axis: string;
      event: string;
      drag: string;
      nest: boolean;
      presence: { prop: string; pickUp: string; putDown: string; dropTarget: string | null } | null;
    }

    interface ReorderDrop {
      target: HTMLElement | null;
      position: "before" | "after" | "inside" | "last";
      group: HTMLElement | null;
    }

    // A place of a nested move: the gap before the visible item `gap` (the
    // moved item and its descendants left out), and the depth there.
    interface ReorderNestPlace {
      gap: number;
      depth: number;
    }

    interface ReorderSession {
      config: ReorderConfig;
      item: HTMLElement;
      drop: ReorderDrop | null;
      cancel: (() => void) | null;
      place?: ReorderNestPlace;
    }

    interface ReorderLanding {
      id: string;
      rect: DOMRect;
    }

    // The reorders of the component, with their parts as selectors.
    const reorderConfigs: ReorderConfig[] = [
    #{configs}
    ];
    const reorderRoot = #{Jason.encode!(root)};
    const reorderSessions = new WeakMap<HTMLElement, ReorderSession>();
    // The latest context (from `reorderUpdate`): a presence reads its prop
    // when a move happens.
    const reorderContexts = new WeakMap<HTMLElement, ReorderContext>();
    // The controls of an item, where a press is not a drag. A link is not
    // one: a press on it without a move follows it, a drag moves the item.
    const reorderControls = "button, input, select, textarea, label, summary, [contenteditable], [data-no-activate]";

    // With a presence that is on (its prop is true), the steps of a move go
    // to the caller as they happen, so it can show them to other users.
    function reorderTell(root: HTMLElement, config: ReorderConfig, step: "pickUp" | "putDown" | "dropTarget", detail: object): void {
      const presence = config.presence;
      const context = reorderContexts.get(root);
      const name = presence ? presence[step] : null;
      if (!presence || !name || !context?.props) return;
      if (Object.entries(context.props).some(([key, on]) => key === presence.prop && on === true)) context.emit?.(name, detail);
    }

    function reorderTarget(root: HTMLElement, config: ReorderConfig, item: HTMLElement, drop: ReorderDrop | null): void {
      const detail: Record<string, string | null> = {
        id: item.dataset.id ?? "",
        target: drop?.target?.dataset.id ?? null,
        position: drop ? drop.position : null,
      };
      if (config.groups) detail.group = drop?.group?.dataset.id ?? null;
      if (config.rows) detail.row = reorderRowOf(config, drop?.group ?? null);
      reorderTell(root, config, "dropTarget", detail);
    }

    // Where the last pointer drop let an item go (its copy's box), by the
    // items' selector, for a slide (`reorderLanding`).
    const reorderLandings = new WeakMap<HTMLElement, Map<string, ReorderLanding>>();

    const reorderOwn = (root: HTMLElement, selector: string): HTMLElement[] =>
      Array.from(root.querySelectorAll<HTMLElement>(selector)).filter(
        (el) => !el.closest("[data-ghost]") && el.parentElement?.closest(reorderRoot) === root,
      );

    const reorderGroupOf = (config: ReorderConfig, item: HTMLElement): HTMLElement | null =>
      config.groups ? item.closest<HTMLElement>(config.groups) : null;

    // Whether two groups are one group, or with `rows` the same group (its
    // `data-id`) of two rows, which a full group's limit counts as one.
    const reorderSameGroup = (config: ReorderConfig, a: HTMLElement | null, b: HTMLElement | null): boolean =>
      a === b || (!!config.rows && !!a && !!b && a.dataset.id !== undefined && a.dataset.id === b.dataset.id);

    // The row (`rows`) of a group: the `data-id` of the nearest row around it.
    const reorderRowOf = (config: ReorderConfig, group: HTMLElement | null): string | null =>
      (config.rows ? group?.closest<HTMLElement>(config.rows)?.dataset.id : null) ?? null;

    const reorderSiblings = (root: HTMLElement, config: ReorderConfig, group: HTMLElement | null): HTMLElement[] =>
      reorderOwn(root, config.items).filter((el) => reorderGroupOf(config, el) === group);

    const reorderSame = (a: ReorderDrop | null, b: ReorderDrop | null): boolean =>
      a === b || (a !== null && b !== null && a.target === b.target && a.position === b.position && a.group === b.group);

    function reorderMark(root: HTMLElement, context: ReorderContext, drop: ReorderDrop | null): void {
      for (const el of root.querySelectorAll("[data-drop]")) context.js.removeAttribute(el, "data-drop");
      if (!drop) return;
      if (drop.target) context.js.setAttribute(drop.target, "data-drop", drop.position);
      else if (drop.group) context.js.setAttribute(drop.group, "data-drop", "last");
    }

    // The status's message for a step, with the item's name and place (its
    // own place, or the new one after a move).
    function reorderSay(root: HTMLElement, config: ReorderConfig, step: "picked" | "moved" | "dropped" | "cancelled", item: HTMLElement, position?: number, count?: number): void {
      const status = config.status ? root.querySelector<HTMLElement>(config.status) : null;
      const template = status?.dataset[step];
      if (!status || template === undefined) return;
      const list = config.nest
        ? reorderChildren(root, config, reorderParent(root, config, item))
        : reorderSiblings(root, config, reorderGroupOf(config, item));
      status.textContent = template
        .replaceAll("{name}", item.dataset.label ?? "")
        .replaceAll("{position}", String(position ?? list.indexOf(item) + 1))
        .replaceAll("{count}", String(count ?? list.length));
    }

    // A place among `list` (the group's items but the moved one): before the
    // item at `at`, after the last, or the end of an empty group.
    const reorderAt = (list: HTMLElement[], at: number, group: HTMLElement | null): ReorderDrop =>
      list.length === 0
        ? { target: null, position: "last", group }
        : at < list.length
          ? { target: list[at], position: "before", group }
          : { target: list[list.length - 1], position: "after", group };

    // A place reached by a move forward: after the item that it passed.
    const reorderAfter = (list: HTMLElement[], at: number, group: HTMLElement | null): ReorderDrop =>
      at > 0 && at <= list.length ? { target: list[at - 1], position: "after", group } : reorderAt(list, at, group);

    // The index in `list` before which `drop` puts the item.
    const reorderIndex = (list: HTMLElement[], drop: ReorderDrop): number =>
      drop.target ? list.indexOf(drop.target) + (drop.position === "after" ? 1 : 0) : list.length;

    // An item with a handle of its own moves; one without stays.
    const reorderMovable = (config: ReorderConfig, el: HTMLElement): boolean =>
      Array.from(el.querySelectorAll(config.handle)).some((handle) => handle.closest(config.items) === el);

    // Nesting (`nest`) --------------------------------------------------------

    // The item around an item (its parent), or null at the top.
    function reorderParent(root: HTMLElement, config: ReorderConfig, el: HTMLElement): HTMLElement | null {
      const parent = el.parentElement?.closest<HTMLElement>(config.items) ?? null;
      return parent && root.contains(parent) && parent.parentElement?.closest(reorderRoot) === root ? parent : null;
    }

    function reorderDepth(root: HTMLElement, config: ReorderConfig, el: HTMLElement): number {
      let depth = 1;
      for (let p = reorderParent(root, config, el); p; p = reorderParent(root, config, p)) depth++;
      return depth;
    }

    // The children of `parent` (the top level for null), in order.
    const reorderChildren = (root: HTMLElement, config: ReorderConfig, parent: HTMLElement | null): HTMLElement[] =>
      reorderOwn(root, config.items).filter((el) => reorderParent(root, config, el) === parent);

    // The visible items that a nested drop goes between: all but the moved
    // item and its descendants, in order.
    const reorderRows = (root: HTMLElement, config: ReorderConfig, item: HTMLElement): HTMLElement[] =>
      reorderOwn(root, config.items).filter((el) => el !== item && !item.contains(el));

    // The depths that a gap takes: from the depth of the item below it (it
    // goes before that item) to one deeper than the item above (inside it).
    function reorderRange(root: HTMLElement, config: ReorderConfig, rows: HTMLElement[], gap: number): [number, number] {
      const above = rows[gap - 1];
      const below = rows[gap];
      const max = above ? reorderDepth(root, config, above) + 1 : 1;
      const min = below ? reorderDepth(root, config, below) : 1;
      return [Math.min(min, max), max];
    }

    // The drop of a place: before the item below at its depth, inside the
    // item above one deeper, else after the ancestor of the item above at
    // the depth.
    function reorderNestDrop(root: HTMLElement, config: ReorderConfig, rows: HTMLElement[], place: ReorderNestPlace): ReorderDrop | null {
      const above = rows[place.gap - 1];
      const below = rows[place.gap];
      if (below && (!above || reorderDepth(root, config, below) === place.depth)) return { target: below, position: "before", group: null };
      if (!above) return { target: null, position: "last", group: null };
      const top = reorderDepth(root, config, above);
      if (place.depth > top) return { target: above, position: "inside", group: null };
      let at: HTMLElement | null = above;
      for (let d = top; at && d > place.depth; d--) at = reorderParent(root, config, at);
      return at ? { target: at, position: "after", group: null } : null;
    }

    // The place of the item itself, when it is picked up.
    function reorderNestHome(root: HTMLElement, config: ReorderConfig, item: HTMLElement): ReorderNestPlace {
      const rows = reorderRows(root, config, item);
      const gap = rows.findIndex((el) => (item.compareDocumentPosition(el) & Node.DOCUMENT_POSITION_FOLLOWING) !== 0);
      return { gap: gap < 0 ? rows.length : gap, depth: reorderDepth(root, config, item) };
    }

    // The parent and the index among its children (the moved item left out)
    // that a drop gives the item.
    function reorderNestSpot(root: HTMLElement, config: ReorderConfig, item: HTMLElement, drop: ReorderDrop): { parent: HTMLElement | null; at: number; count: number } {
      const parent = drop.position === "inside" ? drop.target : drop.target ? reorderParent(root, config, drop.target) : null;
      const list = reorderChildren(root, config, parent).filter((el) => el !== item);
      const at =
        drop.position === "inside" || drop.position === "last" || !drop.target
          ? list.length
          : list.indexOf(drop.target) + (drop.position === "after" ? 1 : 0);
      return { parent, at, count: list.length + 1 };
    }

    // The status's message for a new place of a nested move.
    function reorderSayPlace(root: HTMLElement, config: ReorderConfig, item: HTMLElement, drop: ReorderDrop | null): void {
      const status = config.status ? root.querySelector<HTMLElement>(config.status) : null;
      if (!status || !drop) return;
      const spot = reorderNestSpot(root, config, item, drop);
      const template = spot.parent ? status.dataset.place : (status.dataset.placeTop ?? status.dataset.place);
      if (template === undefined) return;
      status.textContent = template
        .replaceAll("{name}", item.dataset.label ?? "")
        .replaceAll("{position}", String(spot.at + 1))
        .replaceAll("{count}", String(spot.count))
        .replaceAll("{parent}", spot.parent?.dataset.label ?? "");
    }

    // A nested step: along the axis to the next gap (`step`), or across it
    // to the next depth (`deeper`), keeping the depth when the gap takes it.
    function reorderNestStep(root: HTMLElement, config: ReorderConfig, item: HTMLElement, session: ReorderSession, step: number, deeper: number, to?: number): ReorderDrop | null {
      const rows = reorderRows(root, config, item);
      const from = session.place ?? reorderNestHome(root, config, item);
      const gap = Math.max(0, Math.min(rows.length, to ?? from.gap + step));
      const [min, max] = reorderRange(root, config, rows, gap);
      const depth = Math.max(min, Math.min(max, from.depth + deeper));
      session.place = { gap, depth };
      return reorderNestDrop(root, config, rows, session.place);
    }

    // The drop place under the pointer in a tree: inside an item in the
    // middle of its line, before or after it at the edges (before its first
    // child when it shows its children). Never in the moved item.
    function reorderNestHit(root: HTMLElement, config: ReorderConfig, item: HTMLElement, target: HTMLElement, x: number, y: number): ReorderDrop | null {
      if (target === item || item.contains(target)) return null;
      const line = target.firstElementChild ?? target;
      const box = line.getBoundingClientRect();
      const size = config.axis === "x" ? box.width : box.height;
      const at = config.axis === "x" ? x - box.left : y - box.top;
      if (at < size / 4) return { target, position: "before", group: null };
      if (at <= (size * 3) / 4) return { target, position: "inside", group: null };
      const first = reorderChildren(root, config, target).find((el) => el !== item);
      return first ? { target: first, position: "before", group: null } : { target, position: "after", group: null };
    }

    // The places (indexes in the group's items but `item`) that a drop may
    // take: never past a run of items without a handle at the start or the
    // end of the group. Null: the group has no place (all its items stay, or
    // it is full, `data-full`, and the item comes from another group).
    function reorderBounds(root: HTMLElement, config: ReorderConfig, item: HTMLElement, group: HTMLElement | null): [number, number] | null {
      if (group && group.hasAttribute("data-full") && !reorderSameGroup(config, reorderGroupOf(config, item), group)) return null;
      const full = reorderSiblings(root, config, group);
      if (full.length === 0) return [0, 0];
      let lead = 0;
      while (lead < full.length && !reorderMovable(config, full[lead])) lead++;
      if (lead === full.length) return null;
      let trail = 0;
      while (!reorderMovable(config, full[full.length - 1 - trail])) trail++;
      const size = full.filter((el) => el !== item).length;
      return [lead, size - trail];
    }

    // A drop place that the bounds allow, or null.
    function reorderAllowed(root: HTMLElement, config: ReorderConfig, item: HTMLElement, drop: ReorderDrop | null): ReorderDrop | null {
      if (!drop) return null;
      const bounds = reorderBounds(root, config, item, drop.group);
      if (!bounds) return null;
      const at = reorderIndex(reorderSiblings(root, config, drop.group).filter((el) => el !== item), drop);
      return at >= bounds[0] && at <= bounds[1] ? drop : null;
    }

    // The drop place one step (-1 or 1) from `drop`, or from the item's own
    // place: forward, after the item it passed; back, before it. `across`
    // moves to the next group that has a place, at its end. At a bound the
    // place stays.
    function reorderStep(root: HTMLElement, config: ReorderConfig, item: HTMLElement, drop: ReorderDrop | null, step: number, across: boolean): ReorderDrop | null {
      const group = drop ? drop.group : reorderGroupOf(config, item);
      if (across) {
        const all = reorderOwn(root, config.groups ?? "");
        for (let at = all.findIndex((el) => el === group) + step; at >= 0 && at < all.length; at += step) {
          const bounds = reorderBounds(root, config, item, all[at]);
          if (!bounds) continue;
          const list = reorderSiblings(root, config, all[at]).filter((el) => el !== item);
          return reorderAt(list, bounds[1], all[at]);
        }
        return drop;
      }
      const bounds = reorderBounds(root, config, item, group);
      if (!bounds) return drop;
      const list = reorderSiblings(root, config, group).filter((el) => el !== item);
      const at = drop ? reorderIndex(list, drop) : reorderSiblings(root, config, group).indexOf(item);
      const to = Math.max(bounds[0], Math.min(bounds[1], at + step));
      if (to === at) return reorderNextRow(root, config, item, group, step) ?? drop;
      return step > 0 ? reorderAfter(list, to, group) : reorderAt(list, to, group);
    }

    // With rows: past the end of a group along the axis, the same group (by
    // its `data-id`) in the next row (or the previous one, at its end), which
    // has a place; else null.
    function reorderNextRow(root: HTMLElement, config: ReorderConfig, item: HTMLElement, group: HTMLElement | null, step: number): ReorderDrop | null {
      if (!config.rows || !config.groups || !group) return null;
      const rows = reorderOwn(root, config.rows);
      const id = group.dataset.id;
      for (let at = rows.findIndex((row) => row.contains(group)) + step; at >= 0 && at < rows.length; at += step) {
        const next = reorderOwn(root, config.groups).find((el) => el.dataset.id === id && rows[at].contains(el));
        const bounds = next ? reorderBounds(root, config, item, next) : null;
        if (!next || !bounds) continue;
        const list = reorderSiblings(root, config, next).filter((el) => el !== item);
        return step > 0 ? reorderAt(list, bounds[0], next) : reorderAt(list, bounds[1], next);
      }
      return null;
    }

    function reorderEnd(root: HTMLElement, drop: boolean, landed?: DOMRect): void {
      const session = reorderSessions.get(root);
      const context = reorderContexts.get(root);
      if (!session || !context) return;
      reorderSessions.delete(root);
      session.cancel?.();
      const { config, item } = session;
      reorderTell(root, config, "putDown", { id: item.dataset.id ?? "" });
      for (const name of ["data-picked", "data-dragging", "data-lifted"]) context.js.removeAttribute(item, name);
      const handle = item.querySelector(config.handle);
      if (handle) context.js.removeAttribute(handle, "aria-pressed");
      reorderMark(root, context, null);
      const place = session.drop;
      if (!drop || !place) return reorderSay(root, config, drop ? "dropped" : "cancelled", item);
      let at: number;
      let count: number;
      if (config.nest) {
        if (place.target && (place.target === item || item.contains(place.target))) return reorderSay(root, config, "dropped", item);
        const spot = reorderNestSpot(root, config, item, place);
        const parent = reorderParent(root, config, item);
        if (spot.parent === parent && reorderChildren(root, config, parent).indexOf(item) === spot.at) return reorderSay(root, config, "dropped", item);
        at = spot.at;
        count = spot.count;
      } else {
        const full = reorderSiblings(root, config, place.group);
        const list = full.filter((el) => el !== item);
        at = reorderIndex(list, place);
        count = list.length + 1;
        if (place.target === item || full.indexOf(item) === at) return reorderSay(root, config, "dropped", item);
      }
      const detail: Record<string, string | null> = {
        id: item.dataset.id ?? "",
        target: place.position === "last" ? null : (place.target?.dataset.id ?? null),
        position: place.position,
      };
      if (config.groups) detail.group = place.group?.dataset.id ?? null;
      if (config.rows) detail.row = reorderRowOf(config, place.group);
      context.js.setAttribute(item, "data-pending", "");
      if (landed) {
        const landings = reorderLandings.get(root) ?? new Map<string, ReorderLanding>();
        landings.set(config.items, { id: detail.id ?? "", rect: landed });
        reorderLandings.set(root, landings);
      }
      reorderSay(root, config, "moved", item, at + 1, count);
      context.emit?.(config.event, detail);
    }

    // The reorder whose handle has the focus, and its item.
    function reorderFocused(root: HTMLElement, target: EventTarget | null): { config: ReorderConfig; item: HTMLElement; handle: HTMLElement } | null {
      if (!(target instanceof Element)) return null;
      for (const config of reorderConfigs) {
        const handle = target.closest<HTMLElement>(config.handle);
        const item = handle?.closest<HTMLElement>(config.items);
        if (handle && item && item.parentElement?.closest(reorderRoot) === root) return { config, item, handle };
      }
      return null;
    }

    function reorderKey(root: HTMLElement, event: KeyboardEvent): void {
      const context = reorderContexts.get(root);
      const focused = reorderFocused(root, event.target);
      if (!context || !focused) return;
      const { config, item, handle } = focused;
      const session = reorderSessions.get(root);
      const rtl = getComputedStyle(root).direction === "rtl";
      const keys = config.axis === "x"
        ? { previous: rtl ? "ArrowRight" : "ArrowLeft", next: rtl ? "ArrowLeft" : "ArrowRight", before: "ArrowUp", after: "ArrowDown" }
        : { previous: "ArrowUp", next: "ArrowDown", before: rtl ? "ArrowRight" : "ArrowLeft", after: rtl ? "ArrowLeft" : "ArrowRight" };
      if (!session || session.item !== item) {
        if (event.key !== " " && event.key !== "Enter") return;
        event.preventDefault();
        // Another user moves the item: it stays where it is.
        if (item.hasAttribute("data-moving")) return;
        if (session) reorderEnd(root, false);
        reorderSessions.set(root, { config, item, drop: null, cancel: null });
        reorderTell(root, config, "pickUp", { id: item.dataset.id ?? "" });
        context.js.setAttribute(item, "data-picked", "");
        context.js.setAttribute(item, "data-lifted", "");
        context.js.setAttribute(handle, "aria-pressed", "true");
        reorderSay(root, config, "picked", item);
        return;
      }
      if (event.key === " " || event.key === "Enter") {
        event.preventDefault();
        reorderEnd(root, true);
      } else if (event.key === "Escape") {
        event.preventDefault();
        event.stopPropagation();
        reorderEnd(root, false);
      } else if (event.key === "Tab") {
        reorderEnd(root, false);
      } else if (config.nest) {
        let drop: ReorderDrop | null;
        if (event.key === keys.previous) drop = reorderNestStep(root, config, item, session, -1, 0);
        else if (event.key === keys.next) drop = reorderNestStep(root, config, item, session, 1, 0);
        else if (event.key === keys.before) drop = reorderNestStep(root, config, item, session, 0, -1);
        else if (event.key === keys.after) drop = reorderNestStep(root, config, item, session, 0, 1);
        else if (event.key === "Home") drop = reorderNestStep(root, config, item, session, 0, 0, 0);
        else if (event.key === "End") drop = reorderNestStep(root, config, item, session, 0, 0, Infinity);
        else return;
        event.preventDefault();
        session.drop = drop;
        reorderMark(root, context, drop);
        reorderTarget(root, config, item, drop);
        reorderSayPlace(root, config, item, drop);
      } else {
        const group = session.drop ? session.drop.group : reorderGroupOf(config, item);
        const list = reorderSiblings(root, config, group).filter((el) => el !== item);
        let drop: ReorderDrop | null = session.drop;
        if (event.key === keys.previous) drop = reorderStep(root, config, item, drop, -1, false);
        else if (event.key === keys.next) drop = reorderStep(root, config, item, drop, 1, false);
        else if (event.key === keys.before && config.groups) drop = reorderStep(root, config, item, drop, -1, true);
        else if (event.key === keys.after && config.groups) drop = reorderStep(root, config, item, drop, 1, true);
        else if (event.key === "Home" || event.key === "End") {
          const bounds = reorderBounds(root, config, item, group);
          if (bounds) drop = event.key === "Home" ? reorderAt(list, bounds[0], group) : reorderAfter(list, bounds[1], group);
        } else return;
        event.preventDefault();
        session.drop = drop;
        reorderMark(root, context, drop);
        reorderTarget(root, config, item, drop);
      }
    }

    // The drop place under the pointer: the item's half along the axis, or
    // the end of an empty group.
    function reorderHit(root: HTMLElement, config: ReorderConfig, item: HTMLElement, x: number, y: number): ReorderDrop | null {
      const under = document.elementFromPoint(x, y);
      const target = under?.closest<HTMLElement>(config.items);
      if (target && target.parentElement?.closest(reorderRoot) === root) {
        if (config.nest) return reorderNestHit(root, config, item, target, x, y);
        if (target === item) return null;
        const box = target.getBoundingClientRect();
        const after = config.axis === "x" ? x > box.left + box.width / 2 : y > box.top + box.height / 2;
        return reorderAllowed(root, config, item, { target, position: after ? "after" : "before", group: reorderGroupOf(config, target) });
      }
      const group = config.groups ? under?.closest<HTMLElement>(config.groups) : null;
      if (group && group.parentElement?.closest(reorderRoot) === root) {
        const bounds = reorderBounds(root, config, item, group);
        const list = reorderSiblings(root, config, group).filter((el) => el !== item);
        return bounds ? reorderAt(list, bounds[1], group) : null;
      }
      return null;
    }

    // Scrolls the containers whose edge the pointer is at; whether any moved.
    function reorderScroll(el: Element | null, x: number, y: number): boolean {
      let moved = false;
      const by = (node: Element, top: number, left: number): void => {
        const before = node.scrollTop + node.scrollLeft;
        node.scrollTop += top;
        node.scrollLeft += left;
        if (node.scrollTop + node.scrollLeft !== before) moved = true;
      };
      for (let node = el; node; node = node.parentElement) {
        const style = getComputedStyle(node);
        if (!/auto|scroll/.test(style.overflowX + style.overflowY)) continue;
        const box = node.getBoundingClientRect();
        const top = y < box.top + 48 ? -12 : y > box.bottom - 48 ? 12 : 0;
        const left = x < box.left + 48 ? -12 : x > box.right - 48 ? 12 : 0;
        if (top || left) by(node, top, left);
      }
      const page = y < 48 ? -12 : y > window.innerHeight - 48 ? 12 : 0;
      if (page) {
        const before = window.scrollY;
        window.scrollBy(0, page);
        if (window.scrollY !== before) moved = true;
      }
      return moved;
    }

    // Where a pointer drag of `config` starts: on a handle; with `drag:
    // "item"` anywhere on an item that has one, but on its controls; with a
    // part, anywhere on that part of the item, but on its controls. A press
    // on an item of another reorder inside the item is that reorder's.
    function reorderGrab(root: HTMLElement, config: ReorderConfig, target: Element): { item: HTMLElement; handle: HTMLElement } | null {
      const own = target.closest<HTMLElement>(config.handle);
      let item: HTMLElement | null = own ? own.closest<HTMLElement>(config.items) : null;
      if (!own) {
        if (config.drag === "handle") return null;
        item = target.closest<HTMLElement>(config.items);
        const control = target.closest(reorderControls);
        if (!item || (control && item.contains(control))) return null;
        if (config.drag !== "item" && target.closest(config.drag)?.closest(config.items) !== item) return null;
      }
      if (!item || item.parentElement?.closest(reorderRoot) !== root || item.hasAttribute("data-moving")) return null;
      for (const other of reorderConfigs) {
        const inner = other === config ? null : target.closest(other.items);
        if (inner && inner !== item && item.contains(inner)) return null;
      }
      const handle = own ?? Array.from(item.querySelectorAll<HTMLElement>(config.handle)).find((el) => el.closest(config.items) === item);
      if (!handle || (handle instanceof HTMLButtonElement && handle.disabled)) return null;
      return { item, handle };
    }

    // A list (no groups, no nesting) under the pointer: its items' middles
    // along the axis, measured once without their translations (a preview
    // that slides the items aside, as DataTable's columns, must not move
    // the places it is drawn from), and again after a scroll or a resize.
    interface ReorderLayout {
      items: { el: HTMLElement; mid: number; size: number }[];
      home: number;
      box: { left: number; top: number; right: number; bottom: number };
    }

    const reorderShift = (el: HTMLElement): [number, number] => {
      const value = getComputedStyle(el).translate;
      if (!value || value === "none") return [0, 0];
      const [tx, ty] = value.split(" ").map((v) => Number.parseFloat(v) || 0);
      return [tx ?? 0, ty ?? 0];
    };

    function reorderMeasure(root: HTMLElement, config: ReorderConfig, item: HTMLElement): ReorderLayout {
      const full = reorderSiblings(root, config, null);
      const rootBox = root.getBoundingClientRect();
      const box = { left: rootBox.left, top: rootBox.top, right: rootBox.right, bottom: rootBox.bottom };
      const items = full
        .filter((el) => el !== item)
        .map((el) => {
          const r = el.getBoundingClientRect();
          const [tx, ty] = reorderShift(el);
          const left = r.left - tx;
          const top = r.top - ty;
          box.left = Math.min(box.left, left);
          box.top = Math.min(box.top, top);
          box.right = Math.max(box.right, left + r.width);
          box.bottom = Math.max(box.bottom, top + r.height);
          return config.axis === "x" ? { el, mid: left + r.width / 2, size: r.width } : { el, mid: top + r.height / 2, size: r.height };
        });
      return { items, home: Math.max(0, full.indexOf(item)), box };
    }

    // The drop place in a list: before the first item whose middle the
    // pointer has not passed. An item counts as passed a few pixels beyond
    // its middle in the way of the move, and stays passed until the pointer
    // is a few pixels back before it, so a pointer that rests at a middle
    // does not flip the place. `at` is the current index (the item's own
    // place at first); the item's own place is no drop.
    function reorderLinearHit(root: HTMLElement, config: ReorderConfig, item: HTMLElement, layout: ReorderLayout, at: number, x: number, y: number): { at: number; drop: ReorderDrop | null } {
      const { box } = layout;
      if (x < box.left || x > box.right || y < box.top || y > box.bottom) return { at: layout.home, drop: null };
      const pos = config.axis === "x" ? x : y;
      let next = 0;
      for (const [i, m] of layout.items.entries()) {
        const band = Math.min(8, m.size / 4);
        if (!(i < at ? pos > m.mid - band : pos > m.mid + band)) break;
        next = i + 1;
      }
      if (next === layout.home) return { at: next, drop: null };
      const list = layout.items.map((m) => m.el);
      return { at: next, drop: reorderAllowed(root, config, item, reorderAt(list, next, null)) };
    }

    function reorderPointer(root: HTMLElement, event: PointerEvent): void {
      if (event.button !== 0 || !(event.target instanceof Element)) return;
      const target = event.target;
      const grabs = reorderConfigs.flatMap((config) => {
        const grab = reorderGrab(root, config, target);
        return grab ? [{ config, ...grab }] : [];
      });
      // The innermost item, when two reorders could take the press.
      const grab = grabs.find((g) => !grabs.some((o) => o !== g && g.item !== o.item && g.item.contains(o.item)));
      if (!grab) return;
      const { config, item } = grab;
      const startX = event.clientX;
      const startY = event.clientY;
      let ghost: HTMLElement | null = null;
      let start: DOMRect | null = null;
      let frame = 0;
      let x = startX;
      let y = startY;
      const session: ReorderSession = { config, item, drop: null, cancel: null };
      // A list's places, measured when the drag starts and after a scroll
      // or a resize (not on every frame of a preview's slide).
      const linear = !config.nest && !config.groups;
      let layout: ReorderLayout | null = null;
      let at = -1;
      const remeasure = (): void => {
        layout = null;
      };

      // The drop place under the pointer, marked and sent when it changes.
      const track = (context: ReorderContext): void => {
        let drop: ReorderDrop | null;
        if (linear) {
          layout ??= reorderMeasure(root, config, item);
          if (at < 0) at = layout.home;
          const hit = reorderLinearHit(root, config, item, layout, at, x, y);
          at = hit.at;
          drop = hit.drop;
        } else drop = reorderHit(root, config, item, x, y);
        if (reorderSame(drop, session.drop)) return;
        session.drop = drop;
        reorderMark(root, context, drop);
        reorderTarget(root, config, item, drop);
      };
      // A scroll at an edge moves the items under a still pointer: the drop
      // place follows them.
      const tick = (): void => {
        const context = reorderContexts.get(root);
        if (reorderScroll(root, x, y) && context) track(context);
        frame = requestAnimationFrame(tick);
      };
      const move = (e: PointerEvent): void => {
        const context = reorderContexts.get(root);
        if (!context) return;
        x = e.clientX;
        y = e.clientY;
        if (!ghost) {
          if (Math.hypot(x - startX, y - startY) < 4) return;
          reorderEnd(root, false);
          reorderSessions.set(root, session);
          reorderTell(root, config, "pickUp", { id: item.dataset.id ?? "" });
          context.js.setAttribute(item, "data-dragging", "");
          start = item.getBoundingClientRect();
          // The copy is in the root, so the component's (scoped) styles
          // reach it; `data-ghost` keeps it out of the items, and
          // `data-lifted` gives it the motion's lift.
          const copy = item.cloneNode(true);
          if (!(copy instanceof HTMLElement)) return;
          ghost = copy;
          for (const name of ["id", "data-id", "data-dragging", "data-drop", "data-picked", "tabindex"]) ghost.removeAttribute(name);
          ghost.setAttribute("aria-hidden", "true");
          ghost.setAttribute("data-ghost", "");
          ghost.setAttribute("data-lifted", "");
          ghost.inert = true;
          Object.assign(ghost.style, { position: "fixed", margin: "0", left: `${start.left}px`, top: `${start.top}px`, width: `${start.width}px`, height: `${start.height}px`, boxSizing: "border-box", pointerEvents: "none", opacity: "0.9", zIndex: "2147483647", cursor: "grabbing" });
          ghost.style.willChange = "translate";
          // An item in an open popover (a panel in the top layer): the copy
          // goes into the popover, or the panel would cover it.
          const layer = item.closest<HTMLElement>(":popover-open");
          (layer && root.contains(layer) ? layer : root).append(ghost);
          frame = requestAnimationFrame(tick);
        }
        // The copy follows the pointer by a translation (no layout; its own
        // transform is the lift); the drop place is marked and sent only
        // when it changes.
        ghost.style.translate = `${x - startX}px ${y - startY}px`;
        track(context);
      };
      const stop = (): void => {
        window.removeEventListener("pointermove", move);
        window.removeEventListener("pointerup", up);
        window.removeEventListener("pointercancel", cancel);
        window.removeEventListener("keydown", key, true);
        window.removeEventListener("scroll", remeasure, true);
        window.removeEventListener("resize", remeasure);
        cancelAnimationFrame(frame);
        ghost?.remove();
      };
      const up = (): void => {
        if (!ghost || !start) return stop();
        // The click that ends a drag is not a press (nor a link's). It comes
        // in the task of the pointerup, or never (the pressed element left
        // the page): the next click after it is the user's again.
        const swallow = (e: MouseEvent): void => {
          e.stopPropagation();
          e.preventDefault();
        };
        window.addEventListener("click", swallow, { capture: true, once: true });
        setTimeout(() => window.removeEventListener("click", swallow, { capture: true }), 0);
        // The copy's box without its lift: where the item was, moved by the pointer.
        const landed = new DOMRect(start.left + x - startX, start.top + y - startY, start.width, start.height);
        stop();
        reorderEnd(root, true, landed);
      };
      const cancel = (): void => {
        stop();
        if (ghost) reorderEnd(root, false);
      };
      const key = (e: KeyboardEvent): void => {
        if (e.key !== "Escape" || !ghost) return;
        e.preventDefault();
        e.stopPropagation();
        cancel();
      };
      session.cancel = stop;
      window.addEventListener("pointermove", move);
      window.addEventListener("pointerup", up);
      window.addEventListener("pointercancel", cancel);
      window.addEventListener("keydown", key, true);
      window.addEventListener("scroll", remeasure, true);
      window.addEventListener("resize", remeasure);
    }

    const reorderStops = new WeakMap<HTMLElement, () => void>();

    /** Starts the reorders in `root`, from the controller's `mount`. */
    export function reorderMount(root: HTMLElement, context: ReorderContext): void {
      reorderContexts.set(root, context);
      const key = (e: KeyboardEvent): void => reorderKey(root, e);
      const down = (e: PointerEvent): void => reorderPointer(root, e);
      // Leaving the handles cancels a keyboard move.
      const out = (e: FocusEvent): void => {
        const session = reorderSessions.get(root);
        const to = e.relatedTarget instanceof Element ? e.relatedTarget : null;
        if (session && !session.cancel && !to?.closest(session.config.handle)) reorderEnd(root, false);
      };
      // A link or an image of an item that a press drags has no native drag
      // (it would cancel the pointer's).
      const native = (e: DragEvent): void => {
        const target = e.target instanceof Element ? e.target : null;
        if (target && reorderConfigs.some((config) => config.drag !== "handle" && reorderGrab(root, config, target))) e.preventDefault();
      };
      root.addEventListener("keydown", key);
      root.addEventListener("pointerdown", down);
      root.addEventListener("focusout", out);
      root.addEventListener("dragstart", native);
      reorderStops.set(root, () => {
        reorderEnd(root, false);
        root.removeEventListener("keydown", key);
        root.removeEventListener("pointerdown", down);
        root.removeEventListener("focusout", out);
        root.removeEventListener("dragstart", native);
      });
    }

    /** Stops the reorders in `root`, from the controller's `unmount`. */
    export function reorderUnmount(root: HTMLElement): void {
      reorderStops.get(root)?.();
      reorderStops.delete(root);
      reorderContexts.delete(root);
      reorderLandings.delete(root);
    }

    /**
     * Where the last pointer drop of the items (`items`, their selector, or
     * the first reorder's) let its item go: the id and the box of the copy
     * that followed the pointer, once (a slide of the item starts there).
     */
    export function reorderLanding(root: HTMLElement, items?: string): ReorderLanding | null {
      const landings = reorderLandings.get(root);
      const key = items ?? reorderConfigs[0].items;
      const landing = landings?.get(key) ?? null;
      landings?.delete(key);
      return landing;
    }

    /** After the caller's items changed: the pending moves are done. */
    export function reorderUpdate(root: HTMLElement, context: ReorderContext): void {
      reorderContexts.set(root, context);
      for (const el of root.querySelectorAll("[data-pending]")) context.js.removeAttribute(el, "data-pending");
    }
    """
  end

  defp config(c) do
    @keys
    |> Enum.map(fn
      :presence ->
        {"presence",
         c.presence &&
           Jason.OrderedObject.new(
             Enum.map(["prop", "pickUp", "putDown", "dropTarget"], fn k ->
               {k, Map.fetch!(c.presence, String.to_atom(k))}
             end)
           )}

      k ->
        {Atom.to_string(k), Map.fetch!(c, k)}
    end)
    |> Jason.OrderedObject.new()
    |> Jason.encode!()
  end
end
