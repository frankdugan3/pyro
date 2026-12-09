defmodule Pyro.Solid.ExemplarsTest do
  # The Solid emitter, tested with pyro's exemplars (one small component for
  # each lowering feature). The generated source of each one is a snapshot
  # in `test/snapshots/exemplars`; `PYRO_SNAPSHOTS=update mix test` rewrites
  # them after a review. The package passes `tsc`, and the stories and
  # expectations of each exemplar render under Solid's development build on
  # happy-dom: their checks hold, and Solid reports no diagnostic.
  use ExUnit.Case, async: false

  alias Pyro.Emitter.Solid, as: Emitter
  alias Pyro.SolidTest.Render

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
    Pyro.Exemplars.MountFocus,
    Pyro.Exemplars.WithExtension
  ]

  @snapshots Path.expand("../snapshots/exemplars", __DIR__)

  setup_all do
    Render.install!()
    components = Enum.map(@modules, &Pyro.Component.Info.ir/1)
    design = Pyro.Design.load!(hd(components).design)

    lib = %Pyro.IR.Library{
      module: Pyro.Exemplars,
      prefix: design.prefix,
      design: design,
      components: components,
      frameworks: [Pyro.Frameworks.Solid],
      locales: ["en", "de"],
      default_locale: "en",
      translations:
        Pyro.Library.Info.translations(
          ["en", "de"],
          "en",
          Path.expand("../../../pyro/test/support/gettext", __DIR__)
        )
    }

    %{lib: lib, files: Map.new(Emitter.emit(lib, []))}
  end

  # The locale context, the messages, the catalog of each locale but the
  # default (whose texts are in `messages.ts`) and the formats.
  test "the messages", %{files: files} do
    for name <- ~w(locale.tsx messages.ts messages.de.ts format.ts status.ts),
        do: snapshot!(name, Map.fetch!(files, "solid/src/" <> name))
  end

  describe "Solid source" do
    for module <- @modules do
      @module module
      test "#{inspect(module)}", %{files: files} do
        c = Pyro.Component.Info.ir(@module)
        name = "#{Emitter.file(c)}.tsx"
        snapshot!(name, Map.fetch!(files, "solid/src/" <> name))

        # The TypeScript translation of the helpers.
        helpers = "#{Emitter.file(c)}.helpers.ts"
        if c.helpers != [], do: snapshot!(helpers, Map.fetch!(files, "solid/src/" <> helpers))

        # The generated zoom keys, scroll range and ISO days.
        for suffix <- ~w(zoom range dates),
            name = "#{Emitter.file(c)}.#{suffix}.ts",
            Map.has_key?(files, "solid/src/" <> name),
            do: snapshot!(name, Map.fetch!(files, "solid/src/" <> name))
      end
    end
  end

  # A narrowed value is a local (`<Show when={pyroP.icon}>{(icon) => ...}`), and
  # `hd/1` and its kin throw as Elixir does: no `x!` anywhere.
  test "the TypeScript has no non-null assertion", %{files: files} do
    for {path, text} <- files, String.ends_with?(path, [".ts", ".tsx"]) do
      refute text =~ ~r/(?<=[\w\)\]])!(?=[.\)\],;\s}\[])/, "#{path} has a non-null assertion"
    end
  end

  test "the package passes tsc", %{files: files} do
    Pyro.Gen.TypeScript.compile(Enum.to_list(files))
  end

  @tag timeout: 180_000
  test "the stories and expectations render, and their checks hold", %{lib: lib, files: files} do
    if Render.node_cmd() == nil,
      do: flunk("Node 26 (through mise) is needed for the render tests.")

    cases =
      for c <- lib.components,
          {title, props, slots, checks, locale, handles, zone} <-
            Enum.map(
              c.stories,
              &{"story #{&1.name}", &1.props, &1.slots, &1.expect, &1.locale, &1.handles,
               &1.time_zone}
            ) ++
              Enum.map(
                c.expectations,
                &{&1.name, &1.given, &1.slots, &1.checks, nil, &1.handles, nil}
              ) do
        %{
          "title" => "#{inspect(c.module)} #{title}",
          "locale" => locale || lib.default_locale,
          "timeZone" => zone || "UTC",
          "handles" => Enum.map(handles, &("on" <> Pyro.IR.Names.pascal(&1))),
          "component" => Emitter.component_name(c),
          "rootClass" => c.root_class,
          "props" => Map.new(props, fn {k, v} -> {Pyro.Template.Lower.prop_key(k), json(v)} end),
          "slots" =>
            Map.new(slots, fn {k, v} ->
              s = Enum.find(c.slots, &(&1.name == k))
              {Emitter.slot_prop(s || k), slot(v, s)}
            end),
          "checks" => Enum.map(checks, &Pyro.Emitter.Stories.check/1)
        }
      end

    scenario = """
    import { createComponent, flush } from "solid-js";
    import { render } from "@solidjs/web";
    import * as C from "./solid/src/index";
    import { failures } from "./checks.js";

    const diagnostics: string[] = [];
    for (const level of ["warn", "error"] as const) {
      const original = console[level];
      console[level] = (...args: unknown[]) => { diagnostics.push(args.map(String).join(" ")); original(...args); };
    }

    // `{let}` is a slot with an argument, `{arg}` a value read from it.
    const read = (arg: any, path: string[]) => path.reduce((v, k) => v?.[k], arg);
    const isArg = (v: any) => v !== null && typeof v === "object" && Array.isArray(v.arg);
    const valueOf = (v: any, arg: any) => (isArg(v) ? read(arg, v.arg) : v);
    // A slot with entries is a list of `{attrs, content}`: objects with `children`.
    const isEntry = (v: any) => v !== null && typeof v === "object" && "attrs" in v && "content" in v;
    const content = (value: any, arg?: any): any =>
      Array.isArray(value) && value.some(isEntry)
        ? value.map((e: any) => ({ ...e.attrs, children: content(e.content, arg) }))
        : value !== null && typeof value === "object" && !Array.isArray(value) && "let" in value
        ? (a: any) => content(value.let, a)
        : Array.isArray(value)
          ? value.map((v) =>
              typeof v === "string"
                ? v
                : isArg(v)
                  ? String(read(arg, v.arg))
                  : createComponent((C as any)[v.component], {
                      ...Object.fromEntries(Object.entries(v.props).map(([k, x]) => [k, valueOf(x, arg)])),
                      ...Object.fromEntries(Object.entries(v.slots).map(([k, x]) => [k, content(x, arg)])),
                    }),
            )
          : value;

    const cases = #{Jason.encode!(cases)};
    const results = [];
    for (const k of cases) {
      const host = document.createElement("div");
      document.body.append(host);
      const props: any = { ...k.props };
      // Slots are getters, as compiled JSX passes them, so a family's members
      // render inside its context.
      for (const [name, value] of Object.entries(k.slots)) Object.defineProperty(props, name, { get: () => content(value), enumerable: true });
      for (const name of k.handles) props[name] = () => {};
      // Each story renders inside the library's LocaleProvider, in its
      // locale (loaded first) and its zone.
      await C.loadLocale(k.locale);
      const view = () => createComponent((C as any)[k.component], props);
      const dispose = render(
        () => createComponent(C.LocaleProvider, { locale: k.locale, timeZone: k.timeZone, get children() { return view(); } }),
        host,
      );
      flush();
      results.push({ title: k.title, failures: failures(host.firstElementChild, k.checks, k.rootClass) });
      dispose();
      host.remove();
    }
    console.log("RESULTS " + JSON.stringify({ results, diagnostics }));
    """

    {output, status} = Render.in_dir(&Render.run(&1, files, scenario))
    assert status == 0, output
    [_, json] = Regex.run(~r/RESULTS (.*)$/m, output)
    %{"results" => results, "diagnostics" => diagnostics} = Jason.decode!(json)

    assert diagnostics == [], "Solid reported: #{Enum.join(diagnostics, "\n")}"

    failed =
      for %{"failures" => [_ | _]} = r <- results,
          do: "#{r["title"]}: #{Enum.join(r["failures"], "; ")}"

    assert failed == [], Enum.join(failed, "\n")
  end

  # `:no-format`: the text of the element is the template's, whitespace and
  # all, as LiveView renders it (pyro's exemplar test; the stories' text
  # checks collapse whitespace).
  test "a `:no-format` element renders its text as written", %{files: files} do
    if Render.node_cmd() == nil,
      do: flunk("Node 26 (through mise) is needed for the render tests.")

    name = Emitter.component_name(Pyro.Component.Info.ir(Pyro.Exemplars.NoFormat))

    scenario = """
    import { createComponent, flush } from "solid-js";
    import { render } from "@solidjs/web";
    import * as C from "./solid/src/index";

    const texts: (string | null)[] = [];
    await C.loadLocale("en");
    for (const loud of [false, true]) {
      const host = document.createElement("div");
      document.body.append(host);
      const view = () => createComponent((C as any).#{name}, { name: "Ada", loud });
      const dispose = render(
        () => createComponent(C.LocaleProvider, { locale: "en", timeZone: "UTC", get children() { return view(); } }),
        host,
      );
      flush();
      texts.push(host.querySelector("pre")?.textContent ?? null);
      dispose();
      host.remove();
    }
    console.log("RESULTS " + JSON.stringify(texts));
    """

    {output, status} = Render.in_dir(&Render.run(&1, files, scenario))
    assert status == 0, output
    [_, json] = Regex.run(~r/RESULTS (.*)$/m, output)

    assert Jason.decode!(json) ==
             for(
               word <- ["quiet", "LOUD"],
               do: ~s|  def  hello(name),\n    do: "Hello, Ada!"  &  #{word}\n|
             )
  end

  # The TypeScript half of each helper gives the results of its examples,
  # as the Elixir half does in the LiveView tests.
  test "the helpers give the results of their examples", %{lib: lib, files: files} do
    if Render.node_cmd() == nil,
      do: flunk("Node 26 (through mise) is needed for the render tests.")

    with_helpers = Enum.filter(lib.components, &(&1.helpers != []))

    imports =
      Enum.map_join(with_helpers, "\n", fn c ->
        ~s(import * as #{Emitter.component_name(c)} from "./solid/src/#{Emitter.file(c)}.helpers";)
      end)

    cases =
      for c <- with_helpers, h <- c.helpers, {args, result} <- h.examples do
        "[#{Jason.encode!("#{c.name}.#{h.name}(#{Enum.map_join(args, ", ", &inspect/1)})")}, " <>
          "(#{Emitter.component_name(c)} as any).#{Pyro.IR.Names.camel(h.name)}(...#{Jason.encode!(args)}.map((a) => a ?? undefined)), " <>
          "#{Jason.encode!(result)}]"
      end

    scenario = """
    #{imports}
    // Objects compare by their keys in order, as Elixir maps do.
    const canon = (v: unknown): string =>
      JSON.stringify(v, (_k, x) => (x && typeof x === "object" && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort(([a], [b]) => (a < b ? -1 : 1))) : x));
    const cases: [string, unknown, unknown][] = [
    #{Enum.join(cases, ",\n")}
    ];
    const failures = cases
      .filter(([, got, want]) => canon(got) !== canon(want))
      .map(([title, got, want]) => `${title} gave ${JSON.stringify(got)}, not ${JSON.stringify(want)}`);
    console.log("RESULTS " + JSON.stringify(failures));
    """

    {output, status} = Render.in_dir(&Render.run(&1, files, scenario))
    assert status == 0, output
    [_, json] = Regex.run(~r/RESULTS (.*)$/m, output)
    assert Jason.decode!(json) == []
  end

  # The TypeScript of each built-in Expr function (`functions.ts`) gives
  # the results of its examples, as the Elixir does in pyro's tests.
  test "the built-in functions give the results of their examples", %{files: files} do
    if Render.node_cmd() == nil,
      do: flunk("Node 26 (through mise) is needed for the render tests.")

    cases =
      for module <- Pyro.Expr.Functions.list(),
          f = Pyro.Expr.Function.spec(module),
          {args, result} <- f.examples do
        title = "#{f.name}(#{Enum.map_join(args, ", ", &inspect/1)})"

        "[#{Jason.encode!(title)}, (fn as any).#{Pyro.Expr.Function.ts_name(f)}(...#{Jason.encode!(camel(args))}), " <>
          "#{Jason.encode!(camel(result))}]"
      end

    scenario = """
    import * as fn from "./solid/src/functions";
    // Objects compare by their keys in order, as Elixir maps do.
    const canon = (v: unknown): string =>
      JSON.stringify(v ?? null, (_k, x) => (x && typeof x === "object" && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort(([a], [b]) => (a < b ? -1 : 1))) : x));
    const cases: [string, unknown, unknown][] = [
    #{Enum.join(cases, ",\n")}
    ];
    const failures = cases
      .filter(([, got, want]) => canon(got) !== canon(want))
      .map(([title, got, want]) => `${title} gave ${JSON.stringify(got)}, not ${JSON.stringify(want)}`);
    console.log("RESULTS " + JSON.stringify(failures));
    """

    {output, status} = Render.in_dir(&Render.run(&1, files, scenario))
    assert status == 0, output
    [_, json] = Regex.run(~r/RESULTS (.*)$/m, output)
    assert Jason.decode!(json) == []
  end

  # An example's value as TypeScript has it: maps' keys in camelCase.
  defp camel(map) when is_map(map),
    do: Map.new(map, fn {k, v} -> {Pyro.IR.Names.camel(k), camel(v)} end)

  defp camel(list) when is_list(list), do: Enum.map(list, &camel/1)
  defp camel(v), do: v

  # `zoned` (`Pyro.Zoned`): the wall time of a canonical value in a zone and
  # back, a DST gap moving forward and an ambiguous wall time taking the
  # earlier offset. LiveView's hook inlines the same functions.
  test "zoned converts between the canonical value and the wall time", %{files: files} do
    if Render.node_cmd() == nil,
      do: flunk("Node 26 (through mise) is needed for the render tests.")

    scenario = ~S"""
    import { zonedValue, zonedWall } from "./solid/src/ex-zoned.zoned";
    const cases: [string, string, string][] = [
      ["wall in Berlin", zonedWall("2026-11-22T08:30:00Z", "Europe/Berlin", false), "2026-11-22T09:30"],
      ["wall with seconds", zonedWall("2026-11-22T08:30:15Z", "UTC", false), "2026-11-22T08:30:15"],
      ["wall of an offset", zonedWall("2026-11-22T08:30:00-05:00", "UTC", false), "2026-11-22T13:30"],
      ["naive wall", zonedWall("2026-11-22T09:30:00", "Asia/Tokyo", true), "2026-11-22T09:30"],
      ["no value", zonedWall(undefined, "UTC", false), ""],
      ["value in Berlin", zonedValue("2026-11-22T09:30", "Europe/Berlin", false), "2026-11-22T08:30:00Z"],
      ["summer in Berlin", zonedValue("2026-07-01T12:00", "Europe/Berlin", false), "2026-07-01T10:00:00Z"],
      ["a gap moves forward", zonedValue("2026-03-29T02:30", "Europe/Berlin", false), "2026-03-29T01:30:00Z"],
      ["a gap in New York", zonedValue("2026-03-08T02:30", "America/New_York", false), "2026-03-08T07:30:00Z"],
      ["an ambiguity takes the earlier offset", zonedValue("2026-10-25T02:30", "Europe/Berlin", false), "2026-10-25T00:30:00Z"],
      ["naive value", zonedValue("2026-11-22T09:30", "Asia/Tokyo", true), "2026-11-22T09:30:00"],
      ["empty", zonedValue("", "UTC", false), ""],
    ];
    const failures = cases.filter(([, got, want]) => got !== want).map(([title, got, want]) => `${title}: ${got}, not ${want}`);
    console.log("RESULTS " + JSON.stringify(failures));
    """

    {output, status} = Render.in_dir(&Render.run(&1, files, scenario))
    assert status == 0, output
    [_, json] = Regex.run(~r/RESULTS (.*)$/m, output)
    assert Jason.decode!(json) == []
  end

  # A slot with an argument is `{"let": content}`, a function of it in the
  # scenario; `{"arg": path}` reads the argument.
  # A slot with entries is a list of `{"attrs", "content"}`, an object
  # with `children` each in the scenario.
  defp slot(content, %Pyro.IR.Slot{entry: e} = s) when e != nil,
    do:
      for(
        %Pyro.IR.Story.Entry{attrs: attrs, content: inner} <- content,
        do: %{
          "attrs" => Map.new(attrs, fn {k, v} -> {Pyro.Template.Lower.prop_key(k), json(v)} end),
          "content" => slot(inner, %{s | entry: nil})
        }
      )

  defp slot(content, %Pyro.IR.Slot{arg: arg}) when arg != nil, do: %{"let" => slot(content, nil)}

  defp slot(content, _slot) when is_list(content) do
    Enum.map(content, fn
      %Pyro.IR.Story.Child{module: m, props: props, slots: slots} ->
        c = Pyro.Component.Info.ir(m)

        %{
          "component" => Emitter.component_name(c),
          "props" => Map.new(props, fn {k, v} -> {Pyro.Template.Lower.prop_key(k), json(v)} end),
          "slots" =>
            Map.new(slots, fn {k, v} ->
              s = Enum.find(c.slots, &(&1.name == k))
              {Emitter.slot_prop(s || k), slot(v, s)}
            end)
        }

      %Pyro.IR.Story.Arg{} = a ->
        json(a)

      text ->
        text
    end)
  end

  defp slot(text, _slot), do: text

  defp json(%Pyro.IR.Story.Arg{path: path}),
    do: %{"arg" => Enum.map(path, &Pyro.Template.Lower.prop_key/1)}

  defp json(v) when is_atom(v) and v not in [true, false, nil], do: Atom.to_string(v)
  defp json(v) when is_list(v), do: Enum.map(v, &json/1)

  defp json(v) when is_map(v),
    do: Map.new(v, fn {k, val} -> {Pyro.Template.Lower.prop_key(k), json(val)} end)

  defp json(v), do: v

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
