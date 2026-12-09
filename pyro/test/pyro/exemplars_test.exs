defmodule Pyro.ExemplarsTest do
  # The emitters, tested with the exemplars of `test/support/exemplars`: one
  # small component for each lowering feature. The generated source of
  # each one is a snapshot in `test/snapshots/exemplars`; a change shows as
  # a diff, which is reviewed. `PYRO_SNAPSHOTS=update mix test` rewrites
  # them. The stories and expectations of each exemplar also render with
  # the generated function component, and their checks hold on the DOM.
  use ExUnit.Case, async: false

  require Phoenix.LiveViewTest

  alias Pyro.Test.Conformance

  @modules [
    Pyro.Exemplars.Attributes,
    Pyro.Exemplars.Expressions,
    Pyro.Exemplars.Branches,
    Pyro.Exemplars.Slots,
    Pyro.Exemplars.Leaf,
    Pyro.Exemplars.Nested,
    Pyro.Exemplars.NativeRoot,
    Pyro.Exemplars.Composite,
    Pyro.Exemplars.Link,
    Pyro.Exemplars.Concept,
    Pyro.Exemplars.Icons,
    Pyro.Exemplars.Styles,
    Pyro.Exemplars.SrOnly,
    Pyro.Exemplars.NoFormat,
    Pyro.Exemplars.TableRows,
    Pyro.Exemplars.Helpers,
    Pyro.Exemplars.SlotOnly,
    Pyro.Exemplars.ConceptDefaults,
    Pyro.Exemplars.RootStyle,
    Pyro.Exemplars.Messages,
    Pyro.Exemplars.Handled,
    Pyro.Exemplars.NestedEvents,
    Pyro.Exemplars.Ranges,
    Pyro.Exemplars.Status,
    Pyro.Exemplars.Navigate,
    Pyro.Exemplars.Ids,
    Pyro.Exemplars.Details,
    Pyro.Exemplars.Fragments,
    Pyro.Exemplars.State,
    Pyro.Exemplars.StateMessages,
    Pyro.Exemplars.Controller,
    Pyro.Exemplars.ControllerFormat,
    Pyro.Exemplars.Roving,
    Pyro.Exemplars.Rovings,
    Pyro.Exemplars.Active,
    Pyro.Exemplars.Toggles,
    Pyro.Exemplars.KeepFocus,
    Pyro.Exemplars.Axis,
    Pyro.Exemplars.Describe,
    Pyro.Exemplars.ListEdits,
    Pyro.Exemplars.Popover,
    Pyro.Exemplars.DynamicTag,
    Pyro.Exemplars.Lists,
    Pyro.Exemplars.TargetValue,
    Pyro.Exemplars.Uid,
    Pyro.Exemplars.Preferences,
    Pyro.Exemplars.FamilyItem,
    Pyro.Exemplars.Family,
    Pyro.Exemplars.Lifecycle,
    Pyro.Exemplars.Modal,
    Pyro.Exemplars.FormField,
    Pyro.Exemplars.FieldFrame,
    Pyro.Exemplars.FieldValue,
    Pyro.Exemplars.FieldInput,
    Pyro.Exemplars.Steps,
    Pyro.Exemplars.RowActions,
    Pyro.Exemplars.Modifiers,
    Pyro.Exemplars.FormValues,
    Pyro.Exemplars.Bytes,
    Pyro.Exemplars.Dates,
    Pyro.Exemplars.Formats,
    Pyro.Exemplars.Zoned,
    Pyro.Exemplars.ZonedPage,
    Pyro.Exemplars.DateHelpers,
    Pyro.Exemplars.MapHelpers,
    Pyro.Exemplars.Tree,
    Pyro.Exemplars.NestedController,
    Pyro.Exemplars.Keyed,
    Pyro.Exemplars.SlotArgs,
    Pyro.Exemplars.Entries,
    Pyro.Exemplars.SlotArgsCaller,
    Pyro.Exemplars.Sortable,
    Pyro.Exemplars.WithDetail,
    Pyro.Exemplars.WithBranches,
    Pyro.Exemplars.Positions,
    Pyro.Exemplars.Guards,
    Pyro.Exemplars.WithNarrowing,
    Pyro.Exemplars.Collection,
    Pyro.Exemplars.WidgetKeys,
    Pyro.Exemplars.MountFocus
  ]

  # `Pyro.Exemplars.WithExtension` is not here: its template extension
  # lowers to Solid only (pyro_solid's exemplars), and LiveView's error is
  # tested in `Pyro.Template.ExtensionTest`.

  @snapshots Path.expand("../snapshots/exemplars", __DIR__)

  setup_all do
    lib = Conformance.library(@modules)

    files =
      Map.new(
        Pyro.Emitter.LiveView.emit(lib, []) ++
          Pyro.Emitter.CSS.emit(lib, []) ++ Pyro.Emitter.Icons.emit(lib, [])
      )

    Conformance.compile_live!(files)
    %{lib: lib, files: files}
  end

  describe "LiveView source" do
    for module <- @modules do
      @module module
      test "#{inspect(module)}", %{lib: lib, files: files} do
        c = Pyro.Component.Info.ir(@module)
        path = "live/lib/#{Macro.underscore(Pyro.Frameworks.LiveView.module(lib, c))}.ex"
        snapshot!("live/#{c.name}.ex", Map.fetch!(files, path))
      end
    end
  end

  test "the stylesheets", %{files: files} do
    snapshot!("css/components.css", Map.fetch!(files, "css/components.css"))
    snapshot!("css/icons.css", Map.fetch!(files, "css/icons.css"))
  end

  describe "LiveView conformance" do
    for module <- @modules do
      @module module
      test "#{inspect(module)}", %{lib: lib} do
        c = Pyro.Component.Info.ir(@module)

        cases =
          Enum.map(
            c.stories,
            &{"story #{&1.name}", &1.props, &1.slots, &1.expect, &1.locale, &1.handles,
             &1.time_zone}
          ) ++
            Enum.map(
              c.expectations,
              &{&1.name, &1.given, &1.slots, &1.checks, nil, &1.handles, nil}
            )

        for {title, props, slots, checks, locale, handles, zone} <- cases do
          html = Conformance.render_live(lib, c, props, slots, locale, handles, zone)
          assert Conformance.failures(html, c, checks) == [], "#{title}:\n#{html}"
        end
      end
    end
  end

  # `:no-format`: the text of the element is the template's, whitespace and
  # all (the stories' text checks collapse whitespace). pyro_solid's
  # exemplar test checks the same text under Solid.
  test "a `:no-format` element renders its text as written", %{lib: lib} do
    c = Pyro.Component.Info.ir(Pyro.Exemplars.NoFormat)

    for {loud, word} <- [{false, "quiet"}, {true, "LOUD"}] do
      html = Conformance.render_live(lib, c, %{name: "Ada", loud: loud}, %{})
      [pre] = html |> LazyHTML.from_fragment() |> LazyHTML.query("pre") |> Enum.to_list()

      assert LazyHTML.text(pre) ==
               ~s|  def  hello(name),\n    do: "Hello, Ada!"  &  #{word}\n|
    end
  end

  # The Elixir half of each helper, as the generated module has it, gives
  # the results of its examples (Solid's half: pyro_solid's exemplar test).
  test "the helpers of the LiveView modules give the results of their examples", %{lib: lib} do
    for module <- @modules,
        c = Pyro.Component.Info.ir(module),
        h <- c.helpers,
        {args, result} <- h.examples do
      live = Pyro.Frameworks.LiveView.module(lib, c)
      args = Enum.map(args, &Pyro.Emitter.LiveView.example_value/1)
      result = Pyro.Emitter.LiveView.example_value(result)
      assert apply(live, h.name, args) == result, "#{inspect(live)}.#{h.name}#{inspect(args)}"
    end
  end

  # `format(size, :bytes)`: the generated module gives the reference's
  # text (`Pyro.Format.bytes_parts/1`) across the units and their rounding
  # edges, in the page's locale.
  test "the LiveView byte format is the reference's", %{lib: lib} do
    format = Module.concat([lib.module, Live, Format])
    page = Module.concat([lib.module, Live, Locale])

    sizes =
      [0, 1, 1023, 1024, 1075, 10_239, 10_240, 1_048_575, 1_048_576, 1_073_741_823] ++
        [5 * 1024 ** 4, 2048 * 1024 ** 4] ++ Enum.map(1..40, &(&1 * 997 ** 3))

    for size <- sizes, {locale, separator} <- [{"en", "."}, {"de", ","}] do
      page.put(locale, "Etc/UTC")

      want =
        case Pyro.Format.bytes_parts(size) do
          {:integer, n, name} -> "#{n} #{name}"
          {:tenths, n, name} -> "#{div(n, 10)}#{separator}#{rem(n, 10)} #{name}"
        end

      assert format.bytes(size) == want, "#{size} in #{locale}"
    end
  end

  # The page's locale and zone: `<Lib>.Live.Locale` matches the browser's
  # languages to the library's locales, and puts them for the formats.
  test "the LiveView locale matches and puts the page's locale and zone", %{lib: lib} do
    page = Module.concat([lib.module, Live, Locale])
    format = Module.concat([lib.module, Live, Format])

    assert page.match("de-AT,de;q=0.9,en;q=0.8") == "de"
    assert page.match(["fr-FR", "en-GB"]) == "en"
    assert page.match("fr") == nil

    page.put("de", "Europe/Berlin", hour_cycle: "h12")
    assert page.cldr_locale() == "de-u-hc-h12"
    assert format.local_zone() == "Europe/Berlin"
    assert format.local_day("2026-11-12T23:30:00Z", nil) == "2026-11-13"

    # `zoned`'s first render: the wall time of a canonical value.
    assert page.wall("2026-11-22T08:30:00Z", nil, false) == "2026-11-22T09:30"
    assert page.wall("2026-11-22T08:30:15Z", "America/New_York", false) == "2026-11-22T03:30:15"
    assert page.wall(~U[2026-07-01 10:00:00Z], nil, false) == "2026-07-01T12:00"
    assert page.wall("2026-11-22T09:30:00", "Asia/Tokyo", true) == "2026-11-22T09:30"
    assert page.wall("2026-11-22T09:30", nil, true) == "2026-11-22T09:30"
    assert page.wall(nil, nil, false) == ""
    page.put("en", "Etc/UTC")
  end

  # The locale plug serves a domain's PO file as JSON, plural forms by CLDR
  # category, with a content hash that makes it immutable.
  @tag :tmp_dir
  # A fuzzy or an obsolete message is left out, as GNU gettext does.
  test "the locale plug serves an app's catalog", %{lib: lib, tmp_dir: dir} do
    plug = Module.concat([lib.module, Live, Locale, Plug])
    po = Path.join(dir, "pl/LC_MESSAGES/shop.po")
    File.mkdir_p!(Path.dirname(po))

    File.write!(po, ~S"""
    msgid ""
    msgstr ""
    "Language: pl\n"
    "Plural-Forms: nplurals=3; plural=(n==1 ? 0 : n%10>=2 && n%10<=4 && (n%100<12 || n%100>14) ? 1 : 2);\n"

    msgctxt "button"
    msgid "Save"
    msgstr "Zapisz"

    msgid "Untranslated"
    msgstr ""

    #, fuzzy
    msgid "Guessed"
    msgstr "Zgadnięte"

    #~ msgid "Old"
    #~ msgstr "Stary"

    msgid "%{count} file"
    msgid_plural "%{count} files"
    msgstr[0] "%{count} plik"
    msgstr[1] "%{count} pliki"
    msgstr[2] "%{count} plików"
    """)

    priv = Path.relative_to(dir, Application.app_dir(:pyro), force: true)
    backend = Module.concat(__MODULE__, "Backend#{System.unique_integer([:positive])}")

    Code.compile_string("""
    defmodule #{inspect(backend)} do
      def __gettext__(:otp_app), do: :pyro
      def __gettext__(:priv), do: #{inspect(priv)}
    end
    """)

    options = plug.init(gettext: backend)
    conn = plug.call(Plug.Test.conn(:get, "/pl/shop.json"), options)

    assert conn.status == 200
    assert Plug.Conn.get_resp_header(conn, "cache-control") == ["no-cache"]

    assert JSON.decode!(conn.resp_body) == %{
             "button" => %{"Save" => "Zapisz"},
             "" => %{
               "%{count} file" => %{
                 "one" => "%{count} plik",
                 "few" => "%{count} pliki",
                 "many" => "%{count} plików"
               }
             }
           }

    url = plug.url("/pyro/locale/", "pl", "shop", backend)
    assert "/pyro/locale/pl/shop.json?v=" <> _ = url

    conn =
      plug.call(Plug.Test.conn(:get, String.replace_prefix(url, "/pyro/locale", "")), options)

    assert Plug.Conn.get_resp_header(conn, "cache-control") == [
             "public, max-age=31536000, immutable"
           ]

    assert plug.call(Plug.Test.conn(:get, "/de/missing.json"), options).resp_body == "{}"
    assert plug.call(Plug.Test.conn(:get, "/x/../etc.json"), options).status == 404
    plug.reset()
  end

  # `form_field`: a LiveView form's field fills the props; its errors
  # show once the field is used, interpolated, and a caller's own errors
  # win.
  test "a form field fills the props of an input", %{lib: lib} do
    live = Pyro.Frameworks.LiveView.module(lib, Pyro.Component.Info.ir(Pyro.Exemplars.FormField))
    component = Function.capture(live, :ex_form_field, 1)
    render = fn assigns -> Phoenix.LiveViewTest.render_component(component, assigns) end
    errors = [email: {"should be at least %{count} character(s)", count: 3}]

    used = Phoenix.Component.to_form(%{"email" => "ad"}, as: :user, errors: errors)
    html = render.(field: used[:email], label: "Email")
    assert html =~ ~s(id="user_email-control")
    assert html =~ ~s(name="user[email]")
    assert html =~ ~s(value="ad")
    assert html =~ "should be at least 3 character(s)"

    unused =
      Phoenix.Component.to_form(%{"_unused_email" => "", "email" => ""},
        as: :user,
        errors: errors
      )

    refute render.(field: unused[:email], label: "Email") =~ "should be at least"

    assert render.(field: used[:email], label: "Email", errors: ["zu kurz"]) =~ "zu kurz"
  end

  # A root style whose own part may be nil keeps the caller's `style`, and
  # a decimal is a `Decimal` as Ash gives it (the stories pass strings).
  test "a missing own style keeps the caller's, and decimals are Decimals", %{lib: lib} do
    live =
      Pyro.Frameworks.LiveView.module(lib, Pyro.Component.Info.ir(Pyro.Exemplars.WithNarrowing))

    component = Function.capture(live, :ex_with_narrowing, 1)
    render = fn assigns -> Phoenix.LiveViewTest.render_component(component, assigns) end

    assert render.(style: "color: red") =~ ~s(style="color: red")
    assert render.(hue: 30, style: "color: red") =~ ~s(style="--_ex-hue: 30; color: red")
    assert render.(hue: 30) =~ ~s(style="--_ex-hue: 30")

    html = render.(amount: Decimal.new("1234.5"), limit: Decimal.new("1000"))
    assert html =~ ~s(<span data-part="amount">1,234.50</span>)
    assert html =~ ~s(data-part="over")
    assert render.(amount: Decimal.new("0.00")) =~ ~s(data-part="zero")
    refute render.(amount: Decimal.new("12"), limit: Decimal.new("12.0")) =~ ~s(data-part="over")
  end

  # A hook sends its events to the root's `phx-target`, as a LiveComponent
  # gives it (`phx-target={@myself}`), and to the LiveView without one.
  # The hook of `ex_target_value` runs in Node, on the root that the
  # component renders.
  @tag :tmp_dir
  test "a hook sends to the root's phx-target", %{lib: lib, files: files, tmp_dir: dir} do
    node = System.find_executable("node") || flunk("Node is needed to run the hook.")
    c = Pyro.Component.Info.ir(Pyro.Exemplars.TargetValue)
    live = Pyro.Frameworks.LiveView.module(lib, c)
    source = Map.fetch!(files, "live/lib/#{Macro.underscore(live)}.ex")

    [_, hook] =
      Regex.run(
        ~r/<script :type=\{Phoenix.LiveView.ColocatedHook\}[^>]*>\n(.*)<\/script>/s,
        source
      )

    File.write!(Path.join(dir, "hook.mjs"), hook)

    File.write!(Path.join(dir, "run.mjs"), ~S"""
    import hook from "./hook.mjs";
    const attrs = JSON.parse(process.argv[2]);
    const sent = [];
    const self = {
      el: { getAttribute: (name) => attrs[name] ?? null },
      pushEvent: (event, payload) => sent.push({ to: null, event, payload }),
      pushEventTo: (to, event, payload) => sent.push({ to, event, payload }),
    };
    hook.emit.call(self, "size", { size: 25 });
    console.log(JSON.stringify(sent));
    """)

    run = fn root ->
      {html, _} =
        Code.eval_string(
          """
          import Phoenix.Component
          import Phoenix.LiveViewTest
          import #{inspect(live)}
          assigns = %{}
          rendered_to_string(~H\"""
          #{root}
          \""")
          """,
          [],
          __ENV__
        )

      [{_, attrs, _} | _] =
        html
        |> LazyHTML.from_fragment()
        |> LazyHTML.to_tree()
        |> Enum.filter(&(is_tuple(&1) and tuple_size(&1) == 3))

      {out, 0} = System.cmd(node, ["run.mjs", JSON.encode!(Map.new(attrs))], cd: dir)
      JSON.decode!(out)
    end

    assert run.(~s(<.ex_target_value id="t" on_size="size" phx-target="1" />)) ==
             [%{"to" => "1", "event" => "size", "payload" => %{"size" => 25}}]

    assert run.(~s(<.ex_target_value id="t" on_size="size" />)) ==
             [%{"to" => nil, "event" => "size", "payload" => %{"size" => 25}}]
  end

  # A state-driven attribute that reads a message: the hook's `apply()`
  # fills it from the root's `data-messages`, which the server renders in
  # the page's locale, and a string `aria-*` value stays as it is. The hook
  # of `ex_state_messages` runs in Node, on the root that the component
  # renders.
  @tag :tmp_dir
  test "a hook's messages are the server's, in the page's locale", %{
    lib: lib,
    files: files,
    tmp_dir: dir
  } do
    node = System.find_executable("node") || flunk("Node is needed to run the hook.")
    c = Pyro.Component.Info.ir(Pyro.Exemplars.StateMessages)
    live = Pyro.Frameworks.LiveView.module(lib, c)
    source = Map.fetch!(files, "live/lib/#{Macro.underscore(live)}.ex")

    [_, hook] =
      Regex.run(
        ~r/<script :type=\{Phoenix.LiveView.ColocatedHook\}[^>]*>\n(.*)<\/script>/s,
        source
      )

    File.write!(Path.join(dir, "hook.mjs"), hook)

    File.write!(Path.join(dir, "run.mjs"), ~S"""
    import hook from "./hook.mjs";
    const root = JSON.parse(process.argv[2]);
    const set = {};
    const self = {
      ...hook,
      el: { dataset: { props: root["data-props"], messages: root["data-messages"] } },
      state: { ownOpen: true },
      each: (selector, f) => f({ part: selector.match(/"(\w+)"/)[1] }),
      attr: (el, name, value) => { set[`${el.part} ${name}`] = value; },
    };
    const out = [];
    for (const open of [true, false]) {
      self.state.ownOpen = open;
      self.apply();
      out.push({ ...set });
    }
    const m = self.messages();
    out.push([m.items({ count: 0 }), m.items({ count: 1 }), m.items({ count: 2 })]);
    console.log(JSON.stringify(out));
    """)

    backend = Module.concat([lib.module, Live, Gettext])

    run = fn locale, count ->
      {html, _} =
        Gettext.with_locale(backend, locale, fn ->
          Code.eval_string(
            """
            import Phoenix.Component
            import Phoenix.LiveViewTest
            import #{inspect(live)}
            assigns = %{}
            rendered_to_string(~H\"""
            <.ex_state_messages id="s" page={3} count={#{count}} />
            \""")
            """,
            [],
            __ENV__
          )
        end)

      [{_, attrs, _} | _] =
        html
        |> LazyHTML.from_fragment()
        |> LazyHTML.to_tree()
        |> Enum.filter(&(is_tuple(&1) and tuple_size(&1) == 3))

      {out, 0} = System.cmd(node, ["run.mjs", JSON.encode!(Map.new(attrs))], cd: dir)
      JSON.decode!(out)
    end

    assert [open, closed, items] = run.("en", 2)

    assert open == %{
             "toggle aria-label" => "Hide",
             "toggle aria-current" => "page",
             "content title" => "2 items",
             "content hidden" => nil
           }

    assert closed == %{
             "toggle aria-label" => "Show",
             "toggle aria-current" => "false",
             "content title" => "Page 3",
             "content hidden" => ""
           }

    assert items == ["No items", "1 item", "2 items"]

    assert [%{"toggle aria-label" => "Ausblenden", "content title" => "1 Element"}, closed, items] =
             run.("de", 1)

    assert %{"toggle aria-label" => "Einblenden", "content title" => "Seite 3"} = closed
    assert items == ["Keine Elemente", "1 Element", "2 Elemente"]
  end

  defp snapshot!(name, contents) do
    path = Path.join(@snapshots, name)
    contents = IO.iodata_to_binary(contents)

    if System.get_env("PYRO_SNAPSHOTS") == "update" or not File.exists?(path) do
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, contents)
    else
      assert contents == File.read!(path),
             "#{name} changed. Review the diff, then run with PYRO_SNAPSHOTS=update."
    end
  end
end
