defmodule Pyro.KeepFocus do
  @moduledoc """
  Keeps the focus on the page when the caller removes the focused item of
  a list (`keep_focus` in the DSL):

      keep_focus :chips do
        focus :body       # the part in each item that takes the focus (default: the item)
        fallback :add     # when no item takes it (default: the list)
        previous false    # without a next item, the previous one (default: true)
      end

  The name is the list's part; its items are its element children, each
  keyed by `data-value` (a nested component's root, such as a chip). A
  focus in an item remembers it. When a render removes that item while
  the focus is lost (on the body), the focus moves to the item that took
  its place, else (with `previous`) the one before, else to `fallback`.
  A focus that the user moved elsewhere stays.

  It is generated TypeScript (`<file>.keep.ts`), as `Pyro.Roving` is:
  Solid imports it, binds `<fun>Focus` on the list's `focusin` and runs a
  `MutationObserver` of the root from its mount to its unmount, so the list
  may render only while it has items; LiveView's colocated hook inlines it.
  """

  alias Pyro.IR.Names

  @doc "The functions bound on the lists, by DOM event: `[{part, native, fun}]`."
  def handlers(k), do: [{k.name, "focusin", k.fun <> "Focus"}]

  @doc """
  The TypeScript of a component's kept focuses. Each is a map with `name`,
  `fun`, `list` (its selector), `focus` and `fallback` (selectors or nil)
  and `previous`; `root` is the root's selector.
  """
  def source(keeps, root) do
    Enum.join(
      [
        "// Keeps the focus when the caller removes the focused item (`Pyro.KeepFocus`).",
        "",
        "interface KeepLast {",
        "  value: string;",
        "  index: number;",
        "}",
        "",
        "const KEEP_ROOT = #{Jason.encode!(root)};",
        "",
        "const keepItems = (list: HTMLElement): HTMLElement[] =>",
        "  Array.from(list.children).filter((el): el is HTMLElement => el instanceof HTMLElement);"
      ] ++ Enum.flat_map(keeps, &keep_source/1),
      "\n"
    ) <> "\n"
  end

  defp keep_source(k) do
    next =
      if k.previous,
        do: "items[Math.min(last.index, items.length - 1)]",
        else: "items[last.index]"

    target =
      if k.focus,
        do: "next?.querySelector<HTMLElement>(#{Jason.encode!(k.focus)})",
        else: "next"

    fallback =
      if k.fallback,
        do: "root.querySelector<HTMLElement>(#{Jason.encode!(k.fallback)})",
        else: "list"

    [
      "",
      "// #{inspect(k.name)}: the item of the focus, by root.",
      "const #{k.fun}Last = new WeakMap<HTMLElement, KeepLast>();",
      "const #{k.fun}Observers = new WeakMap<HTMLElement, MutationObserver>();",
      "",
      "// The list may render only while it has items: without it, no item is left.",
      "function #{k.fun}Restore(root: HTMLElement): void {",
      "  const last = #{k.fun}Last.get(root);",
      "  if (!last) return;",
      "  const list = root.querySelector<HTMLElement>(#{Jason.encode!(k.list)});",
      "  const items = list ? keepItems(list) : [];",
      "  if (items.some((item) => item.dataset.value === last.value)) return;",
      "  #{k.fun}Last.delete(root);",
      "  // The focus went somewhere else, such as into an editor.",
      "  if (document.activeElement && document.activeElement !== document.body) return;",
      "  const next = #{next};",
      "  (#{target} ?? #{fallback})?.focus();",
      "}",
      "",
      "export function #{k.fun}Mount(root: HTMLElement): void {",
      "  const observer = new MutationObserver(() => #{k.fun}Restore(root));",
      "  observer.observe(root, { childList: true, subtree: true });",
      "  #{k.fun}Observers.set(root, observer);",
      "}",
      "",
      "export function #{k.fun}Unmount(root: HTMLElement): void {",
      "  #{k.fun}Observers.get(root)?.disconnect();",
      "  #{k.fun}Observers.delete(root);",
      "  #{k.fun}Last.delete(root);",
      "}",
      "",
      "// A focus in an item remembers it.",
      "export function #{k.fun}Focus(list: HTMLElement, event: Event): void {",
      "  const target = event.target instanceof Node ? event.target : null;",
      "  const root = list.closest<HTMLElement>(KEEP_ROOT);",
      "  const items = keepItems(list);",
      "  const index = items.findIndex((item) => item.contains(target));",
      "  if (root && index >= 0) #{k.fun}Last.set(root, { value: items[index].dataset.value ?? \"\", index });",
      "}"
    ]
  end

  @doc false
  def fun(name), do: "keep" <> Names.pascal(name)
end
