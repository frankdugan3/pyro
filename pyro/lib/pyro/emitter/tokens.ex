defmodule Pyro.Emitter.Tokens do
  @moduledoc """
  Emits the document-level design tokens.

    * `css/tokens.css` - the layer order, `@property` registrations, the
      `<prefix>.tokens` layer on `:root`, and the `<prefix>.theme` layer with
      one block for each theme and mode value. A design with a `layer`
      (`"layer": "vendor"`) puts every Pyro layer inside it:
      `vendor.pyro.tokens`, `vendor.pyro.components`, ...
    * `design/tokens.dtcg.json` - a DTCG export with one token set for each theme.
    * `design/guidelines.md` - the description and guide of every role,
      theme, intent and concept, and the contrast report: the ratio of every
      pair that `Pyro.Design.Verify` checks. Pyro Studio serves it to agents.

  Two themes that differ only in the ladder column share one declaration
  with `light-dark()`, and selecting them sets `color-scheme`. Color tokens
  are not registered with `@property`, because a registered color computes
  `light-dark()` where it is declared, which breaks nested theme regions.

  Derived values, such as colors with alpha and `--mix()` results, are
  declared in every block that changes colors. A custom property computes
  where it is declared, so a value declared only on `:root` would keep the
  default theme's colors in other regions. Unused derived values are not
  emitted.
  """

  @behaviour Pyro.Emitter

  alias Pyro.CSS.{Functions, Printer}
  alias Pyro.Design.Color, as: C
  alias Pyro.Design.Value
  alias Pyro.Design.Verify
  alias Pyro.IR.Design, as: D
  alias Pyro.IR.Names

  @impl true
  def emit(%Pyro.IR.Library{} = lib, _opts) do
    [
      {"css/tokens.css", css(lib)},
      {"design/tokens.dtcg.json", Jason.encode_to_iodata!(dtcg(lib.design), pretty: true)},
      {"design/guidelines.md", guidelines(lib.design)}
    ]
  end

  @doc "Builds `tokens.css`."
  def css(%Pyro.IR.Library{design: design} = lib) do
    # The motion tokens that the design sets read color tokens: they are
    # declared where the colors are, as the derived values are.
    derived = derived(lib) ++ motion_decls(design)
    {base_themes, scoped_themes} = split_themes(design)
    default = D.default_theme(design)

    root_colors = color_decls(design, base_themes, nil)

    root = [
      "color-scheme: #{if D.system_default?(design), do: "light dark", else: scheme(default.ladder)};",
      root_colors,
      scale_decls(design, design.scales),
      motion_comment(design),
      derived
    ]

    theme_blocks =
      Enum.map(base_themes, fn theme ->
        ~s([#{design.theme_attribute}="#{theme.name}"] {\n  color-scheme: #{scheme(theme.ladder)};\n}\n)
      end) ++
        [~s([#{design.theme_attribute}="system"] {\n  color-scheme: light dark;\n}\n)] ++
        Enum.map(scoped_themes, &scoped_theme(design, &1, derived, lib))

    mode_blocks = Enum.flat_map(design.modes, &mode_blocks(design, &1, base_themes, derived))

    # The layers: `pyro.tokens`, or inside the design's `layer`.
    l = D.layer_root(design)

    [
      Printer.layer_order(l),
      "\n\n",
      properties(design),
      "@layer #{l}.tokens {\n",
      indent(":root {\n#{indent(lines(root))}\n}\n"),
      "\n",
      "}\n\n",
      "@layer #{l}.theme {\n",
      indent(Enum.join(theme_blocks ++ mode_blocks, "\n")),
      "}\n",
      native_functions(lib)
    ]
    |> IO.iodata_to_binary()
  end

  defp lines(parts),
    do: parts |> List.flatten() |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join("\n")

  defp scheme(:light), do: "light"
  defp scheme(:dark), do: "dark"

  # Themes with no remaps and no component properties only select a ladder
  # column, so `light-dark()` covers them.
  defp split_themes(design) do
    Enum.split_with(design.themes, &(&1.remaps == %{} and &1.component_properties == []))
  end

  defp color_decls(design, themes, mode, only_steps \\ nil) do
    light = Enum.find(themes, &(&1.ladder == :light))
    dark = Enum.find(themes, &(&1.ladder == :dark))
    default = D.default_theme(design)

    for role <- design.roles,
        step <- design.steps,
        only_steps == nil or step.name in only_steps,
        line <- [mode == nil && comment(step_comment(role, step)), :decl],
        line do
      name = "--#{design.prefix}-color-#{Names.kebab(role.name)}-#{Names.kebab(step.name)}"
      get = fn theme -> theme && D.color(design, theme.name, role.name, step.name, mode) end

      value =
        case {get.(light), get.(dark)} do
          {%{} = l, %{} = d} -> "light-dark(#{C.to_css(l)}, #{C.to_css(d)})"
          _ -> C.to_css(get.(default) || D.color(design, default.name, role.name, step.name))
        end

      if line == :decl, do: "#{name}: #{value};", else: line
    end
  end

  defp step_comment(role, step) do
    if step.description,
      do: "#{Names.kebab(role.name)} #{Names.kebab(step.name)}: #{step.description}"
  end

  # A CSS comment, or nil for no text.
  defp comment(nil), do: nil
  defp comment(text), do: "/* " <> String.replace(text, "*/", "* /") <> " */"

  defp scale_decls(design, scales) do
    for {kind, values} <- Enum.sort(scales),
        {name, value} <- values,
        line <- scale_lines(design, kind, name, values),
        line do
      if line == :decl,
        do:
          "--#{design.prefix}-#{Names.kebab(kind)}-#{name}: #{Value.to_css(value, design.prefix)};",
        else: line
    end
  end

  # The comment of the scale before its first entry, the comment of the entry, and the declaration.
  defp scale_lines(design, kind, name, values) do
    first? = match?([{^name, _} | _], values)
    scale_doc = first? && get_in(design.scale_docs, [kind, :description])
    entry_doc = get_in(design.entry_docs, [{kind, name}, :description])

    [scale_doc && comment("#{Names.kebab(kind)}: #{scale_doc}"), comment(entry_doc), :decl]
  end

  defp properties(design) do
    for {kind, values} <- Enum.sort(design.scales),
        {name, value} <- values,
        type = Value.type(value),
        syntax = Value.syntax(type),
        syntax != nil,
        Value.computationally_independent?(value),
        into: [] do
      "@property --#{design.prefix}-#{Names.kebab(kind)}-#{name} {\n  syntax: \"#{syntax}\";\n  inherits: true;\n  initial-value: #{Value.to_css(value)};\n}\n"
    end
    |> case do
      [] -> []
      list -> [list, "\n"]
    end
  end

  defp scoped_theme(design, theme, derived, lib) do
    p = design.prefix

    colors =
      for role <- design.roles, step <- design.steps do
        "--#{p}-color-#{Names.kebab(role.name)}-#{Names.kebab(step.name)}: #{C.to_css(D.color(design, theme.name, role.name, step.name))};"
      end

    props =
      for prop <- theme.component_properties,
          component = Enum.find(lib.components, &(&1.module == prop.component)) do
        "--#{p}-#{Names.kebab(component.name)}-#{Names.kebab(prop.name)}: #{Value.to_css(prop.value, p)};"
      end

    body = lines(["color-scheme: #{scheme(theme.ladder)};", colors, props, derived])

    ~s|@scope ([#{design.theme_attribute}="#{theme.name}"]) {\n  :scope {\n#{indent(indent(body))}\n  }\n}\n|
  end

  defp mode_blocks(design, mode, base_themes, derived) do
    p = design.prefix
    [_default | others] = mode.values

    Enum.flat_map(others, fn value ->
      factors =
        for {kind, per_value} <- mode.scale, f = Keyword.get(per_value, value), do: {kind, f}

      scaled =
        for {kind, f} <- factors, {name, v} <- Map.get(design.scales, kind, []) do
          "--#{p}-#{Names.kebab(kind)}-#{name}: #{Value.to_css(Value.scale(v, f), p)};"
        end

      colors =
        if Keyword.has_key?(mode.ladder, value),
          do:
            color_decls(
              design,
              base_themes,
              {mode.name, value},
              Keyword.keys(Keyword.fetch!(mode.ladder, value))
            ) ++ derived,
          else: []

      body = lines([scaled, colors])
      attr = ~s([#{mode.attribute}="#{Names.kebab(value)}"])

      blocks = [~s(#{attr} {\n#{indent(body)}\n}\n)]

      if mode.media do
        not_default = ~s|:root:not([#{mode.attribute}])|

        blocks ++
          [~s(@media #{mode.media} {\n  #{not_default} {\n#{indent(indent(body))}\n  }\n}\n)]
      else
        blocks
      end
    end)
  end

  @doc "Every derived value that some component uses, as declarations."
  def derived(%Pyro.IR.Library{components: components}) do
    components
    |> Enum.flat_map(&((&1.style && &1.style.derived) || []))
    |> Enum.uniq_by(& &1.name)
    |> Enum.sort_by(& &1.name)
    |> Enum.map(&"#{&1.name}: #{&1.value};")
  end

  # The public motion tokens that the design sets (`Pyro.IR.Design.motion_tokens/0`).
  defp motion_decls(design) do
    for {name, value} <- design.motion,
        do:
          "--#{design.prefix}-motion-#{Names.kebab(name)}: #{D.motion_value(design, name, value)};"
  end

  defp motion_comment(design) do
    names =
      Enum.map_join(
        D.motion_tokens(),
        ", ",
        &"--#{design.prefix}-motion-#{Names.kebab(elem(&1, 0))}"
      )

    comment(
      "motion: #{names}. Every component's motion reads them; unset, each component's own choice applies."
    )
  end

  defp native_functions(%Pyro.IR.Library{css_functions: :native, design: design}) do
    p = design.prefix

    roles = Enum.map_join(design.roles, " | ", &Names.kebab(&1.name))
    steps = Enum.map_join(design.steps, " | ", &Names.kebab(&1.name))

    branches =
      for role <- design.roles, step <- design.steps do
        r = Names.kebab(role.name)
        s = Names.kebab(step.name)
        "    style(--role: #{r}) and style(--step: #{s}): var(--#{p}-color-#{r}-#{s});"
      end

    color = """

    /* Native accessors and design functions (css_functions: :native). */
    @function --color(
      --role type(#{roles}),
      --step type(#{steps}),
      --alpha <percentage>: 100%
    ) returns <color> {
      --c: if(
    #{Enum.join(branches, "\n")}
        else: var(--#{p}-color-neutral-surface)
      );
      result: oklab(from var(--c) l a b / var(--alpha));
    }
    """

    [color | Enum.map(design.functions, &Functions.definition(&1, p))]
  end

  defp native_functions(_), do: []

  # Guidelines ----------------------------------------------------------------

  @doc "Builds `guidelines.md`: the design's guidance and its contrast report."
  def guidelines(%D{} = design) do
    sections = [
      {"Color roles", design.roles},
      {"Themes", design.themes},
      {"Intents", design.intents},
      {"Concepts", design.concepts}
    ]

    rows =
      design
      |> Verify.contrast_pairs()
      |> Enum.sort_by(&(&1.ratio / &1.needed))
      |> Enum.map_join("\n", &contrast_row/1)

    """
    # Design guidelines of #{design.source}

    #{Enum.map_join(sections, "\n", fn {title, items} -> guidance(title, items) end)}
    #{ladder_guidance(design)}
    #{scale_guidance(design)}
    #{size_guidance(design)}
    #{icon_guidance(design)}
    #{motion_guidance(design)}
    ## Contrast

    Every pair meets its minimum in every theme and mode; Pyro rejects a
    design that does not. The lowest margin is first.

    | Theme | Mode | Role | Text | Background | Ratio | Minimum |
    | --- | --- | --- | --- | --- | --- | --- |
    #{rows}
    """
  end

  defp guidance(_title, []), do: ""

  defp guidance(title, items) do
    "## #{title}\n\n" <>
      Enum.map_join(items, "\n", fn item ->
        "- `#{Names.kebab(item.name)}`: #{item.description || ""} #{item.guide || ""}"
        |> String.trim_trailing()
      end) <> "\n"
  end

  defp doc_line(name, %{} = doc) do
    "- `#{name}`: #{Map.get(doc, :description) || ""} #{Map.get(doc, :guide) || ""}"
    |> String.trim_trailing()
  end

  defp ladder_guidance(%D{steps: []}), do: ""

  defp ladder_guidance(design) do
    steps = Enum.map_join(design.steps, "\n", &doc_line(Names.kebab(&1.name), &1))

    groups =
      Enum.map(design.separations, &{"Separated", &1}) ++ Enum.map(design.tints, &{"Tinted", &1})

    groups =
      Enum.map_join(groups, "\n", fn {kind, g} ->
        doc_line("#{kind}: #{Enum.map_join(g.steps, ", ", &Names.kebab/1)}", g)
      end)

    "## Ladder steps\n\nEvery role has these steps.\n\n#{steps}\n" <>
      if(groups == "", do: "", else: "\n#{groups}\n")
  end

  defp scale_guidance(%D{scales: scales}) when scales == %{}, do: ""

  defp scale_guidance(design) do
    body =
      Enum.map_join(Enum.sort(design.scales), "\n", fn {kind, values} ->
        k = Names.kebab(kind)
        doc = Map.get(design.scale_docs, kind, %{})

        entries =
          Enum.map_join(values, "\n", fn {name, value} ->
            entry = Map.get(design.entry_docs, {kind, name}, %{})
            doc_line("--#{k}(#{name})", entry) <> " (`#{Value.to_css(value, design.prefix)}`)"
          end)

        "### #{k}\n\n" <>
          String.trim("#{Map.get(doc, :description) || ""} #{Map.get(doc, :guide) || ""}") <>
          "\n\n#{entries}\n"
      end)

    "## Scales\n\n" <> body
  end

  defp size_guidance(design) do
    rows =
      for concept <- design.concepts, size <- concept.sizes do
        doc_line("#{Names.kebab(concept.name)} #{Names.kebab(size.name)}", size)
      end

    if rows == [], do: "", else: "## Concept sizes\n\n" <> Enum.join(rows, "\n") <> "\n"
  end

  defp motion_guidance(design) do
    rows =
      Enum.map_join(D.motion_tokens(), "\n", fn {name, token} ->
        value =
          case Keyword.fetch(design.motion, name) do
            {:ok, v} -> "`#{D.motion_value(design, name, v)}`"
            :error -> "unset"
          end

        "- `--#{design.prefix}-motion-#{Names.kebab(name)}`: #{token.description} (#{value})"
      end)

    """
    ## Motion

    Every component's `motion` reads these public tokens, so a theme sets
    the motion of all the components at once: in the design's `motion` (a
    role, a duration or an easing of the design), or in any CSS, on the
    root or on a region. Unset, each component's own choice applies.

    #{rows}
    """
  end

  defp icon_guidance(%D{icons: icons}) when icons == %{}, do: ""

  defp icon_guidance(design) do
    "## Icons\n\nThe names that `icon` props take. An unknown name is a compile error.\n\n" <>
      Enum.map_join(Enum.sort(design.icons), "\n", fn {name, icon} -> doc_line(name, icon) end) <>
      "\n"
  end

  defp contrast_row(pair) do
    mode = if pair.mode, do: "#{elem(pair.mode, 0)}: #{elem(pair.mode, 1)}", else: ""

    "| #{pair.theme} | #{mode} | #{Names.kebab(pair.role)} | #{Names.kebab(pair.fg)} | " <>
      "#{Names.kebab(pair.bg)} | #{ratio(pair.ratio)}:1 | #{ratio(pair.needed)}:1 |"
  end

  defp ratio(value), do: :erlang.float_to_binary(value / 1, decimals: 2)

  # DTCG ----------------------------------------------------------------------

  @doc "Builds the DTCG export: one token set for each theme."
  def dtcg(%D{} = design) do
    sets =
      Map.new(design.themes, fn theme ->
        colors =
          Map.new(design.roles, fn role ->
            {Names.kebab(role.name),
             design.steps
             |> Map.new(fn step ->
               {l, c, h} = C.components(D.color(design, theme.name, role.name, step.name))

               {Names.kebab(step.name),
                described(
                  %{
                    "$type" => "color",
                    "$value" => %{"colorSpace" => "oklch", "components" => [l, c, h]}
                  },
                  step.description
                )}
             end)
             |> described(role.description)}
          end)

        scales =
          Map.new(design.scales, fn {kind, values} ->
            {Names.kebab(kind),
             values
             |> Map.new(fn {name, value} ->
               {name,
                described(
                  dtcg_value(value, design.prefix),
                  get_in(design.entry_docs, [{kind, name}, :description])
                )}
             end)
             |> described(get_in(design.scale_docs, [kind, :description]))}
          end)

        {Atom.to_string(theme.name),
         %{"color" => colors} |> Map.merge(scales) |> Map.merge(dtcg_motion(design))}
      end)

    %{
      "$description" => "Design tokens of #{design.source}, one set for each theme.",
      "sets" => sets
    }
  end

  # The motion tokens that the design sets, as aliases of its tokens.
  defp dtcg_motion(%D{motion: []}), do: %{}

  defp dtcg_motion(design) do
    tokens = D.motion_tokens()

    motion =
      Map.new(design.motion, fn {name, value} ->
        %{kind: kind, description: description} = Keyword.fetch!(tokens, name)

        token =
          case kind do
            :role -> %{"$type" => "color", "$value" => "{color.#{value}.accent}"}
            :duration -> %{"$type" => "duration", "$value" => "{duration.#{value}}"}
            :easing -> %{"$type" => "cubicBezier", "$value" => "{easing.#{value}}"}
          end

        {Names.kebab(name), described(token, description)}
      end)

    %{"motion" => motion}
  end

  defp described(token, nil), do: token
  defp described(token, text), do: Map.put(token, "$description", text)

  defp dtcg_value({n, unit}, _) when unit in [:ms, :s],
    do: %{"$type" => "duration", "$value" => %{"value" => n, "unit" => Atom.to_string(unit)}}

  defp dtcg_value({n, unit}, _) when is_number(n),
    do: %{"$type" => "dimension", "$value" => %{"value" => n, "unit" => Atom.to_string(unit)}}

  defp dtcg_value({:cubic_bezier, a, b, c, d}, _),
    do: %{"$type" => "cubicBezier", "$value" => [a, b, c, d]}

  defp dtcg_value(n, _) when is_number(n), do: %{"$type" => "number", "$value" => n}

  defp dtcg_value(other, prefix),
    do: %{"$type" => "string", "$value" => Value.to_css(other, prefix)}

  defp indent(text), do: Printer.indent(text)
end
