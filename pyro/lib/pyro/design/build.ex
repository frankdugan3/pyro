defmodule Pyro.Design.Build do
  @moduledoc false
  # Builds `%Pyro.IR.Design{}` from a decoded design file (`Pyro.Design`).
  # Structural errors (a wrong shape, an unknown step or role, the default
  # theme) stop the build; the design checks are `Pyro.Design.Verify`.

  alias Pyro.CSS.Functions
  alias Pyro.Design.Color, as: C
  alias Pyro.Design.Value
  alias Pyro.Dsl.Error
  alias Pyro.IR.Design, as: IR
  alias Pyro.IR.Names

  @top ~w(prefix layer css_functions theme_attribute default_theme ladder roles themes scales modes intents concepts icons functions motion)
  @scale_kinds ~w(space radius font_size font_weight line_height duration easing size width border_width inset shadow z)
  @concept_states ~w(hover active pressed selected expanded focus_visible invalid read_only disabled busy)
  @concept_properties ~w(radius block_size padding_inline border_width font_size gap)
  @concept_layout %{
    "display" => ~w(inline-flex flex inline-block block inline-grid grid),
    "align_items" => ~w(center start end baseline stretch),
    "justify_content" => ~w(center start end space-between),
    "text_decoration" => ~w(none underline),
    "cursor" => ~w(pointer default text)
  }
  @types ~w(length color number percentage time any)

  @doc false
  def scale_kinds, do: Enum.map(@scale_kinds, &String.to_atom/1)

  @doc false
  # `{:ok, design}` or `{:error, opts}` with the first error, in the form of
  # `Pyro.Dsl.Error.build/1`.
  def build(data, source, text, layers \\ nil) do
    layers =
      for {file, body} <- layers || [{source, text}],
          do: %{source: file, lines: String.split(body, "\n")}

    ctx = %{source: source, lines: String.split(text, "\n"), layers: layers}
    {:ok, design(data, ctx)}
  catch
    {:pyro_design_error, opts} -> {:error, opts}
  end

  @doc false
  # The annotation of the line where `needles` appear, one after the other:
  # `["\"roles\"", ~s("name": "primary")]` is the role `primary`. After a
  # `"name"` line, the next needle is looked up in the same object, before
  # or after the name, so key order does not matter.
  def json_location(%{layers: [_, _ | _] = layers}, needles) do
    # In an extended design, the file that gives the most of the path: the
    # extending file first, on a tie.
    {layer, {line, _found}} =
      layers
      |> Enum.map(&{&1, find_line(&1.lines, needles)})
      |> Enum.max_by(fn {_, {_, found}} -> found end, fn -> {hd(layers), {0, 0}} end)

    Error.source_location(layer.source, line + 1)
  end

  def json_location(%{source: source, lines: lines}, needles) do
    {line, _found} = find_line(lines, needles)
    Error.source_location(source, line + 1)
  end

  # The line of the last needle found, and how many needles were found.
  defp find_line(lines, needles) do
    lines = List.to_tuple(lines)

    {line, _, found} =
      Enum.reduce(needles, {0, nil, 0}, fn needle, {from, object, found} ->
        {first, last} = object || {from, tuple_size(lines) - 1}

        case Enum.find(first..last//1, &String.contains?(elem(lines, &1), needle)) do
          nil ->
            {from, nil, found}

          i ->
            {i, if(String.contains?(needle, ~s("name":)), do: object_range(lines, i)), found + 1}
        end
      end)

    {line, found}
  end

  # The lines of the JSON object that holds line `i`, by indentation.
  defp object_range(lines, i) do
    indent = indent(elem(lines, i))
    inside = &(indent(elem(lines, &1)) >= indent and String.trim(elem(lines, &1)) != "")
    first = Enum.find(i..0//-1, i, &(not inside.(&1))) + 1
    last = Enum.find(i..(tuple_size(lines) - 1)//1, tuple_size(lines), &(not inside.(&1))) - 1
    {min(first, i), max(last, i)}
  end

  defp indent(line), do: byte_size(line) - byte_size(String.trim_leading(line))

  defp fail!(ctx, code, path, needles, why, extra \\ []) do
    throw(
      {:pyro_design_error,
       [code: code, module: nil, path: path, location: json_location(ctx, needles), why: why] ++
         extra}
    )
  end

  defp named(name), do: ~s("name": "#{name}")

  # The design ------------------------------------------------------------------

  defp design(data, ctx) do
    object!(data, [], [], ctx)
    keys!(data, @top, [], [], ctx)

    prefix = data["prefix"]

    unless is_binary(prefix) and prefix =~ ~r/^[a-z][a-z0-9-]*$/,
      do:
        fail!(
          ctx,
          :design_invalid,
          [:prefix],
          [~s("prefix")],
          "`prefix` is #{inspect(prefix)}. It must be a name such as \"pyro\": lowercase letters, digits and dashes."
        )

    {steps, separations, tints} = ladder(data["ladder"], ctx)
    roles = roles(data["roles"], ctx)
    themes = themes(data["themes"], ctx)

    {scales, scale_docs, entry_docs} = scales(data["scales"], ctx)

    design = %IR{
      source: ctx.source,
      prefix: prefix,
      default_theme: default_theme(data["default_theme"], ctx),
      icons: icons(data["icons"], ctx),
      scale_docs: scale_docs,
      entry_docs: entry_docs,
      theme_attribute:
        attribute(data["theme_attribute"], [:theme_attribute], ctx) || "data-#{prefix}-theme",
      css_functions: css_functions(data["css_functions"], ctx),
      layer: layer(data["layer"], ctx),
      steps: steps,
      separations: separations,
      tints: tints,
      roles: roles,
      themes: themes,
      modes: modes(data["modes"], prefix, ctx),
      intents: intents(data["intents"], roles, ctx),
      concepts: concepts(data["concepts"], ctx),
      functions: Functions.builtins() ++ functions(data["functions"], ctx),
      scales: scales,
      motion: motion(data["motion"], roles, scales, ctx)
    }

    validate_themes!(design, ctx)
    validate_ladder!(design, tints, ctx)
    %{design | colors: resolve_colors(design)}
  end

  defp default_theme(nil, _ctx), do: nil
  defp default_theme("system", _ctx), do: :system

  defp default_theme(other, ctx),
    do:
      fail!(
        ctx,
        :design_invalid,
        [:default_theme],
        [~s("default_theme")],
        "`default_theme` is #{inspect(other)}. It must be \"system\", or be left out so that the theme with `\"default\": true` applies.",
        fix: ~s(write "default_theme": "system", or mark one theme with "default": true.)
      )

  defp css_functions(nil, _ctx), do: :expand
  defp css_functions("expand", _ctx), do: :expand
  defp css_functions("native", _ctx), do: :native

  defp css_functions(other, ctx),
    do:
      fail!(
        ctx,
        :design_invalid,
        [:css_functions],
        [~s("css_functions")],
        "`css_functions` is #{inspect(other)}. It must be \"expand\" or \"native\"."
      )

  # The cascade layer that holds Pyro's layers: `"vendor"` gives
  # `vendor.pyro.tokens`, `vendor.pyro.components`, ...
  defp layer(nil, _ctx), do: nil

  defp layer(value, ctx) do
    if is_binary(value) and value =~ ~r/^[a-zA-Z_][a-zA-Z0-9_-]*(\.[a-zA-Z_][a-zA-Z0-9_-]*)*$/,
      do: value,
      else:
        fail!(
          ctx,
          :design_invalid,
          [:layer],
          [~s("layer")],
          "`layer` is #{inspect(value)}. It must be a cascade layer name, such as \"vendor\" or \"app.vendor\".",
          fix: ~s(write "layer": "vendor", or leave it out.)
        )
  end

  defp attribute(nil, _path, _ctx), do: nil

  defp attribute(value, path, ctx) do
    if is_binary(value) and value =~ ~r/^[a-z][a-z0-9-]*$/,
      do: value,
      else:
        fail!(
          ctx,
          :design_invalid,
          path,
          [~s("#{List.last(path)}")],
          "#{label(path)} is #{inspect(value)}. It must be an attribute name such as \"data-theme\"."
        )
  end

  # Shapes ----------------------------------------------------------------------

  defp object?(%Jason.OrderedObject{}), do: true
  defp object?(%{__struct__: _}), do: false
  defp object?(%{}), do: true
  defp object?(_), do: false

  defp entries(%Jason.OrderedObject{values: values}), do: values
  defp entries(%{} = map), do: Enum.sort(map)

  defp object!(value, path, needles, ctx) do
    if object?(value),
      do: value,
      else: fail!(ctx, :design_invalid, path, needles, "#{label(path)} must be an object.")
  end

  defp list!(nil, _path, _needles, _ctx), do: []
  defp list!(value, _path, _needles, _ctx) when is_list(value), do: value

  defp list!(_value, path, needles, ctx),
    do: fail!(ctx, :design_invalid, path, needles, "#{label(path)} must be a list.")

  defp keys!(object, allowed, path, needles, ctx) do
    for {key, _} <- entries(object), key not in allowed do
      fail!(
        ctx,
        :design_invalid,
        path ++ [key],
        needles ++ [~s("#{key}")],
        "#{label(path)} has the unknown key #{inspect(key)}.",
        suggestions: Error.did_you_mean(key, allowed)
      )
    end

    object
  end

  defp name!(object, path, needles, ctx) do
    case object["name"] do
      name when is_binary(name) and name != "" ->
        String.to_atom(name)

      other ->
        fail!(
          ctx,
          :design_invalid,
          path,
          needles,
          "#{label(path)} has the name #{inspect(other)}. It must be a string."
        )
    end
  end

  defp atom!(value, path, needles, ctx) do
    if is_binary(value) and value != "",
      do: String.to_atom(value),
      else:
        fail!(
          ctx,
          :design_invalid,
          path,
          needles,
          "#{label(path)} is #{inspect(value)}. It must be a name."
        )
  end

  defp atom_or_nil(nil, _path, _needles, _ctx), do: nil
  defp atom_or_nil(value, path, needles, ctx), do: atom!(value, path, needles, ctx)

  defp number!(value, _path, _needles, _ctx) when is_number(value), do: value

  defp number!(value, path, needles, ctx),
    do:
      fail!(
        ctx,
        :design_invalid,
        path,
        needles,
        "#{label(path)} is #{inspect(value)}. It must be a number."
      )

  defp string_or_nil(value, _path, _needles, _ctx) when is_binary(value) or is_nil(value),
    do: value

  defp string_or_nil(value, path, needles, ctx),
    do:
      fail!(
        ctx,
        :design_invalid,
        path,
        needles,
        "#{label(path)} is #{inspect(value)}. It must be a string."
      )

  defp bool(nil), do: false
  defp bool(value), do: value == true

  defp one_of!(value, allowed, path, needles, ctx) do
    if value in allowed,
      do: String.to_atom(value),
      else:
        fail!(
          ctx,
          :design_invalid,
          path,
          needles,
          "#{label(path)} is #{inspect(value)}. It must be one of #{Enum.map_join(allowed, ", ", &inspect/1)}."
        )
  end

  defp label([]), do: "The design"
  defp label(path), do: "`" <> Enum.map_join(path, ".", &to_string/1) <> "`"

  # Documentation fields of an entity.
  defp docs(object, path, needles, ctx) do
    [
      description: string_or_nil(object["description"], path ++ [:description], needles, ctx),
      guide: string_or_nil(object["guide"], path ++ [:guide], needles, ctx)
    ]
  end

  # Each entry of a list of named objects, with its path, needles and name.
  defp each_named(list, section, allowed, ctx, fun) do
    for item <- list!(list, [section], [~s("#{section}")], ctx) do
      needles = [~s("#{section}")]
      object!(item, [section], needles, ctx)
      name = name!(item, [section], needles, ctx)
      needles = needles ++ [named(name)]
      keys!(item, allowed, [section, name], needles, ctx)
      fun.(item, name, [section, name], needles)
    end
  end

  # Ladder ----------------------------------------------------------------------

  defp ladder(nil, _ctx), do: {[], [], []}

  defp ladder(ladder, ctx) do
    object!(ladder, [:ladder], [~s("ladder")], ctx)
    keys!(ladder, ~w(steps separate tints), [:ladder], [~s("ladder")], ctx)

    tints =
      for tint <- list!(ladder["tints"], [:ladder, :tints], [~s("tints")], ctx) do
        path = [:ladder, :tints]
        needles = [~s("ladder"), ~s("tints")]
        object!(tint, path, needles, ctx)
        keys!(tint, ~w(steps of over description guide), path, needles, ctx)

        Map.new(
          [
            steps: atoms!(tint["steps"], path ++ [:steps], needles, ctx),
            of: atom!(tint["of"] || "accent", path ++ [:of], needles, ctx),
            over: atom!(tint["over"] || "surface", path ++ [:over], needles, ctx),
            location: json_location(ctx, needles)
          ] ++ docs(tint, path, needles, ctx)
        )
      end

    tinted = for t <- tints, step <- t.steps, into: %{}, do: {step, {t.of, t.over}}

    steps =
      for step <- list!(ladder["steps"], [:ladder, :steps], [~s("ladder")], ctx) do
        needles = [~s("ladder"), ~s("steps")]
        object!(step, [:ladder, :steps], needles, ctx)
        name = name!(step, [:ladder, :steps], needles, ctx)
        needles = needles ++ [named(name)]
        path = [:ladder, :steps, name]
        keys!(step, ~w(name light dark description guide), path, needles, ctx)

        struct(
          IR.Step,
          [
            name: name,
            light: number!(step["light"], path ++ [:light], needles, ctx),
            dark: number!(step["dark"], path ++ [:dark], needles, ctx),
            tint: tinted[name],
            location: json_location(ctx, needles),
            locations: %{
              light: json_location(ctx, needles ++ [~s("light")]),
              dark: json_location(ctx, needles ++ [~s("dark")])
            }
          ] ++ docs(step, path, needles, ctx)
        )
      end

    separations =
      for sep <- list!(ladder["separate"], [:ladder, :separate], [~s("separate")], ctx) do
        path = [:ladder, :separate]
        needles = [~s("ladder"), ~s("separate")]
        object!(sep, path, needles, ctx)
        keys!(sep, ~w(steps min_delta_l description guide), path, needles, ctx)

        Map.new(
          [
            steps: atoms!(sep["steps"], path ++ [:steps], needles, ctx),
            min_delta_l: number!(sep["min_delta_l"] || 2, path ++ [:min_delta_l], needles, ctx),
            location: json_location(ctx, needles)
          ] ++ docs(sep, path, needles, ctx)
        )
      end

    {steps, separations, tints}
  end

  defp atoms!(list, path, needles, ctx) do
    list
    |> list!(path, needles, ctx)
    |> Enum.map(&atom!(&1, path, needles, ctx))
  end

  # Roles -----------------------------------------------------------------------

  defp roles(list, ctx) do
    each_named(list, :roles, ~w(name seed description guide), ctx, fn role, name, path, needles ->
      case seed(role["seed"]) do
        {:ok, seed} ->
          struct(
            IR.Role,
            [name: name, seed: seed, location: json_location(ctx, needles)] ++
              docs(role, path, needles, ctx)
          )

        :error ->
          fail!(
            ctx,
            :design_invalid_color,
            path ++ [:seed],
            needles ++ [~s("seed")],
            "role #{inspect(name)} has the seed #{inspect(role["seed"])}, which is not a color.",
            fix:
              ~s(use {"l": 0.55, "c": 0.16, "h": 262} (OKLCH, with l from 0 to 1\) or a CSS color string.)
          )
      end
    end)
  end

  defp seed(value) do
    if object?(value) do
      case {value["l"], value["c"], value["h"]} do
        {l, c, h} when is_number(l) and is_number(c) and is_number(h) ->
          C.to_oklch({:oklch, l, c, h})

        _ ->
          :error
      end
    else
      if is_binary(value), do: C.to_oklch(value), else: :error
    end
  end

  # Themes ----------------------------------------------------------------------

  defp themes(list, ctx) do
    raw =
      each_named(
        list,
        :themes,
        ~w(name ladder extends default description guide remaps component_properties),
        ctx,
        fn theme, name, path, needles ->
          %{
            name: name,
            ladder:
              theme["ladder"] &&
                one_of!(theme["ladder"], ~w(light dark), path ++ [:ladder], needles, ctx),
            extends: atom_or_nil(theme["extends"], path ++ [:extends], needles, ctx),
            default: bool(theme["default"]),
            docs: docs(theme, path, needles, ctx),
            location: json_location(ctx, needles),
            needles: needles,
            remaps: remaps(theme["remaps"], path, needles, ctx),
            component_properties:
              component_properties(theme["component_properties"], path, needles, ctx)
          }
        end
      )

    by_name = Map.new(raw, &{&1.name, &1})

    Enum.map(raw, fn theme ->
      struct(
        IR.Theme,
        [
          name: theme.name,
          ladder: theme.ladder || inherited_ladder(theme, by_name, 0) || :light,
          extends: theme.extends,
          default: theme.default,
          location: theme.location,
          remaps: inherited_remaps(theme, by_name, 0),
          component_properties: theme.component_properties
        ] ++ theme.docs
      )
    end)
  end

  defp remaps(nil, _path, _needles, _ctx), do: []

  defp remaps(remaps, path, needles, ctx) do
    object!(remaps, path ++ [:remaps], needles, ctx)

    for {role, to} <- entries(remaps),
        do: {String.to_atom(role), atom!(to, path ++ [:remaps, role], needles, ctx)}
  end

  defp component_properties(list, path, needles, ctx) do
    for prop <- list!(list, path ++ [:component_properties], needles, ctx) do
      p = path ++ [:component_properties]
      object!(prop, p, needles, ctx)
      keys!(prop, ~w(component name value), p, needles, ctx)

      value =
        case Value.from_json(prop["value"]) do
          {:ok, value} ->
            value

          :error ->
            fail!(
              ctx,
              :design_invalid,
              p ++ [:value],
              needles,
              "#{label(p)} has the value #{inspect(prop["value"])}, which is not a design value."
            )
        end

      %{
        component:
          Module.concat([string_or_nil(prop["component"], p ++ [:component], needles, ctx)]),
        name: atom!(prop["name"], p ++ [:name], needles, ctx),
        value: value,
        location: json_location(ctx, needles ++ [~s("component_properties")])
      }
    end
  end

  defp inherited_ladder(_theme, _by_name, depth) when depth > 8, do: nil
  defp inherited_ladder(%{extends: nil}, _, _), do: nil

  defp inherited_ladder(%{extends: parent}, by_name, depth) do
    case Map.get(by_name, parent) do
      nil -> nil
      p -> p.ladder || inherited_ladder(p, by_name, depth + 1)
    end
  end

  defp inherited_remaps(theme, by_name, depth) do
    parent =
      if theme.extends && depth < 8,
        do:
          by_name
          |> Map.get(theme.extends, %{remaps: [], extends: nil})
          |> inherited_remaps(by_name, depth + 1),
        else: %{}

    Map.merge(parent, Map.new(theme.remaps))
  end

  # Modes -----------------------------------------------------------------------

  defp modes(list, prefix, ctx) do
    each_named(
      list,
      :modes,
      ~w(name values media attribute scale ladder description guide),
      ctx,
      fn mode, name, path, needles ->
        struct(
          IR.Mode,
          [
            name: name,
            values: atoms!(mode["values"], path ++ [:values], needles, ctx),
            media: string_or_nil(mode["media"], path ++ [:media], needles, ctx),
            attribute:
              attribute(mode["attribute"], path ++ [:attribute], ctx) ||
                "data-#{prefix}-#{Names.kebab(name)}",
            location: json_location(ctx, needles),
            scale: nested(mode["scale"], 2, path ++ [:scale], needles, ctx),
            ladder: nested(mode["ladder"], 3, path ++ [:ladder], needles, ctx)
          ] ++ docs(mode, path, needles, ctx)
        )
      end
    )
  end

  # Nested objects as keyword lists, with numbers at `depth`:
  # `{"space": {"compact": 0.75}}` is `[space: [compact: 0.75]]`.
  defp nested(nil, _depth, _path, _needles, _ctx), do: []
  defp nested(value, 0, path, needles, ctx), do: number!(value, path, needles, ctx)

  defp nested(value, depth, path, needles, ctx) do
    object!(value, path, needles, ctx)

    for {key, inner} <- entries(value),
        do: {String.to_atom(key), nested(inner, depth - 1, path ++ [key], needles, ctx)}
  end

  # Scales ----------------------------------------------------------------------

  # `{scales, scale_docs, entry_docs}`. A scale is an object with an optional
  # `description` and `guide`, and its entries: each entry is an object with
  # a `value`, a `description` and an optional `guide`. `space` has a `base`
  # and `steps` instead of entries, documented once.
  defp scales(nil, _ctx), do: {%{}, %{}, %{}}

  defp scales(scales, ctx) do
    object!(scales, [:scales], [~s("scales")], ctx)
    keys!(scales, @scale_kinds, [:scales], [~s("scales")], ctx)

    parsed =
      for {kind, values} <- entries(scales) do
        path = [:scales, kind]
        needles = [~s("scales"), ~s("#{kind}")]
        object!(values, path, needles, ctx)
        kind_atom = String.to_atom(kind)
        {entries, entry_docs} = scale_values(kind, values, path, needles, ctx)

        docs =
          Map.new(docs(values, path, needles, ctx) ++ [location: json_location(ctx, needles)])

        {{kind_atom, entries}, {kind_atom, docs},
         Enum.map(entry_docs, fn {name, d} -> {{kind_atom, name}, d} end)}
      end

    {Map.new(parsed, &elem(&1, 0)), Map.new(parsed, &elem(&1, 1)),
     parsed |> Enum.flat_map(&elem(&1, 2)) |> Map.new()}
  end

  defp scale_values("space", values, path, needles, ctx) do
    keys!(values, ~w(base steps description guide), path, needles, ctx)
    base = value!(values["base"], path ++ [:base], needles, ctx)
    steps = values["steps"] |> list!(path ++ [:steps], needles, ctx)

    {Enum.map(
       steps,
       &{step_name(number!(&1, path ++ [:steps], needles, ctx)), Value.scale(base, &1)}
     ), []}
  end

  defp scale_values(_kind, values, path, needles, ctx) do
    entries =
      for {name, entry} <- entries(values), name not in ~w(description guide) do
        epath = path ++ [name]
        eneedles = needles ++ [~s("#{name}")]

        unless object?(entry) and entry["value"] != nil do
          fail!(
            ctx,
            :design_invalid,
            epath,
            eneedles,
            "#{label(epath)} must be an object with a `value` and a `description`.",
            fix:
              ~s(write {"value": #{Jason.encode!(entry)}, "description": "What the value is for."}.)
          )
        end

        keys!(entry, ~w(value description guide), epath, eneedles, ctx)
        kebab = Names.kebab(name)

        {{kebab, value!(entry["value"], epath ++ [:value], eneedles, ctx)},
         {kebab,
          Map.new(docs(entry, epath, eneedles, ctx) ++ [location: json_location(ctx, eneedles)])}}
      end

    for {name, value} <- [{"description", values["description"]}, {"guide", values["guide"]}],
        value != nil and not is_binary(value) do
      fail!(
        ctx,
        :design_invalid,
        path ++ [name],
        needles ++ [~s("#{name}")],
        "#{label(path ++ [name])} must be a string. A scale entry cannot be named #{inspect(name)}."
      )
    end

    {Enum.map(entries, &elem(&1, 0)), Enum.map(entries, &elem(&1, 1))}
  end

  # Icons -----------------------------------------------------------------------

  # `{"plus": {"path": "M12 5v14M5 12h14", "description": "Adds an item."}}`:
  # an outline icon on a 24 by 24 grid, drawn with the text color.
  # `motion`: the values of the public motion tokens (`IR.motion_tokens/0`),
  # each the name of a role, a duration or an easing of the design.
  defp motion(nil, _roles, _scales, _ctx), do: []

  defp motion(motion, roles, scales, ctx) do
    tokens = IR.motion_tokens()
    object!(motion, [:motion], [~s("motion")], ctx)
    keys!(motion, Enum.map(tokens, &Atom.to_string(elem(&1, 0))), [:motion], [~s("motion")], ctx)

    for {name, %{kind: kind}} <- tokens,
        value = motion[Atom.to_string(name)],
        value != nil do
      known =
        case kind do
          :role -> Enum.map(roles, &Names.kebab(&1.name))
          kind -> scales |> Map.get(kind, []) |> Enum.map(&elem(&1, 0))
        end

      what = if kind == :role, do: "a role", else: "a #{kind} of the scales"

      unless is_binary(value) and Names.kebab(value) in known do
        fail!(
          ctx,
          :design_invalid,
          [:motion, name],
          [~s("motion"), ~s("#{name}")],
          "`motion.#{name}` is #{inspect(value)}. It must name #{what}: #{Enum.map_join(known, ", ", &inspect/1)}.",
          suggestions: if(is_binary(value), do: Error.did_you_mean(value, known), else: [])
        )
      end

      {name, Names.kebab(value)}
    end
  end

  defp icons(nil, _ctx), do: %{}

  defp icons(icons, ctx) do
    object!(icons, [:icons], [~s("icons")], ctx)

    Map.new(entries(icons), fn {name, icon} ->
      path = [:icons, name]
      needles = [~s("icons"), ~s("#{name}")]

      unless name =~ ~r/^[a-z][a-z0-9-]*$/ do
        fail!(
          ctx,
          :design_invalid,
          path,
          needles,
          "the icon name #{inspect(name)} must be lowercase letters, digits and dashes, such as \"chevron-down\"."
        )
      end

      object!(icon, path, needles, ctx)
      keys!(icon, ~w(path description guide), path, needles, ctx)

      d =
        case icon["path"] do
          d when is_binary(d) and d != "" ->
            d

          other ->
            fail!(
              ctx,
              :design_invalid,
              path ++ [:path],
              needles,
              "icon #{inspect(name)} has the path #{inspect(other)}. It must be the `d` of an SVG path on a 24 by 24 grid."
            )
        end

      {name,
       Map.new([path: d, location: json_location(ctx, needles)] ++ docs(icon, path, needles, ctx))}
    end)
  end

  defp value!(value, path, needles, ctx) do
    case Value.from_json(value) do
      {:ok, value} ->
        value

      :error ->
        fail!(
          ctx,
          :design_invalid,
          path,
          needles,
          "#{label(path)} is #{inspect(value)}, which is not a design value.",
          fix:
            ~s(use a number, a length or time such as "0.25rem" or "120ms", "infinite", ) <>
              ~s({"fluid": [min, max]}, {"cubic_bezier": [x1, y1, x2, y2]} or a list of shadow layers.)
        )
    end
  end

  defp step_name(n) when is_integer(n), do: Integer.to_string(n)
  defp step_name(n) when is_float(n), do: n |> Float.to_string() |> String.replace(".", "-")

  # Intents ---------------------------------------------------------------------

  defp intents(list, roles, ctx) do
    role_names = Enum.map(roles, & &1.name)

    each_named(list, :intents, ~w(name role description guide), ctx, fn intent,
                                                                        name,
                                                                        path,
                                                                        needles ->
      role = atom!(intent["role"], path ++ [:role], needles, ctx)

      unless role in role_names do
        fail!(
          ctx,
          :design_unknown_role,
          path ++ [:role],
          needles ++ [~s("role")],
          "intent #{inspect(name)} uses the unknown role #{inspect(role)}.",
          suggestions: Error.did_you_mean(role, role_names)
        )
      end

      struct(
        IR.Intent,
        [name: name, role: role, location: json_location(ctx, needles)] ++
          docs(intent, path, needles, ctx)
      )
    end)
  end

  # Concepts --------------------------------------------------------------------

  defp concepts(list, ctx) do
    each_named(
      list,
      :concepts,
      ~w(name description guide single_line focus_ring layout states variants sizes exposes) ++
        @concept_properties,
      ctx,
      fn concept, name, path, needles ->
        properties =
          for key <- @concept_properties,
              concept[key] != nil,
              do: {String.to_atom(key), atom!(concept[key], path ++ [key], needles, ctx)}

        struct(
          IR.Concept,
          [
            name: name,
            properties: properties,
            single_line: bool(concept["single_line"]),
            focus_ring: bool(concept["focus_ring"]),
            layout: layout(concept["layout"], path, needles, ctx),
            states: states(concept["states"], path, needles, ctx),
            variants: variants(concept["variants"], path, needles, ctx),
            exposes:
              for(
                step <- list!(concept["exposes"] || [], path ++ [:exposes], needles, ctx),
                do: atom!(step, path ++ [:exposes], needles, ctx)
              ),
            sizes: sizes(concept["sizes"], path, needles, ctx),
            location: json_location(ctx, needles),
            property_locations:
              Map.new(
                @concept_properties,
                &{String.to_atom(&1), json_location(ctx, needles ++ [~s("#{&1}")])}
              )
          ] ++ docs(concept, path, needles, ctx)
        )
      end
    )
  end

  # The box of a concept. Each key takes one of a few keyword values, and
  # `transition` takes the property, a duration and an easing of the scales.
  defp layout(nil, _path, _needles, _ctx), do: []

  defp layout(map, path, needles, ctx) when is_struct(map, Jason.OrderedObject) do
    needles = needles ++ [~s("layout")]
    lpath = path ++ [:layout]
    keys!(map, Map.keys(@concept_layout) ++ ["transition"], lpath, needles, ctx)

    keyword =
      for key <- ~w(display align_items justify_content text_decoration cursor),
          value = map[key],
          value != nil do
        {String.to_atom(key),
         one_of!(
           value,
           Map.fetch!(@concept_layout, key),
           lpath ++ [String.to_atom(key)],
           needles,
           ctx
         )
         |> to_string()}
      end

    transition =
      case map["transition"] do
        nil ->
          []

        t ->
          if object?(t) and is_binary(t["property"]) and is_binary(t["duration"]) and
               is_binary(t["easing"]) do
            keys!(t, ~w(property duration easing), lpath ++ [:transition], needles, ctx)
            [transition: {t["property"], t["duration"], t["easing"]}]
          else
            fail!(
              ctx,
              :design_invalid,
              lpath ++ [:transition],
              needles,
              "#{label(lpath)} `transition` is `{\"property\", \"duration\", \"easing\"}`."
            )
          end
      end

    keyword ++ transition
  end

  defp layout(_other, path, needles, ctx),
    do:
      fail!(
        ctx,
        :design_invalid,
        path ++ [:layout],
        needles,
        "#{label(path)} `layout` is an object."
      )

  defp variants(list, path, needles, ctx) do
    for variant <- list!(list, path ++ [:variants], needles, ctx) do
      needles = needles ++ [~s("variants")]
      object!(variant, path ++ [:variants], needles, ctx)
      name = name!(variant, path ++ [:variants], needles, ctx)
      needles = needles ++ [named(name)]
      vpath = path ++ [:variants, name]

      keys!(
        variant,
        ~w(name description guide role icon prefix fill text border states),
        vpath,
        needles,
        ctx
      )

      text =
        case variant["text"] do
          nil ->
            fail!(
              ctx,
              :design_invalid,
              vpath ++ [:text],
              needles,
              "#{label(vpath)} has no `text`."
            )

          text ->
            color_ref!(text, vpath ++ [:text], needles, ctx)
        end

      struct(
        IR.ConceptVariant,
        [
          name: name,
          fill: color_ref!(variant["fill"] || "none", vpath ++ [:fill], needles, ctx),
          text: text,
          border: color_ref!(variant["border"] || "none", vpath ++ [:border], needles, ctx),
          states: states(variant["states"], vpath, needles, ctx),
          role: variant["role"] && atom!(variant["role"], vpath ++ [:role], needles, ctx),
          icon: variant["icon"],
          prefix: variant["prefix"],
          location: json_location(ctx, needles)
        ] ++ docs(variant, vpath, needles, ctx)
      )
    end
  end

  defp sizes(list, path, needles, ctx) do
    for size <- list!(list, path ++ [:sizes], needles, ctx) do
      needles = needles ++ [~s("sizes")]
      object!(size, path ++ [:sizes], needles, ctx)
      name = name!(size, path ++ [:sizes], needles, ctx)
      needles = needles ++ [named(name)]
      spath = path ++ [:sizes, name]
      keys!(size, ~w(name description guide) ++ @concept_properties, spath, needles, ctx)

      struct(
        IR.ConceptSize,
        [
          name: name,
          properties:
            for(
              key <- @concept_properties,
              size[key] != nil,
              do: {String.to_atom(key), atom!(size[key], spath ++ [key], needles, ctx)}
            ),
          location: json_location(ctx, needles)
        ] ++ docs(size, spath, needles, ctx)
      )
    end
  end

  defp states(list, path, needles, ctx) do
    for state <- list!(list, path ++ [:states], needles, ctx) do
      needles = needles ++ [~s("states")]
      object!(state, path ++ [:states], needles, ctx)
      keys!(state, ~w(name role fill text border cursor), path ++ [:states], needles, ctx)
      name = one_of!(state["name"], @concept_states, path ++ [:states, :name], needles, ctx)
      spath = path ++ [:states, name]

      %IR.ConceptState{
        name: name,
        role: state["role"] && atom!(state["role"], spath ++ [:role], needles, ctx),
        fill: state["fill"] && color_ref!(state["fill"], spath ++ [:fill], needles, ctx),
        text: state["text"] && color_ref!(state["text"], spath ++ [:text], needles, ctx),
        border: state["border"] && color_ref!(state["border"], spath ++ [:border], needles, ctx),
        cursor:
          state["cursor"] &&
            one_of!(
              state["cursor"],
              ~w(not-allowed progress wait default pointer),
              spath ++ [:cursor],
              needles,
              ctx
            )
            |> to_string()
      }
    end
  end

  # A step reference of a concept: "contrast", "none", {"step": "contrast",
  # "alpha": 40}, or {"mix": ["contrast", "surface"], "percent": 15}.
  defp color_ref!(value, path, needles, ctx) do
    case color_ref(value) do
      {:ok, ref} ->
        ref

      :error ->
        fail!(
          ctx,
          :design_invalid,
          path,
          needles,
          "#{label(path)} is #{inspect(value)}, which is not a step reference.",
          fix:
            ~s(use a step name such as "contrast", "none", {"step": "contrast", "alpha": 40} ) <>
              ~s(or {"mix": ["contrast", "surface"], "percent": 15}.)
        )
    end
  end

  defp color_ref(value) when is_binary(value) and value != "", do: {:ok, String.to_atom(value)}

  defp color_ref(value) do
    if object?(value), do: color_object(Map.new(entries(value))), else: :error
  end

  defp color_object(%{"step" => step, "alpha" => alpha})
       when is_binary(step) and is_number(alpha),
       do: {:ok, {String.to_atom(step), alpha}}

  defp color_object(%{"mix" => [a, b], "percent" => pct})
       when is_binary(a) and is_binary(b) and is_number(pct),
       do: {:ok, {:mix, String.to_atom(a), String.to_atom(b), pct}}

  defp color_object(_), do: :error

  # Functions -------------------------------------------------------------------

  defp functions(list, ctx) do
    each_named(
      list,
      :functions,
      ~w(name returns result params media description guide),
      ctx,
      fn f, name, path, needles ->
        struct(
          IR.Function,
          [
            name: name,
            result:
              case f["result"] do
                result when is_binary(result) ->
                  result

                _ ->
                  fail!(
                    ctx,
                    :design_invalid,
                    path ++ [:result],
                    needles,
                    "#{label(path)} has no `result`."
                  )
              end,
            returns: one_of!(f["returns"] || "any", @types, path ++ [:returns], needles, ctx),
            params:
              for param <- list!(f["params"], path ++ [:params], needles, ctx) do
                object!(param, path ++ [:params], needles, ctx)
                keys!(param, ~w(name type default), path ++ [:params], needles, ctx)
                pname = name!(param, path ++ [:params], needles, ctx)

                %IR.Param{
                  name: pname,
                  type:
                    one_of!(param["type"], @types, path ++ [:params, pname, :type], needles, ctx),
                  default:
                    string_or_nil(
                      param["default"],
                      path ++ [:params, pname, :default],
                      needles,
                      ctx
                    )
                }
              end,
            media:
              for media <- list!(f["media"], path ++ [:media], needles, ctx) do
                object!(media, path ++ [:media], needles, ctx)
                keys!(media, ~w(query result), path ++ [:media], needles, ctx)

                {string_or_nil(media["query"], path ++ [:media, :query], needles, ctx),
                 string_or_nil(media["result"], path ++ [:media, :result], needles, ctx)}
              end
          ] ++ docs(f, path, needles, ctx)
        )
      end
    )
  end

  # Structural checks -----------------------------------------------------------

  defp validate_ladder!(design, tints, ctx) do
    names = IR.step_names(design)
    missing = IR.standard_steps() -- names

    if missing != [] do
      fail!(
        ctx,
        :design_unknown_step,
        [:ladder, :steps],
        [~s("ladder"), ~s("steps")],
        "the ladder does not define the steps #{Enum.map_join(missing, ", ", &inspect/1)}.",
        fix: "add a step for each of #{Enum.map_join(IR.standard_steps(), ", ", &inspect/1)}."
      )
    end

    for sep <- design.separations, step <- sep.steps, step not in names do
      fail!(
        ctx,
        :design_unknown_step,
        [:ladder, :separate],
        [~s("ladder"), ~s("separate")],
        "`separate` uses the unknown step #{inspect(step)}.",
        suggestions: Error.did_you_mean(step, names)
      )
    end

    tinted = Enum.flat_map(tints, & &1.steps)

    for t <- tints,
        {field, step} <- Enum.map(t.steps, &{:steps, &1}) ++ [of: t.of, over: t.over],
        problem = tint_problem(field, step, names, tinted) do
      fail!(
        ctx,
        :design_unknown_step,
        [:ladder, :tints, field],
        [~s("ladder"), ~s("tints"), ~s("#{field}")],
        problem,
        suggestions: if(step in names, do: [], else: Error.did_you_mean(step, names))
      )
    end
  end

  defp tint_problem(field, step, names, tinted) do
    cond do
      step not in names ->
        "a tint uses the unknown step #{inspect(step)}."

      field != :steps and step in tinted ->
        "the `#{field}` step #{inspect(step)} of a tint is a tint itself."

      true ->
        nil
    end
  end

  defp validate_themes!(design, ctx) do
    themes = design.themes

    if design.default_theme == :system, do: validate_system!(design, ctx)

    case {design.default_theme, Enum.count(themes, & &1.default)} do
      {:system, 0} ->
        :ok

      {:system, _} ->
        first = Enum.find(themes, & &1.default)

        fail!(
          ctx,
          :design_default_theme,
          [:themes, first.name],
          [~s("themes"), named(first.name)],
          "the design follows the system theme (`\"default_theme\": \"system\"`), but theme #{inspect(first.name)} is also marked as the default.",
          fix: ~s(remove "default": true from the theme, or remove "default_theme".)
        )

      {_, 1} ->
        :ok

      {_, 0} when themes != [] ->
        fail!(
          ctx,
          :design_default_theme,
          [:themes],
          [~s("themes")],
          "the design has no default theme. It needs exactly one.",
          fix: ~s(set "default": true on one theme.)
        )

      {_, count} when themes != [] ->
        # Point at the second default theme: the first one is the intended default.
        second = themes |> Enum.filter(& &1.default) |> Enum.at(1)

        fail!(
          ctx,
          :design_default_theme,
          [:themes, second.name],
          [~s("themes"), named(second.name)],
          "the design has #{count} default themes. It needs exactly one.",
          fix: ~s(set "default": true on one theme.)
        )

      _ ->
        :ok
    end

    role_names = IR.role_names(design)

    for theme <- themes,
        {role, to} <- theme.remaps,
        r <- [role, to],
        r not in role_names do
      fail!(
        ctx,
        :design_unknown_role,
        [:themes, theme.name, :remaps],
        [~s("themes"), named(theme.name), ~s("remaps")],
        "theme #{inspect(theme.name)} remaps the unknown role #{inspect(r)}.",
        suggestions: Error.did_you_mean(r, role_names)
      )
    end
  end

  defp validate_system!(design, ctx) do
    plain = Enum.filter(design.themes, &(&1.remaps == %{} and &1.component_properties == []))

    unless Enum.any?(plain, &(&1.ladder == :light)) and Enum.any?(plain, &(&1.ladder == :dark)) do
      fail!(
        ctx,
        :design_default_theme,
        [:default_theme],
        [~s("default_theme")],
        "the default theme is \"system\", but the design has no plain light and dark themes to follow the platform with.",
        fix: ~s(add a theme with "ladder": "light" and one with "ladder": "dark", with no remaps.)
      )
    end
  end

  # Colors ----------------------------------------------------------------------

  @doc false
  def resolve_colors(%IR{} = design) do
    variants =
      [nil] ++
        for mode <- design.modes, {value, _} <- mode.ladder, do: {mode.name, value}

    for theme <- design.themes, mode <- variants, into: %{} do
      overrides =
        case mode do
          nil ->
            []

          {mode_name, value} ->
            design.modes
            |> Enum.find(&(&1.name == mode_name))
            |> Map.get(:ladder)
            |> Keyword.get(value, [])
        end

      colors =
        for role <- design.roles, step <- design.steps, into: %{} do
          source = Map.get(theme.remaps, role.name, role.name)
          seed = Enum.find(design.roles, &(&1.name == source)).seed

          {{role.name, step.name}, C.ladder(seed, step, &lightness(design, overrides, theme, &1))}
        end

      {{theme.name, mode}, colors}
    end
  end

  defp lightness(design, overrides, theme, name) do
    step = Enum.find(design.steps, &(&1.name == name))

    overrides
    |> Keyword.get(name, [])
    |> Keyword.get(theme.ladder, Map.fetch!(step, theme.ladder))
  end
end
