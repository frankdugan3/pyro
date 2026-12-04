defmodule Pyro.ZoomKeys do
  @moduledoc """
  + and − step a zoom (`zoom_keys` in the DSL):

      zoom_keys :zoom do
        items [:open, :bar_open]
      end

  The name is an enum prop, such as `{:enum, [:day, :week, :month]}`, whose
  values go from the finest level to the coarsest, and an event of the same
  name with that detail (`detail: [zoom: {:enum, [...]}]`; `event:` names
  another). On a focused element of `items`, + sends the next finer level
  and − the next coarser one; at an end, nothing is sent (the key is still
  taken). A key with Alt, Control or Meta is left alone. The caller owns
  the prop and sets it on the event.

  It is generated TypeScript (`<file>.zoom.ts`), as `Pyro.Roving` is: Solid
  imports it and calls it from the root's `onKeyDown`; LiveView's
  colocated hook inlines it and calls it from a `keydown` on the root, with
  the prop from `data-props`.
  """

  alias Pyro.IR.Names

  @doc """
  The keys of a zoom, as `:keys` writes them, for the help
  (`data-keys-help` on the root), the manifest and the check of the
  commands (`Pyro.Keys.Extension`): `[%{keys: text, help: text}]`.
  """
  def keys(_zoom), do: [%{keys: "Plus", help: "Zoom in"}, %{keys: "-", help: "Zoom out"}]

  @doc "The function of a zoom, such as `zoomKeysZoom`."
  def fun(name), do: "zoomKeys" <> Names.pascal(name)

  @doc """
  The TypeScript of a component's zooms. Each is a map with `fun`,
  `levels` (strings, finest first) and `items` (a selector).
  """
  def source(zooms) do
    Enum.join(
      ["// + and − step a zoom (`Pyro.ZoomKeys`): + to the finer level, − to the coarser."] ++
        Enum.flat_map(zooms, &zoom_source/1),
      "\n"
    ) <> "\n"
  end

  defp zoom_source(z) do
    levels = "#{z.fun}Levels"
    level = "(typeof #{levels})[number]"

    [
      "",
      "// The levels of #{inspect(z.prop)}, from the finest to the coarsest.",
      "const #{levels} = [#{Enum.map_join(z.levels, ", ", &Jason.encode!/1)}] as const;",
      "",
      "export function #{z.fun}(event: KeyboardEvent, current: #{level}, emit: (value: #{level}) => void): void {",
      "  if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey) return;",
      "  if (event.key !== \"+\" && event.key !== \"-\") return;",
      "  if (!(event.target instanceof Element) || !event.target.matches(#{Jason.encode!(z.items)})) return;",
      "  const levels = #{levels};",
      "  const at = levels.indexOf(current);",
      "  const next = levels[Math.max(0, Math.min(levels.length - 1, at + (event.key === \"+\" ? -1 : 1)))];",
      "  event.preventDefault();",
      "  if (next !== current) emit(next);",
      "}"
    ]
  end
end
