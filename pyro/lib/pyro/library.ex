defmodule Pyro.Library do
  @moduledoc """
  Defines a component library: the design, the frameworks and the components.

      defmodule MyApp.Components do
        use Pyro.Library,
          design: "design.json",
          frameworks: [],
          components: [MyApp.Components.Button]

        description "The components of MyApp."
        guide "Compose dialogs from Dialog, never from Dropdown."
      end

  Every component is generated for every framework that the library lists.
  `Pyro.Library.Info.ir/1` builds the `%Pyro.IR.Library{}` that emitters read.
  """

  use Spark.Dsl,
    default_extensions: [extensions: [Pyro.Library.Dsl]],
    opt_schema: [
      design: [
        type: :string,
        required: true,
        doc:
          "The design file (`Pyro.Design`), from the project root, or from the source file's directory when it starts with `./` or `../`."
      ],
      components: [type: {:list, :atom}, default: [], doc: "The component modules."],
      frameworks: [type: {:list, :atom}, default: [], doc: "The framework adapters."],
      functions: [
        type: {:or, [:atom, {:list, :atom}]},
        default: [],
        doc:
          "The Expr functions (`Pyro.Expr.Function`) of the library: a list of function modules, or a module whose `functions/0` lists them (`functions: Brewery.Expr`, `Pyro.Expr.Functions.modules/1`). Its components name them too (`use Pyro.Component, functions: Brewery.Expr`), and an app's components that use the library may call them."
      ]
    ]

  @impl Spark.Dsl
  def handle_opts(opts) do
    quote bind_quoted: [
            design: opts[:design],
            components: opts[:components],
            frameworks: opts[:frameworks],
            functions: opts[:functions]
          ] do
      design =
        if String.starts_with?(design, ["./", "../"]),
          do: Path.expand(design, Path.dirname(__ENV__.file)),
          else: design

      @external_resource Path.expand(design)
      @persist {:pyro_design, design}
      @persist {:pyro_use_location, Pyro.Dsl.Error.source_location(__ENV__.file, __ENV__.line)}
      @persist {:pyro_components, components || []}
      @persist {:pyro_frameworks, frameworks || []}
      @persist {:pyro_functions, functions || []}
      # The project root, which the paths of the library (`design`,
      # `messages_path`) are relative to: another project (an app that
      # generates the library's packages) reads them from its own directory.
      @persist {:pyro_root, File.cwd!()}
    end
  end
end

defmodule Pyro.Library.Dsl do
  @moduledoc "The Spark extension for libraries. It holds the library documentation."

  @library %Spark.Dsl.Section{
    name: :library,
    top_level?: true,
    describe: "Library documentation.",
    schema: [
      description: [type: :string, required: true, doc: "A one-line summary."],
      guide: [
        type: :string,
        required: true,
        doc: "Guidance on how the components combine, in Markdown."
      ],
      npm_scope: [
        type: :string,
        doc:
          "The npm scope of the generated packages, such as `@acme`. The Solid package is " <>
            "`<scope>/solid`. Defaults to `@<prefix>`."
      ],
      locales: [
        type: {:list, :string},
        default: ["en"],
        doc: "The locales of the components' messages, such as `[\"en\", \"de\"]`."
      ],
      default_locale: [
        type: :string,
        default: "en",
        doc: "The locale of the messages as the components write them (English)."
      ],
      messages_path: [
        type: :string,
        default: "priv/gettext",
        doc:
          "The PO files of the messages, from the project root: `<path>/<locale>/LC_MESSAGES/pyro.po` " <>
            "(`mix pyro.messages.extract` writes them)."
      ]
    ]
  }

  use Spark.Dsl.Extension, sections: [@library]
end

