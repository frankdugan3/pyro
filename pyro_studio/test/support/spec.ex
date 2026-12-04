defmodule Pyro.Studio.Spec do
  @moduledoc """
  The harness of the browser specs: interaction specs that open a story
  preview in headless Chromium and drive it with the real mouse and keyboard.
  It is also the parity harness of the plan (3.9): each spec is written once,
  against a target, and runs for every target in `targets/0`.

  A target is an output of the library that a spec can open:
  `:live_view` and `:solid`, Studio's preview pages
  (`/preview/:component/:story/:cell?target=...`). A new target adds a
  clause to `url/4`; the page tells when the component is ready, and
  native events reach the root in every target.

  In a spec, `js/1` gives the page script a small API (`$spec`):

    * `$spec.host` is the component's root element.
    * `$spec.part(name)` and `$spec.parts(name)` find the component's own
      parts by `data-part~=name`: not a nested component's parts (by the
      `parts` of each component in `stories.json`), but the component's
      parts in a nested component's slot, and a nested root that the
      component names so.
    * `$spec.box(name)` is the first such part's bounding box, and
      `$spec.rect(el)` the box of any element (`x`, `y`, `width`, `height`,
      `right`, `bottom`, and the center `cx`, `cy`).
    * `$spec.events` lists the recorded events as `{type, detail}`.

  `record!/2` takes native event names (`"click"`) and records them on the
  root, in every target.

      use Pyro.Studio.Spec, component: "dialog"

      spec "Escape sends close", %{session: s} do
        page = open!(s, "default")
        record!(page, ["close"])
        ...
      end

  `Pyro.Studio.Spec.Formatter` writes the results of every spec for the
  `spec_results` MCP tool.
  """

  alias Pyro.Studio.Browser
  alias Pyro.Studio.Library

  @dist Path.expand("../../../dist", __DIR__)

  @doc "The targets that every spec runs against."
  def targets, do: [:live_view, :solid]

  @doc "The dist root that the specs preview: the workspace's `dist/`."
  def dist, do: @dist

  defmacro __using__(opts) do
    component = Keyword.fetch!(opts, :component)
    # A spec module may run on fewer targets, such as `[:solid]` for a hook
    # while Studio's LiveView preview has no LiveSocket (plans/dsl.md 8.5).
    spec_targets = Keyword.get(opts, :targets, targets())

    quote do
      use ExUnit.Case, async: false

      import Pyro.Studio.Spec,
        only: [spec: 3, open!: 2, open!: 3, js: 2, record!: 2, events: 1, center: 2]

      alias Pyro.Studio.Browser

      @moduletag :browser
      @moduletag spec_component: unquote(component)
      @spec_targets unquote(spec_targets)
      @moduletag timeout: 120_000

      setup_all do
        previous = Application.get_env(:pyro_studio, :dist_path)
        Application.put_env(:pyro_studio, :dist_path, unquote(__MODULE__).dist())
        browser = Browser.launch!()

        on_exit(fn ->
          Browser.close(browser)
          Application.put_env(:pyro_studio, :dist_path, previous)
        end)

        # Not `:browser`: that is the tag of every browser test.
        %{chromium: browser}
      end

      setup %{chromium: browser, target: target} do
        %{session: %{browser: browser, target: target, component: unquote(component)}}
      end
    end
  end

  @doc """
  Defines a spec: one ExUnit test for each target, named
  `"<target>: <name>"`, with `:spec` and `:target` tags.
  """
  defmacro spec(name, context, do: block) do
    quote do
      for target <- @spec_targets do
        @tag spec: unquote(name), target: target
        test "#{target}: #{unquote(name)}", unquote(context) do
          unquote(block)
        end
      end
    end
  end

  @doc """
  Opens the story's cell (the first cell by default) for the session's
  target in a new browser context, and waits until the component is ready.
  Returns a page: `%{page: page_id, frame: frame_id, target: target}`.
  `viewport` (`%{width:, height:}`) sets the size of the page; 1280 by 720
  when nil.
  """
  def open!(
        %{browser: browser, target: target, component: component},
        story,
        cell \\ nil,
        viewport \\ nil
      ) do
    stories = Library.stories(@dist)
    {:ok, c, s, cell} = Library.lookup(stories, component, story, cell)
    {page, frame} = Browser.new_session!(browser, viewport)

    frame
    |> Browser.goto!(url(target, c, s, cell))
    |> Browser.wait_for!(ready(target, c))

    error = Browser.eval!(frame, ~s|document.documentElement.getAttribute("data-pyro-ready")|)

    if error not in [nil, ""],
      do: raise("the #{target} page of #{c["name"]}/#{s["name"]} failed: #{error}")

    Browser.eval!(frame, api(target, c, roots(stories)))

    # The entrance animations end first (a drawer slides in from outside
    # the viewport); a spinner's endless one, and a long one that is a
    # timer (a toast's), do not count.
    Browser.eval!(frame, """
    Promise.all(
      document
        .getAnimations()
        .filter((a) => a.effect && a.effect.getComputedTiming().endTime <= 1000)
        .map((a) => a.finished.catch(() => null))
    ).then(() => true)
    """)

    %{page: page, frame: frame, target: target}
  end

  @doc "Evaluates a JavaScript expression in the page; `$spec` is in scope."
  def js(%{frame: frame}, expression), do: Browser.eval!(frame, expression)

  @doc """
  The center of an element, as `{x, y}` for the mouse helpers of
  `Pyro.Studio.Browser`. `element` is a JavaScript expression, such as
  `$spec.part("close")`. The element is scrolled into view first.
  """
  def center(page, element) do
    %{"cx" => x, "cy" => y} =
      js(
        page,
        "(() => { const el = #{element}; el.scrollIntoView({block: 'nearest', inline: 'nearest'}); return $spec.rect(el); })()"
      )

    {x, y}
  end

  @doc "Starts recording the component events with these names, in `$spec.events`."
  def record!(%{frame: frame, target: target}, names) do
    Browser.eval!(frame, record(target, names))
    :ok
  end

  @doc ~s(The recorded events, oldest first, as `%{"type" => _, "detail" => _}`.)
  def events(%{frame: frame}), do: Browser.eval!(frame, "$spec.events")

  # Targets ---------------------------------------------------------------------

  defp url(target, c, s, cell),
    do: "/preview/#{c["name"]}/#{s["name"]}/#{cell["id"]}?target=#{target}"

  # The preview client sets `data-pyro-ready` once the cell is rendered and
  # the fonts are loaded.
  defp ready(_target, _c), do: ~s|document.documentElement.hasAttribute("data-pyro-ready")|

  defp record(_target, names) do
    """
    for (const name of #{Jason.encode!(names)}) {
      $spec.host.addEventListener(name, (e) => $spec.events.push({ type: name, detail: e.detail ?? null }));
    }
    """
  end

  # The part names of every component of the library, by the class of its
  # root (its tag), to tell the component's own parts from the parts of the
  # components nested in it.
  defp roots(stories) do
    for %{"tag" => "pyro-" <> _ = tag} = c <- stories["components"],
        into: %{},
        do: {tag, c["parts"] || []}
  end

  # `own(el, name)`: no component root between `el` and the host has a part
  # `name`, so `el` is the host's part. An element in a nested component's
  # slot (an input in Field's) stays the host's, as does a nested root that
  # the host names (its `data-part` is the host's).
  defp api(_target, c, roots) do
    """
    (() => {
      // The root again once LiveView replaced it (a controlled story renders
      // a new module, so the root's ids change and the page swaps it).
      const find = () => document.querySelector(#{Jason.encode!("." <> c["tag"])}) || document.querySelector("#pyro-preview > *");
      let found = find();
      const root = () => (found && found.isConnected ? found : (found = find()));
      const owners = #{Jason.encode!(roots)};
      const roots = Object.keys(owners).map((tag) => "." + tag).join(", ");
      const above = (el) => (roots && el.parentElement ? el.parentElement.closest(roots) : null);
      const own = (el, name) => {
        const host = root();
        for (let r = above(el); r && r !== host && host.contains(r); r = above(r)) {
          const tag = [...r.classList].find((cls) => Object.hasOwn(owners, cls));
          if (tag && owners[tag].includes(name)) return false;
        }
        return true;
      };
      const parts = (name) => {
        const host = root();
        return [...(host.matches(`[data-part~="${name}"]`) ? [host] : []), ...host.querySelectorAll(`[data-part~="${name}"]`)].filter((el) => own(el, name));
      };
      const rect = (el) => {
        const r = el.getBoundingClientRect();
        return { x: r.x, y: r.y, width: r.width, height: r.height, right: r.right, bottom: r.bottom, cx: r.x + r.width / 2, cy: r.y + r.height / 2 };
      };
      window.$spec = {
        get host() {
          return root();
        },
        events: [],
        parts,
        part: (name) => parts(name)[0] || null,
        rect,
        box: (name) => rect(parts(name)[0]),
      };
      return true;
    })()
    """
  end
end
