defmodule Pyro.Component.Style do
  @moduledoc """
  Lowers the `style` CST of a component to the CSS IR.

  The stylesheet has a fixed shape. Every selector is checked against the
  component IR, and every design accessor against the design. Concept rules
  come first, then the authored rules in source order.

  A selector targets `:host`, a part (`[part~="name"]`) or `::slotted(...)`.
  `:host(...)` takes reflected attributes, variants, `:state(name)` and
  other pseudo-classes (`:host(:hover)`). Parts can follow `:host(...)` and
  each other with a space, `>`, `+` or `~`, as in
  `[part~="card"]:hover [part~="menu"]`. Only the last part can have a
  pseudo-element.

  ## Rich text

  A part with Pyro's concept `rich_text` (`:concept={rich_text()}`) holds
  HTML that the component does not render, such as a comment's Markdown.
  Its paragraphs, lists, links, code, quotes and headings get rules from
  the design's tokens (`rich_text_css/2`), before the component's own.
  The style may reach them by tag after the part:
  `[part~="body"] a:hover`, `[part~="body"] :where(ul, ol) > li`. The tags
  are #{Enum.map_join(~w(p ul ol li a strong em code pre blockquote h1 h2 h3 h4 h5 h6 hr del img table thead tbody tr th td), ", ", &"`#{&1}`")}.
  """

  alias Pyro.CSS.CST
  alias Pyro.CSS.Functions
  alias Pyro.CSS.IR, as: CSSIR
  alias Pyro.CSS.IR.{Decl, Rule, Selector}
  alias Pyro.CSS.Selector, as: Sel
  alias Pyro.CSS.Token
  alias Pyro.Design.Concepts
  alias Pyro.Dsl.Error
  alias Pyro.Formatter.CSS.Order
  alias Pyro.IR.Design
  alias Pyro.IR.Names

  @conditions ~w(media container supports starting-style)

  @scales %{
    "space" => :space,
    "radius" => :radius,
    "font-size" => :font_size,
    "font-weight" => :font_weight,
    "line-height" => :line_height,
    "duration" => :duration,
    "easing" => :easing,
    "size" => :size,
    "width" => :width,
    "border-width" => :border_width,
    "inset" => :inset,
    "shadow" => :shadow,
    "z" => :z
  }

  @inherited ~w(color font font-family font-size font-style font-weight font-variant font-stretch
                line-height letter-spacing word-spacing text-align text-indent text-transform
                white-space visibility cursor direction quotes list-style list-style-type
                text-shadow hyphens tab-size)

  @doc false
  def scale_accessors, do: @scales

  # The elements of rich text, which the style may select by tag.
  @rich_tags ~w(p ul ol li a strong em code pre blockquote h1 h2 h3 h4 h5 h6 hr del img table
                thead tbody tr th td)

  @rich_blocks ":where(p, ul, ol, pre, blockquote, h1, h2, h3, h4, h5, h6, hr, table)"

  # The rules of the concept `rich_text`, from the design's tokens. `PART`
  # is the part. Zero specificity (`:where`), so the component's own rules
  # win. A token that the design lacks is its fallback (`@rich_fallbacks`).
  @rich_text """
  [part~="PART"] {
    & #{@rich_blocks} {
      margin-block: 0;
    }

    & #{@rich_blocks} + #{@rich_blocks} {
      margin-block-start: --space(2);
    }

    & :where(ul, ol) {
      padding-inline-start: --space(5);
    }

    & :where(li + li) {
      margin-block-start: --space(1);
    }

    & :where(a) {
      color: --color(primary, contrast);
      text-decoration: underline;
      text-underline-offset: 0.15em;
    }

    & :where(a:hover) {
      text-decoration-thickness: 2px;
    }

    & :where(code) {
      padding-inline: --space(1);
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
      font-family: ui-monospace, monospace;
      font-size: 0.9em;
    }

    & :where(pre) {
      padding: --space(2) --space(3);
      overflow-x: auto;
      border-radius: --radius(control);
      background-color: --color(neutral, subtle);
    }

    & :where(pre code) {
      padding: 0;
      background-color: transparent;
    }

    & :where(blockquote) {
      padding-inline-start: --space(3);
      border-inline-start: solid --border-width(strong) --color(neutral, muted);
      color: --color(neutral, contrast_muted);
    }

    & :where(h1, h2, h3, h4, h5, h6) {
      font-size: --font-size(heading_xs);
      font-weight: --font-weight(strong);
      line-height: 1.25;
    }
  }
  """

  @rich_fallbacks %{
    "--space(1)" => "0.25rem",
    "--space(2)" => "0.5rem",
    "--space(3)" => "0.75rem",
    "--space(5)" => "1.25rem",
    "--radius(small)" => "0.1875rem",
    "--radius(control)" => "0.375rem",
    "--border-width(strong)" => "2px",
    "--font-size(heading_xs)" => "1em",
    "--font-weight(strong)" => "600",
    "--color(primary, contrast)" => "LinkText",
    "--color(neutral, subtle)" => "transparent",
    "--color(neutral, muted)" => "currentColor",
    "--color(neutral, contrast_muted)" => "inherit"
  }

  @doc """
  The `~CSS` of the concept `rich_text` on `part` (see "Rich text"), with
  the tokens of `design` (a `Pyro.IR.Design`); a token that the design
  lacks is a plain value.
  """
  def rich_text_css(part, %Design{} = design) do
    @rich_fallbacks
    |> Enum.reject(fn {call, _} -> token?(call, design) end)
    |> Enum.reduce(@rich_text, fn {call, fallback}, css -> String.replace(css, call, fallback) end)
    |> String.replace("PART", Names.kebab(part))
  end

  defp token?(call, design) do
    [name, args] = Regex.run(~r/^--([a-z-]+)\((.*)\)$/, call, capture: :all_but_first)

    args =
      args |> String.split(",") |> Enum.map(&(&1 |> String.trim() |> String.replace("_", "-")))

    case {name, args} do
      {"color", [role, step]} ->
        role in Enum.map(design.roles, &Names.kebab(&1.name)) and
          step in Enum.map(design.steps, &Names.kebab(&1.name))

      {scale, [key]} ->
        design.scales
        |> Map.get(Map.fetch!(@scales, scale), [])
        |> Enum.any?(&(elem(&1, 0) == key))
    end
  end

  @doc "Builds the CSS IR of a component."
  def build(style, component, concepts, design, ctx) do
    {rich_concepts, concepts} = Enum.split_with(concepts, &(&1.name == :rich_text))

    concept_rules =
      Enum.flat_map(concepts, fn concept ->
        Concepts.rules(
          design,
          Design.concept(design, concept.name),
          concept.part,
          Map.new(
            [:variant, :intent, :size],
            &{&1, concept_axis(component, Map.fetch!(concept, &1))}
          )
        )
      end)

    state = %{
      component: component,
      design: design,
      ctx: ctx,
      file: component.file,
      private: MapSet.new(),
      derived: %{},
      defaults: %{},
      keyframes: []
    }

    {authored, state} =
      case style do
        nil ->
          {[], state}

        %CST.Stylesheet{} = sheet ->
          state = %{state | keyframes: keyframes!(sheet.children, state)}
          sheet = CST.strip_trivia(sheet)
          # The concepts declare private properties too, such as `--_control-block-size`.
          concept_private =
            for %Rule{declarations: decls} <- concept_rules,
                %Decl{property: "--_" <> _ = name} <- decls,
                into: MapSet.new(),
                do: name

          state = %{state | private: collect_private(sheet.children, concept_private)}
          {rules, state} = walk(sheet.children, nil, [], state)
          {rules, state}

        other ->
          raise_error(
            state,
            :css_syntax,
            nil,
            "`style` must be a `~CSS` stylesheet, but it is #{inspect(other)}."
          )
      end

    {rich_rules, state} = rich_text!(rich_concepts, state)

    check_concept_properties!(authored, component, design, state)
    check_propagation!(authored, component, state)

    custom_properties = check_custom_properties!(component, design, state)
    {flow_rules, state} = flow_rules(component, state)

    %CSSIR{
      rules: flow_rules ++ concept_rules ++ rich_rules ++ authored,
      derived:
        state.derived
        |> Enum.sort()
        |> Enum.map(fn {name, value} -> %{name: name, value: value} end),
      custom_properties: custom_properties,
      keyframes: state.keyframes
    }
  end

  # The `@keyframes` rules at the top level, as their source text. A name
  # starts with the name of the component, such as `spinner-turn`, or with
  # the name of a library fragment module that the template renders (its
  # style joins the component's), such as `modal-in` for
  # `Pyro.Components.Modal`.
  defp keyframes!(children, state) do
    prefix = Names.kebab(state.component.name) <> "-"
    prefixes = [prefix | library_prefixes(state.component)]

    for %CST.AtRule{name: name} = at <- children, String.downcase(name) == "keyframes" do
      ident = at.prelude |> CST.value_to_string() |> String.trim()

      unless Enum.any?(prefixes, &String.starts_with?(ident, &1)) do
        raise_error(
          state,
          :css_forbidden_at_rule,
          at,
          "`@keyframes #{ident}` does not start with the name of the component.",
          "name it `#{prefix}#{ident}`, so it does not clash with the keyframes of other components. " <>
            "The keyframes of a library fragment start with the name of its module, such as `modal-`."
        )
      end

      CST.to_string(at)
    end
  end

  # A library fragment is inlined as `<module>__<fragment>`.
  # Library fragment modules come back with group 1; their keyframes then
  # start with the module's name too.
  defp library_prefixes(_component), do: []

  # The rules of the concept `rich_text` on each of its parts.
  defp rich_text!(concepts, state) do
    Enum.flat_map_reduce(concepts, state, fn %{part: part}, state ->
      source = rich_text_css(part, state.design)
      {:ok, sheet} = Pyro.CSS.parse_stylesheet_or_value(source, [])
      walk(CST.strip_trivia(sheet).children, nil, [], state)
    end)
  end

  # `provide` declares a named custom property on the host for nested
  # components to read. `isolate :typography` resets inherited text styles
  # on the host to the component's own tokens.
  defp flow_rules(_component, state), do: {[], state}

  # How the concept option picks its value: nil, `{:literal, name}` or `{:attr, attribute}`.
  defp concept_axis(_component, nil), do: nil
  defp concept_axis(_component, {:literal, name}), do: {:literal, name}
  defp concept_axis(component, {:prop, prop}), do: {:attr, attr_of(component, prop)}

  defp attr_of(component, prop_name) do
    case Enum.find(component.props, &(&1.name == prop_name)) do
      %{attribute: attr} when is_binary(attr) -> attr
      _ -> "data-" <> Names.kebab(prop_name)
    end
  end

  # Collects every private `--_` property that the stylesheet declares.
  defp collect_private(children, acc) do
    Enum.reduce(children, acc, fn
      %CST.Declaration{name: "--_" <> _ = name}, acc -> MapSet.put(acc, name)
      %CST.QualifiedRule{block: %CST.Block{children: c}}, acc -> collect_private(c, acc)
      %CST.AtRule{block: %CST.Block{children: c}}, acc -> collect_private(c, acc)
      _, acc -> acc
    end)
  end

  # Walking --------------------------------------------------------------------

  defp walk(children, parent, conditions, state) do
    {rules, decls, state} =
      Enum.reduce(children, {[], [], state}, &walk_node(&1, &2, parent, conditions))

    own =
      if parent && decls != [] do
        [%Rule{selectors: parent, declarations: decls, conditions: conditions}]
      else
        []
      end

    flattened =
      Enum.flat_map(rules, fn
        {:rules, r} -> r
        {:hoist, _} -> []
      end)

    hoisted =
      Enum.flat_map(rules, fn
        {:hoist, h} -> h
        _ -> []
      end)

    {own ++ hoisted ++ flattened, state}
  end

  defp walk_node(%CST.Declaration{} = decl, {rules, decls, state}, parent, conditions)
       when parent != nil do
    {new_decls, hoisted, state} = declaration(decl, state)

    hoisted_rules =
      Enum.map(hoisted, fn {query, d} ->
        %Rule{
          selectors: parent,
          declarations: [d],
          conditions: conditions ++ [{"media", query}],
          expand_only: true
        }
      end)

    {rules ++ [{:hoist, hoisted_rules}], decls ++ new_decls, state}
  end

  defp walk_node(%CST.Declaration{} = decl, {_rules, _decls, state}, _parent, _conditions) do
    raise_error(
      state,
      :css_forbidden_selector,
      decl,
      "the declaration `#{decl.name}` is outside a rule."
    )
  end

  defp walk_node(%CST.QualifiedRule{} = rule, {rules, decls, state}, parent, conditions) do
    selectors = selectors!(rule, parent, state)
    {nested, state} = walk(rule.block.children, selectors, conditions, state)
    {rules ++ [{:rules, nested}], decls, state}
  end

  defp walk_node(%CST.AtRule{name: name} = at, {rules, decls, state}, parent, conditions) do
    name = String.downcase(name)

    cond do
      # Collected by `keyframes!/2`.
      name == "keyframes" and is_nil(parent) and conditions == [] ->
        {rules, decls, state}

      name in @conditions and at.block != nil ->
        walk_condition(at, name, {rules, decls, state}, parent, conditions)

      true ->
        raise_error(
          state,
          :css_forbidden_at_rule,
          at,
          "`style` uses `@#{name}`, which the emitters own or Pyro does not allow.",
          "use only #{Enum.map_join(@conditions, ", ", &"`@#{&1}`")} inside rules, and `@keyframes` at the top level."
        )
    end
  end

  defp walk_node(_node, acc, _parent, _conditions), do: acc

  defp walk_condition(at, name, {rules, decls, state}, parent, conditions) do
    prelude = CST.value_to_string(at.prelude)
    {nested, state} = walk(at.block.children, parent, conditions ++ [{name, prelude}], state)
    {rules ++ [{:rules, nested}], decls, state}
  end

  # Selectors ---------------------------------------------------------------------

  defp selectors!(%CST.QualifiedRule{prelude: prelude} = rule, parent, state) do
    case Sel.parse(prelude) do
      {:ok, list} ->
        list
        |> Enum.flat_map(fn complex -> complex(complex, parent, rule, state) end)
        |> tap(&Enum.each(&1, fn s -> children_only!(s, rule, state) end))

      {:error, error} ->
        raise_error(state, :css_syntax, rule, error.message)
    end
  end

  # `*` is a child of the root, so it only follows `:host >`.
  defp children_only!(%Selector{child: true}, _rule, _state), do: :ok

  defp children_only!(%Selector{} = s, rule, state) do
    if s.part == :* or Enum.any?(s.ancestors, &match?({:*, _, _}, &1)),
      do: forbidden!(rule, state)
  end

  defp complex(%Sel.Complex{parts: parts}, parent, rule, state) do
    case {parent, parts} do
      # `&:hover`, `&::before`
      {parent, [%Sel.Compound{selectors: [{:nesting} | rest]}]} when parent != nil ->
        pseudos = Enum.map(rest, &pseudo!(&1, rule, state))
        Enum.map(parent, fn p -> %{p | pseudos: p.pseudos ++ pseudos} end)

      # `& [part~="x"]`, `&:hover > [part~="x"]`
      {parent, [%Sel.Compound{selectors: [{:nesting} | rest]} | tail]} when parent != nil ->
        pseudos = Enum.map(rest, &pseudo!(&1, rule, state))

        Enum.map(parent, fn p ->
          chain!(%{p | pseudos: p.pseudos ++ pseudos}, tail, rule, state)
        end)

      # `[part~="x"]` inside a rule: a descendant of the parent
      {parent, [%Sel.Compound{} | _]} when parent != nil ->
        Enum.map(parent, &chain!(&1, [:descendant | parts], rule, state))

      {nil, [%Sel.Compound{} = first | rest]} ->
        [chain!(compound!(first, rule, state), rest, rule, state)]

      _ ->
        forbidden!(rule, state)
    end
  end

  # Joins the selector `left` to the combinators and compounds that follow it.
  defp chain!(left, [], _rule, _state), do: left

  # `[part~="body"] a:hover`: the elements of rich text, by tag.
  defp chain!(
         %Selector{part: part, descendant: nil} = left,
         [comb, next | _] = parts,
         rule,
         state
       )
       when is_atom(part) and part not in [nil, :*] and is_atom(comb) do
    if rich_text?(part, state) and tag_compound?(next),
      do: rich_descendant!(left, parts, rule, state),
      else: chain_parts!(left, parts, rule, state)
  end

  defp chain!(left, parts, rule, state), do: chain_parts!(left, parts, rule, state)

  defp rich_descendant!(left, [comb | rest], rule, state) do
    unless Enum.all?(rest, &(is_atom(&1) or rich_compound?(&1))) and
             not Enum.any?(left.pseudos, &String.starts_with?(&1, "::")),
           do: rich_error!(rule, state)

    text = Sel.to_string(%Sel.Complex{parts: rest})
    %{left | descendant: if(comb == :child, do: "> " <> text, else: text)}
  end

  defp rich_text?(part, state) do
    case Enum.find(state.component.parts, &(&1.name == part)) do
      %{concepts: concepts} -> :rich_text in concepts
      nil -> false
    end
  end

  # A compound of rich text: a tag, or `:is(...)`/`:where(...)` of tags,
  # with pseudo-classes and pseudo-elements.
  defp rich_compound?(%Sel.Compound{selectors: selectors}) do
    Enum.all?(selectors, &rich_simple?/1) and
      Enum.any?(selectors, fn
        {:type, _} -> true
        {:pseudo_class, name, args} when name in ~w(is where) and is_list(args) -> true
        _ -> false
      end)
  end

  defp rich_compound?(_), do: false

  # A compound that selects by tag, rich or not.
  defp tag_compound?(%Sel.Compound{selectors: selectors} = compound),
    do: Enum.any?(selectors, &match?({:type, _}, &1)) or rich_compound?(compound)

  defp tag_compound?(_), do: false

  defp rich_simple?({:type, tag}), do: tag in @rich_tags

  defp rich_simple?({:pseudo_class, name, args}) when name in ~w(is where not has),
    do: is_list(args) and Enum.all?(args, &rich_complex?/1)

  defp rich_simple?({:pseudo_class, name, _}), do: name not in ~w(host host-context state parent)
  defp rich_simple?({:pseudo_element, name, _}), do: name != "slotted"
  defp rich_simple?(_), do: false

  defp rich_complex?(%Sel.Complex{parts: parts}),
    do: Enum.all?(parts, &(is_atom(&1) or rich_compound?(&1) or rich_pseudo_only?(&1)))

  defp rich_complex?(_), do: false

  # `:where(li + li)`, `:not(:first-child)`: a pseudo-class alone.
  defp rich_pseudo_only?(%Sel.Compound{selectors: selectors}),
    do:
      selectors != [] and Enum.all?(selectors, &match?({:pseudo_class, _, _}, &1)) and
        Enum.all?(selectors, &rich_simple?/1)

  defp rich_error!(rule, state) do
    raise_error(
      state,
      :css_forbidden_selector,
      rule,
      "the selector `#{CST.selector_to_string(rule.prelude)}` reaches into rich text with more than tags.",
      "inside a part with `:concept={rich_text()}`, select by the tags #{Enum.join(@rich_tags, ", ")}, with pseudo-classes, `:is()` and `:where()`."
    )
  end

  defp chain_parts!(left, [comb, %Sel.Compound{} = compound | rest], rule, state)
       when is_atom(comb) do
    right = compound!(compound, rule, state)
    if right.host != nil, do: forbidden!(rule, state)

    left
    |> join!(comb, right, rule, state)
    |> chain!(rest, rule, state)
  end

  defp chain_parts!(_left, _parts, rule, state), do: forbidden!(rule, state)

  # `:host(...) [part~="x"]` and `:host ::slotted(...)`. Pseudo-classes of
  # the host, as in `:host:hover [part~="x"]`, become host conditions.
  defp join!(%Selector{part: nil, slotted: nil} = host, :descendant, right, rule, state) do
    {classes, elements} = Enum.split_with(host.pseudos, &(not String.starts_with?(&1, "::")))
    if elements != [], do: forbidden!(rule, state)
    %{right | host: host.host ++ Enum.map(classes, &{:pseudo, &1}), parent: host.parent}
  end

  # `:host > *`: the children of the root, such as the avatars of a stack.
  # `@scope` keeps the rule off the inside of a nested component.
  defp join!(
         %Selector{part: nil, slotted: nil} = host,
         :child,
         %Selector{part: :*} = right,
         rule,
         state
       )
       when right.ancestors == [] do
    {classes, elements} = Enum.split_with(host.pseudos, &(not String.starts_with?(&1, "::")))
    if elements != [], do: forbidden!(rule, state)
    %{right | host: host.host ++ Enum.map(classes, &{:pseudo, &1}), child: true}
  end

  # `* + *` and `* ~ *` after `:host > *`: siblings among the children.
  defp join!(
         %Selector{part: left_part} = left,
         comb,
         %Selector{part: right_part} = right,
         rule,
         state
       )
       when :* in [left_part, right_part] do
    if left_part != :* or right_part != :* or comb not in [:next_sibling, :subsequent_sibling] or
         Enum.any?(left.pseudos, &String.starts_with?(&1, "::")),
       do: forbidden!(rule, state)

    %{
      right
      | host: left.host,
        child: left.child,
        ancestors: left.ancestors ++ [{:*, left.pseudos, comb}] ++ right.ancestors
    }
  end

  # `[part~="a"] [part~="b"]`, `[part~="a"] > [part~="b"]` and
  # `[part~="a"] + [part~="b"]` and `[part~="a"] ~ [part~="b"]`, between parts of
  # the component.
  defp join!(%Selector{part: part, slotted: nil} = left, comb, right, rule, state)
       when part != nil and comb in [:descendant, :child, :next_sibling, :subsequent_sibling] do
    if right.part == nil or right.slotted != nil or
         Enum.any?(left.pseudos, &String.starts_with?(&1, "::")),
       do: forbidden!(rule, state)

    %{
      right
      | host: left.host,
        ancestors: left.ancestors ++ [{part, left.pseudos, comb}] ++ right.ancestors
    }
  end

  defp join!(_left, _comb, _right, rule, state), do: forbidden!(rule, state)

  defp compound!(%Sel.Compound{selectors: selectors}, rule, state) do
    selectors
    |> Enum.reduce(%Selector{}, &compound_simple!(&1, &2, rule, state))
    |> tap(fn s ->
      if s.host == nil and s.part == nil and s.slotted == nil, do: forbidden!(rule, state)
    end)
  end

  defp compound_simple!({:pseudo_class, "host", nil}, acc, _rule, _state),
    do: %{acc | host: acc.host || []}

  defp compound_simple!(
         {:pseudo_class, "host", [%Sel.Complex{parts: [%Sel.Compound{selectors: conds}]}]},
         acc,
         rule,
         state
       ),
       do: %{acc | host: (acc.host || []) ++ Enum.map(conds, &host_condition!(&1, rule, state))}

  # `:parent([data-orientation="vertical"]) [part~="x"]` in a family member:
  # the family root's reflected attributes. The root's class comes from its
  # IR when the CSS is printed, after every component compiled, since the
  # root reads its members while it compiles.
  defp compound_simple!(
         {:pseudo_class, "parent", [%Sel.Complex{parts: [%Sel.Compound{selectors: conds}]}]},
         acc,
         rule,
         state
       ) do
    root = state.component.member_of

    unless root,
      do:
        raise_error(
          state,
          :css_forbidden_selector,
          rule,
          "`:parent(...)` selects by the family root's attributes, but the component has no `member_of`.",
          nil,
          []
        )

    conditions =
      Enum.map(conds, fn
        {:attribute, "data-" <> _ = name, op, value, _} when op in [nil, "="] ->
          {:attr, name, value}

        _ ->
          forbidden!(rule, state)
      end)

    %{acc | host: acc.host || [], parent: {root, conditions}}
  end

  defp compound_simple!({:attribute, "part", "~=", name, _}, acc, rule, state),
    do: %{acc | part: part!(name, rule, state)}

  defp compound_simple!({:universal}, %Selector{part: nil, host: nil} = acc, _rule, _state),
    do: %{acc | part: :*}

  # `:host > [data-width="code"]`: the children of the root with a `data-*`
  # attribute, such as the content role of a form grid's values.
  defp compound_simple!({:attribute, "data-" <> _ = name, op, value, _}, acc, _rule, _state)
       when op in [nil, "="] and acc.host == nil and acc.part in [nil, :*] do
    attr = if value, do: ~s([#{name}="#{value}"]), else: "[#{name}]"
    %{acc | part: :*, pseudos: acc.pseudos ++ [attr]}
  end

  defp compound_simple!({:pseudo_element, "slotted", args}, acc, rule, state) do
    slotted!(args, rule, state)
    %{acc | slotted: Sel.to_string(args)}
  end

  defp compound_simple!({kind, _, _} = p, acc, rule, state)
       when kind in [:pseudo_class, :pseudo_element] and (acc.part != nil or acc.host != nil),
       do: %{acc | pseudos: acc.pseudos ++ [pseudo!(p, rule, state)]}

  defp compound_simple!(_simple, _acc, rule, state), do: forbidden!(rule, state)

  defp pseudo!({:pseudo_class, "state", args}, rule, state) do
    name = state_name!(args, rule, state)
    ":state(#{name})"
  end

  defp pseudo!({kind, _, _} = simple, _rule, _state)
       when kind in [:pseudo_class, :pseudo_element],
       do: Sel.to_string(%Sel.Compound{selectors: [simple]})

  defp pseudo!(_, rule, state), do: forbidden!(rule, state)

  defp host_condition!({:attribute, name, op, value, _}, rule, state) when op in [nil, "="] do
    component = state.component
    prop = Enum.find(component.props, &(&1.attribute == name))

    cond do
      prop && value != nil && match?({:enum, _}, prop.type) ->
        {:enum, values} = prop.type
        # Both targets write the value as it is: `top_bar`, not `top-bar`.
        allowed = Enum.map(values, &to_string/1)

        if value not in allowed do
          raise_error(
            state,
            :css_unknown_variant,
            rule,
            "the selector uses #{name}=\"#{value}\", but prop #{inspect(prop.name)} has no such value.",
            nil,
            Error.did_you_mean(value, allowed)
          )
        end

        {:attr, name, value}

      prop ->
        {:attr, name, value}

      true ->
        attrs = component.props |> Enum.filter(& &1.reflect) |> Enum.map(& &1.attribute)
        unreflected = Enum.find(component.props, &("data-" <> Names.kebab(&1.name) == name))

        raise_error(
          state,
          :css_unreflected_prop,
          rule,
          if(unreflected,
            do:
              "the selector uses the attribute `#{name}`, but prop #{inspect(unreflected.name)} does not reflect.",
            else:
              "the selector uses the attribute `#{name}`, which is not a reflected prop. Reflected props are `data-*` attributes, such as `:host([data-size=\"sm\"])`."
          ),
          unreflected && "add `reflect?: true` to prop #{inspect(unreflected.name)}.",
          Error.did_you_mean(name, attrs)
        )
    end
  end

  defp host_condition!({:pseudo_class, "state", args}, rule, state),
    do: {:state, state_name!(args, rule, state)}

  defp host_condition!(
         {:pseudo_class, "not",
          [%Sel.Complex{parts: [%Sel.Compound{selectors: [{:attribute, name, nil, nil, _}]}]}]},
         rule,
         state
       ) do
    {:attr, ^name, nil} = host_condition!({:attribute, name, nil, nil, nil}, rule, state)
    {:not_attr, name}
  end

  # `:host(:hover)`, `:host(:focus-within)`
  defp host_condition!({:pseudo_class, _, _} = simple, rule, state),
    do: {:pseudo, pseudo!(simple, rule, state)}

  defp host_condition!(_, rule, state), do: forbidden!(rule, state)

  defp state_name!(args, rule, state) do
    name =
      case args do
        [%Token{type: :ident, value: v}] -> v
        _ -> raise_error(state, :css_unknown_state, rule, "`:state()` needs one state name.")
      end

    known = []

    unless name in known do
      raise_error(
        state,
        :css_unknown_state,
        rule,
        "the selector uses the state `#{name}`, which the component does not declare.",
        "component state comes back with group 3; style a reflected prop (`:host([data-busy])`) instead.",
        Error.did_you_mean(name, known)
      )
    end

    name
  end

  defp part!(name, rule, state) do
    known = Enum.map(state.component.parts, &Names.kebab(&1.name))

    unless name in known do
      raise_error(
        state,
        :css_unknown_part,
        rule,
        "the selector uses the part `#{name}`, which the template does not declare.",
        "add `part :#{String.replace(name, "-", "_")}` to an element of the template.",
        Error.did_you_mean(name, known)
      )
    end

    state.component.parts |> Enum.find(&(Names.kebab(&1.name) == name)) |> Map.fetch!(:name)
  end

  defp slotted!(_args, rule, state) do
    raise_error(
      state,
      :css_unknown_slot,
      rule,
      "`::slotted` styles slot content through a shadow root, and components have none. Style the part that holds the slot.",
      nil
    )
  end

  defp forbidden!(rule, state) do
    raise_error(
      state,
      :css_forbidden_selector,
      rule,
      "the selector `#{CST.selector_to_string(rule.prelude)}` is outside the expected structure.",
      "target only `:host`, `:host(...)`, `[part~=\"name\"]` and nested `&` pseudo-classes. " <>
        "Parts can follow `:host(...)` and each other with a space, `>`, `+` or `~`, and `:host > *` (then `* + *`, `* ~ *`) selects the children of the root. Give every element that needs styles a `part`."
    )
  end

  # Declarations -----------------------------------------------------------------------

  defp declaration(%CST.Declaration{} = decl, state) do
    name = String.downcase(decl.name)

    if decl.important? do
      raise_error(
        state,
        :css_important,
        decl,
        "the declaration `#{name}` uses `!important`.",
        "remove `!important`. Cascade layers order Pyro styles."
      )
    end

    cond do
      String.starts_with?(name, "--_") ->
        :ok

      String.starts_with?(name, "--") ->
        raise_error(
          state,
          :css_public_write,
          decl,
          "the declaration writes the public custom property `#{name}`.",
          "write a private copy, such as `--_#{String.trim_leading(name, "--")}`, and read public values with `--default()`."
        )

      not Order.known?(name) ->
        raise_error(
          state,
          :css_unknown_property,
          decl,
          "the property `#{name}` is not in the Pyro property list.",
          "check the spelling, or add the property to `Pyro.Formatter.CSS.Order`."
        )

      true ->
        :ok
    end

    {value, native, hoisted, state} = lower_value(decl.value, decl, state)
    location = loc(state, decl)

    hoisted_decls =
      Enum.map(hoisted, fn {query, v} ->
        {query, %Decl{property: name, value: v, native: native, location: location}}
      end)

    {[%Decl{property: name, value: value, native: native, location: location}], hoisted_decls,
     state}
  end

  # Values ---------------------------------------------------------------------------

  defp lower_value(values, decl, state) do
    {pieces, native, hoisted, state} =
      Enum.reduce(values, {[], [], [], state}, fn v, {acc, nat, hoisted, state} ->
        {text, native, h, state} = lower(v, decl, state)
        {[acc, text], [nat, native], hoisted ++ h, state}
      end)

    {squash(pieces), squash(native), hoisted, state}
  end

  defp squash(iodata), do: iodata |> IO.iodata_to_binary() |> String.trim()

  defp lower(%Token{type: :whitespace}, _decl, state), do: {" ", " ", [], state}
  defp lower(%Token{raw: raw}, _decl, state), do: {raw, raw, [], state}

  defp lower(%CST.SimpleBlock{kind: kind, children: children}, decl, state) do
    {inner, native, hoisted, state} = lower_value(children, decl, state)
    close = %{"(" => ")", "[" => "]", "{" => "}"}[kind]
    {[kind, inner, close], [kind, native, close], hoisted, state}
  end

  defp lower(%CST.Function{name: "--" <> fname} = f, decl, state) do
    args = split_args(f.children)
    call(String.downcase(fname), args, f, decl, state)
  end

  defp lower(%CST.Function{name: "var"} = f, decl, state) do
    case split_args(f.children) do
      [[%Token{type: :ident, value: "--_" <> _ = name} | _] | _] ->
        unless MapSet.member?(state.private, name) do
          raise_error(
            state,
            :css_undeclared_private,
            decl,
            "`var(#{name})` reads a private property that the component does not declare.",
            "declare `#{name}` on the same element or an ancestor inside this component."
          )
        end

        {inner, native, hoisted, state} = lower_value(f.children, decl, state)
        {["var(", inner, ")"], ["var(", native, ")"], hoisted, state}

      _ ->
        raise_error(
          state,
          :css_unknown_function,
          decl,
          "`var()` reads a property that is not a private `--_` property.",
          "use a design accessor, such as `--color(neutral, surface)`, or `--default()` for a custom property."
        )
    end
  end

  defp lower(%CST.Function{} = f, decl, state) do
    {inner, native, hoisted, state} = lower_value(f.children, decl, state)
    {[f.name, "(", inner, ")"], [f.name, "(", native, ")"], hoisted, state}
  end

  defp lower(_other, _decl, state), do: {"", "", [], state}

  defp split_args(children) do
    children
    |> Enum.reject(&match?(%Token{type: :whitespace}, &1))
    |> Enum.chunk_by(&match?(%Token{type: :comma}, &1))
    |> Enum.reject(&match?([%Token{type: :comma} | _], &1))
  end

  defp prefix(state), do: state.design.prefix

  defp call("color", args, _f, decl, state) do
    {role, step, alpha} =
      case args do
        [[role], [step]] ->
          {ident(role), ident(step), nil}

        [[role], [step], [%Token{type: :percentage, value: a}]] ->
          {ident(role), ident(step), a}

        _ ->
          raise_error(
            state,
            :css_function_arguments,
            decl,
            "`--color()` takes a role, a step and an optional alpha percentage."
          )
      end

    roles = Enum.map(state.design.roles, &Names.kebab(&1.name))
    steps = Enum.map(state.design.steps, &Names.kebab(&1.name))

    unless role in roles do
      raise_error(
        state,
        :css_unknown_token,
        decl,
        "`--color()` uses the unknown role `#{role}`.",
        nil,
        Error.did_you_mean(role, roles)
      )
    end

    unless step in steps do
      raise_error(
        state,
        :css_unknown_token,
        decl,
        "`--color()` uses the unknown step `#{step}`.",
        nil,
        Error.did_you_mean(step, steps)
      )
    end

    base = "--#{prefix(state)}-color-#{role}-#{step}"
    # The call with the canonical names, which the `@function` types accept.
    native = "--color(#{role}, #{step}#{if alpha, do: ", #{Pyro.Design.Value.num(alpha)}%"})"

    case alpha do
      nil ->
        {"var(#{base})", native, [], state}

      a ->
        alpha_name = "#{base}-#{Pyro.Design.Value.num(a)}"
        definition = "oklab(from var(#{base}) l a b / #{Pyro.Design.Value.num(a / 100)})"

        {"var(#{alpha_name})", native, [],
         %{state | derived: Map.put(state.derived, alpha_name, definition)}}
    end
  end

  defp call("mix", args, _f, decl, state) do
    case args do
      [a, b, [%Token{type: :percentage, value: pct}]] ->
        {la, _, _, state} = lower_value(a, decl, state)
        {lb, _, _, state} = lower_value(b, decl, state)
        name = "--#{prefix(state)}-mix-#{slug(la)}-#{slug(lb)}-#{Pyro.Design.Value.num(pct)}"
        definition = "color-mix(in oklab, #{la}, #{lb} #{Pyro.Design.Value.num(pct)}%)"

        # A derived property, in both modes: the tokens define it.
        {"var(#{name})", "var(#{name})", [],
         %{state | derived: Map.put(state.derived, name, definition)}}

      _ ->
        raise_error(
          state,
          :css_function_arguments,
          decl,
          "`--mix()` takes two colors and a percentage."
        )
    end
  end

  defp call("default", args, f, decl, state) do
    {name, fallback} =
      case args do
        [[%Token{type: :ident, value: n}]] ->
          {n, nil}

        [[%Token{type: :ident, value: n}] | rest] ->
          {n, rest |> Enum.intersperse([%Token{type: :comma, raw: ","}]) |> List.flatten()}

        _ ->
          raise_error(
            state,
            :css_function_arguments,
            decl,
            "`--default()` takes a custom property name and an optional fallback."
          )
      end

    known_custom_property!(name, decl, state)
    cp = Enum.find(state.component.custom_properties, &(Names.kebab(&1.name) == name))

    {fallback_css, fallback_native, hoisted, state} =
      if fallback, do: lower_value(fallback, decl, state), else: {nil, nil, [], state}

    value =
      if fallback_css, do: "var(#{cp.css_name}, #{fallback_css})", else: "var(#{cp.css_name})"

    native =
      if fallback_native,
        do: "var(#{cp.css_name}, #{fallback_native})",
        else: "var(#{cp.css_name})"

    _ = f

    defaults = Map.update(state.defaults, cp.name, [fallback_css], &(&1 ++ [fallback_css]))
    {value, native, hoisted, %{state | defaults: defaults}}
  end

  # `--motion(flash, --color(info, accent))`: a public motion token of the
  # design (`Pyro.IR.Design.motion_tokens/0`), which a theme may set, with
  # the component's own value as the fallback.
  defp call("motion", args, _f, decl, state) do
    names = Enum.map(Design.motion_tokens(), &Names.kebab(elem(&1, 0)))

    {name, fallback} =
      case args do
        [[%Token{type: :ident, value: n}] | rest] when rest != [] ->
          {String.replace(n, "_", "-"),
           rest |> Enum.intersperse([%Token{type: :comma, raw: ","}]) |> List.flatten()}

        _ ->
          raise_error(
            state,
            :css_function_arguments,
            decl,
            "`--motion()` takes a motion token and the component's own value, such as `--motion(slide-duration, --duration(base))`."
          )
      end

    unless name in names do
      raise_error(
        state,
        :css_unknown_token,
        decl,
        "`--motion(#{name})` is not a motion token.",
        nil,
        Error.did_you_mean(name, names)
      )
    end

    {css, native, hoisted, state} = lower_value(fallback, decl, state)
    var = "--#{prefix(state)}-motion-#{name}"
    {"var(#{var}, #{css})", "var(#{var}, #{native})", hoisted, state}
  end

  defp call(name, args, _f, decl, state) when is_map_key(@scales, name) do
    kind = Map.fetch!(@scales, name)

    key =
      case args do
        [[%Token{type: :ident, value: v}]] ->
          String.replace(v, "_", "-")

        [[%Token{type: :number, value: n}]] ->
          Pyro.Design.Value.num(n) |> String.replace(".", "-")

        _ ->
          raise_error(
            state,
            :css_function_arguments,
            decl,
            "`--#{name}()` takes one scale name or step."
          )
      end

    names = state.design.scales |> Map.get(kind, []) |> Enum.map(&elem(&1, 0))

    unless key in names do
      raise_error(
        state,
        :css_unknown_token,
        decl,
        "`--#{name}(#{key})` refers to a step that the #{kind} scale does not define.",
        nil,
        Error.did_you_mean(key, names)
      )
    end

    # A token lookup needs no `@function`: both modes read the custom property.
    value = "var(--#{prefix(state)}-#{name}-#{key})"
    {value, value, [], state}
  end

  defp call(name, args, _f, decl, state) do
    case Design.function(state.design, String.to_atom(String.replace(name, "-", "_"))) do
      nil ->
        raise_error(
          state,
          :css_unknown_function,
          decl,
          "`--#{name}()` is not a design accessor or a design function.",
          nil,
          Error.did_you_mean(
            name,
            Map.keys(@scales) ++
              ~w(color mix default motion) ++
              Enum.map(state.design.functions, &Names.kebab(&1.name))
          )
        )

      function ->
        {lowered, state} =
          Enum.map_reduce(args, state, fn arg, state ->
            {text, native, _, state} = lower_value(arg, decl, state)
            {{text, native}, state}
          end)

        lowered_args = Enum.map(lowered, &elem(&1, 0))

        native_call =
          "--#{Names.kebab(function.name)}(#{Enum.map_join(lowered, ", ", &IO.iodata_to_binary(elem(&1, 1)))})"

        case Functions.expand(function, lowered_args) do
          {:ok, value, media} -> {value, native_call, media, state}
          {:error, why} -> raise_error(state, :css_function_arguments, decl, why)
        end
    end
  end

  # The name of a `--default()` call is a declared custom property, in kebab-case.
  defp known_custom_property!(name, decl, state) do
    known = Enum.map(state.component.custom_properties, &Names.kebab(&1.name))
    kebab = String.replace(name, "_", "-")

    cond do
      name in known ->
        :ok

      kebab in known ->
        raise_error(
          state,
          :css_unknown_custom_property,
          decl,
          "`--default(#{name})` names a custom property in snake_case.",
          "use kebab-case: `--default(#{kebab})`."
        )

      true ->
        raise_error(
          state,
          :css_unknown_custom_property,
          decl,
          "`--default(#{name})` names a custom property that the component does not declare.",
          "declare `custom_property :#{String.replace(name, "-", "_")}, :length` in the `component` section.",
          Error.did_you_mean(name, known)
        )
    end
  end

  defp ident(%Token{type: :ident, value: v}), do: String.replace(v, "_", "-")
  defp ident(_), do: ""

  defp slug(text) do
    case Regex.run(~r/^var\(--[a-z0-9]+-color-([a-z0-9-]+)\)$/, text) do
      [_, name] -> name
      _ -> text |> :erlang.phash2() |> Integer.to_string(36)
    end
  end

  # Checks after lowering ----------------------------------------------------------

  defp check_concept_properties!(rules, component, design, state) do
    root_concepts = for %{part: nil, name: name} <- component.concepts, do: name

    # A pseudo-element, such as `::placeholder`, is not the part itself.
    for rule <- rules,
        %Selector{part: part, pseudos: pseudos} <- rule.selectors,
        part != :*,
        not Enum.any?(pseudos, &String.starts_with?(&1, "::")),
        concept_name <-
          if(part,
            do: component.parts |> Enum.find(&(&1.name == part)) |> Map.get(:concepts, []),
            else: root_concepts
          ),
        concept_name != :rich_text,
        owned =
          Concepts.owned_properties(Design.concept(design, concept_name)),
        decl <- rule.declarations,
        conflict = Enum.find(owned, &overlaps?(decl.property, &1)) do
      raise_error(
        state,
        :css_concept_property,
        decl.location,
        "`style` sets `#{decl.property}` on #{if part, do: "part #{inspect(part)}", else: "the root"}, but concept #{inspect(concept_name)} owns `#{conflict}`.",
        "change the look through the concept options or in the design."
      )
    end
  end

  defp overlaps?(property, owned) do
    property == owned or
      (String.starts_with?(owned, property <> "-") and
         not (property == "border" and owned == "border-radius")) or
      String.starts_with?(property, owned <> "-")
  end

  defp check_propagation!(rules, component, state) do
    for rule <- rules,
        %Selector{part: part} when part not in [nil, :*] <- rule.selectors,
        info = Enum.find(component.parts, &(&1.name == part)),
        info.contains_slot or info.contains_component,
        decl <- rule.declarations,
        decl.property in @inherited,
        String.to_atom(String.replace(decl.property, "-", "_")) not in component.propagate do
      what = if info.contains_slot, do: "a slot", else: "a nested component"

      raise_error(
        state,
        :css_propagation,
        decl.location,
        "`style` sets the inherited property `#{decl.property}` on part #{inspect(part)}, which contains #{what}.",
        "add `propagate: [:#{String.replace(decl.property, "-", "_")}]` to let the value flow into it, " <>
          "or move the declaration to a part that holds no slot or nested component."
      )
    end
  end

  defp check_custom_properties!(component, design, state) do
    for cp <- component.custom_properties do
      calls = Map.get(state.defaults, cp.name, [])

      if calls == [] do
        raise_error(
          state,
          :css_unused_custom_property,
          {:entity, cp.location, [:component, :custom_property, cp.name]},
          "custom property #{inspect(cp.name)} is never read with `--default()`.",
          "read it in `style`, for example `--_#{Names.kebab(cp.name)}: --default(#{Names.kebab(cp.name)}, ...)`."
        )
      end

      themed? =
        Enum.all?(design.themes, fn theme ->
          Enum.any?(
            theme.component_properties,
            &(&1.component == component.module and &1.name == cp.name)
          )
        end)

      if Enum.any?(calls, &is_nil/1) and not themed? do
        raise_error(
          state,
          :css_custom_property_value,
          {:entity, cp.location, [:component, :custom_property, cp.name]},
          "custom property #{inspect(cp.name)} has a `--default()` call with no fallback, and not every theme sets it.",
          "add a fallback, such as `--default(#{Names.kebab(cp.name)}, --size(control))`."
        )
      end

      %{cp | fallback: calls |> Enum.reject(&is_nil/1) |> List.first()}
    end
  end

  # Errors ------------------------------------------------------------------------------

  # The exact position of a CST node inside the `~CSS` sigil, with an end
  # position when the node fits on one line, so editors underline it.
  defp loc(state, %{line: line, column: column} = node)
       when is_integer(line) and is_binary(state.file) do
    text = node_text(node)

    end_location =
      if is_integer(column) and text != "" and not String.contains?(text, "\n"),
        do: {line, column + String.length(text)}

    Error.source_location(state.file, line, column, end_location)
  end

  defp loc(_state, _), do: nil

  # The stylesheet has no trivia here, so rebuild the declaration as the
  # formatter writes it.
  defp node_text(%CST.Declaration{} = d), do: d.raw <> ": " <> CST.value_to_string(d.value)

  defp node_text(%CST.QualifiedRule{prelude: prelude}), do: CST.selector_to_string(prelude)

  defp node_text(%CST.AtRule{name: name, prelude: prelude}),
    do: String.trim("@#{name} " <> CST.value_to_string(prelude))

  defp node_text(_), do: ""

  # `node_or_location` is a CST node, an annotation, or `{:entity, anno, path}`
  # for an error about an entity outside `style`, such as a custom property.
  defp raise_error(state, code, node_or_location, why, fix \\ nil, suggestions \\ []) do
    {location, path} =
      case node_or_location do
        %{line: _} = node -> {loc(state, node), [:component, :style]}
        {:entity, anno, path} -> {anno, path}
        other -> {other, [:component, :style]}
      end

    Error.raise!(
      code: code,
      module: state.ctx.module,
      path: path,
      location: location || Error.option_location(state.ctx.dsl, [:component], :style),
      why: why,
      fix: fix,
      suggestions: suggestions
    )
  end
end
