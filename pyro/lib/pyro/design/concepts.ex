defmodule Pyro.Design.Concepts do
  @moduledoc """
  Resolves concept colors and generates the CSS rules of a concept on a part.

  Intents set private color properties on the part, such as
  `--_control-contrast`. Variants and states read those properties. Sizes
  set private properties too, such as `--_control-block-size`, which the
  owned declarations read; a component can set one of them in its own
  rules, as an icon-only button sets `--_control-padding-inline: 0`. Each
  component gets its own copy of the rules, so its output stays
  self-contained.

  Each axis (variant, intent and size) is selected by a host attribute
  (`{:attr, name}`), fixed (`{:literal, name}`), or left at the default
  (`nil`).
  """

  alias Pyro.CSS.IR.{Decl, Rule, Selector}
  alias Pyro.Design.Color, as: C
  alias Pyro.Design.Value
  alias Pyro.Design.Verify
  alias Pyro.IR.Design, as: IR
  alias Pyro.IR.Names

  @owned %{
    radius: ["border-radius"],
    block_size: ["min-block-size"],
    padding_inline: ["padding-inline"],
    border_width: ["border-width", "border-style"],
    font_size: ["font-size"],
    gap: ["gap"],
    single_line: ["line-height", "white-space", "min-inline-size"],
    focus_ring: ["outline", "outline-offset"],
    colors: ["background-color", "color", "border-color"]
  }

  @states [
    :hover,
    :active,
    :pressed,
    :selected,
    :expanded,
    :focus_visible,
    :invalid,
    :read_only,
    :disabled,
    :busy
  ]

  @layout_properties %{
    display: "display",
    align_items: "align-items",
    justify_content: "justify-content",
    text_decoration: "text-decoration",
    cursor: "cursor",
    transition: "transition"
  }

  @doc "The states of a concept, in the order of their rules."
  def state_names, do: @states

  @doc "The CSS properties that a concept owns."
  def owned_properties(%IR.Concept{} = concept) do
    keys =
      Keyword.keys(concept.properties) ++
        Enum.flat_map(concept.sizes, &Keyword.keys(&1.properties)) ++
        if(concept.single_line, do: [:single_line], else: []) ++
        if(concept.focus_ring, do: [:focus_ring], else: []) ++
        if(concept.variants != [], do: [:colors], else: [])

    layout = Enum.map(Keyword.keys(concept.layout), &Map.fetch!(@layout_properties, &1))
    cursor = if Enum.any?(concept.states, & &1.cursor), do: ["cursor"], else: []

    (Enum.flat_map(keys, &Map.fetch!(@owned, &1)) ++ layout ++ cursor) |> Enum.uniq()
  end

  @doc """
  Merges the colors of a variant and one of its states. `role` is the role
  whose steps the state reads (an `invalid` field's `danger`), or nil for
  the intent's.
  """
  def look(%IR.Concept{} = concept, %IR.ConceptVariant{} = variant, state) do
    base = %{fill: variant.fill, text: variant.text, border: variant.border, role: nil}

    states =
      Enum.filter(concept.states, &(&1.name == state)) ++
        Enum.filter(variant.states, &(&1.name == state))

    Enum.reduce(states, base, fn s, acc ->
      acc
      |> put_if(:fill, s.fill)
      |> put_if(:text, s.text)
      |> put_if(:border, s.border)
      |> put_if(:role, s.role)
    end)
  end

  defp put_if(map, _key, nil), do: map
  defp put_if(map, key, value), do: Map.put(map, key, value)

  @doc """
  Resolves a color reference to `%Color.Oklch{}`.

  `:none` resolves to `base`. A `{step, alpha}` reference is composited over `base`.
  """
  def resolve(:none, _colors, _role, base), do: base
  def resolve(step, colors, role, _base) when is_atom(step), do: Map.fetch!(colors, {role, step})

  def resolve({step, alpha}, colors, role, base),
    do: C.over(Map.fetch!(colors, {role, step}), alpha / 100, base)

  def resolve({:mix, a, b, pct}, colors, role, _base),
    do: C.mix(Map.fetch!(colors, {role, a}), Map.fetch!(colors, {role, b}), pct)

  @doc "Returns every step that a concept reads."
  def steps(%IR.Concept{} = concept) do
    refs =
      for v <- concept.variants,
          look <- [v | v.states] ++ concept.states,
          ref <- [Map.get(look, :fill), Map.get(look, :text), Map.get(look, :border)],
          do: ref

    refs = if concept.focus_ring, do: [:accent | refs], else: refs
    refs = refs ++ concept.exposes

    refs
    |> Enum.flat_map(fn
      :none -> []
      nil -> []
      {:mix, a, b, _} -> [a, b]
      {step, _} -> [step]
      step -> [step]
    end)
    |> Enum.uniq()
  end

  @doc """
  Generates the rules of `concept` on `part`.

  `axes` has the `:variant`, `:intent` and `:size` selection: `nil`,
  `{:attr, host_attribute}` or `{:literal, name}`.
  """
  def rules(%IR{} = design, %IR.Concept{} = concept, part, axes) do
    c = Names.kebab(concept.name)
    steps = steps(concept)
    intent_vars = &intent_vars(design.prefix, c, steps, &1)
    default_intent = default_intent(design)

    base_intent =
      case axes[:intent] do
        {:literal, name} -> Enum.find(design.intents, &(&1.name == name)) || default_intent
        _ -> default_intent
      end

    # A concept whose variants name their roles (a status) takes the colors
    # of the variant's role: the default variant's, or a literal one.
    base_intent =
      case role_variant(concept, axes[:variant]) do
        nil -> base_intent
        variant -> %{name: variant.name, role: variant.role}
      end

    base_size =
      case axes[:size] do
        {:literal, name} -> Enum.find(concept.sizes, &(&1.name == name))
        _ -> List.first(concept.sizes)
      end

    base =
      %Rule{
        selectors: [%Selector{part: part, pseudos: []}],
        declarations:
          intent_vars.(base_intent.role) ++
            structure(design, concept) ++ size_decls(design, concept, base_size, c, true)
      }

    intents = intent_rules(design, default_intent, part, axes[:intent], intent_vars)

    [base | intents] ++
      size_rules(design, concept, part, axes[:size], c) ++
      variant_rules(
        concept,
        part,
        axes[:variant],
        c,
        {intent_vars, &intent_vars(design.prefix, c, &2, &1)}
      ) ++
      focus_rules(concept, part, c) ++ cursor_rules(concept, part)
  end

  # The cursor of each state that sets one, after the colors, so a later
  # state wins: busy (`progress`) over disabled (`not-allowed`).
  defp cursor_rules(concept, part) do
    for state <- Enum.sort_by(concept.states, &Enum.find_index(@states, fn s -> s == &1.name end)),
        state.cursor do
      %Rule{
        selectors: [%Selector{part: part, pseudos: [state_pseudo(state.name)]}],
        declarations: [decl("cursor", state.cursor)]
      }
    end
  end

  # The properties that some size of the concept sets, in a fixed order.
  defp size_kinds(concept) do
    kinds = concept.sizes |> Enum.flat_map(&Keyword.keys(&1.properties)) |> Enum.uniq()

    Enum.filter(
      [:radius, :block_size, :padding_inline, :border_width, :font_size, :gap],
      &(&1 in kinds)
    )
  end

  # The private properties of a size, and (`owned`) the declarations that read them.
  defp size_decls(_design, _concept, nil, _c, _owned), do: []

  defp size_decls(design, concept, size, c, owned) do
    Enum.flat_map(size_kinds(concept), fn kind ->
      private = "--_#{c}-#{Names.kebab(kind)}"

      # A size that does not set a property keeps the concept's own value.
      value =
        case Keyword.get(size.properties, kind) ||
               (owned && Keyword.get(concept.properties, kind)) do
          nil -> nil
          name -> scale_var(design, kind, name)
        end

      [value && decl(private, value)] ++
        if(owned, do: owned_decls(kind, "var(#{private})"), else: [])
    end)
    |> Enum.reject(&is_nil/1)
  end

  defp size_rules(design, concept, part, {:attr, attr}, c) do
    case concept.sizes do
      [_default | others] ->
        for size <- others do
          %Rule{
            selectors: [
              %Selector{host: [{:attr, attr, Names.kebab(size.name)}], part: part}
            ],
            declarations: size_decls(design, concept, size, c, false)
          }
        end

      [] ->
        []
    end
  end

  defp size_rules(_design, _concept, _part, _axis, _c), do: []

  defp scale_var(design, kind, name),
    do: "var(--#{design.prefix}-#{Names.kebab(Verify.scale_for(kind))}-#{Names.kebab(name)})"

  defp owned_decls(:radius, var), do: [decl("border-radius", var)]
  defp owned_decls(:block_size, var), do: [decl("min-block-size", var)]
  defp owned_decls(:padding_inline, var), do: [decl("padding-inline", var)]

  defp owned_decls(:border_width, var),
    do: [decl("border-width", var), decl("border-style", "solid")]

  defp owned_decls(:font_size, var), do: [decl("font-size", var)]
  defp owned_decls(:gap, var), do: [decl("gap", var)]

  defp default_intent(design) do
    Enum.find(design.intents, &(&1.name == :neutral)) || List.first(design.intents) ||
      %{name: :neutral, role: :neutral}
  end

  defp intent_vars(prefix, c, steps, role) do
    Enum.map(
      steps,
      &decl(
        "--_#{c}-#{Names.kebab(&1)}",
        "var(--#{prefix}-color-#{Names.kebab(role)}-#{Names.kebab(&1)})"
      )
    )
  end

  defp intent_rules(design, default_intent, part, {:attr, intent_attr}, intent_vars) do
    for intent <- design.intents, intent.name != default_intent.name do
      %Rule{
        selectors: [
          %Selector{host: [{:attr, intent_attr, Names.kebab(intent.name)}], part: part}
        ],
        declarations: intent_vars.(intent.role)
      }
    end
  end

  defp intent_rules(_design, _default_intent, _part, _axis, _intent_vars), do: []

  defp role_variant(%IR.Concept{variants: [first | _] = variants}, axis) do
    if first.role do
      case axis do
        {:literal, name} -> Enum.find(variants, &(&1.name == name)) || first
        _ -> first
      end
    end
  end

  defp role_variant(_concept, _axis), do: nil

  defp variant_rules(%IR.Concept{variants: []}, _part, _axis, _c, _vars), do: []

  defp variant_rules(concept, part, axis, c, {intent_vars, state_vars}) do
    [default_variant | _] = variants = concept.variants

    {variant_attr, shown} =
      case axis do
        {:attr, attr} -> {attr, variants}
        {:literal, name} -> {nil, [Enum.find(variants, &(&1.name == name)) || default_variant]}
        _ -> {nil, [default_variant]}
      end

    selector = &variant_selector(&1, default_variant, part, variant_attr, &2)

    for variant <- shown do
      rest = look(concept, variant, nil)

      # A variant with a role sets that role's steps first (the default one
      # is in the base rule).
      role_vars =
        if variant.role && variant_attr && variant.name != default_variant.name,
          do: intent_vars.(variant.role),
          else: []

      [
        %Rule{
          selectors: selector.(variant, []),
          declarations: role_vars ++ color_decls(rest, nil, c)
        }
        | state_rules(concept, variant, rest, c, selector, state_vars)
      ]
    end
    |> List.flatten()
  end

  defp ref_steps(nil), do: []
  defp ref_steps(:none), do: []
  defp ref_steps({:mix, a, b, _}), do: [a, b]
  defp ref_steps({step, _alpha}), do: [step]
  defp ref_steps(step) when is_atom(step), do: [step]

  # A state with a role (an invalid field's danger) sets that role's steps
  # that its colors read, and the accent of the focus ring.
  defp state_rules(concept, variant, rest, c, selector, state_vars) do
    (Enum.map(concept.states, & &1.name) ++ Enum.map(variant.states, & &1.name))
    |> Enum.uniq()
    |> Enum.sort_by(&Enum.find_index(@states, fn s -> s == &1 end))
    |> Enum.map(fn state ->
      look = look(concept, variant, state)

      role_vars =
        if look.role do
          read =
            [look.fill, look.text, look.border]
            |> Enum.flat_map(&ref_steps/1)
            |> Kernel.++(if concept.focus_ring, do: [:accent], else: [])
            |> Enum.uniq()

          state_vars.(look.role, read)
        else
          []
        end

      %Rule{
        selectors: selector.(variant, [state_pseudo(state)]),
        declarations: role_vars ++ color_decls(look, rest, c)
      }
    end)
  end

  defp variant_selector(_variant, _default_variant, part, nil, pseudos),
    do: [%Selector{part: part, pseudos: pseudos}]

  defp variant_selector(variant, default_variant, part, variant_attr, pseudos) do
    selector = %Selector{
      host: [{:attr, variant_attr, Names.kebab(variant.name)}],
      part: part,
      pseudos: pseudos
    }

    if variant.name == default_variant.name,
      do: [%Selector{host: [{:not_attr, variant_attr}], part: part, pseudos: pseudos}, selector],
      else: [selector]
  end

  defp focus_rules(%IR.Concept{focus_ring: focus_ring}, _part, _c)
       when focus_ring in [nil, false],
       do: []

  defp focus_rules(_concept, part, c) do
    [
      %Rule{
        # A wrapper part, such as the frame of a combobox, shows the ring
        # when the input inside it has the focus.
        selectors: [
          %Selector{part: part, pseudos: [":focus-visible"]},
          %Selector{part: part, pseudos: [":has(:focus-visible)"]}
        ],
        declarations: [
          decl("outline", "2px solid var(--_#{c}-accent)"),
          decl("outline-offset", "2px")
        ]
      }
    ]
  end

  defp structure(design, concept) do
    sized = size_kinds(concept)

    props =
      for {kind, name} <- concept.properties,
          kind not in sized,
          d <- owned_decls(kind, scale_var(design, kind, name)),
          do: d

    single =
      if concept.single_line,
        do: [
          decl("min-inline-size", "fit-content"),
          decl("line-height", "1"),
          decl("white-space", "nowrap")
        ],
        else: []

    layout =
      Enum.map(concept.layout, fn
        {:transition, {property, duration, easing}} ->
          decl(
            "transition",
            "#{property} var(--#{design.prefix}-duration-#{Names.kebab(duration)}) var(--#{design.prefix}-easing-#{Names.kebab(easing)})"
          )

        {key, value} ->
          decl(Map.fetch!(@layout_properties, key), value)
      end)

    layout ++ props ++ single
  end

  defp color_decls(look, previous, c) do
    [
      {"background-color", :fill},
      {"color", :text},
      {"border-color", :border}
    ]
    |> Enum.flat_map(fn {property, key} ->
      value = Map.get(look, key)

      cond do
        previous && Map.get(previous, key) == value -> []
        value in [nil] -> []
        value == :none and key == :fill -> [decl(property, "transparent")]
        value == :none -> [decl(property, "transparent")]
        true -> [decl(property, color_css(value, c))]
      end
    end)
  end

  @doc "Prints a concept color reference as CSS that reads the private color properties."
  def color_css(step, c) when is_atom(step), do: "var(--_#{c}-#{Names.kebab(step)})"

  def color_css({:mix, a, b, pct}, c),
    do: "color-mix(in oklab, #{color_css(a, c)}, #{color_css(b, c)} #{pct}%)"

  def color_css({step, alpha}, c),
    do: "oklab(from #{color_css(step, c)} l a b / #{Value.num(alpha / 100)})"

  defp state_pseudo(:hover), do: ":hover:not(:disabled, [aria-disabled=\"true\"])"
  defp state_pseudo(:active), do: ":active:not(:disabled, [aria-disabled=\"true\"])"
  defp state_pseudo(:focus_visible), do: ":focus-visible"
  defp state_pseudo(:disabled), do: ":is(:disabled, [aria-disabled=\"true\"])"
  defp state_pseudo(:pressed), do: aria_state("pressed")
  defp state_pseudo(:selected), do: aria_state("selected")
  defp state_pseudo(:expanded), do: aria_state("expanded")
  defp state_pseudo(:busy), do: ~s([aria-busy="true"])
  # A wrapper part, such as the frame of a combobox, is invalid when the
  # input inside it is.
  defp state_pseudo(:invalid), do: ~s|:is([aria-invalid="true"], :has([aria-invalid="true"]))|
  defp state_pseudo(:read_only), do: ~s|:is([readonly], [aria-readonly="true"])|

  # The specificity of a hover, so that the later state wins over hover.
  defp aria_state(name),
    do: ":is([aria-#{name}=\"true\"]):not(:disabled, [aria-disabled=\"true\"])"

  defp decl(property, value),
    do: %Decl{property: property, value: value, native: value, source: :concept}
end
