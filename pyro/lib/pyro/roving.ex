defmodule Pyro.Roving do
  @moduledoc """
  Roving focus (`roving` in the DSL): the arrow keys, Home and End move the
  focus among the items of an element, as in a toolbar, a tab list, a
  grid of days or a tree.

      roving :days do
        on :month
        items :day_button
        tab_stop true          # tabindex 0 and -1; the first item when none
        layout {:grid, 7}      # :list | :grid | {:grid, n} | :lanes | :cells | :tree
        past_edge :date_change # an arrow past the edge sends an event
        activate :activate     # a click outside a control, or Enter, sends activate
      end

  It is generated TypeScript, one module for all the rovings of a
  component: Solid imports it (`<file>.roving.ts`) and binds its functions
  on the `on` element (and runs its update in an effect after each
  render); LiveView's colocated hook inlines it and calls it from its
  listeners, `mounted` and `updated`. For each roving `name`:

  - `<name>Keydown(container, event, context)`: the keys;
  - `<name>Focus(container, event, context)`, with `tab_stop`: the item
    that gets the focus becomes the tab stop;
  - `<name>Click(container, event, context)`, with `activate`;
  - `<name>Update(root, context)`, with `tab_stop`: after each render,
    each container keeps one tab stop: the one it had, else its current
    item (`aria-current`, `aria-selected="true"` or `data-current`), else
    its first. After `past_edge`, the current item takes the stop and the
    focus once the caller's render arrives.

  The `context` is `{ emit, js }`: `emit` sends an event of the component
  (in kebab-case), `js` sets attributes so that a LiveView patch keeps
  them. A handler of the template that runs first and calls
  `preventDefault()` keeps a key or a click from the roving.

  ## Layouts

  - `:list` (the default): one line; the orientation is the `on`
    element's `aria-orientation` (horizontal unless it says `vertical`),
    or the `orientation` option. Left and Right swap in RTL, and do
    nothing in a text field.
  - `:grid`: rows of the measured width (the items on the first line);
    `{:grid, n}`: rows of `n`. Up and Down move by a row, Left and Right
    to the previous and next item (across rows), Home and End to the ends
    of the row, with Ctrl (or in a grid of one column) to the first and
    last item.
  - `:lanes`: the items' parents are lanes side by side (a board): Up and
    Down in a lane, Left and Right to the nearest item of the next lane
    that has one, Home and End in the lane.
  - `:cells`: the items' parents are rows (`role="gridcell"` items, a
    table's grid mode): the arrows by row and column, Home and End in the
    row, with Ctrl to the first and last cell, Page Up and Page Down by
    `page` rows.
  - `:tree`: the items are tree items in document order: Up and Down,
    Home and End, Right opens a closed item (`expand` sends `{id,
    expanded: true}`) or goes to its first child, Left closes an open one
    or goes to the parent.

  `wrap` (lists) moves from the last item to the first. `past_edge` sends
  an event for an arrow past the first or last item (a grid of days: the
  items' `data-<key>` are ISO dates, and the event's one detail key gets
  the date that the arrow would reach). `activate` sends `{id}`, the
  `data-id` of the item or of the nearest ancestor with one, on Enter (an
  item that is a button or link gets its native click instead) and on a
  click on the item that is not on another control or a text selection.
  `click_on_focus` clicks the item that gets the focus (a tab list's
  automatic activation), unless it is a link or an ancestor has
  `data-activation="manual"`. `typeahead` moves to the next item whose text
  (or `data-label`) starts with the keys typed in the last half second.
  """

  alias Pyro.IR.Names

  @focusable ~s|a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])|

  @doc "The selector of the focusable elements, for `items: :focusable`."
  def focusable, do: @focusable

  @doc "The layouts that `layout` takes."
  def layouts, do: [:list, :grid, :lanes, :cells, :tree]

  @doc "The functions that a roving exports, by DOM event: `[{native, fun}]`."
  def handlers(r) do
    [{"keydown", r.fun <> "Keydown"}] ++
      if(r.tab_stop, do: [{"focusin", r.fun <> "Focus"}], else: []) ++
      if r.activate, do: [{"click", r.fun <> "Click"}], else: []
  end

  @doc """
  The keys of a roving, as `:keys` writes them, for the help
  (`data-keys-help` on its container), the manifest and the check of the
  commands (`Pyro.Keys.Extension`): `[%{keys: text, help: text}]`.
  Typeahead takes the printable keys and is not listed.
  """
  def keys(r) do
    page = if r.page, do: [{"PageUp | PageDown", "Up or down by #{r.page}"}], else: []
    activate = if r.activate, do: [{"Enter", "Open"}], else: []

    for {keys, help} <-
          arrow_keys(r.layout, r.orientation) ++ end_keys(r.layout) ++ page ++ activate,
        do: %{keys: keys, help: help}
  end

  defp arrow_keys(:list, :vertical), do: [{"ArrowUp | ArrowDown", "Previous or next item"}]
  defp arrow_keys(:list, :horizontal), do: [{"InlineStart | InlineEnd", "Previous or next item"}]

  defp arrow_keys(:list, _),
    do: [{"ArrowUp | ArrowDown | InlineStart | InlineEnd", "Previous or next item"}]

  defp arrow_keys(:grid, _),
    do: [
      {"ArrowUp | ArrowDown", "Item above or below"},
      {"InlineStart | InlineEnd", "Previous or next item"}
    ]

  defp arrow_keys(:lanes, _),
    do: [
      {"ArrowUp | ArrowDown", "Previous or next item in the lane"},
      {"InlineStart | InlineEnd", "Item in the lane before or after"}
    ]

  defp arrow_keys(:cells, _),
    do: [
      {"ArrowUp | ArrowDown", "Cell above or below"},
      {"InlineStart | InlineEnd", "Cell before or after"}
    ]

  defp arrow_keys(:tree, _),
    do: [
      {"ArrowUp | ArrowDown", "Previous or next item"},
      {"InlineEnd", "Open the item, or go to its first child"},
      {"InlineStart", "Close the item, or go to its parent"}
    ]

  defp end_keys(layout) when layout in [:grid, :cells],
    do: [{"Home | End", "Start or end of the row"}, {"Ctrl+Home | Ctrl+End", "First or last"}]

  defp end_keys(:lanes), do: [{"Home | End", "First or last in the lane"}]
  defp end_keys(_), do: [{"Home | End", "First or last"}]

  @doc "True when a roving runs after each render (`<name>Update`)."
  def update?(r), do: r.tab_stop

  @doc "The events that the rovings send."
  def events(rovings) do
    rovings
    |> Enum.flat_map(fn r ->
      [r.activate, r.expand, r.past_edge && elem(r.past_edge, 0)]
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  @doc "True when the functions take a context (`{ emit, js }`)."
  def context?(rovings), do: Enum.any?(rovings, &(&1.tab_stop or events([&1]) != []))

  @doc """
  The TypeScript of the rovings of a component. Each is a map with `fun`
  (the functions' prefix), `on` (the container's selector), `items` (the
  items' selector), `layout`, `columns`, `orientation`, `wrap`, `page`,
  `tab_stop`, `typeahead`, `click_on_focus`, `activate`, `expand` and
  `past_edge` (`{event, key}`); `root` is the root's selector.
  """
  def source(rovings, root) do
    events = events(rovings)
    context? = context?(rovings)
    stops? = Enum.any?(rovings, & &1.tab_stop)

    emit_type =
      if events == [],
        do: [],
        else: [
          "  emit: (name: #{Enum.map_join(events, " | ", &Jason.encode!(Names.kebab(&1)))}, detail: object) => void;"
        ]

    context =
      if context?,
        do:
          [
            "/** The last argument: sends an event, and sets attributes that a LiveView patch keeps. */",
            "export interface RovingContext {"
          ] ++
            emit_type ++
            [
              "  js: {",
              "    setAttribute(el: Element, name: string, value: string): void;",
              "    removeAttribute(el: Element, name: string): void;",
              "  };",
              "}",
              ""
            ],
        else: []

    helpers =
      if(stops?, do: ["const ROVING_ROOT = #{Jason.encode!(root)};"], else: []) ++
        [
          ~s|const ROVING_CONTROLS = "a[href], button, input, select, textarea, summary";|,
          "",
          "// The items of a container: not those of a nested container, nor hidden or",
          "// disabled ones; with a tab stop, only focusable ones (a control, an element",
          "// with a `tabindex`, or a grid's cell).",
          "function rovingItems(container: HTMLElement, items: string, on: string, focusable: boolean, cells: boolean): HTMLElement[] {",
          "  return Array.from(container.querySelectorAll<HTMLElement>(items)).filter(",
          "    (el) =>",
          "      el.parentElement?.closest(on) === container &&",
          ~s|      el.closest("[hidden], [inert]") === null &&|,
          ~s|      !el.matches(":disabled") &&|,
          ~s|      (cells ? el.getAttribute("role") === "gridcell" : !focusable \|\| el.matches(ROVING_CONTROLS) \|\| el.hasAttribute("tabindex")),|,
          "  );",
          "}"
        ] ++
        if(stops?,
          do: [
            "",
            "// The tab stop: the one item with `tabindex=\"0\"`.",
            ~s|function rovingStop(items: HTMLElement[], item: HTMLElement, js: RovingContext["js"]): void {|,
            "  for (const el of items) {",
            ~s|    const want = el === item ? "0" : "-1";|,
            ~s|    if (el.getAttribute("tabindex") !== want) js.setAttribute(el, "tabindex", want);|,
            "  }",
            "}",
            "",
            "// The roots whose next render moves a roving's focus to its current item.",
            "const rovingPending = new WeakMap<Element, string>();",
            "",
            "// After each render: each container has one tab stop (the one it had, else",
            "// its current item, else its first); after an arrow past the edge, the",
            "// current item takes it, and the focus.",
            "function rovingSync(root: HTMLElement, name: string, on: string, selector: string, cells: boolean, js: RovingContext[\"js\"]): void {",
            "  const refocus = rovingPending.get(root) === name;",
            "  if (refocus) rovingPending.delete(root);",
            "  const containers = root.matches(on) ? [root] : Array.from(root.querySelectorAll<HTMLElement>(on)).filter((el) => el.closest(ROVING_ROOT) === root);",
            "  for (const container of containers) {",
            "    const items = rovingItems(container, selector, on, true, cells);",
            "    if (items.length === 0) continue;",
            ~s|    const current = items.find((el) => el.matches('[aria-current]:not([aria-current="false"]), [aria-selected="true"], [data-current]'));|,
            ~s|    const had = items.find((el) => el.getAttribute("tabindex") === "0");|,
            "    const item = (refocus ? current ?? had : had ?? current) ?? items[0];",
            "    rovingStop(items, item, js);",
            "    if (refocus) item.focus();",
            "  }",
            "}"
          ],
          else: []
        ) ++
        if(Enum.any?(rovings, & &1.typeahead),
          do: [
            "",
            "// Typeahead: the keys typed in the last half second, by container.",
            "const rovingTyped = new WeakMap<HTMLElement, { text: string; at: number }>();"
          ],
          else: []
        ) ++
        if(Enum.any?(rovings, &(&1.layout in [:lanes, :cells])),
          do: [
            "",
            "// The items by their parents: the lanes of a board, the rows of a grid.",
            "function rovingGroups(items: HTMLElement[]): HTMLElement[][] {",
            "  const groups = new Map<Element | null, HTMLElement[]>();",
            "  for (const el of items) {",
            "    const group = groups.get(el.parentElement) ?? [];",
            "    group.push(el);",
            "    groups.set(el.parentElement, group);",
            "  }",
            "  return Array.from(groups.values());",
            "}"
          ],
          else: []
        ) ++
        if(Enum.any?(rovings, &(&1.layout == :grid and &1.columns == nil)),
          do: [
            "",
            "// The columns of a grid: the items on its first line (by their place on the page,\n// as each may have a parent of its own).",
            "function rovingColumns(items: HTMLElement[]): number {",
            "  const top = items[0]?.getBoundingClientRect().top ?? 0;",
            "  let n = 0;",
            "  for (const el of items) {",
            "    if (Math.abs(el.getBoundingClientRect().top - top) > 1) break;",
            "    n += 1;",
            "  }",
            "  return Math.max(1, n);",
            "}"
          ],
          else: []
        ) ++
        if(Enum.any?(rovings, &(&1.past_edge != nil and elem(&1.past_edge, 1) != nil)),
          do: [
            "",
            "// An ISO day `n` days away.",
            "function rovingAddDays(day: string, n: number): string {",
            ~s|  const [y, m, d] = day.split("-").map(Number);|,
            "  return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10);",
            "}"
          ],
          else: []
        )

    functions = Enum.flat_map(rovings, &functions(&1, context?))

    Enum.join(
      [
        "// Roving focus (`Pyro.Roving`): the arrows, Home and End move the focus among the items."
      ] ++ context ++ helpers ++ functions,
      "\n"
    ) <> "\n"
  end

  defp functions(r, context?) do
    arg = if context?, do: ", context: RovingContext", else: ""

    items =
      "rovingItems(container, #{Jason.encode!(r.items)}, #{Jason.encode!(r.on_selector)}, #{r.tab_stop}, #{r.layout == :cells})"

    keydown(r, arg, items) ++
      if(r.tab_stop, do: focus(r, arg, items), else: []) ++
      if(r.activate, do: click(r, arg, items), else: []) ++
      if r.tab_stop, do: update(r, arg), else: []
  end

  defp keydown(r, arg, items) do
    go = fn indent ->
      if r.tab_stop,
        do: "rovingStop(items, to, context.js);\n#{indent}to.focus();",
        else: "to.focus();"
    end

    click =
      if r.click_on_focus,
        do:
          "\n  if (!(to instanceof HTMLAnchorElement) && !container.closest('[data-activation=\"manual\"]')) to.click();",
        else: ""

    activate =
      if r.activate,
        do: """
          // Enter opens the item; a button or a link gets its native click.
          if (event.key === "Enter") {
            const id = item.closest<HTMLElement>("[data-id]")?.dataset.id;
            if (item.matches(ROVING_CONTROLS) || id === undefined) return;
            event.preventDefault();
            context.emit(#{Jason.encode!(Names.kebab(r.activate))}, { id });
            return;
          }
        """,
        else: ""

    typeahead =
      if r.typeahead,
        do: """
          // Typeahead: the next item whose text starts with the keys typed.
          if (event.key.length === 1 && event.key !== " " && !event.ctrlKey) {
            const now = Date.now();
            const last = rovingTyped.get(container);
            const key = event.key.toLowerCase();
            const text = last && now - last.at < 500 ? last.text + key : key;
            rovingTyped.set(container, { text, at: now });
            const order = [...items.slice(i + 1), ...items.slice(0, i + 1)];
            const to = order.find((el) => (el.dataset.label ?? el.textContent ?? "").trim().toLowerCase().startsWith(text));
            if (!to) return;
            event.preventDefault();
            #{go.("    ")}
            return;
          }
        """,
        else: ""

    ctrl =
      if r.layout in [:grid, :cells],
        do: ~s|  if (event.ctrlKey && event.key !== "Home" && event.key !== "End") return;\n|,
        else: ~s|  if (event.ctrlKey) return;\n|

    [
      "",
      "export function #{r.fun}Keydown(container: HTMLElement, event: KeyboardEvent#{arg}): void {",
      "  if (event.defaultPrevented || event.altKey || event.metaKey) return;",
      "  const items = #{items};",
      "  // A key on the item itself, not on a control inside it.\n  const i = items.findIndex((el) => el === event.target);",
      "  if (i < 0) return;",
      "  const item = items[i];"
    ] ++
      lines(activate) ++
      lines(typeahead) ++
      lines(ctrl) ++
      [
        ~s|  const rtl = getComputedStyle(container).direction === "rtl";|,
        ~s|  const next = rtl ? "ArrowLeft" : "ArrowRight";|,
        ~s|  const previous = rtl ? "ArrowRight" : "ArrowLeft";|
      ] ++
      layout(r) ++
      [
        "  if (!to) return;",
        "  event.preventDefault();"
      ] ++
      lines("  " <> go.("  ") <> click) ++ ["}"]
  end

  # The key's target, `to`, by the layout.
  defp layout(%{layout: :list} = r) do
    {forward, back} =
      case r.orientation do
        :vertical ->
          {~s|event.key === "ArrowDown"|, ~s|event.key === "ArrowUp"|}

        :horizontal ->
          {"event.key === next", "event.key === previous"}

        :both ->
          {~s|event.key === "ArrowDown" \|\| event.key === next|,
           ~s|event.key === "ArrowUp" \|\| event.key === previous|}

        :auto ->
          {"event.key === forward", "event.key === back"}
      end

    auto =
      if r.orientation == :auto,
        do: [
          ~s|  const vertical = container.getAttribute("aria-orientation") === "vertical";|,
          ~s|  const field = event.target instanceof Element && event.target.matches("input, textarea, select, [contenteditable]");|,
          ~s|  if (field && !vertical && (event.key === "ArrowLeft" \|\| event.key === "ArrowRight")) return;|,
          ~s|  const forward = vertical ? "ArrowDown" : next;|,
          ~s|  const back = vertical ? "ArrowUp" : previous;|
        ],
        else: []

    page =
      if r.page,
        do: [
          ~s|  else if (event.key === "PageDown") j = Math.min(items.length - 1, i + #{r.page});|,
          ~s|  else if (event.key === "PageUp") j = Math.max(0, i - #{r.page});|
        ],
        else: []

    auto ++
      [
        "  let j: number;",
        "  if (#{forward}) j = i + 1;",
        "  else if (#{back}) j = i - 1;",
        ~s|  else if (event.key === "Home") j = 0;|,
        ~s|  else if (event.key === "End") j = items.length - 1;|
      ] ++ page ++ ["  else return;"] ++ bounds(r)
  end

  defp layout(%{layout: :grid} = r) do
    columns =
      if r.columns,
        do: "  const columns: number = #{r.columns};",
        else: "  const columns = rovingColumns(items);"

    [
      columns,
      "  const row = i - (i % columns);",
      "  let j: number;",
      ~s|  if (event.key === "ArrowDown") j = i + columns;|,
      ~s|  else if (event.key === "ArrowUp") j = i - columns;|,
      "  else if (event.key === next) j = i + 1;",
      "  else if (event.key === previous) j = i - 1;",
      ~s|  else if (event.key === "Home") j = event.ctrlKey \|\| columns === 1 ? 0 : row;|,
      ~s|  else if (event.key === "End") j = event.ctrlKey \|\| columns === 1 ? items.length - 1 : Math.min(items.length - 1, row + columns - 1);|,
      "  else return;"
    ] ++ bounds(r)
  end

  defp layout(%{layout: :lanes}) do
    [
      "  const lanes = rovingGroups(items);",
      "  const lane = lanes.findIndex((l) => l.includes(item));",
      "  const cards = lanes[lane];",
      "  const k = cards.indexOf(item);",
      "  // The nearest item of the next lane that has one.",
      "  const across = (step: number): HTMLElement | undefined => {",
      "    const other = lanes[lane + step];",
      "    return other ? other[Math.min(k, other.length - 1)] : undefined;",
      "  };",
      "  let to: HTMLElement | undefined;",
      ~s|  if (event.key === "ArrowDown") to = cards[Math.min(cards.length - 1, k + 1)];|,
      ~s|  else if (event.key === "ArrowUp") to = cards[Math.max(0, k - 1)];|,
      "  else if (event.key === next) to = across(1);",
      "  else if (event.key === previous) to = across(-1);",
      ~s|  else if (event.key === "Home") to = cards[0];|,
      ~s|  else if (event.key === "End") to = cards[cards.length - 1];|,
      "  else return;"
    ]
  end

  defp layout(%{layout: :cells} = r) do
    page =
      if r.page,
        do: [
          ~s|  else if (event.key === "PageDown") to = at(r + #{r.page}, c);|,
          ~s|  else if (event.key === "PageUp") to = at(r - #{r.page}, c);|
        ],
        else: []

    [
      "  const rows = rovingGroups(items);",
      "  const r = rows.findIndex((row) => row.includes(item));",
      "  const c = rows[r].indexOf(item);",
      "  const at = (ri: number, ci: number): HTMLElement | undefined => {",
      "    const row = rows[Math.max(0, Math.min(rows.length - 1, ri))];",
      "    return row[Math.max(0, Math.min(row.length - 1, ci))];",
      "  };",
      "  let to: HTMLElement | undefined;",
      ~s|  if (event.key === "ArrowDown") to = at(r + 1, c);|,
      ~s|  else if (event.key === "ArrowUp") to = at(r - 1, c);|,
      "  else if (event.key === next) to = at(r, c + 1);",
      "  else if (event.key === previous) to = at(r, c - 1);",
      ~s|  else if (event.key === "Home") to = event.ctrlKey ? at(0, 0) : at(r, 0);|,
      ~s|  else if (event.key === "End") to = event.ctrlKey ? at(rows.length - 1, Infinity) : at(r, Infinity);|
    ] ++ page ++ ["  else return;"]
  end

  defp layout(%{layout: :tree} = r) do
    expand = fn open ->
      if r.expand,
        do:
          ~s|{ event.preventDefault(); if (item.dataset.id !== undefined) context.emit(#{Jason.encode!(Names.kebab(r.expand))}, { id: item.dataset.id, expanded: #{open} }); return; }|,
        else: "return;"
    end

    [
      ~s|  const expanded = item.getAttribute("aria-expanded");|,
      "  let to: HTMLElement | undefined;",
      ~s|  if (event.key === "ArrowDown") to = items[i + 1];|,
      ~s|  else if (event.key === "ArrowUp") to = items[i - 1];|,
      ~s|  else if (event.key === "Home") to = items[0];|,
      ~s|  else if (event.key === "End") to = items[items.length - 1];|,
      "  else if (event.key === next) {",
      ~s|    // A closed item opens; an open one goes to its first child.|,
      ~s|    if (expanded === "false") #{expand.("true")}|,
      ~s|    if (expanded === "true" && items[i + 1] && item.contains(items[i + 1])) to = items[i + 1];|,
      "  } else if (event.key === previous) {",
      ~s|    // An open item closes; a closed one goes to its parent.|,
      ~s|    if (expanded === "true") #{expand.("false")}|,
      "    const parent = item.parentElement?.closest<HTMLElement>(#{Jason.encode!(r.items)});",
      "    if (parent && items.includes(parent)) to = parent;",
      "  } else return;"
    ]
  end

  # An index past the ends: it wraps, sends `past_edge` or stops.
  defp bounds(r) do
    out =
      cond do
        r.past_edge ->
          {event, key} = r.past_edge

          detail =
            if key,
              do:
                ~s|const from = item.dataset.#{Names.camel(key)};\n    if (from !== undefined) context.emit(#{Jason.encode!(Names.kebab(event))}, { #{Names.camel(key)}: rovingAddDays(from, j - i) });|,
              else: ~s|context.emit(#{Jason.encode!(Names.kebab(event))}, {});|

          [
            "  if (j < 0 || j >= items.length) {",
            "    // Past the edge: the caller moves on, and its render takes the focus.",
            "    event.preventDefault();",
            "    const root = container.closest(ROVING_ROOT);",
            "    if (root) rovingPending.set(root, #{Jason.encode!(r.fun)});",
            "    " <> detail,
            "    return;",
            "  }"
          ]

        r.layout == :list and r.wrap ->
          ["  j = (j + items.length) % items.length;"]

        true ->
          ["  j = Math.max(0, Math.min(items.length - 1, j));"]
      end

    out ++ ["  const to = items[j];"]
  end

  defp focus(r, arg, items) do
    [
      "",
      "export function #{r.fun}Focus(container: HTMLElement, event: FocusEvent#{arg}): void {",
      "  const items = #{items};",
      "  const item = items.find((el) => el === event.target);",
      "  if (item) rovingStop(items, item, context.js);",
      "}"
    ]
  end

  defp click(r, arg, items) do
    stop = if r.tab_stop, do: ["  rovingStop(items, item, context.js);"], else: []

    [
      "",
      "// A click on an item, not on another control in it nor a text selection, opens it.",
      "export function #{r.fun}Click(container: HTMLElement, event: MouseEvent#{arg}): void {",
      "  if (event.defaultPrevented || !(event.target instanceof Element)) return;",
      ~s|  const owner = event.target.closest<HTMLElement>("[data-id]");|,
      "  if (!owner || !container.contains(owner)) return;",
      "  const items = #{items};",
      ~s|  const item = items.find((el) => el.closest("[data-id]") === owner);|,
      "  if (!item) return;",
      ~s|  const inner = event.target.closest("a, button, input, select, textarea, label, summary, [popover], [data-no-activate]");|,
      "  if (inner && inner !== item && owner.contains(inner)) return;",
      "  if (window.getSelection()?.toString()) return;"
    ] ++
      stop ++
      [
        ~s|  context.emit(#{Jason.encode!(Names.kebab(r.activate))}, { id: owner.dataset.id ?? "" });|,
        "}"
      ]
  end

  defp update(r, arg) do
    [
      "",
      "export function #{r.fun}Update(root: HTMLElement#{arg}): void {",
      "  rovingSync(root, #{Jason.encode!(r.fun)}, #{Jason.encode!(r.on_selector)}, #{Jason.encode!(r.items)}, #{r.layout == :cells}, context.js);",
      "}"
    ]
  end

  defp lines(""), do: []
  defp lines(text), do: text |> String.trim_trailing() |> String.split("\n")
end
