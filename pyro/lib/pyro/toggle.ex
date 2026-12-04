defmodule Pyro.Toggle do
  @moduledoc """
  Popovers and disclosures that the caller can own (`popover` and
  `disclosure` in the DSL), beside `Pyro.Modal`:

      popover on: :panel, open: :open, dismiss: :close, trigger: :trigger
      disclosure on: :details, open: :open, toggle: :toggle

  - **`popover`** is a part with the `popover` attribute (or the root). A
    boolean `open` prop, when the caller sets it, shows or hides it after
    each render; without a value the browser alone opens and closes it.
    Each close (Escape, a press outside, another popover, or `open` set to
    false) sends `dismiss`. A `trigger` that is not a `popovertarget`
    button (whose expanded state the browser derives), such as a
    combobox's input, gets `aria-expanded` from the popover's state.
  - **`disclosure`** is a `<details>` part. A new `open` from the caller
    opens or closes it; otherwise the user's state stays across patches.
    Only the user's own opens and closes send `toggle` with `{open}`: the
    native `toggle` also fires when a render sets `open`, and sending that
    back would let a caller that renders on `toggle` loop.

  It is generated TypeScript (`<file>.toggle.ts`), as `Pyro.Roving` is:
  Solid imports it and binds `<fun>Toggle` on the part's native `toggle`
  and runs `<fun>Update` after each render; LiveView's colocated hook
  inlines it. Attributes go through `js`, so a LiveView patch keeps them.
  """

  alias Pyro.IR.Names

  @doc "The functions bound on the parts, by DOM event: `[{part, native, fun}]`."
  def handlers(t),
    do: if(toggle?(t), do: [{t.on, "toggle", t.fun <> "Toggle"}], else: [])

  @doc "Whether the toggle has `<fun>Update`, to run after each render."
  def update?(%{kind: :popover, open: open}), do: open != nil
  def update?(%{kind: :disclosure}), do: true

  defp toggle?(%{kind: :popover} = t), do: t.trigger != nil or t.dismiss != nil
  defp toggle?(%{kind: :disclosure} = t), do: t.toggle != nil

  @doc "The events that the toggles send."
  def events(toggles),
    do:
      toggles
      |> Enum.map(&(Map.get(&1, :dismiss) || Map.get(&1, :toggle)))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

  @doc "The props that the toggles read."
  def props(toggles), do: toggles |> Enum.map(& &1.open) |> Enum.reject(&is_nil/1) |> Enum.uniq()

  @doc """
  The TypeScript of a component's toggles. Each is a map with `kind`
  (`:popover` or `:disclosure`), `on` (`:root` or a part), `fun`,
  `selector`, `open` (a prop or nil), `dismiss`, `trigger` (a selector)
  and `toggle`; `root` is the root's selector.
  """
  def source(toggles, root) do
    events = events(toggles)

    emit =
      if events == [],
        do: [],
        else: [
          "  emit: (name: #{Enum.map_join(events, " | ", &Jason.encode!(Names.kebab(&1)))}, detail: object) => void;"
        ]

    Enum.join(
      [
        "// Popovers and disclosures that the caller can own (`Pyro.Toggle`).",
        "",
        "/** The last argument: the props, sends an event, and sets attributes that a LiveView patch keeps. */",
        "export interface ToggleContext {",
        "  props: Record<string, unknown>;"
      ] ++
        emit ++
        [
          "  js: {",
          "    setAttribute(el: Element, name: string, value: string): void;",
          "    removeAttribute(el: Element, name: string): void;",
          "  };",
          "}"
        ] ++
        if(Enum.any?(toggles, &(Map.get(&1, :trigger) && &1.on != :root)),
          do: ["", "const TOGGLE_ROOT = #{Jason.encode!(root)};"],
          else: []
        ) ++ Enum.flat_map(toggles, &toggle_source/1),
      "\n"
    ) <> "\n"
  end

  defp find(%{on: :root}, root), do: root

  defp find(t, root),
    do: "#{root}.querySelector<#{element(t)}>(#{Jason.encode!(t.selector)})"

  defp element(%{kind: :disclosure}), do: "HTMLDetailsElement"
  defp element(_), do: "HTMLElement"

  defp open_of(t), do: ~s|context.props[#{Jason.encode!(Names.camel(t.open))}]|

  defp toggle_source(%{kind: :popover} = t) do
    update =
      if t.open,
        do: [
          "",
          "// The caller's `open`, when it has a value, shows or hides the popover.",
          "export function #{t.fun}Update(root: HTMLElement, context: ToggleContext): void {",
          "  const panel = #{find(t, "root")};",
          "  const open = #{open_of(t)};",
          ~s|  if (!panel \|\| typeof open !== "boolean" \|\| open === panel.matches(":popover-open")) return;|,
          "  if (open) panel.showPopover();",
          "  else panel.hidePopover();",
          "}"
        ],
        else: []

    trigger =
      if t.trigger,
        do: [
          "  const root = #{if t.on == :root, do: "panel", else: "panel.closest<HTMLElement>(TOGGLE_ROOT)"};",
          "  const trigger = root?.querySelector(#{Jason.encode!(t.trigger)});",
          ~s|  if (trigger && !trigger.hasAttribute("popovertarget")) context.js.setAttribute(trigger, "aria-expanded", String(open));|
        ],
        else: []

    dismiss =
      if t.dismiss,
        do: ["  if (!open) context.emit(#{Jason.encode!(Names.kebab(t.dismiss))}, {});"],
        else: []

    update ++
      if toggle?(t),
        do:
          [
            "",
            "// The popover opened or closed: the trigger follows, and a close sends the dismissal.",
            "export function #{t.fun}Toggle(panel: HTMLElement, event: Event, context: ToggleContext): void {",
            "  if (event.target !== panel) return;",
            ~s|  const open = (event as ToggleEvent).newState === "open";|
          ] ++ trigger ++ dismiss ++ ["}"],
        else: []
  end

  defp toggle_source(%{kind: :disclosure} = t) do
    [
      "",
      "// The caller's `open` at the last update, to tell a new one.",
      "const #{t.fun}Previous = new WeakMap<HTMLElement, boolean>();",
      "",
      "// A new `open` from the caller opens or closes the details; else the user's state stays.",
      "export function #{t.fun}Update(root: HTMLElement, context: ToggleContext): void {",
      "  const open = #{open_of(t)} === true;",
      "  const details = #{find(t, "root")};",
      "  const before = #{t.fun}Previous.get(root);",
      "  if (details && before !== undefined && before !== open) details.open = open;",
      "  #{t.fun}Previous.set(root, open);",
      "}"
    ] ++
      if(t.toggle,
        do: [
          "",
          "// Only the user's own opens and closes send the toggle, not a render's.",
          "export function #{t.fun}Toggle(details: HTMLDetailsElement, event: Event, context: ToggleContext): void {",
          "  if (event.target !== details || details.open === (#{open_of(t)} === true)) return;",
          "  context.emit(#{Jason.encode!(Names.kebab(t.toggle))}, { open: details.open });",
          "}"
        ],
        else: []
      )
  end
end