defmodule Pyro.Library.Info do
  @moduledoc "Reads a compiled library."

  alias Pyro.Component.Info, as: ComponentInfo
  alias Pyro.Design
  alias Pyro.Dsl.Error
  alias Spark.Dsl.Extension

  @doc "Returns the component modules."
  def components(library), do: Extension.get_persisted(library, :pyro_components, [])

  @doc "Returns the Expr function modules of the library (`functions:`)."
  def functions(library),
    do: library |> Extension.get_persisted(:pyro_functions, []) |> Pyro.Expr.Functions.modules()

  @doc "Returns the path of the design file, as `design:` gives it."
  def design(library), do: Extension.get_persisted(library, :pyro_design)

  @doc """
  The design file's path from the root of the library's project, whatever
  the current directory.
  """
  def design_path(library), do: from_root(library, design(library))

  defp from_root(library, path),
    do: Path.expand(path, Extension.get_persisted(library, :pyro_root, File.cwd!()))

  @doc """
  The npm package of the library's output for a framework, such as
  `"@acme/solid"`: the library's `npm_scope` (or `@<prefix>`) and the
  framework's name. An app imports the library's components from it.
  """
  def package(library, framework) when is_atom(framework) do
    scope =
      Extension.get_opt(library, [:library], :npm_scope) ||
        "@" <> Design.load!(design_path(library)).prefix

    scope <> "/" <> Atom.to_string(framework)
  end

  @doc """
  Builds the `%Pyro.IR.Library{}`. `components` can limit the list, for
  example to the components that compiled.
  """
  def ir(library, opts \\ []) do
    design = Design.load!(design_path(library))
    modules = Keyword.get(opts, :components, components(library))

    components =
      Enum.map(modules, fn module ->
        if Pyro.Component.component?(module) do
          ComponentInfo.ir(module)
        else
          Error.raise!(
            code: :library_unknown_component,
            module: library,
            path: [:library, :components],
            location: Error.use_location(library),
            why: "the library lists #{inspect(module)}, which is not a Pyro component.",
            fix: "remove it from `components:`, or add `use Pyro.Component` to it."
          )
        end
      end)

    components = Enum.map(components, &resolve_story_children/1)
    locales = Extension.get_opt(library, [:library], :locales, ["en"])
    default_locale = Extension.get_opt(library, [:library], :default_locale, "en")
    messages_path = messages_path(library)

    unless default_locale in locales do
      Error.raise!(
        code: :invalid_locales,
        module: library,
        path: [:library, :default_locale],
        location: Error.use_location(library),
        why:
          "the default locale #{inspect(default_locale)} is not in `locales` (#{inspect(locales)}).",
        fix: "add #{inspect(default_locale)} to `locales`."
      )
    end

    %Pyro.IR.Library{
      module: library,
      prefix: design.prefix,
      design: design,
      description: Extension.get_opt(library, [:library], :description),
      guide: Extension.get_opt(library, [:library], :guide),
      npm_scope: Extension.get_opt(library, [:library], :npm_scope) || "@#{design.prefix}",
      version: version(library),
      components: components,
      frameworks: Extension.get_persisted(library, :pyro_frameworks, []),
      functions: functions(library),
      css_functions: design.css_functions,
      locales: locales,
      default_locale: default_locale,
      messages_path: messages_path,
      translations: translations(locales, default_locale, messages_path)
    }
  end

  @doc """
  The directory of the library's PO files (`messages_path`), from the root
  of the library's project, whatever the current directory.
  """
  def messages_path(library) do
    from_root(library, Extension.get_opt(library, [:library], :messages_path, "priv/gettext"))
  end

  @doc """
  The translations of the messages, from the PO files under `path`:
  `%{locale => %{{msgctxt, msgid} => msgstr}}` for each locale but the
  default. An entry with an empty `msgstr` is left out, so the English
  text stands for it.
  """
  def translations(locales, default_locale, path) do
    for locale <- locales, locale != default_locale, into: %{} do
      file = Path.join([path, locale, "LC_MESSAGES", "pyro.po"])

      entries =
        if File.regular?(file) do
          for %Expo.Message.Singular{} = m <- Expo.PO.parse_file!(file).messages,
              not m.obsolete,
              text = IO.iodata_to_binary(m.msgstr),
              text != "",
              into: %{},
              do: {{IO.iodata_to_binary(m.msgctxt || []), IO.iodata_to_binary(m.msgid)}, text}
        else
          %{}
        end

      {locale, entries}
    end
  end

  @doc """
  Fills the `name` of the components in the slot content
  of the stories and expectations of `component` (`Pyro.IR.Story.Child`).
  """
  def resolve_story_children(%Pyro.IR.Component{stories: stories} = component) do
    %{
      component
      | stories: Enum.map(stories, &%{&1 | slots: resolve_slots(&1.slots)}),
        expectations: Enum.map(component.expectations, &%{&1 | slots: resolve_slots(&1.slots)})
    }
  end

  defp resolve_slots(slots), do: Map.new(slots, fn {k, v} -> {k, resolve_content(v)} end)

  defp resolve_content(list) when is_list(list) do
    Enum.map(list, fn
      %Pyro.IR.Story.Child{module: module} = child ->
        child = %{child | slots: resolve_slots(child.slots)}

        if Pyro.Component.component?(module) do
          ir = ComponentInfo.ir(module)
          %{child | name: ir.name}
        else
          child
        end

      text ->
        text
    end)
  end

  defp resolve_content(text), do: text

  # The version of the application that defines the library, for the
  # generated packages. The application need not be loaded (`mix pyro.gen`
  # and Studio's regeneration do not start it): its `.app` file is next to
  # the module's beam. A library outside an application has no version.
  defp version(library) do
    with app when is_atom(app) and app != nil <- app_of(library),
         _ <- Application.load(app),
         vsn when is_list(vsn) <- Application.spec(app, :vsn) do
      to_string(vsn)
    else
      _ -> nil
    end
  end

  defp app_of(library), do: Application.get_application(library) || beam_app(library)

  defp beam_app(library) do
    with path when is_list(path) <- :code.which(library),
         [app_file] <-
           path |> List.to_string() |> Path.dirname() |> Path.join("*.app") |> Path.wildcard() do
      app_file |> Path.basename(".app") |> String.to_atom()
    else
      _ -> nil
    end
  end

  @doc """
  Checks the library across components. Returns a list of error option
  keyword lists, in the form that `Pyro.Dsl.Error.build/1` takes.
  """
  def check(%Pyro.IR.Library{} = lib) do
    duplicate_tags =
      lib.components
      |> Enum.group_by(& &1.root_class)
      |> Enum.filter(fn {_, list} -> length(list) > 1 end)
      |> Enum.map(fn {tag, [_, second | _]} ->
        [
          code: :library_duplicate_tag,
          module: lib.module,
          path: [:library],
          location: Error.component_location(second.module, :name),
          why:
            "#{inspect(second.module)} has the root class #{tag}, which another component in the library uses."
        ]
      end)

    theme_properties =
      for theme <- lib.design.themes,
          prop <- theme.component_properties,
          component <- Enum.filter(lib.components, &(&1.module == prop.component)),
          cp <- [Enum.find(component.custom_properties, &(&1.name == prop.name))],
          is_nil(cp) or not cp.themeable do
        [
          code: :design_theme_property,
          module: nil,
          path: [:themes, theme.name, :component_properties],
          location: prop.location,
          why:
            "theme #{inspect(theme.name)} sets #{inspect(prop.name)} of #{inspect(prop.component)}, " <>
              "which is not a themeable custom property.",
          fix:
            "declare `custom_property #{inspect(prop.name)}` with `themeable? true` in the component."
        ]
      end

    framework_errors = Enum.flat_map(lib.frameworks, & &1.check(lib))

    duplicate_tags ++
      theme_properties ++ story_child_errors(lib) ++ framework_errors
  end

  # The components in story slots are Pyro components, and the story sets
  # only their props and slots.
  defp story_child_errors(%Pyro.IR.Library{} = lib) do
    for component <- lib.components,
        story <- component.stories,
        child <- story_children(Map.values(story.slots)),
        error <- story_child_error(component, story, child),
        do: error
  end

  defp story_children(contents) do
    Enum.flat_map(contents, fn
      list when is_list(list) ->
        Enum.flat_map(list, fn
          %Pyro.IR.Story.Child{} = child -> [child | story_children(Map.values(child.slots))]
          _ -> []
        end)

      _ ->
        []
    end)
  end

  defp story_child_error(component, story, %Pyro.IR.Story.Child{module: module} = child) do
    base = [
      code: :unknown_story_value,
      module: component.module,
      path: [:component, :stories, :story, story.name],
      location: Error.component_location(component.module, :name)
    ]

    if Pyro.Component.component?(module) do
      ir = ComponentInfo.ir(module)
      props = for p <- ir.props, do: p.name
      slots = Enum.map(ir.slots, & &1.name)

      events = for %Pyro.IR.Event{native: false, name: n} <- ir.events, do: n

      for {given, names, what} <- [
            {child.props, props, "prop"},
            {child.slots, slots, "slot"},
            {Enum.map(child.handles, &{&1, true}), events, "event"}
          ],
          {name, _} <- given,
          name not in names do
        base ++
          [
            why:
              "story #{inspect(story.name)} gives #{inspect(module)} the unknown #{what} #{inspect(name)}.",
            suggestions: Error.did_you_mean(name, names)
          ]
      end
    else
      [
        base ++
          [
            why:
              "story #{inspect(story.name)} renders #{inspect(module)}, which is not a Pyro component."
          ]
      ]
    end
  end
end
