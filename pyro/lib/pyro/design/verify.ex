defmodule Pyro.Design.Verify do
  @moduledoc """
  The checks of a design (`Pyro.Design`):

    * Every role, theme, mode, intent, concept and concept variant has a
      `description` and a `guide`. Every ladder step, separation, tint,
      scale, scale entry and concept size has a `description` (its `guide`
      is optional).
    * Steps listed in `separate` differ in lightness by at least `min_delta_l`.
    * In every theme and mode, `contrast` meets 4.5:1 on every background
      step, `contrast_muted` meets 4.5:1 on `surface`, and `accent` meets 3:1
      on `surface`.
    * Every text-on-fill pair of every concept variant, intent and state
      meets 4.5:1. Disabled states are exempt, as in WCAG.

  `problems/1` returns every failure, in this order, in the form of
  `Pyro.Dsl.Error.build/1`. `Pyro.Design.load!/1` raises the first.
  """

  alias Pyro.Design.Color, as: C
  alias Pyro.Design.Concepts
  alias Pyro.Dsl.Error
  alias Pyro.IR.Design, as: IR
  alias Pyro.IR.Names

  @backgrounds ~w(surface zebra subtle muted hover active selected selected_hover)a

  @doc "Every failed check of the design, as error options."
  def problems(%IR{} = design) do
    docs(design) ++ separation(design) ++ contrast(design) ++ concepts(design) ++ variants(design)
  end

  # A variant's role and icon are the design's; the variants of a concept
  # all name a role, or none does.
  defp variants(design) do
    roles = Enum.map(design.roles, & &1.name)

    variant_problems =
      for concept <- design.concepts,
          variant <- concept.variants,
          why <- variant_problems(concept, variant, roles, design) do
        problem(
          design,
          :design_unknown_role,
          [:concepts, concept.name, :variants, variant.name],
          variant.location || concept.location,
          why,
          []
        )
      end

    state_problems =
      for concept <- design.concepts,
          state <- concept.states ++ Enum.flat_map(concept.variants, & &1.states),
          state.role && state.role not in roles do
        problem(
          design,
          :design_unknown_role,
          [:concepts, concept.name, :states, state.name],
          concept.location,
          "state #{inspect(state.name)} of concept #{inspect(concept.name)} uses the unknown role #{inspect(state.role)}.",
          []
        )
      end

    variant_problems ++ state_problems
  end

  defp variant_problems(concept, variant, roles, design) do
    label = "variant #{inspect(variant.name)} of concept #{inspect(concept.name)}"

    [
      variant.role && variant.role not in roles &&
        "#{label} uses the unknown role #{inspect(variant.role)}.",
      variant.icon && not Map.has_key?(design.icons, variant.icon) &&
        "#{label} uses the unknown icon #{inspect(variant.icon)}.",
      (Enum.any?(concept.variants, & &1.role) and is_nil(variant.role)) &&
        "#{label} has no `role`, but other variants of the concept have one."
    ]
    |> Enum.filter(&is_binary/1)
  end

  defp problem(design, code, path, location, why, extra) do
    [code: code, module: nil, path: path, location: location || file_location(design), why: why] ++
      extra
  end

  defp file_location(design), do: Error.source_location(design.source || "design.json", 1)

  defp docs(design) do
    checks =
      Enum.map(design.roles, &{&1, [:roles, &1.name], "role #{inspect(&1.name)}"}) ++
        Enum.map(design.themes, &{&1, [:themes, &1.name], "theme #{inspect(&1.name)}"}) ++
        Enum.map(design.modes, &{&1, [:modes, &1.name], "mode #{inspect(&1.name)}"}) ++
        Enum.map(design.intents, &{&1, [:intents, &1.name], "intent #{inspect(&1.name)}"}) ++
        Enum.flat_map(design.concepts, fn c ->
          [{c, [:concepts, c.name], "concept #{inspect(c.name)}"}] ++
            Enum.map(
              c.variants,
              &{&1, [:concepts, c.name, :variants, &1.name],
               "variant #{inspect(&1.name)} of concept #{inspect(c.name)}"}
            )
        end)

    full =
      for {entity, path, label} <- checks,
          missing = Enum.filter([:description, :guide], &blank?(Map.get(entity, &1))),
          missing != [] do
        problem(
          design,
          :missing_documentation,
          path,
          entity.location,
          "#{label} has no #{Enum.map_join(missing, " and no ", &to_string/1)}.",
          fix:
            "add a `description` with a one-line summary and a `guide` with guidance on when to use it."
        )
      end

    values =
      Enum.map(design.steps, &{&1, [:ladder, :steps, &1.name], "step #{inspect(&1.name)}"}) ++
        Enum.map(
          Enum.with_index(design.separations),
          fn {s, i} ->
            {s, [:ladder, :separate, i],
             "the separation of #{Enum.map_join(s.steps, ", ", &inspect/1)}"}
          end
        ) ++
        Enum.map(
          Enum.with_index(design.tints),
          fn {t, i} ->
            {t, [:ladder, :tints, i], "the tint of #{Enum.map_join(t.steps, ", ", &inspect/1)}"}
          end
        ) ++
        Enum.map(Enum.sort(design.scale_docs), fn {kind, d} ->
          {d, [:scales, kind], "scale #{inspect(kind)}"}
        end) ++
        Enum.map(Enum.sort(design.entry_docs), fn {{kind, name}, d} ->
          {d, [:scales, kind, name], "entry #{inspect(name)} of scale #{inspect(kind)}"}
        end) ++
        Enum.flat_map(design.concepts, fn c ->
          Enum.map(
            c.sizes,
            &{&1, [:concepts, c.name, :sizes, &1.name],
             "size #{inspect(&1.name)} of concept #{inspect(c.name)}"}
          )
        end)

    short =
      for {entity, path, label} <- values, blank?(Map.get(entity, :description)) do
        problem(
          design,
          :missing_documentation,
          path,
          Map.get(entity, :location),
          "#{label} has no description.",
          fix:
            "add a `description` with a one-line summary of what the value is for, and a `guide` if it needs one."
        )
      end

    full ++ short
  end

  defp blank?(nil), do: true
  defp blank?(s) when is_binary(s), do: String.trim(s) == ""

  defp separation(design) do
    for sep <- design.separations,
        column <- [:light, :dark],
        [a, b] <- pairs(sep.steps),
        la = lightness(design, a, column),
        lb = lightness(design, b, column),
        abs(la - lb) < sep.min_delta_l do
      problem(
        design,
        :design_separation,
        [:ladder, :separate],
        sep.location,
        "in the #{column} column, steps #{inspect(a)} (#{la}) and #{inspect(b)} (#{lb}) differ by " <>
          "#{abs(la - lb)}. They need a difference of at least #{sep.min_delta_l}.",
        fix: "change the #{column} lightness of #{inspect(a)} or #{inspect(b)}."
      )
    end
  end

  defp pairs(list) do
    for {a, i} <- Enum.with_index(list), {b, j} <- Enum.with_index(list), i < j, do: [a, b]
  end

  defp lightness(design, step, column),
    do: design.steps |> Enum.find(&(&1.name == step)) |> Map.fetch!(column)

  @doc """
  The contrast pairs that the design must meet, with their ratios: one map
  for each theme, mode, role and pair, with `:theme`, `:mode`, `:role`,
  `:fg`, `:bg`, `:ratio` and `:needed`. `mode` is nil, or `{mode, value}`.
  """
  def contrast_pairs(%IR{} = design) do
    pairs =
      Enum.map(@backgrounds, &{:contrast, &1, 4.5}) ++
        [{:contrast_muted, :surface, 4.5}, {:accent, :surface, 3.0}]

    for {{theme, mode}, colors} <- Enum.sort(design.colors),
        role <- design.roles,
        {fg, bg, needed} <- pairs do
      %{
        theme: theme,
        mode: mode,
        role: role.name,
        fg: fg,
        bg: bg,
        needed: needed,
        ratio: C.contrast(colors[{role.name, fg}], colors[{role.name, bg}])
      }
    end
  end

  defp contrast(design) do
    for %{theme: theme, mode: mode, fg: fg, bg: bg, needed: needed, ratio: ratio} = pair <-
          contrast_pairs(design),
        ratio < needed do
      role = Enum.find(design.roles, &(&1.name == pair.role))
      theme_ir = Enum.find(design.themes, &(&1.name == theme))
      column = theme_ir.ladder

      fix =
        case suggest(design, theme_ir, role, fg, bg, needed) do
          {l, r} ->
            "set the #{column} lightness of step #{inspect(fg)} to #{l}. That gives #{fmt(r)}:1."

          nil ->
            "change the #{column} lightness of #{inspect(fg)} or #{inspect(bg)}."
        end

      problem(
        design,
        :design_contrast,
        [:ladder, :steps, fg, column],
        step_location(design, fg, column),
        "in theme #{inspect(theme)}#{mode_label(mode)}, role #{inspect(role.name)} has a contrast " <>
          "ratio of #{fmt(ratio)}:1 for #{inspect(fg)} on #{inspect(bg)}. It needs #{fmt(needed)}:1.",
        fix: fix
      )
    end
  end

  defp mode_label(nil), do: ""
  defp mode_label({mode, value}), do: " with mode #{inspect(mode)} set to #{inspect(value)}"

  # The line of the failing column of the step.
  defp step_location(design, step, column) do
    Enum.find_value(design.steps, &(&1.name == step && &1.locations[column]))
  end

  defp suggest(design, theme, role, fg, bg, needed) do
    current = lightness(design, fg, theme.ladder)
    seed = Enum.find(design.roles, &(&1.name == Map.get(theme.remaps, role.name, role.name))).seed
    bg_step = Enum.find(design.steps, &(&1.name == bg))
    bg_color = C.ladder(seed, bg_step, &lightness(design, &1, theme.ladder))

    0..100
    |> Enum.sort_by(&{abs(&1 - current), &1})
    |> Enum.find_value(fn l ->
      ratio = C.contrast(C.step(seed, l), bg_color)
      if ratio >= needed, do: {l, ratio}
    end)
  end

  defp concepts(design) do
    unknown =
      for concept <- design.concepts,
          {kind, name} <-
            concept.properties ++ Enum.flat_map(concept.sizes, & &1.properties),
          scale = scale_for(kind),
          names = design.scales |> Map.get(scale, []) |> Enum.map(&elem(&1, 0)),
          Names.kebab(name) not in names do
        problem(
          design,
          :css_unknown_token,
          [:concepts, concept.name, kind],
          concept.property_locations[kind] || concept.location,
          "concept #{inspect(concept.name)} sets #{kind} to #{inspect(name)}, which the #{scale} scale does not define.",
          suggestions: Error.did_you_mean(Names.kebab(name), names)
        )
      end

    neutral = neutral_role(design)

    contrast =
      for {{theme, mode}, colors} <- Enum.sort(design.colors),
          concept <- design.concepts,
          variant <- concept.variants,
          intent <-
            if(variant.role,
              do: [%{name: variant.name, role: variant.role}],
              else: intents_or_neutral(design)
            ),
          state <- [nil | Enum.map(concept.states ++ variant.states, & &1.name)] |> Enum.uniq(),
          state != :disabled,
          look = Concepts.look(concept, variant, state),
          role = look.role || intent.role,
          fill = Concepts.resolve(look.fill, colors, role, colors[{neutral, :surface}]),
          ratio = C.contrast(Concepts.resolve(look.text, colors, role, fill), fill),
          ratio < 4.5 do
        problem(
          design,
          :design_contrast,
          [:concepts, concept.name, :variants, variant.name],
          variant.location || concept.location,
          "in theme #{inspect(theme)}#{mode_label(mode)}, concept #{inspect(concept.name)} variant " <>
            "#{inspect(variant.name)} with intent #{inspect(intent.name)}#{state_label(state)} has text " <>
            "#{inspect(look.text)} on fill #{inspect(look.fill)} at #{fmt(ratio)}:1. It needs 4.5:1.",
          fix:
            ~s(use a text step with more contrast, such as "contrast" on light fills or "surface" on "contrast" fills.)
        )
      end

    unknown ++ contrast
  end

  defp state_label(nil), do: ""
  defp state_label(state), do: " in state #{inspect(state)}"

  defp intents_or_neutral(%IR{intents: [], roles: roles}),
    do: [%{name: :neutral, role: neutral_role(%IR{prefix: nil, roles: roles})}]

  defp intents_or_neutral(%IR{intents: intents}), do: intents

  defp neutral_role(%IR{roles: roles}) do
    if Enum.any?(roles, &(&1.name == :neutral)), do: :neutral, else: hd(roles).name
  end

  @doc "The scale that a concept property reads."
  def scale_for(:radius), do: :radius
  def scale_for(:block_size), do: :size
  def scale_for(:padding_inline), do: :inset
  def scale_for(:border_width), do: :border_width
  def scale_for(:font_size), do: :font_size
  def scale_for(:gap), do: :space

  defp fmt(ratio), do: :erlang.float_to_binary(ratio / 1, decimals: 2)
end
