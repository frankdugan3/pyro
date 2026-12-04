defmodule Pyro.ScrollRange do
  @moduledoc """
  The days to load when the user scrolls near an end of a horizontal axis
  (`scroll_range` in the DSL):

      scroll_range :range do
        on :scroll
        margin 7        # days from an end (default 7)
        debounce 300    # milliseconds after the last scroll (default 300)
      end

  The name is an event with `detail: [start: :string, end: :string]`. The
  part `on` scrolls the axis; it carries `data-start` (the ISO day at its
  start edge) and `data-px` (the width of a day in pixels). A pause in its
  scrolling within `margin` days of an end sends the event with the days
  from one view before the visible days to two views after them; the
  caller loads them and sets its range.

  It is generated TypeScript (`<file>.range.ts`, which calls
  `Pyro.Dates`), as `Pyro.Roving` is: Solid imports it and calls it from
  the part's `onScroll`; LiveView's colocated hook inlines it and calls it
  from a `scroll` of the part (in the capture phase: it does not bubble).
  """

  alias Pyro.IR.Names

  @doc "The function of a range, such as `scrollRangeRange`."
  def fun(name), do: "scrollRange" <> Names.pascal(name)

  @doc """
  The TypeScript of a component's ranges. Each is a map with `fun`,
  `margin` and `debounce`; `file` is the component's file name, for the
  import of `Pyro.Dates`.
  """
  def source(ranges, file) do
    Enum.join(
      [
        "// The days to load when the user scrolls near an end (`Pyro.ScrollRange`).",
        ~s(import { dateAdd } from "./#{file}.dates";)
      ] ++ Enum.flat_map(ranges, &range_source/1),
      "\n"
    ) <> "\n"
  end

  defp range_source(r) do
    [
      "",
      "const #{r.fun}Timers = new WeakMap<HTMLElement, number>();",
      "",
      "export function #{r.fun}(scroll: HTMLElement, emit: (start: string, end: string) => void): void {",
      "  window.clearTimeout(#{r.fun}Timers.get(scroll));",
      "  #{r.fun}Timers.set(",
      "    scroll,",
      "    window.setTimeout(() => {",
      "      const px = Number(scroll.dataset.px) || 16;",
      "      const start = scroll.dataset.start ?? \"\";",
      "      const near =",
      "        scroll.scrollLeft < px * #{r.margin} || scroll.scrollLeft + scroll.clientWidth > scroll.scrollWidth - px * #{r.margin};",
      "      if (!near || start === \"\") return;",
      "      const first = Math.floor(scroll.scrollLeft / px);",
      "      const shown = Math.ceil(scroll.clientWidth / px);",
      "      emit(dateAdd(start, first - shown), dateAdd(start, first + shown * 2));",
      "    }, #{r.debounce})",
      "  );",
      "}"
    ]
  end
end
