defmodule Pyro.Studio.ConformancePixelsTest do
  # The pixel comparison of the conformance plan (`plans/dsl.md` 6): every
  # story cell and every expectation of the library in `dist/`, in light and
  # dark (or the cell's own theme), is captured in headless Chromium in
  # LiveView and in Solid, and the screenshots must be identical. When they
  # differ, the message gives the computed styles of the root and of every
  # part that differ, to find the cause.
  #
  # No image is stored: the targets are compared with each other.
  #
  # It is slow, and the tree parity of conformance_test.exs catches most
  # differences, so it runs before a release or on request:
  #
  #     mix test --include pixels
  use ExUnit.Case, async: false

  alias Pyro.Studio.{Browser, Conformance, Library}

  @moduletag :browser
  @moduletag :pixels
  @moduletag timeout: 900_000

  @dist Path.expand("../../../dist", __DIR__)

  @properties ~w(display position box-sizing width height margin padding color background-color
                 border border-radius box-shadow outline opacity font-family font-size font-weight
                 line-height letter-spacing text-align gap cursor transform transition
                 align-items justify-content min-block-size min-inline-size padding-inline
                 white-space text-decoration mask-image)

  # Transitions and animations stop, so the styles and pixels are read at
  # rest in both targets.
  @freeze """
  (async () => {
    const style = document.createElement("style");
    style.textContent = "*, *::before, *::after { transition: none !important; animation: none !important; caret-color: transparent !important; }";
    document.head.append(style);
    await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    return true;
  })()
  """

  # The preview is painted again in full right before the screenshot. Solid
  # renders on the client, after the first paint, so part of its region can
  # be painted twice, and a partial repaint antialiases a curved edge (a
  # rounded corner, an avatar's circle) one level differently in about one
  # capture in four. Hiding and showing the preview repaints it whole in
  # both targets, so the bytes are the same (plans/dsl.md 7.3).
  @repaint """
  (async () => {
    const frames = () => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    const preview = document.getElementById("pyro-preview");
    preview.style.visibility = "hidden";
    await frames();
    preview.style.visibility = "";
    await frames();
    return true;
  })()
  """

  setup_all do
    previous = Application.get_env(:pyro_studio, :dist_path)
    Application.put_env(:pyro_studio, :dist_path, @dist)
    stories = Library.stories(@dist)
    :ok = Conformance.warm_up!(stories)
    browser = Browser.launch!()

    on_exit(fn ->
      Browser.close(browser)
      Application.put_env(:pyro_studio, :dist_path, previous)
    end)

    %{chromium: browser, stories: stories}
  end

  test "every story and expectation looks the same in every target", ctx do
    cases = Conformance.cases(ctx.stories)

    assert cases != [],
           "no stories in #{@dist}/stories.json; run `mix pyro.gen` in pyro_components"

    failures =
      cases
      |> Conformance.concurrently(fn kase ->
        compare(kase, Map.new(Conformance.targets(), &{&1, capture(ctx.chromium, kase, &1)}))
      end)
      |> List.flatten()

    assert failures == [], Enum.join(failures, "\n")
  end

  defp capture(browser, kase, target) do
    Conformance.visit(browser, kase, target, fn page, frame ->
      Browser.eval!(frame, @freeze)

      result =
        Browser.eval!(frame, """
        (() => {
          const host = document.querySelector(#{Jason.encode!("." <> kase.component["tag"])}) || document.querySelector("#pyro-preview > *");
          const props = #{Jason.encode!(@properties)};
          const style = (el) => { const cs = getComputedStyle(el); return Object.fromEntries(props.map((p) => [p, cs.getPropertyValue(p)])); };
          const styles = { root: style(host) };
          [...host.querySelectorAll("[data-part]")].forEach((el, i) => { styles[`${el.getAttribute("data-part")}#${i}`] = style(el); });
          const r = document.getElementById("pyro-preview").getBoundingClientRect();
          return { styles, rect: { x: r.x, y: r.y, width: Math.ceil(r.width), height: Math.ceil(r.height) } };
        })()
        """)

      Browser.eval!(frame, @repaint)
      Map.put(result, "png", Browser.screenshot!(page, result["rect"]))
    end)
  end

  defp compare(kase, %{"live_view" => {:error, e}}),
    do: ["#{kase.title}: the LiveView preview failed: #{e}"]

  defp compare(kase, %{"solid" => {:error, e}}),
    do: ["#{kase.title}: the Solid preview failed: #{e}"]

  defp compare(_kase, %{"live_view" => {:ok, %{"png" => png}}, "solid" => {:ok, %{"png" => png}}}),
       do: []

  defp compare(kase, %{"live_view" => {:ok, lv}, "solid" => {:ok, solid}}) do
    styles =
      case style_diff(lv["styles"], solid["styles"]) do
        "" -> "the computed styles are the same"
        diff -> "the computed styles differ: #{diff}"
      end

    [
      "#{kase.title}: the screenshots differ (#{lv["rect"]["width"]}x#{lv["rect"]["height"]} and #{solid["rect"]["width"]}x#{solid["rect"]["height"]}); #{styles}"
    ]
  end

  defp style_diff(a, b) do
    for key <- Enum.uniq(Map.keys(a) ++ Map.keys(b)),
        {pa, pb} = {a[key] || %{}, b[key] || %{}},
        prop <- Enum.uniq(Map.keys(pa) ++ Map.keys(pb)),
        pa[prop] != pb[prop] do
      "#{key} #{prop}: #{inspect(pa[prop])} vs #{inspect(pb[prop])}"
    end
    |> Enum.take(10)
    |> Enum.join("; ")
  end
end
