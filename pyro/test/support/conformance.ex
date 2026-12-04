defmodule Pyro.Test.Conformance do
  @moduledoc false
  # Renders the stories of the exemplars with the generated LiveView output
  # and checks their expectations on the DOM, as the generated conformance
  # tests do in `dist/live/test`.

  alias Pyro.Emitter.LiveView, as: Emitter
  alias Pyro.IR

  @doc "The library of the exemplars."
  def library(modules) do
    design =
      modules |> hd() |> Pyro.Component.Info.ir() |> Map.fetch!(:design) |> Pyro.Design.load!()

    %IR.Library{
      module: Pyro.Exemplars,
      prefix: design.prefix,
      design: design,
      components: Enum.map(modules, &Pyro.Component.Info.ir/1),
      frameworks: [Pyro.Frameworks.LiveView],
      locales: ["en", "de"],
      default_locale: "en",
      translations:
        Pyro.Library.Info.translations(["en", "de"], "en", Path.expand("gettext", __DIR__))
    }
  end

  @doc "Compiles the generated function components of `files` in memory."
  def compile_live!(files) do
    Code.put_compiler_option(:ignore_module_conflict, true)

    # Gettext reads the PO files when its backend compiles: the generated
    # ones go to a directory of their own.
    priv =
      Path.join(System.tmp_dir!(), "pyro-exemplars-gettext-#{System.unique_integer([:positive])}")

    for {"live/priv/gettext/" <> rest, source} <- files do
      path = Path.join(priv, rest)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, source)
    end

    sources =
      for {path, source} <- files,
          String.starts_with?(path, "live/lib/"),
          source = IO.iodata_to_binary(source),
          do:
            {path,
             String.replace(
               source,
               ~r/use Gettext\.Backend, otp_app: (:\w+)/,
               "use Gettext.Backend, otp_app: \\1, priv: #{inspect(priv)}"
             )}

    # The library's modules (Gettext, plurals, formats) first, then the
    # components, leaves first: a module that imports another needs it
    # compiled.
    sources
    |> Enum.sort_by(fn {_path, source} ->
      {not String.contains?(source, "use Gettext.Backend"),
       not String.contains?(source, "@behaviour Plug"),
       String.contains?(source, "use Phoenix.Component"),
       length(Regex.scan(~r/^  import /m, source))}
    end)
    |> leaves_first([])
    |> Enum.each(fn {path, source} -> Code.compile_string(source, path) end)
  end

  # Each module after the modules of the batch that it imports, else in
  # the order given.
  defp leaves_first([], placed), do: Enum.reverse(placed)

  defp leaves_first(sources, placed) do
    defined = MapSet.new(sources, &module_of/1)

    next =
      Enum.find(sources, fn {_, source} ->
        ~r/^  import ([\w.]+)/m
        |> Regex.scan(source, capture: :all_but_first)
        |> Enum.all?(fn [m] -> not MapSet.member?(defined, m) end)
      end) || hd(sources)

    leaves_first(List.delete(sources, next), [next | placed])
  end

  defp module_of({_path, source}) do
    case Regex.run(~r/^defmodule ([\w.]+)/m, source, capture: :all_but_first) do
      [m] -> m
      nil -> nil
    end
  end

  @doc "Renders a story or an expectation of `c` with the generated function component."
  def render_live(
        lib,
        %IR.Component{} = c,
        props,
        slots,
        locale \\ nil,
        handles \\ [],
        time_zone \\ nil
      ) do
    modules =
      [c | for(m <- c.uses_components ++ story_modules(slots), do: Pyro.Component.Info.ir(m))]
      |> Enum.uniq_by(& &1.name)
      |> Enum.map(&Pyro.Frameworks.LiveView.module(lib, &1))

    imports = Enum.map_join(modules, "\n", &"import #{inspect(&1)}")
    call = Emitter.call(c, props, slots, handles)

    code = """
    import Phoenix.Component
    import Phoenix.LiveViewTest
    #{imports}
    assigns = %{}
    rendered_to_string(~H\"\"\"
    #{call}
    \"\"\")
    """

    # The page's locale and zone, as `<Lib>.Live.Locale`'s on_mount puts them.
    page = Module.concat([lib.module, Live, Locale])
    Code.ensure_loaded(page)

    if function_exported?(page, :put, 2),
      do: page.put(locale || lib.default_locale, time_zone || "Etc/UTC")

    eval = fn -> elem(Code.eval_string(code, [], __ENV__), 0) end

    Gettext.with_locale(
      Module.concat([lib.module, Live, Gettext]),
      locale || lib.default_locale,
      eval
    )
  end

  defp story_modules(slots) do
    for {_, content} <- slots, is_list(content), %IR.Story.Child{module: m} <- content, do: m
  end

  @doc "The failed checks of `checks` on `html`, as messages."
  def failures(html, %IR.Component{} = c, checks) do
    doc = LazyHTML.from_fragment(html)

    [{tag, attrs, _} | _] =
      doc |> LazyHTML.to_tree() |> Enum.filter(&(is_tuple(&1) and tuple_size(&1) == 3))

    attrs = Map.new(attrs, fn {k, v} -> {k, if(k == "style", do: css(v), else: v)} end)

    root_class =
      if String.contains?(attrs["class"] || "", c.root_class),
        do: [],
        else: ["the root has no class #{c.root_class}"]

    root_class ++ Enum.flat_map(checks, &check(&1, doc, tag, attrs))
  end

  defp check(%IR.Check{kind: :root, args: %{tag: t, attrs: want}}, _doc, tag, attrs) do
    tag_errors = if t && t != tag, do: ["the root is <#{tag}>, not <#{t}>"], else: []

    attr_errors =
      for {name, value} <- want,
          got = Map.get(attrs, name),
          got != value(name, value),
          do: "the root's #{name} is #{inspect(got)}, not #{inspect(value(name, value))}"

    tag_errors ++ attr_errors
  end

  defp check(%IR.Check{kind: :attr, args: %{name: n, value: v}}, _doc, _tag, attrs),
    do:
      if(Map.get(attrs, n) == value(n, v),
        do: [],
        else: ["the root's #{n} is #{inspect(Map.get(attrs, n))}"]
      )

  defp check(%IR.Check{kind: :no_attr, args: %{name: n}}, _doc, _tag, attrs),
    do: if(Map.has_key?(attrs, n), do: ["the root has #{n}"], else: [])

  defp check(%IR.Check{kind: :part, args: %{name: n}}, doc, _tag, _attrs),
    do: if(count(doc, part(n)) > 0, do: [], else: ["no part #{n}"])

  defp check(%IR.Check{kind: :no_part, args: %{name: n}}, doc, _tag, _attrs),
    do: if(count(doc, part(n)) == 0, do: [], else: ["the part #{n} is rendered"])

  defp check(%IR.Check{kind: :text, args: %{name: n, value: v}}, doc, _tag, _attrs) do
    # The first one, as `checks.js` reads it: a part can repeat in a range.
    text =
      doc
      |> LazyHTML.query(part(n))
      |> Enum.take(1)
      |> Enum.map_join(&LazyHTML.text/1)
      |> String.replace(~r/\s+/u, " ")
      |> String.trim()

    if text == v, do: [], else: ["the text of #{n} is #{inspect(text)}, not #{inspect(v)}"]
  end

  defp check(%IR.Check{kind: kind, args: %{module: m}}, doc, _tag, _attrs)
       when kind in [:component, :no_component] do
    n = count(doc, "." <> Pyro.Component.Info.ir(m).root_class)

    case {kind, n} do
      {:component, 0} -> ["#{inspect(m)} is not rendered"]
      {:no_component, n} when n > 0 -> ["#{inspect(m)} is rendered"]
      _ -> []
    end
  end

  defp part(n), do: ~s([data-part~="#{Pyro.IR.Names.kebab(n)}"])
  defp count(doc, selector), do: doc |> LazyHTML.query(selector) |> Enum.count()
  defp value(true), do: ""
  defp value(v), do: v

  defp value("style", v), do: css(value(v))
  defp value(_name, v), do: value(v)

  # A `style` is a list of declarations: a DOM writes `a: 1;`, HEEx `a: 1`.
  defp css(s),
    do:
      s
      |> String.split(";")
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.join("; ")
end
