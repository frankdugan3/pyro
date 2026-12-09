defmodule Pyro.Studio.BehaviorsTest do
  # The behavior specs of the library in `dist/` (`behavior` in a
  # component's `conformance`, plans/dsl.md 5.3): each runs on its story's
  # first cell in Studio's Chromium, in every target, with the real mouse
  # and keyboard. A step's element is the root, a part, a text, a family
  # member or a slotted component (or its part) by its position; `emitted` reads the events that the preview recorded
  # (`window.__pyroEvents`: the LiveView preview's events, the Solid
  # preview's handler calls).
  use ExUnit.Case, async: false

  alias Pyro.Studio.{Browser, Library, Spec}

  @moduletag :browser
  @moduletag timeout: 600_000

  setup_all do
    previous = Application.get_env(:pyro_studio, :dist_path)
    Application.put_env(:pyro_studio, :dist_path, Spec.dist())
    browser = Browser.launch!()

    on_exit(fn ->
      Browser.close(browser)
      Application.put_env(:pyro_studio, :dist_path, previous)
    end)

    # Not `:browser`: that is the tag of every browser test.
    %{chromium: browser, stories: Library.stories(Spec.dist())}
  end

  test "every behavior spec holds in every target", %{chromium: browser, stories: stories} do
    # `PYRO_BEHAVIORS=drawer,menu` runs the specs of these components only.
    only =
      case System.get_env("PYRO_BEHAVIORS") do
        nil -> nil
        names -> String.split(names, ",", trim: true)
      end

    specs =
      for c <- stories["components"],
          only == nil or c["name"] in only,
          b <- c["behaviors"] || [],
          target <- Spec.targets(),
          do: {c, b, target}

    failures =
      for {c, b, target} <- specs,
          failure = run(browser, c, b, target),
          do: "#{c["name"]} (#{target}): #{b["name"]}: #{failure}"

    assert failures == [], Enum.join(failures, "\n")
  end

  # Runs the steps; returns nil, or what failed.
  defp run(browser, c, b, target) do
    session = %{browser: browser, target: target, component: c["name"]}

    viewport =
      case b["viewport"] do
        %{"width" => width, "height" => height} -> %{width: width, height: height}
        nil -> nil
      end

    page = Spec.open!(session, b["story"], nil, viewport)

    {failure, _} =
      Enum.reduce_while(b["steps"], {nil, 0}, fn step, {nil, seen} ->
        case step(page, step, seen) do
          {:ok, seen} -> {:cont, {nil, seen}}
          {:error, why} -> {:halt, {"#{step["kind"]} #{describe(step)}: #{why}", seen}}
        end
      end)

    failure
  rescue
    e -> Exception.message(e)
  end

  defp step(page, %{"kind" => "focus", "target" => t}, seen) do
    Spec.js(page, "(#{element(t)}).focus()")
    {:ok, seen}
  end

  # With `outside`, a press just left of the element, near its top (a
  # modal dialog's or a drawer's backdrop, whose target is the dialog).
  defp step(page, %{"kind" => "click", "target" => t} = s, seen) do
    mark(page, t)
    opts = if s["outside"], do: [force: true, position: %{x: -8, y: 8}], else: [force: true]
    Browser.click!(page.frame, "[data-spec-target]", opts)
    {:ok, seen}
  end

  defp step(page, %{"kind" => "hover", "target" => t}, seen) do
    mark(page, t)
    Browser.hover!(page.frame, "[data-spec-target]")
    {:ok, seen}
  end

  # A press on the element's center, moves to the point `at` of `to`, and
  # the button stays down for the next steps; `drop` releases it.
  defp step(page, %{"kind" => "drag", "target" => t, "to" => to, "at" => at}, seen) do
    from = Spec.center(page, element(t))
    Browser.hold!(page.page, from, point(page, to, at))
    {:ok, seen}
  end

  defp step(page, %{"kind" => "drop", "target" => t, "at" => at}, seen) do
    Browser.release!(page.page, point(page, t, at))
    {:ok, seen}
  end

  defp step(_page, %{"kind" => "wait", "ms" => ms}, seen) do
    Process.sleep(ms)
    {:ok, seen}
  end

  # The caller renders the component again with the props: the LiveView
  # preview assigns them, the Solid preview sets its props signal. The
  # later steps wait for what the new props change.
  defp step(page, %{"kind" => "set_props", "props" => props}, seen) do
    Spec.js(page, "window.__pyroSetProps(#{Jason.encode!(props)})")
    {:ok, seen}
  end

  defp step(page, %{"kind" => "selection", "key" => text}, seen) do
    expression = "String(document.getSelection() ?? '') === #{Jason.encode!(text)}"

    if wait(page, expression),
      do: {:ok, seen},
      else:
        {:error,
         "the selected text is #{inspect(Spec.js(page, "String(document.getSelection() ?? '')"))}"}
  end

  defp step(page, %{"kind" => "press", "key" => key}, seen) do
    Browser.press_focused!(page.frame, key)
    {:ok, seen}
  end

  defp step(page, %{"kind" => "focused", "target" => t}, seen) do
    check(
      page,
      "(() => { const el = #{element(t)}; return !!el && (el === document.activeElement || el.contains(document.activeElement)); })()",
      seen
    )
  end

  # The event, after the ones that an earlier `emitted` matched; a detail
  # key matches in snake_case (LiveView) or camelCase (Solid), and a value
  # that Solid leaves undefined matches nil.
  defp step(page, %{"kind" => "emitted", "event" => event, "detail" => detail}, seen) do
    expression = """
    (() => {
      const want = #{Jason.encode!(detail)};
      const camel = (k) => k.replace(/_([a-z])/g, (_, c) => c.toUpperCase());
      const events = (window.__pyroEvents || []).slice(#{seen});
      const i = events.findIndex((e) => e.type === #{Jason.encode!(event)} &&
        Object.entries(want).every(([k, v]) => String((e.detail || {})[k] ?? (e.detail || {})[camel(k)] ?? null) === String(v)));
      return i < 0 ? null : #{seen} + i + 1;
    })()
    """

    case wait(page, expression) do
      nil ->
        {:error,
         "not sent; the events were #{inspect(Spec.js(page, "JSON.stringify(window.__pyroEvents || [])"))}"}

      n ->
        {:ok, n}
    end
  end

  # No such event since the last `emitted`, after the page had time to send
  # one (LiveView's goes through the server).
  defp step(page, %{"kind" => "not_emitted", "event" => event}, seen) do
    Process.sleep(300)

    sent =
      Spec.js(
        page,
        "(window.__pyroEvents || []).slice(#{seen}).filter((e) => e.type === #{Jason.encode!(event)}).length"
      )

    if sent == 0, do: {:ok, seen}, else: {:error, "it was sent"}
  end

  defp step(page, %{"kind" => "attrs", "target" => t, "attrs" => attrs}, seen) do
    expression = """
    (() => {
      const el = #{element(t)};
      const want = #{Jason.encode!(attrs)};
      return !!el && Object.entries(want).every(([k, v]) => el.getAttribute(k) === v);
    })()
    """

    if wait(page, expression) do
      {:ok, seen}
    else
      got =
        Spec.js(
          page,
          "(() => { const el = #{element(t)}; return el ? JSON.stringify(Object.fromEntries([...el.attributes].map((a) => [a.name, a.value]))) : 'no element'; })()"
        )

      {:error, "the attributes are #{got}"}
    end
  end

  defp step(page, %{"kind" => "property", "target" => t, "properties" => props}, seen) do
    expression = """
    (() => {
      const el = #{element(t)};
      const want = #{Jason.encode!(props)};
      return !!el && Object.entries(want).every(([k, v]) => el[k] === v);
    })()
    """

    if wait(page, expression) do
      {:ok, seen}
    else
      got =
        Spec.js(
          page,
          "(() => { const el = #{element(t)}; return el ? JSON.stringify(Object.fromEntries(Object.keys(#{Jason.encode!(props)}).map((k) => [k, el[k]]))) : 'no element'; })()"
        )

      {:error, "the properties are #{got}"}
    end
  end

  # The element's popover, `<details>` or `<dialog>`, the element or the
  # closest around it.
  defp step(page, %{"kind" => kind, "target" => t}, seen) when kind in ["open", "closed"] do
    open =
      "((el) => { const box = el && el.closest('[popover], details, dialog'); return !!box && (box.matches(':popover-open') || box.open === true); })(#{element(t)})"

    check(page, if(kind == "open", do: open, else: "!" <> open), seen)
  end

  # The element shows on the page, or not (not rendered, or hidden by a box
  # around it).
  defp step(page, %{"kind" => kind, "target" => t}, seen)
       when kind in ["visible", "not_visible"] do
    visible = "((el) => !!el && el.checkVisibility())(#{element(t)})"
    check(page, if(kind == "visible", do: visible, else: "!" <> visible), seen)
  end

  # The element is on top at its center and near its start (in its writing
  # direction): in the viewport, not clipped and not covered.
  defp step(page, %{"kind" => "in_view", "target" => t}, seen) do
    check(
      page,
      """
      ((el) => {
        if (!el) return false;
        const r = el.getBoundingClientRect();
        if (r.width < 1 || r.height < 1) return false;
        const y = r.y + r.height / 2;
        const start = getComputedStyle(el).direction === "rtl" ? r.right - 2 : r.x + 2;
        return [r.x + r.width / 2, start].every((x) => {
          const hit = document.elementFromPoint(x, y);
          return !!hit && (hit === el || el.contains(hit));
        });
      })(#{element(t)})
      """,
      seen
    )
  end

  # Marks the element, for the mouse to find it by a selector.
  defp mark(page, t) do
    Spec.js(
      page,
      "(() => { document.querySelectorAll('[data-spec-target]').forEach((e) => e.removeAttribute('data-spec-target')); (#{element(t)}).setAttribute('data-spec-target', ''); })()"
    )
  end

  # The point `at` (fractions of the width and the height) of an element,
  # in viewport pixels; it does not scroll, so a drag's start stays put.
  defp point(page, t, %{"x" => fx, "y" => fy}) do
    %{"x" => x, "y" => y} =
      Spec.js(
        page,
        "(() => { const r = $spec.rect(#{element(t)}); return { x: r.x + r.width * #{fx}, y: r.y + r.height * #{fy} }; })()"
      )

    {x, y}
  end

  defp check(page, expression, seen) do
    if wait(page, expression), do: {:ok, seen}, else: {:error, "it does not hold"}
  end

  # The expression's value once truthy, or within two seconds its last value.
  defp wait(page, expression, tries \\ 20) do
    case Spec.js(page, expression) do
      value when value not in [nil, false] ->
        value

      _ when tries == 0 ->
        nil

      _ ->
        Process.sleep(100)
        wait(page, expression, tries - 1)
    end
  end

  # A slotted component by its position, or a part of it (before `part`,
  # which this target may also have).
  defp element(%{"in" => selector, "index" => i} = t) do
    inner = "$spec.host.querySelectorAll(#{Jason.encode!(selector)})[#{i}]"

    case t["part"] do
      nil ->
        inner

      part ->
        "((el) => el && el.querySelector(#{Jason.encode!(~s([data-part~="#{part}"]))}))(#{inner})"
    end
  end

  defp element(%{"root" => true}), do: "$spec.host"

  # The innermost element with the text, or the control around it (a
  # tree item).
  defp element(%{"text" => text}),
    do:
      "((el) => el && (el.closest('button, a[href], input, select, textarea, [role=treeitem], [role=row][tabindex]') || el))([...$spec.host.querySelectorAll('*')].reverse().find((el) => el.textContent.trim() === #{Jason.encode!(text)}))"

  defp element(%{"label" => label}),
    do:
      "((all) => all.find((el) => el.checkVisibility()) ?? all[0])([...$spec.host.querySelectorAll(#{Jason.encode!("[aria-label=#{Jason.encode!(label)}]")})])"

  # The first such part with the attributes of `where`.
  defp element(%{"part" => part, "where" => where}),
    do:
      "((want) => $spec.parts(#{Jason.encode!(part)}).find((el) => Object.entries(want).every(([k, v]) => el.getAttribute(k) === v)) ?? null)(#{Jason.encode!(where)})"

  defp element(%{"part" => part}), do: "$spec.part(#{Jason.encode!(part)})"

  defp element(%{"member" => selector, "index" => i}),
    do: "$spec.host.querySelectorAll(#{Jason.encode!(selector)})[#{i}]"

  defp describe(%{"target" => t, "attrs" => a}), do: "#{Jason.encode!(t)} #{Jason.encode!(a)}"

  defp describe(%{"target" => t, "properties" => p}),
    do: "#{Jason.encode!(t)} #{Jason.encode!(p)}"

  defp describe(%{"ms" => ms}), do: "#{ms} ms"
  defp describe(%{"props" => props}), do: Jason.encode!(props)
  defp describe(%{"target" => t}), do: Jason.encode!(t)
  defp describe(%{"event" => e, "kind" => "not_emitted"}), do: e
  defp describe(%{"key" => key}), do: key
  defp describe(%{"event" => e, "detail" => d}), do: "#{e} #{Jason.encode!(d)}"
end
