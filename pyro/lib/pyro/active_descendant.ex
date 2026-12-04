defmodule Pyro.ActiveDescendant do
  @moduledoc """
  An active option by `aria-activedescendant` (`active_descendant` in the
  DSL): the focus stays in a control (a search input, or the list
  itself), and the control's `aria-activedescendant` names the option that
  the keys move.

      active_descendant :results do
        control :search       # gets aria-activedescendant (default: the list)
        options :option       # role="option", keyed by data-value
        wrap true
        page 8
        reset :first          # new options: the first is active (:selected | :none)
        typeahead true
        filter :search        # hides the options that do not match
        choose :run           # Enter or a click sends run with the id
      end

  The name is the list's part. The options are its `options` part (or its
  `role="option"` elements, a nested component's too, but not those of a
  nested list), each keyed by `data-value`; an option without an `id` gets
  one. The active option has `data-active` (and `aria-selected="true"` with
  `selection_follows`). While the list is hidden (`hidden`, or in a closed
  popover) the keys do nothing and the control names no option.

  - Down and Up move (from the last to the first with `wrap`), Home and End
    to the ends (in a text field only with Ctrl), Page Down and Page Up by
    `page`, a printable key by the text typed (`typeahead`, not in a text
    field), and so does the pointer over an option. A press in the list
    keeps the focus in the control.
  - New options (after a render, or a change of the DOM such as a slot's)
    make an option active by `reset`: `:first`, `:selected` (the active one
    while it is there, else the first `aria-selected="true"`, else the
    first) or `:none` (the active one while it is there).
  - `filter` names the text input whose value hides the options whose text
    (or `data-label`) and value do not contain it; the first that shows
    becomes active when the active one hides.
  - `choose` sends `{id}`, the active option's `data-value`, for Enter and
    for a click on an option. Without it, a controller reads the active
    option (`[data-active]`) for its own keys and clicks, and may call
    `<name>Activate(root, value, context)` to set it.

  It is generated TypeScript (`<file>.active.ts`): Solid imports it and
  binds its functions on the control and the list (and runs its update
  after each render, and a `MutationObserver` for the list's content);
  LiveView's colocated hook inlines it.
  """

  alias Pyro.IR.Names

  @doc "The resets that `reset` takes."
  def resets, do: [:first, :selected, :none]

  @doc """
  The functions bound on the control and on the list, by DOM event:
  `[{:control | :list, native, fun}]`.
  """
  def handlers(a) do
    [{:control, "keydown", a.fun <> "Keydown"}] ++
      if(a.filter, do: [{:filter, "input", a.fun <> "Filter"}], else: []) ++
      [{:list, "pointermove", a.fun <> "Hover"}, {:list, "click", a.fun <> "Click"}] ++
      if a.control != a.name, do: [{:list, "mousedown", a.fun <> "Press"}], else: []
  end

  @doc """
  The keys of an active descendant, as `:keys` writes them, for the help
  (`data-keys-help` on its control), the manifest and the check of the
  commands (`Pyro.Keys.Extension`): `[%{keys: text, help: text}]`.
  Typeahead takes the printable keys and is not listed.
  """
  def keys(a) do
    [
      {"ArrowUp | ArrowDown", "Previous or next option"},
      {"Home | End", "First or last option"}
    ]
    |> Kernel.++(if a.page, do: [{"PageUp | PageDown", "Up or down by #{a.page}"}], else: [])
    |> Kernel.++(if a.choose, do: [{"Enter", "Choose the option"}], else: [])
    |> Enum.map(fn {keys, help} -> %{keys: keys, help: help} end)
  end

  @doc "The events that the active descendants send (not the actions that `choose` runs)."
  def events(actives),
    do:
      actives
      |> Enum.reject(&Map.get(&1, :choose_action, false))
      |> Enum.map(& &1.choose)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

  @doc "The actions that `choose` runs with the option's value: `[name]`."
  def actions(actives),
    do: for(%{choose_action: true, choose: name} <- actives, uniq: true, do: name)

  @doc """
  The TypeScript of the active descendants of a component. Each is a map
  with `name`, `fun`, `list` (its selector), `control` (part name) and
  `control_selector`, `options`, `wrap`, `page`, `reset`, `typeahead`,
  `filter` (selector), `choose` and `selection_follows`; `root` is the
  root's selector.
  """
  def source(actives, root) do
    events = events(actives) ++ actions(actives)

    emit =
      if events == [],
        do: [],
        else: [
          "  emit: (name: #{Enum.map_join(events, " | ", &Jason.encode!(Names.kebab(&1)))}, detail: object) => void;"
        ]

    Enum.join(
      [
        "// An active option by `aria-activedescendant` (`Pyro.ActiveDescendant`): the",
        "// focus stays in the control, and the keys move the active option.",
        "",
        "/** The last argument: sends an event, and sets attributes that a LiveView patch keeps. */",
        "export interface ActiveContext {"
      ] ++
        emit ++
        [
          "  js: {",
          "    setAttribute(el: Element, name: string, value: string): void;",
          "    removeAttribute(el: Element, name: string): void;",
          "  };",
          "}",
          "",
          "const ACTIVE_ROOT = #{Jason.encode!(root)};",
          ~s|const ACTIVE_TEXT = "input:not([type=checkbox]):not([type=radio]), textarea, [contenteditable]";|,
          "",
          "interface ActiveState {",
          "  value: string | null;",
          "  /** The values of the options at the last sync, to tell new ones. */",
          "  seen: string;",
          "  observer?: MutationObserver;",
          "}",
          "",
          "// The options of a list (not those of a nested list), the shown ones.",
          "function activeOptions(list: HTMLElement, selector: string): HTMLElement[] {",
          "  return Array.from(list.querySelectorAll<HTMLElement>(selector)).filter(",
          ~s|    (el) => el.parentElement?.closest('[role="listbox"]') === list \|\| list.getAttribute("role") !== "listbox",|,
          "  );",
          "}",
          "",
          ~s|const activeShown = (el: HTMLElement): boolean => !el.hasAttribute("hidden");|,
          "",
          "// A hidden list, or one in a closed popover, takes no keys.",
          "function activeOpen(list: HTMLElement): boolean {",
          ~s|  if (list.closest("[hidden]")) return false;|,
          ~s|  const popover = list.closest("[popover]");|,
          ~s|  return !popover \|\| popover.matches(":popover-open");|,
          "}",
          "",
          "// Marks the active option, gives the options ids, and points the control at it.",
          "function activeMark(root: HTMLElement, list: HTMLElement, control: HTMLElement | null, options: HTMLElement[], state: ActiveState, prefix: string, follows: boolean, reveal: boolean, js: ActiveContext[\"js\"]): void {",
          "  let current: HTMLElement | undefined;",
          "  options.forEach((option, i) => {",
          ~s|    if (!option.id) js.setAttribute(option, "id", `${root.id}-${prefix}-${i + 1}`);|,
          "    const on = option.dataset.value === state.value && activeShown(option);",
          "    if (on) current = option;",
          ~s|    if (on && !option.hasAttribute("data-active")) js.setAttribute(option, "data-active", "");|,
          ~s|    if (!on && option.hasAttribute("data-active")) js.removeAttribute(option, "data-active");|,
          ~s|    if (follows && option.getAttribute("aria-selected") !== String(on)) js.setAttribute(option, "aria-selected", String(on));|,
          "  });",
          "  if (!control) return;",
          ~s|  if (current && activeOpen(list)) js.setAttribute(control, "aria-activedescendant", current.id);|,
          ~s|  else if (control.hasAttribute("aria-activedescendant")) js.removeAttribute(control, "aria-activedescendant");|,
          ~s|  if (current && reveal) current.scrollIntoView({ block: "nearest" });|,
          "}"
        ] ++
        Enum.flat_map(actives, &functions/1),
      "\n"
    ) <> "\n"
  end

  defp functions(a) do
    list = Jason.encode!(a.list)
    options = Jason.encode!(a.options)
    control = Jason.encode!(a.control_selector)
    follows = to_string(a.selection_follows)
    f = a.fun

    reset =
      case a.reset do
        :first ->
          "shown[0]?.dataset.value ?? null"

        :selected ->
          ~s|kept ?? shown.find((o) => o.getAttribute("aria-selected") === "true")?.dataset.value ?? shown[0]?.dataset.value ?? null|

        :none ->
          "kept"
      end

    gone =
      if a.reset == :none,
        do: "null",
        else: "shown[0]?.dataset.value ?? null"

    move = fn back ->
      if back,
        do: if(a.wrap, do: "i <= 0 ? n - 1 : i - 1", else: "i < 0 ? n - 1 : Math.max(0, i - 1)"),
        else:
          if(a.wrap,
            do: "i < 0 \|\| i >= n - 1 ? 0 : i + 1",
            else: "i < 0 ? 0 : Math.min(n - 1, i + 1)"
          )
    end

    page =
      if a.page,
        do: [
          ~s|  else if (event.key === "PageDown") j = Math.min(n - 1, Math.max(0, i) + #{a.page});|,
          ~s|  else if (event.key === "PageUp") j = Math.max(0, i - #{a.page});|
        ],
        else: []

    choose =
      if a.choose,
        do: [
          ~s|  else if (event.key === "Enter") {|,
          "    if (i < 0) return;",
          "    event.preventDefault();",
          ~s|    context.emit(#{Jason.encode!(Names.kebab(a.choose))}, { id: shown[i].dataset.value ?? "" });|,
          "    return;",
          "  }"
        ],
        else: []

    typeahead =
      if a.typeahead,
        do: [
          ~s|  else if (!text && event.key.length === 1 && event.key !== " " && !event.ctrlKey) {|,
          "    const key = event.key.toLowerCase();",
          "    const order = [...shown.slice(i + 1), ...shown.slice(0, i + 1)];",
          ~s|    const match = order.find((o) => (o.dataset.label ?? o.textContent ?? "").trim().toLowerCase().startsWith(key));|,
          "    if (!match) return;",
          "    j = shown.indexOf(match);",
          "  }"
        ],
        else: []

    filter =
      if a.filter,
        do: [
          "",
          "// The text of the filter hides the options that do not contain it.",
          "function #{f}Filtered(root: HTMLElement, list: HTMLElement, js: ActiveContext[\"js\"]): void {",
          "  const input = root.querySelector<HTMLInputElement>(#{Jason.encode!(a.filter)});",
          ~s|  const needle = (input?.value ?? "").trim().toLowerCase();|,
          "  for (const option of activeOptions(list, #{options})) {",
          ~s|    const text = `${option.dataset.label ?? option.textContent ?? ""} ${option.dataset.value ?? ""}`.toLowerCase();|,
          ~s|    const hide = needle !== "" && !text.includes(needle);|,
          ~s|    if (hide && !option.hasAttribute("hidden")) js.setAttribute(option, "hidden", "");|,
          ~s|    if (!hide && option.hasAttribute("hidden")) js.removeAttribute(option, "hidden");|,
          "  }",
          "}",
          "",
          "export function #{f}Filter(input: HTMLElement, _event: Event, context: ActiveContext): void {",
          "  const root = input.closest<HTMLElement>(ACTIVE_ROOT);",
          "  if (root) #{f}Sync(root, context, true);",
          "}"
        ],
        else: []

    filtered = if a.filter, do: ["  #{f}Filtered(root, list, context.js);"], else: []

    # The part that shows only while no option shows ("No match").
    empty =
      if a[:empty],
        do: [
          "  const empty = root.querySelector<HTMLElement>(#{Jason.encode!(a.empty)});",
          "  if (empty) {",
          "    const none = !options.some(activeShown);",
          ~s|    if (none && empty.hasAttribute("hidden")) context.js.removeAttribute(empty, "hidden");|,
          ~s|    if (!none && !empty.hasAttribute("hidden")) context.js.setAttribute(empty, "hidden", "");|,
          "  }"
        ],
        else: []

    [
      "",
      "// `#{a.name}`: the active option by root.",
      "const #{f}State = new WeakMap<HTMLElement, ActiveState>();",
      "",
      "function #{f}Of(root: HTMLElement): ActiveState {",
      "  let state = #{f}State.get(root);",
      "  if (!state) {",
      ~s|    state = { value: null, seen: "" };|,
      "    #{f}State.set(root, state);",
      "  }",
      "  return state;",
      "}",
      "",
      "// After a render or a change of the list: new options reset the active one.",
      "function #{f}Sync(root: HTMLElement, context: ActiveContext, reveal: boolean): void {",
      "  const list = root.querySelector<HTMLElement>(#{list});",
      "  if (!list) return;"
    ] ++
      filtered ++
      [
        "  const state = #{f}Of(root);",
        "  const options = activeOptions(list, #{options});",
        "  const shown = options.filter(activeShown);",
        ~s|  const seen = options.map((o) => o.dataset.value ?? "").join("\\n");|,
        "  const kept = shown.some((o) => o.dataset.value === state.value) ? state.value : null;",
        "  if (seen !== state.seen) {",
        "    state.seen = seen;",
        "    state.value = #{reset};",
        "  } else if (kept === null) state.value = #{gone};"
      ] ++
      empty ++
      [
        "  activeMark(root, list, root.querySelector<HTMLElement>(#{control}), options, state, #{Jason.encode!(Names.kebab(a.name))}, #{follows}, reveal, context.js);",
        "}",
        "",
        "export function #{f}Mount(root: HTMLElement, context: ActiveContext): void {",
        "  const state = #{f}Of(root);",
        "  state.observer = new MutationObserver((records) => {",
        ~s|    if (records.some((r) => r.type === "childList")) #{f}Sync(root, context, false);|,
        "  });",
        "  state.observer.observe(root, { childList: true, subtree: true });",
        "  #{f}Sync(root, context, false);",
        "}",
        "",
        "export function #{f}Update(root: HTMLElement, context: ActiveContext): void {",
        "  #{f}Sync(root, context, false);",
        "}",
        "",
        "export function #{f}Unmount(root: HTMLElement): void {",
        "  #{f}State.get(root)?.observer?.disconnect();",
        "  #{f}State.delete(root);",
        "}",
        "",
        "// Makes an option active (or none), for a controller.",
        "export function #{f}Activate(root: HTMLElement, value: string | null, context: ActiveContext): void {",
        "  #{f}Of(root).value = value;",
        "  #{f}Sync(root, context, true);",
        "}",
        "",
        "export function #{f}Keydown(control: HTMLElement, event: KeyboardEvent, context: ActiveContext): void {",
        "  if (event.defaultPrevented || event.altKey || event.metaKey) return;",
        "  const root = control.closest<HTMLElement>(ACTIVE_ROOT);",
        "  const list = root?.querySelector<HTMLElement>(#{list});",
        "  if (!root || !list || !activeOpen(list)) return;",
        "  const state = #{f}Of(root);",
        "  const options = activeOptions(list, #{options});",
        "  const shown = options.filter(activeShown);",
        "  const n = shown.length;",
        "  if (n === 0) return;",
        "  const i = shown.findIndex((o) => o.dataset.value === state.value);",
        "  const text = event.target instanceof Element && event.target.matches(ACTIVE_TEXT);",
        "  let j: number;",
        ~s|  if (event.key === "ArrowDown") j = #{move.(false)};|,
        ~s|  else if (event.key === "ArrowUp") j = #{move.(true)};|,
        ~s|  else if ((event.key === "Home" \|\| event.key === "End") && (!text \|\| event.ctrlKey)) j = event.key === "Home" ? 0 : n - 1;|
      ] ++
      page ++
      choose ++
      typeahead ++
      [
        "  else return;",
        "  event.preventDefault();",
        "  state.value = shown[j].dataset.value ?? null;",
        "  activeMark(root, list, root.querySelector<HTMLElement>(#{control}), options, state, #{Jason.encode!(Names.kebab(a.name))}, #{follows}, true, context.js);",
        "}",
        "",
        "// The option under the pointer, in this list.",
        "function #{f}At(list: HTMLElement, event: Event): HTMLElement | undefined {",
        "  const target = event.target instanceof Element ? event.target : null;",
        "  return activeOptions(list, #{options}).find((o) => activeShown(o) && o.contains(target));",
        "}",
        "",
        "export function #{f}Hover(list: HTMLElement, event: PointerEvent, context: ActiveContext): void {",
        "  const root = list.closest<HTMLElement>(ACTIVE_ROOT);",
        "  const option = #{f}At(list, event);",
        "  if (!root || !option || option.dataset.value === #{f}Of(root).value) return;",
        "  #{f}Of(root).value = option.dataset.value ?? null;",
        "  #{f}Sync(root, context, false);",
        "}",
        "",
        "export function #{f}Click(list: HTMLElement, event: MouseEvent, context: ActiveContext): void {",
        "  const root = list.closest<HTMLElement>(ACTIVE_ROOT);",
        "  const option = #{f}At(list, event);",
        "  if (!root || !option) return;",
        "  #{f}Of(root).value = option.dataset.value ?? null;",
        "  #{f}Sync(root, context, false);"
      ] ++
      if(a.choose,
        do: [
          "  if (!event.defaultPrevented) context.emit(#{Jason.encode!(Names.kebab(a.choose))}, { id: option.dataset.value ?? \"\" });"
        ],
        else: []
      ) ++
      ["}"] ++
      if(a.control != a.name,
        do: [
          "",
          "// A press in the list keeps the focus in the control.",
          "export function #{f}Press(_list: HTMLElement, event: MouseEvent, _context: ActiveContext): void {",
          "  event.preventDefault();",
          "}"
        ],
        else: []
      ) ++ filter
  end
end
