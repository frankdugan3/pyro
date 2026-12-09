defmodule Pyro.Dsl.Error do
  @moduledoc """
  Builds DSL errors with one fixed structure.

  Each error tells the author what is wrong, where it is, what they probably
  meant and how to fix it. The same fields reach every surface: the terminal,
  `mix pyro.gen --diagnostics json`, Studio and the MCP `validate` tool.

  ## Fields

    * `:code` - required. A stable atom from `codes/0`.
    * `:module`, `:path` - the module and the Spark path, with entity names.
    * `:location` - required. An `:erl_anno` value from Spark.
    * `:why` - one sentence with the offending values inlined.
    * `:suggestions` - names for "Did you mean". Use `did_you_mean/3`.
    * `:fix` - only when the fix is not clear from `:why`.
  """

  alias Spark.Dsl.Entity
  alias Spark.Dsl.Extension
  alias Spark.Dsl.Transformer

  @codes %{
    unknown_reference:
      "An expression refers to a name that is not a prop, a state entry or a loop variable.",
    unknown_state: "An action refers to a state entry that the component does not declare.",
    unknown_event: "An `emit` refers to an event that the component does not declare.",
    duplicate_part: "Two elements declare the same part name.",
    unknown_focus_part: "`focus_part` names a part that the template does not declare.",
    duplicate_slot: "Two outlets declare the same slot name.",
    reserved_prop_name:
      "A prop uses a name that every framework output reserves (`class`, `style`, `children`, `ref`).",
    missing_documentation: "A documented entity has no `description` or `guide`.",
    unknown_story_value:
      "A story or a behavior's `set_props` sets a prop or slot that the component does not declare.",
    unknown_story_frame:
      "A story's `frame` is not one of the elements that Studio renders around a component (`\"ul\"`, `\"ol\"`, `\"menu\"`).",
    unknown_concept:
      "A template uses a concept, or a concept variant, intent or size, that the design does not define.",
    unknown_icon:
      "A story or a nested component sets an icon prop to a name that the design's `icons` section does not define.",
    unknown_message:
      "A `msg/2` reads a message that the component's `messages` section does not declare.",
    invalid_message:
      "A `message` is not valid MessageFormat 2, uses a form that Pyro does not compile, or repeats a key.",
    duplicate_message:
      "Two messages of a component have the same text, which would be one PO entry and one translation.",
    invalid_zoned:
      "A `zoned` directive is not on a `datetime-local` input, names a prop that does not exist or is not a string, or sets an unknown option.",
    invalid_family:
      "A `family` is not the root of a family, a `context?` prop has no `context` entry of its family, or a `context` entry reads state.",
    invalid_locales:
      "A library's `locales` or `default_locale` is not a CLDR locale, or the default is not in `locales`.",
    invalid_controller:
      "A component declares more than one `controller`, or its `props:` names a prop that the component does not declare.",
    invalid_route:
      "A component's `route` does not start with `/`, has a param that is not a snake_case name, or declares a prop of a param that is not a string.",
    invalid_form_field:
      "A `form_field` names an unknown key, a prop that does not exist, is required or has the wrong type, or the component reads no id.",
    invalid_field:
      "A `field` repeats, names a frame that is not a field frame, a part that is not one element outside a `:for`, a part that sets an attribute the field sets, or a component without a `label` string or an `errors` list of strings.",
    invalid_modal:
      "A `modal` names a part that is not a `<dialog>`, an `open:` that is not a boolean prop, or a `dismiss:` event without a `reason` that takes \"escape\" and \"outside\".",
    invalid_guard:
      "A `read_only` names a prop that is not a boolean, or the template has no checkbox, radio or select for it, one without a `:part`, or one that binds the event it guards; or a `picker` names a part that is not a `<button>` beside an `<input>`, or one that binds `click`.",
    invalid_reorder:
      "A `reorder` (or its `presence`) misses `items`, `handle` or `emit`, names a `move` in its `presence` (its items move by `emit`) or something that is not a part, a boolean prop, a prop of the right type or an event with the right detail in the controller's `emits:`, repeats a name, or runs in a controller that does not call it; or it is the keyword form of before.",
    invalid_roving:
      "A `roving` is the keyword form of before, repeats a name, names a part that does not exist, a `layout` that Pyro does not know, an option that its layout does not take, or an `activate`, `past_edge` or `expand` event that the component does not declare with the detail it sends.",
    invalid_active_descendant:
      "An `active_descendant` names a list, a `control`, `options` or a `filter` that is not a part, repeats a list, or a `choose` event that the component does not declare with `id: :string`.",
    invalid_popover:
      "A `popover` is `on` a part without the `popover` attribute, repeats a part, names an `open:` that is not a boolean prop, a `dismiss:` event that the component does not declare without a detail, or a `trigger:` that is not a part.",
    invalid_keep_focus:
      "A `keep_focus` names a list or a `fallback` that is not a part, or repeats a list.",
    invalid_describe:
      "A `describe` names a part that is not an element of the template, is by a part that more than one element has or that is always hidden, or sets an attribute that the part sets itself.",
    invalid_zoom_keys:
      "A `zoom_keys` names a prop that is not an enum, an event that the component does not declare with the prop's enum in its detail, or an item that is not a part, or repeats a prop.",
    invalid_scroll_range:
      "A `scroll_range` names an event that the component does not declare with `start` and `end`, or is `on` a part that is not in the template or does not set `data-start` and `data-px`.",
    invalid_announce:
      "An `announce` names a part that is not an element of the template, repeats a part, or names one that sets `role`, `aria-live` or `aria-atomic` itself.",
    invalid_disclosure:
      "A `disclosure` is `on` a part that is not a `<details>`, repeats a part, names an `open:` that is not a boolean prop, or a `toggle:` event that the component does not declare with `detail: [open: :boolean]`.",
    invalid_declaration:
      "A `list_value`, `navigation`, `lanes`, `range` or `measure` names a prop, a slot, a field, an event or a collection that the component does not declare, or repeats; or a `range`'s `presence` misses `move`, `moving`, `pick_up` or `put_down`, or names something that is not a boolean prop, a prop of the right type or an event with the right detail in the controller's `emits:`.",
    invalid_motion:
      "A `motion` misses `items` (or its `flash` misses `moved`), names something that is not a part or a prop of the right type, a `lift` that is not `:tilt`, `:raise` or `:none`, a duration, an easing or a color role that the design does not define, repeats a name or the items of another motion, or runs in a controller that does not call it.",
    slot_name_clash:
      "A slot has the name of a prop, so a framework component would have two props with one name.",
    invalid_helper:
      "A `helper` repeats a name or has the name of a function, has arguments or types that a helper cannot take, examples that do not fit (or any, when private), or a body that is not one expression of Expr or of another type than it declares.",
    invalid_function:
      "A component's `functions:` (or its app's, libraries' or template extensions') lists a module that is not an Expr function (`Pyro.Expr.Function`), or two functions in scope have one name (or one TypeScript name), or one has the name of a built-in.",
    css_unknown_part: "A `style` selector refers to a part that the template does not declare.",
    css_unknown_state:
      "A `style` selector refers to a state that the component does not declare.",
    css_unknown_variant:
      "A `style` selector refers to a variant value that the component does not declare.",
    css_unreflected_prop:
      "A `style` selector refers to a prop that does not reflect to an attribute.",
    css_unknown_slot:
      "A `::slotted` selector refers to a slot that the template does not declare.",
    css_forbidden_selector:
      "A `style` selector uses a type, class or ID selector into the template.",
    css_forbidden_at_rule: "A `style` uses an at-rule that the emitters own.",
    css_important: "A `style` declaration uses `!important`.",
    css_unknown_token: "A design accessor refers to a token that the design does not define.",
    css_unknown_function: "A dashed function is not a design accessor or a design function.",
    css_function_arguments: "A design function gets the wrong number or type of arguments.",
    css_undeclared_private:
      "A `style` reads a private `--_` property that the component does not declare.",
    css_public_write: "A `style` writes a public custom property directly.",
    css_unknown_custom_property:
      "A `--default()` call names a custom property that the component does not declare.",
    css_unused_custom_property: "A declared custom property is never read with `--default()`.",
    css_custom_property_value: "A custom property has no fallback and no value in every theme.",
    css_concept_property: "A `style` sets a CSS property that a concept on the same part owns.",
    css_unknown_property: "A `style` sets a CSS property that Pyro does not know.",
    css_propagation:
      "A `style` sets an inherited property on a part with a slot or nested component.",
    css_syntax: "The `~CSS` content has a syntax error.",
    design_contrast: "A text and fill pair does not meet the WCAG 2.2 AA contrast ratio.",
    design_separation: "Two ladder steps that appear together are too close in lightness.",
    design_unknown_role: "A design entity refers to a role that the design does not define.",
    design_unknown_step:
      "A design entity refers to a ladder step that the design does not define.",
    design_default_theme: "The design does not have exactly one default theme.",
    design_invalid: "The design file cannot be read, or does not have the expected shape.",
    design_invalid_color: "A color value cannot be converted to OKLCH.",
    design_theme_property: "A theme sets a component custom property that is not themeable.",
    template_syntax: "The `~PYRO` template has a syntax error.",
    template_type:
      "An expression of the template has the wrong type, reads a name that is not a prop, or uses a form outside Expr.",
    template_target:
      "A directive of a template extension is in a template emitted for a target that the extension does not lower.",
    template_root:
      "The template does not have exactly one root element, or the root has a `:part`.",
    missing_template: "A component has no `template`.",
    prop_type: "A prop has a type that Pyro does not know, or a default that does not fit it.",
    invalid_event:
      "A `native` event is on a component whose root is not one native element, or an `on:` names a part that the template does not declare.",
    unused_slot: "A declared slot is not rendered by the template.",
    unused_fragment: "A fragment is not rendered by the template.",
    invalid_fragment:
      "A fragment's arg has a type that Pyro does not know, or the name of a prop, a slot, a state or `id`.",
    invalid_expectation:
      "An expectation names a part, attribute or component that does not exist, or has an unknown check.",
    library_unknown_component: "A library lists a module that is not a Pyro component.",
    library_duplicate_tag: "Two components in a library have the same tag name.",
    loop_id:
      "A nested component inside a `:for` has an `id` that does not read the loop variable, so every item renders the same `id`.",
    invalid_collection:
      "A `collection` is keyed by a field that is not a string, id or integer of its shape, a `:for` over it is not keyed by its key, or one that is not `whole` renders in more than one `:for`, inside another `:for`, as something other than an element without an `id`, in a parent without a `:part` or with other children, or is read outside its `:for`."
  }

  @doc "Every error code of Pyro with a short description."
  def codes, do: @codes

  @doc """
  Builds a `Spark.Error.DslError` with a rendered message.

  `:code` must be in the registry: Pyro's own codes, or the module in
  `:registry`. A library on top of Pyro, such as pyro_maniac, defines its
  codes in a module with `codes/0` (see `Pyro.Dsl.Error.Registry`) and
  passes it as `registry:`.
  """
  def build(opts) do
    code = Keyword.fetch!(opts, :code)
    registry = Keyword.get(opts, :registry, __MODULE__)

    unless Map.has_key?(registry.codes(), code) do
      raise ArgumentError, "unknown DSL error code #{inspect(code)} in #{inspect(registry)}"
    end

    # The key is required. The value is `nil` only when the module compiles
    # without `debug_info`, because Spark then records no annotations.
    location = Keyword.fetch!(opts, :location)

    %Spark.Error.DslError{
      module: opts[:module],
      path: opts[:path] || [],
      location: location,
      message: render(opts)
    }
    |> Map.put(:stacktrace, nil)
    |> Map.put(:code, code)
  end

  @doc """
  The code of a DSL error that `build/1` made, or `nil` for one that Spark
  raised itself.

  `Spark.Error.DslError` has no field for it, so `build/1` adds a `:code`
  key to the struct; Spark keeps it when it sets the module and reraises.
  """
  def code(%{__struct__: Spark.Error.DslError} = error), do: Map.get(error, :code)

  @doc """
  Builds and raises the error.

  When the `PYRO_DIAGNOSTICS_FILE` environment variable is set, it also
  appends the error data as one JSON line to that file. `mix pyro.gen
  --diagnostics json` reads it, because compile diagnostics carry only text.
  """
  def raise!(opts) do
    error = build(opts)
    record(opts, error)
    raise error
  end

  defp record(opts, error) do
    case System.get_env("PYRO_DIAGNOSTICS_FILE") do
      nil ->
        :ok

      file ->
        data =
          opts
          |> to_map()
          |> Map.put(:message, Exception.message(error))
          |> Map.put(:severity, "error")

        File.write(file, [Jason.encode!(data), "\n"], [:append])
    end
  end

  @doc """
  Renders the full message with the source snippet, as the terminal shows it.
  Tests compare against this form.
  """
  def format(opts) do
    message = Exception.message(build(opts))
    message <> (snippet(Keyword.get(opts, :location)) || "")
  end

  @doc """
  Returns the data of an error for JSON diagnostics.
  """
  def to_map(opts) do
    location = Keyword.get(opts, :location)

    %{
      code: opts[:code],
      module: opts[:module] && inspect(opts[:module]),
      path: Enum.map(opts[:path] || [], &to_string/1),
      file: location && anno_file(location),
      line: location && anno_line(location),
      column: location && anno_column(location),
      end_line: location && elem(anno_end(location), 0),
      end_column: location && elem(anno_end(location), 1),
      why: opts[:why],
      fix: opts[:fix],
      suggestions: Enum.map(opts[:suggestions] || [], &format_name/1)
    }
  end

  @doc """
  Renders the body of the message: the reason, suggestions and fix.
  Spark adds the module and path header, and Elixir adds the source snippet.
  """
  def render(opts) do
    why = Keyword.fetch!(opts, :why)
    suggestions = Keyword.get(opts, :suggestions, [])
    fix = Keyword.get(opts, :fix)

    [
      why,
      if(suggestions != [],
        do:
          "\n\n  Did you mean:\n" <> Enum.map_join(suggestions, "\n", &"    * #{format_name(&1)}")
      ),
      if(fix, do: "\n\n  Fix: #{fix}")
    ]
    |> Enum.reject(&is_nil/1)
    |> IO.iodata_to_binary()
  end

  defp format_name(name) when is_atom(name), do: inspect(name)
  defp format_name(name), do: to_string(name)

  @doc """
  Returns up to three names from `candidates` that are similar to `name`.

  Names need a Jaro similarity of at least 0.75. Ties sort by name.
  """
  def did_you_mean(name, candidates, opts \\ []) do
    threshold = Keyword.get(opts, :threshold, 0.75)
    max = Keyword.get(opts, :max, 3)
    target = to_string(name)

    candidates
    |> Enum.uniq()
    |> Enum.reject(&(&1 == name))
    |> Enum.map(&{&1, String.jaro_distance(target, to_string(&1))})
    |> Enum.filter(fn {_, score} -> score >= threshold end)
    |> Enum.sort_by(fn {candidate, score} -> {-score, to_string(candidate)} end)
    |> Enum.take(max)
    |> Enum.map(&elem(&1, 0))
  end

  # Locations -----------------------------------------------------------------
  #
  # Every DSL error carries the most specific annotation available. Spark
  # emits a diagnostic at that position before it raises, so editors and
  # language servers show the error on the right line. Use these helpers,
  # in this order of preference:
  #
  #   1. `source_location/4` for a position inside embedded source, such as `~CSS`
  #   2. `property_location/2` for one property of an entity
  #   3. `entity_location/1` for a whole entity
  #   4. `option_location/3` for a section option
  #   5. `section_location/2` for a whole section
  #   6. `use_location/1` for an option of `use`
  #
  # `component_location/2` reads the same annotations from a compiled
  # component, for checks that run after compilation, such as emitters.
  # The `Pyro.Credo.DslErrorLocation` check enforces these rules.

  @doc """
  The annotation of one property of an entity.

  Spark records property annotations for options set in the body of an
  entity. For other properties this falls back to the entity annotation.
  """
  def property_location(entity, property) when is_atom(property) do
    Entity.property_anno(entity, property) || entity_location(entity)
  end

  @doc "The annotation of an entity, from the line where it is declared to its `end`."
  def entity_location(entity), do: Entity.anno(entity)

  @doc """
  The annotation of a section option. Falls back to the section.

  `dsl` is the DSL state in a transformer, or a compiled module.
  """
  def option_location(dsl, path, option) do
    Extension.get_opt_anno(dsl, path, option) || section_location(dsl, path)
  end

  @doc "The annotation of a section. Falls back to the `use` line of the module."
  def section_location(dsl, path) do
    Extension.get_section_anno(dsl, path) || use_location(dsl)
  end

  @doc """
  The annotation of the `use` line of a Pyro module. Errors about `use`
  options, such as `design:`, point here.
  """
  def use_location(dsl) do
    case dsl do
      module when is_atom(module) -> Extension.get_persisted(module, :pyro_use_location)
      dsl -> Transformer.get_persisted(dsl, :pyro_use_location)
    end
  end

  @doc """
  The annotation of a compiled component option, such as `:guide`. Falls back
  to the `component` section.
  """
  def component_location(module, option) when is_atom(module) do
    option_location(module, [:component], option)
  end

  @doc """
  The annotation of a position in embedded source, such as a node of a
  `~CSS` sigil. `end_location` is `{line, column}` when known.
  """
  def source_location(file, line, column \\ nil, end_location \\ nil)

  def source_location(file, line, column, end_location)
      when is_binary(file) and is_integer(line) do
    position = if is_integer(column), do: {line, column}, else: line
    anno = :erl_anno.set_file(String.to_charlist(file), :erl_anno.new(position))

    case end_location do
      {l, c} when is_integer(l) and is_integer(c) -> :erl_anno.set_end_location({l, c}, anno)
      _ -> anno
    end
  end

  def source_location(_file, _line, _column, _end_location), do: nil

  @doc "Returns the message of a raised DSL error with its source snippet."
  # The pattern is open: an error from `build/1` has the extra `:code` key.
  def with_snippet(%{__struct__: Spark.Error.DslError} = error) do
    Exception.message(error) <> (snippet(error.location) || "")
  end

  defp snippet(nil), do: nil

  defp snippet(location) do
    file = anno_file(location)
    line = anno_line(location)

    with true <- is_binary(file) and is_integer(line),
         {:ok, source} <- File.read(file),
         text when is_binary(text) <- source |> String.split("\n") |> Enum.at(line - 1) do
      trimmed = String.trim_leading(text)
      indent = String.length(text) - String.length(trimmed)
      content = String.trim_trailing(trimmed)
      number = Integer.to_string(line)
      pad = String.duplicate(" ", String.length(number))

      [
        "\n#{pad} │\n",
        "#{number} │ #{text |> String.trim_trailing()}\n",
        "#{pad} │ #{String.duplicate(" ", indent)}#{String.duplicate("~", String.length(content))}\n",
        "#{pad} │\n",
        "#{pad} └─ #{Path.relative_to_cwd(file)}:#{line}: (file)"
      ]
      |> IO.iodata_to_binary()
    else
      _ -> nil
    end
  end

  @doc false
  def anno_end(anno) do
    case :erl_anno.end_location(anno) do
      {line, column} -> {line, column}
      line when is_integer(line) -> {line, nil}
      _ -> {nil, nil}
    end
  end

  @doc false
  def anno_file(anno) do
    case :erl_anno.file(anno) do
      :undefined -> nil
      file -> to_string(file)
    end
  end

  @doc false
  def anno_line(anno) do
    case :erl_anno.location(anno) do
      {line, _} -> line
      line -> line
    end
  end

  @doc false
  def anno_column(anno) do
    case :erl_anno.location(anno) do
      {_, column} -> column
      _ -> nil
    end
  end
end

defmodule Pyro.Dsl.Error.Registry do
  @moduledoc """
  The error codes of a library that raises DSL errors with `Pyro.Dsl.Error`.

      defmodule MyLib.Dsl.Errors do
        use Pyro.Dsl.Error.Registry,
          codes: %{
            unknown_view: "A view refers to an action that the resource does not define."
          }
      end

      Pyro.Dsl.Error.raise!(
        registry: MyLib.Dsl.Errors,
        code: :unknown_view,
        location: Pyro.Dsl.Error.entity_location(view),
        ...
      )

  Test the codes with `Pyro.Test.DslError.uncovered_codes/2`, so every code
  has a test.
  """

  @doc "Every code with a short description."
  @callback codes() :: %{atom() => String.t()}

  defmacro __using__(codes: codes) do
    quote do
      @behaviour Pyro.Dsl.Error.Registry
      @impl true
      def codes, do: unquote(codes)
    end
  end
end
