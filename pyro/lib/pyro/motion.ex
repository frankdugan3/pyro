defmodule Pyro.Motion do
  @moduledoc """
  Motion (`motion` in the DSL): how the items of a keyed list move, in
  both frameworks, with the same generated TypeScript. A component may
  have several (KanbanBoard animates its cards and its lanes); one module
  runs them all, beside the controller:

      motion :cards do
        items :card
        within :lanes
        lift :tilt
        slide
        flash do
          moved :moved
        end
      end

  Solid writes it as `<file>.motion.ts`; LiveView's colocated hook inlines
  it, after the reorder module and before the controller. Both call
  `motionMount`, `motionUpdate` and `motionUnmount` with the controller's
  context, after the controller's own `mount` and `update` (so a slide
  measures what the controller changed) and its `unmount`.

  - **The places** of the items (the part `items`, keyed by `data-id`) are
    measured after each render, in the content of `within` (a part, or the
    root): a scroll of the page, of that box or of a list inside it is not
    a move, and a running slide does not count.
  - **`slide`:** when the order of the items changed (in their lists), an
    item whose place changed slides there from its old place (FLIP, by a
    transform; no node moves). An item dropped by the pointer slides from
    where its copy was (`reorderLanding` of a reorder of the same items).
    An item inside another item that slides (a card in a lane) goes with
    it. The duration and easing are the design's, read at run time from
    the item's `--_motion-slide-duration` and `--_motion-slide-easing`.
  - **`flash`:** the prop `moved`, `[%{id, at}]`: an item whose `at` is new
    (not the one at the last render) glows after its slide, in
    `--_motion-flash`, and has `data-flash` while it does. The entries at
    mount do not flash.
  - **`lift`:** a reorder of the same items sets `data-lifted` on a
    keyboard pick-up and on the pointer's copy; the generated CSS gives it
    the tilt (`rotate(2deg) scale(1.02)` and the floating shadow) or the
    raise (the scale and the shadow).
  - **Reduced motion** (`prefers-reduced-motion: reduce`): no slide and no
    tilt; the flash is a static highlight for a moment.

  ## Theming

  The private properties default to the public motion tokens of the
  design (`Pyro.IR.Design.motion_tokens/0`), then to the choice in the
  DSL, so a theme sets the motion of every component at once:

  | Private | Public token | Else |
  | --- | --- | --- |
  | `--_motion-flash` | `--<prefix>-motion-flash` | the accent of `flash`'s `color` |
  | `--_motion-flash-duration` | `--<prefix>-motion-flash-duration` | `flash`'s `duration` |
  | `--_motion-slide-duration` | `--<prefix>-motion-slide-duration` | `slide`'s `duration` |
  | `--_motion-slide-easing` | `--<prefix>-motion-slide-easing` | `slide`'s `easing` |

  The design sets them in its `motion` (`"motion": {"flash": "info",
  "slide_duration": "slow"}`: a role, a duration or an easing of the
  design), or any CSS does, on the root or on a region:

      :root {
        --pyro-motion-flash: oklch(70% 0.15 145);
        --pyro-motion-slide-duration: 120ms;
      }

  The generated CSS reads them with the accessor `--motion(name, fallback)`,
  which any component's `style` can use too.
  """

  alias Pyro.IR.Names

  @keys [:items, :within, :slide, :flash, :reorder]

  @doc """
  The TypeScript. `motions` are the configurations, each a map with the
  selectors `items` and `within` (nil for the root), `slide` (a boolean),
  `flash` (the camelCase key of the `moved` prop, or nil) and `reorder`
  (true when a reorder of the same items gives landings). `root_class`
  finds the component's own items; `file` is the component's file name,
  for the import of `reorderLanding` (`reorder?`, the component has
  reorders).
  """
  def source(motions, opts) do
    root = "." <> Keyword.fetch!(opts, :root_class)
    configs = Enum.map_join(motions, "\n", fn c -> "  " <> config(c) <> "," end)

    landing =
      if Keyword.get(opts, :reorder?, false),
        do: """
        import { reorderLanding } from "./#{Keyword.fetch!(opts, :file)}.reorder";

        const motionLanding = (root: HTMLElement, items: string): { id: string; rect: DOMRect } | null => reorderLanding(root, items);
        """,
        else: """
        const motionLanding = (_root: HTMLElement, _items: string): { id: string; rect: DOMRect } | null => null;
        """

    """
    // Motion of keyed items: the slide to a new place (FLIP) and the flash
    // of an item that another user moved (`Pyro.Motion`). It moves no node.
    #{String.trim_trailing(landing)}

    interface MotionContext {
      props?: object;
      js: {
        setAttribute(el: Element, name: string, value: string): void;
        removeAttribute(el: Element, name: string): void;
      };
    }

    interface MotionConfig {
      items: string;
      within: string | null;
      slide: boolean;
      flash: string | null;
      reorder: boolean;
    }

    interface MotionPlace {
      left: number;
      top: number;
    }

    interface MotionState {
      places: Map<string, MotionPlace>;
      order: string;
      landing: { id: string; rect: DOMRect } | null;
      flashed: Map<string, string>;
    }

    const motionConfigs: MotionConfig[] = [
    #{configs}
    ];
    const motionRoot = #{Jason.encode!(root)};
    const motionStates = new WeakMap<HTMLElement, MotionState[]>();

    const motionReduced = (): boolean => typeof matchMedia === "function" && matchMedia("(prefers-reduced-motion: reduce)").matches;

    // The items of this component (not of a nested one, nor a drag's copy).
    const motionItems = (root: HTMLElement, config: MotionConfig): HTMLElement[] =>
      Array.from(root.querySelectorAll<HTMLElement>(config.items)).filter(
        (el) => el.dataset.id !== undefined && !el.hasAttribute("data-ghost") && el.parentElement?.closest(motionRoot) === root,
      );

    // The box whose content the places are in.
    const motionBox = (root: HTMLElement, config: MotionConfig): HTMLElement =>
      (config.within
        ? Array.from(root.querySelectorAll<HTMLElement>(config.within)).find((el) => el.parentElement?.closest(motionRoot) === root)
        : undefined) ?? root;

    // A box in the content of `box`; `from` is the element that holds it
    // (its scrolled ancestors up to `box` count).
    function motionPlaceIn(box: HTMLElement, rect: DOMRect, from: Element | null): MotionPlace {
      const base = box.getBoundingClientRect();
      let left = rect.left - base.left;
      let top = rect.top - base.top;
      for (let node = from; node; node = node === box ? null : node.parentElement) {
        left += node.scrollLeft;
        top += node.scrollTop;
      }
      return { left, top };
    }

    // An item's place without the translations of running slides (its own
    // and its ancestors' up to `box`).
    function motionPlaceOf(box: HTMLElement, el: HTMLElement): MotionPlace {
      const place = motionPlaceIn(box, el.getBoundingClientRect(), el.parentElement);
      for (let node: HTMLElement | null = el; node && node !== box; node = node.parentElement) {
        const transform = getComputedStyle(node).transform;
        if (!transform || transform === "none") continue;
        const matrix = new DOMMatrixReadOnly(transform);
        place.left -= matrix.m41;
        place.top -= matrix.m42;
      }
      return place;
    }

    const motionMeasure = (box: HTMLElement, items: HTMLElement[]): Map<string, MotionPlace> =>
      new Map(items.map((el) => [el.dataset.id ?? "", motionPlaceOf(box, el)]));

    // The order of the items in their lists: a render that changes none (a
    // presence, a count) slides nothing.
    function motionOrder(items: HTMLElement[]): string {
      const lists: Element[] = [];
      return items
        .map((el) => {
          const list = el.parentElement ?? el;
          if (!lists.includes(list)) lists.push(list);
          return `${lists.indexOf(list)}:${el.dataset.id ?? ""}`;
        })
        .join(",");
    }

    // A time of the design, from a custom property of the item ("200ms").
    function motionTime(el: HTMLElement, name: string, fallback: number): number {
      const value = getComputedStyle(el).getPropertyValue(name).trim();
      const n = parseFloat(value);
      if (!Number.isFinite(n)) return fallback;
      return value.endsWith("ms") ? n : value.endsWith("s") ? n * 1000 : n;
    }

    // The entries of the `moved` prop: `{id, at}`, `at` as text.
    function motionMoved(context: MotionContext, config: MotionConfig): [string, string][] {
      if (!config.flash || !context.props) return [];
      const value = Object.entries(context.props).find(([key]) => key === config.flash)?.[1];
      if (!Array.isArray(value)) return [];
      return value.flatMap((entry: unknown): [string, string][] =>
        typeof entry === "object" && entry !== null && "id" in entry && "at" in entry ? [[String(entry.id), String(entry.at)]] : [],
      );
    }

    function motionSlide(el: HTMLElement, dx: number, dy: number): number {
      const duration = motionTime(el, "--_motion-slide-duration", 200);
      if (typeof el.animate !== "function") return 0;
      const easing = getComputedStyle(el).getPropertyValue("--_motion-slide-easing").trim() || "ease-out";
      el.animate([{ transform: `translate(${dx}px, ${dy}px)` }, { transform: "none" }], { duration, easing, composite: "add" });
      return duration;
    }

    // A glow in `--_motion-flash` after `delay`; with reduced motion, a
    // static highlight for a moment. `data-flash` while it runs.
    function motionFlash(el: HTMLElement, delay: number, context: MotionContext): void {
      const style = getComputedStyle(el);
      const color = style.getPropertyValue("--_motion-flash").trim() || "Highlight";
      const duration = motionTime(el, "--_motion-flash-duration", 320);
      const glow = `0 0 0 0.25rem ${color}`;
      const none = "0 0 0 0 transparent";
      const frames = motionReduced()
        ? [{ boxShadow: glow }, { boxShadow: glow }]
        : [{ boxShadow: none }, { boxShadow: glow, offset: 0.25 }, { boxShadow: glow, offset: 0.6 }, { boxShadow: none }];
      context.js.setAttribute(el, "data-flash", "");
      const done = (): void => context.js.removeAttribute(el, "data-flash");
      // Without animations (an old browser, a test DOM): the mark only.
      if (typeof el.animate !== "function") return void setTimeout(done, delay + duration * 3);
      el.animate(frames, { duration: duration * 3, delay, easing: "ease-out" }).finished.then(done, done);
    }

    /** Measures the items in `root`, from the controller's `mount`. */
    export function motionMount(root: HTMLElement, context: MotionContext): void {
      motionStates.set(
        root,
        motionConfigs.map((config) => {
          const items = motionItems(root, config);
          return {
            places: motionMeasure(motionBox(root, config), items),
            order: motionOrder(items),
            landing: null,
            flashed: new Map(motionMoved(context, config)),
          };
        }),
      );
    }

    /** After a render: the slides of the items whose places changed, then the flashes. */
    export function motionUpdate(root: HTMLElement, context: MotionContext): void {
      const states = motionStates.get(root);
      if (!states) return motionMount(root, context);
      const slides: { el: HTMLElement; dx: number; dy: number }[] = [];
      const flashes: HTMLElement[] = [];
      motionConfigs.forEach((config, i) => {
        const state = states[i];
        const box = motionBox(root, config);
        const items = motionItems(root, config);
        const dropped = config.reorder ? motionLanding(root, config.items) : null;
        if (dropped) state.landing = dropped;
        const order = motionOrder(items);
        if (config.slide && order !== state.order && !motionReduced()) {
          for (const el of items) {
            const id = el.dataset.id ?? "";
            const now = motionPlaceOf(box, el);
            const old = state.places.get(id);
            const moved = !old || Math.abs(old.left - now.left) >= 1 || Math.abs(old.top - now.top) >= 1;
            let was = old;
            // A pointer drop slides from the copy, once the item has moved.
            if (state.landing?.id === id && moved) {
              was = motionPlaceIn(box, state.landing.rect, el.parentElement);
              state.landing = null;
            }
            if (!was) continue;
            const dx = was.left - now.left;
            const dy = was.top - now.top;
            if (Math.abs(dx) >= 1 || Math.abs(dy) >= 1) slides.push({ el, dx, dy });
          }
        }
        state.order = order;
        state.places = motionMeasure(box, items);
        for (const [id, at] of motionMoved(context, config)) {
          if (state.flashed.get(id) === at) continue;
          state.flashed.set(id, at);
          const el = items.find((item) => item.dataset.id === id);
          if (el) flashes.push(el);
        }
      });
      // An item inside another one that slides goes with it.
      const sliding = new Set(slides.map((s) => s.el));
      const times = new Map<HTMLElement, number>();
      for (const { el, dx, dy } of slides) {
        let inner = false;
        for (let node = el.parentElement; node && node !== root; node = node.parentElement) inner = inner || sliding.has(node);
        if (!inner) times.set(el, motionSlide(el, dx, dy));
      }
      for (const el of flashes) motionFlash(el, times.get(el) ?? 0, context);
    }

    /** Forgets `root`, from the controller's `unmount`. */
    export function motionUnmount(root: HTMLElement): void {
      motionStates.delete(root);
    }
    """
  end

  defp config(c) do
    @keys
    |> Enum.map(&{Atom.to_string(&1), Map.fetch!(c, &1)})
    |> Jason.OrderedObject.new()
    |> Jason.encode!()
  end

  @doc """
  The default CSS of the motions, in the `~CSS` dialect, which joins the
  component's stylesheet before its own rules (so they restyle it): the
  custom properties that the runtime reads, on the items, and the lift on
  `[data-lifted]`.
  """
  def style(motions) do
    Enum.map_join(motions, "\n", fn m ->
      part = ~s([part~="#{Names.kebab(m.items)}"])

      vars =
        if(m.slide,
          do: [
            "--_motion-slide-duration: --motion(slide-duration, --duration(#{m.slide.duration}));",
            "--_motion-slide-easing: --motion(slide-easing, --easing(#{m.slide.easing}));"
          ],
          else: []
        ) ++
          if m.flash,
            do: [
              "--_motion-flash: --motion(flash, --color(#{m.flash.color}, accent));",
              "--_motion-flash-duration: --motion(flash-duration, --duration(#{m.flash.duration}));"
            ],
            else: []

      transform =
        case m.lift do
          :tilt -> "rotate(2deg) scale(1.02)"
          :raise -> "scale(1.02)"
          :none -> nil
        end

      rule(part, vars) <>
        if transform do
          rule(part <> ":is([data-lifted])", [
            "box-shadow: --shadow(floating);",
            "transform: #{transform};"
          ]) <>
            "@media (prefers-reduced-motion: reduce) {\n" <>
            rule(part <> ":is([data-lifted])", ["transform: none;"]) <> "}\n"
        else
          ""
        end
    end)
  end

  defp rule(_selector, []), do: ""

  defp rule(selector, decls),
    do: "#{selector} {\n" <> Enum.map_join(decls, "", &"  #{&1}\n") <> "}\n"
end
