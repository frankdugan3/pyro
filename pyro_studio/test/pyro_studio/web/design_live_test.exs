defmodule Pyro.Studio.Web.DesignLiveTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.Design.Schema
  alias Pyro.Studio.Web.DesignForm

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    file = Path.join(tmp, "design.json")
    File.cp!(Path.expand("../../../../pyro/test/support/design.json", __DIR__), file)
    previous = Application.get_env(:pyro_studio, :design_path)
    Application.put_env(:pyro_studio, :design_path, file)
    on_exit(fn -> Application.put_env(:pyro_studio, :design_path, previous) end)
    %{design_file: file, original: File.read!(file)}
  end

  defp set_form(path), do: "#" <> DesignForm.dom_id(path, "set")
  defp json(path), do: DesignForm.json(path)

  defp index(file, path, name) do
    {:ok, data} = Pyro.Design.decode(File.read!(file))
    data |> Schema.get(path) |> Enum.find_index(&(&1["name"] == name))
  end

  test "/design has a tab for each section, the contrast and the source", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/design")

    for tab <-
          ~w(general ladder roles themes scales modes intents concepts icons functions motion contrast source) do
      assert has_element?(view, "#design-tab-#{tab}[href='/design?tab=#{tab}']")
    end

    assert has_element?(view, "#design-tab-general[aria-selected=true]")
    assert has_element?(view, set_form(["prefix"]) <> " input[name=value][value=pyro]")
    assert has_element?(view, "#design-save[disabled]")
    assert has_element?(view, "#design-bar #ui-theme #ui-theme-dark")
  end

  test "a role is edited in its own colors", %{conn: conn} = ctx do
    i = index(ctx.design_file, ["roles"], "primary")
    {:ok, view, _html} = live(conn, "/design?tab=roles")
    item = "#" <> DesignForm.dom_id(["roles", i], "item")

    assert has_element?(view, item <> ".themed[style*='--role-surface: light-dark(oklch(99%']")
    assert has_element?(view, item <> "[style*='--role-accent: light-dark(oklch(58% 0.155 262)']")

    # The color mode works on this page too.
    view |> element("#ui-theme-dark") |> render_click()
    assert has_element?(view, "#ui-theme-dark[aria-pressed=true]")
  end

  test "every tab renders the components design", %{conn: conn} do
    Application.put_env(
      :pyro_studio,
      :design_path,
      Path.expand("../../../../pyro_components/design.json", __DIR__)
    )

    {:ok, view, _html} = live(conn, "/design")

    for tab <-
          ~w(general ladder roles themes scales modes intents concepts icons functions motion contrast source) do
      html = view |> element("#design-tab-#{tab}") |> render_click()
      assert html =~ ~s(id="design-panel-#{tab}"), "tab #{tab}"
      refute html =~ "design-error", "tab #{tab}"
    end
  end

  test "roles, steps, separations and tints show their colors", %{conn: conn} = ctx do
    i = index(ctx.design_file, ["roles"], "primary")
    {:ok, view, _html} = live(conn, "/design?tab=roles")

    role_preview = "#" <> DesignForm.dom_id(["roles", i, "$preview"], "preview")
    assert has_element?(view, role_preview <> " .design-swatch[title^='primary accent (dark)']")

    # A tint swatch says how it is made, and draws it as a gauge: the
    # accent's share over the surface gray.
    subtle =
      " .design-swatch.tint[title^='primary subtle (light)'][title*='% accent over surface']"

    assert has_element?(
             view,
             role_preview <> subtle <> " .design-tint-gauge > span[style*='inline-size']"
           )

    refute has_element?(
             view,
             role_preview <> " .design-swatch[title^='primary accent (light)'] .design-tint-gauge"
           )

    refute has_element?(view, "#design-swatches")

    {:ok, view, _html} = live(conn, "/design?tab=ladder")
    s = index(ctx.design_file, ["ladder", "steps"], "accent")
    step_preview = "#" <> DesignForm.dom_id(["ladder", "steps", s, "$preview"], "preview")

    for role <- ~w(neutral primary danger),
        do:
          assert(
            has_element?(view, step_preview <> " .design-swatch[title^='#{role} accent (light)']")
          )

    separation = "#" <> DesignForm.dom_id(["ladder", "separate", 0, "$preview"], "preview")
    assert has_element?(view, separation <> " .design-swatch-label", "surface · L 99")
    assert has_element?(view, separation <> " .design-swatch[title^='danger zebra (dark)']")

    tint = "#" <> DesignForm.dom_id(["ladder", "tints", 0, "$preview"], "preview")

    assert has_element?(
             view,
             tint <>
               " .design-tint-example[title='primary tints over surface (dark)'] .design-tint-chip",
             "subtle"
           )
  end

  test "the source tab is highlighted JSON, not an editor", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/design?tab=source")
    assert has_element?(view, "#design-source pre.lumis")
    assert has_element?(view, "#design-source", ~s("prefix"))
    refute has_element?(view, "#design-source textarea")
    refute render(view) =~ ~s(phx-change="source")
  end

  test "a seed change is a draft until Save writes it", %{conn: conn} = ctx do
    i = index(ctx.design_file, ["roles"], "primary")
    {:ok, view, _html} = live(conn, "/design?tab=roles")
    before = view |> element("[title^='primary accent (light)']") |> render()

    view
    |> form(set_form(["roles", i, "seed"]), %{
      "path" => json(["roles", i, "seed"]),
      "l" => "0.55",
      "c" => "0.16",
      "h" => "140"
    })
    |> render_change()

    assert has_element?(view, "#design-dirty")
    refute view |> element("[title^='primary accent (light)']") |> render() == before
    assert File.read!(ctx.design_file) == ctx.original

    view |> element("#design-save") |> render_click()
    assert File.read!(ctx.design_file) =~ ~s("l": 0.55,\n        "c": 0.16,\n        "h": 140)
    refute has_element?(view, "#design-dirty")
  end

  test "a draft that fails a check shows why and cannot be saved", %{conn: conn} = ctx do
    i = index(ctx.design_file, ["ladder", "steps"], "contrast")
    path = ["ladder", "steps", i, "light"]
    {:ok, view, _html} = live(conn, "/design?tab=ladder")

    view |> form(set_form(path), %{"path" => json(path), "value" => "70"}) |> render_change()

    assert has_element?(view, "#design-problems", "contrast")
    assert has_element?(view, "#design-save[disabled]")

    view |> element("#design-tab-contrast") |> render_click()
    assert has_element?(view, "#contrast-summary", "fail")

    view |> element("#design-revert") |> render_click()
    refute has_element?(view, "#design-problems")
    assert File.read!(ctx.design_file) == ctx.original
  end

  test "lists and maps add, move and remove entries", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/design?tab=roles")

    view |> element("#" <> DesignForm.dom_id(["roles"], "add")) |> render_click()
    assert has_element?(view, ".design-item-head strong", "role_1")

    # Items reorder by drag and drop on their handle; there are no arrows.
    sortable = "#" <> DesignForm.dom_id(["roles"], "sort") <> "[phx-hook=DesignSortable]"
    assert has_element?(view, sortable <> " > [data-sort-item] [data-drag-handle]")
    refute has_element?(view, "button[phx-click=move]")

    view
    |> element(sortable)
    |> render_hook("move", %{"path" => json(["roles"]), "from" => 3, "to" => 0})

    assert view |> element(sortable <> " > [data-index='0'] .design-item-head strong") |> render() =~
             "role_1"

    {:ok, view, _html} = live(conn, "/design?tab=scales")

    view
    |> form("#" <> DesignForm.dom_id(["scales", "radius"], "add"), %{"key" => "huge"})
    |> render_submit()

    path = ["scales", "radius", "huge", "value"]
    assert has_element?(view, set_form(path))

    view
    |> form(set_form(path), %{
      "path" => json(path),
      "kind" => "length",
      "number" => "3",
      "unit" => "em"
    })
    |> render_change()

    view |> element("#design-tab-source") |> render_click()
    assert has_element?(view, "#design-source", ~s("huge"))
    assert has_element?(view, "#design-source", ~s("3em"))

    # The description of an entry is an input, and shows next to its name.
    {:ok, view, _html} = live(conn, "/design?tab=scales")
    desc = ["scales", "radius", "control", "description"]

    view
    |> form(set_form(desc), %{"path" => json(desc), "value" => "The radius of controls."})
    |> render_change()

    assert has_element?(view, ".design-item-summary", "The radius of controls.")
  end

  test "the icons tab edits icons and previews them", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/design?tab=icons")

    view
    |> form("#" <> DesignForm.dom_id(["icons"], "add"), %{"key" => "spark"})
    |> render_submit()

    assert has_element?(
             view,
             "#" <> DesignForm.dom_id(["icons", "spark", "$preview"], "preview") <> " svg path"
           )

    path = ["icons", "spark", "path"]

    view
    |> form(set_form(path), %{"path" => json(path), "value" => "M4 4h16"})
    |> render_change()

    assert has_element?(view, "svg path[d='M4 4h16']")
  end

  test "the motion tab sets the motion tokens", %{conn: conn} = ctx do
    {:ok, view, _html} = live(conn, "/design?tab=motion")

    for token <- ~w(flash flash_duration slide_duration slide_easing),
        do: assert(has_element?(view, set_form(["motion", token]) <> " select[name=value]"))

    assert has_element?(view, set_form(["motion", "flash"]) <> " option[value=danger]")
    assert has_element?(view, set_form(["motion", "slide_duration"]) <> " option[value=base]")

    for {token, value} <- [{"flash", "danger"}, {"slide_duration", "base"}] do
      path = ["motion", token]
      view |> form(set_form(path), %{"path" => json(path), "value" => value}) |> render_change()
    end

    refute has_element?(view, "#design-error")
    refute has_element?(view, "#design-problems")
    view |> element("#design-save") |> render_click()

    {:ok, data} = Pyro.Design.decode(File.read!(ctx.design_file))
    assert data["motion"].values == [{"flash", "danger"}, {"slide_duration", "base"}]

    # An unknown name is the build's error.
    {:ok, view, _html} = live(conn, "/design?tab=motion")
    path = ["motion", "slide_easing"]
    view |> element(set_form(path)) |> render_change(%{"path" => json(path), "value" => "bouncy"})
    assert has_element?(view, "#design-error", "motion.slide_easing")
  end

  describe "a design that extends another" do
    # The test design is the base; the app's file overrides the prefix and
    # the primary seed, and adds a role.
    setup %{design_file: file, original: original, tmp_dir: tmp} do
      File.write!(Path.join(tmp, "base.json"), original)

      File.write!(file, """
      {
        "extends": "base.json",
        "prefix": "app",
        "roles": [
          {"name": "primary", "seed": {"l": 0.6, "c": 0.12, "h": 140}},
          {"name": "brand", "seed": {"l": 0.6, "c": 0.1, "h": 30}, "description": "The brand.", "guide": "Use it for the logo."}
        ]
      }
      """)

      %{original: File.read!(file)}
    end

    test "shows what it inherits, marked", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/design")

      assert has_element?(view, "#design-extends", "base.json")
      refute has_element?(view, "#design-error")
      refute has_element?(view, "#design-problems")
      assert has_element?(view, set_form(["extends"]) <> " input[value='base.json']")
      assert has_element?(view, set_form(["prefix"]) <> ".origin-overridden input[value=app]")
      assert has_element?(view, "#" <> DesignForm.dom_id(["prefix"], "reset"))
      assert has_element?(view, set_form(["theme_attribute"]) <> ":not(.origin-inherited)")

      {:ok, view, _html} = live(conn, "/design?tab=roles")
      # Base order, then the app's new role.
      assert render(view) =~ ~r/neutral.*primary.*danger.*brand/s

      assert has_element?(view, "#" <> DesignForm.dom_id(["roles", 0], "inherited"))
      assert has_element?(view, set_form(["roles", 0, "description"]) <> ".origin-inherited")
      assert has_element?(view, "#" <> DesignForm.dom_id(["roles", 1], "overridden"))
      assert has_element?(view, set_form(["roles", 1, "seed"]) <> ".origin-overridden")
      assert has_element?(view, set_form(["roles", 1, "description"]) <> ".origin-inherited")
      refute has_element?(view, "#" <> DesignForm.dom_id(["roles", 3], "inherited"))
      refute has_element?(view, "#" <> DesignForm.dom_id(["roles", 3], "overridden"))

      # Inherited scales show with their values.
      {:ok, view, _html} = live(conn, "/design?tab=scales")

      assert has_element?(
               view,
               set_form(["scales", "duration", "fast", "value"]) <> ".origin-inherited"
             )
    end

    test "overrides an inherited value, and Reset inherits it again", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, "/design?tab=roles")
      path = ["roles", 0, "description"]

      view
      |> form(set_form(path), %{"path" => json(path), "value" => "Grays."})
      |> render_change()

      assert has_element?(view, set_form(path) <> ".origin-overridden")
      assert has_element?(view, "#design-dirty")
      view |> element("#design-save") |> render_click()

      # The file gets only the override.
      {:ok, data} = Pyro.Design.decode(File.read!(ctx.design_file))

      assert Enum.find(data["roles"], &(&1["name"] == "neutral")).values ==
               [{"name", "neutral"}, {"description", "Grays."}]

      refute data["themes"]

      view |> element("#" <> DesignForm.dom_id(path, "reset")) |> render_click()
      assert has_element?(view, set_form(path) <> ".origin-inherited")
      assert has_element?(view, set_form(path) <> " input[value^='Gray colors']")

      # An inherited role cannot be removed or renamed.
      view
      |> element("#" <> DesignForm.dom_id(["roles", 0], "item") <> " button[phx-click=remove]")
      |> render_click()

      assert has_element?(view, "#design-notice", "cannot be removed")
    end

    test "a missing base is an error", %{conn: conn} = ctx do
      File.write!(ctx.design_file, ~s({"extends": "nowhere.json", "prefix": "app"}))
      {:ok, view, _html} = live(conn, "/design")
      assert has_element?(view, "#design-base-error", "nowhere.json")
      refute has_element?(view, "#design-extends")
    end
  end

  test "the Studio sidebar links to the design page", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")
    assert has_element?(view, "#design-open[href='/design']")
  end
end
