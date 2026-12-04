defmodule Pyro.Studio.Design.Schema do
  @moduledoc """
  The shape of a design file (`Pyro.Design`), for the inputs of the design
  page. Every key of the file has a spec here, so every value can be edited
  through an input.

  A spec is a map with a `type`:

    * `:object` - `fields`, a list of `{key, spec}`. A field with
      `optional: true` can be absent.
    * `:list` - `of`, the spec of the items, and `new`, a function of the
      design and the list that builds an item.
    * `:map` - keys chosen by the user: `key` (a spec for the key: `:string`,
      an `:enum` or a `:ref`), `of` (a spec, or a function of the key) and
      `new` (a function of the key and the design). `fields` lists fixed
      keys with their own spec, as in an object (a scale's `description`);
      they are not entries, and no entry can take their name.
    * `:string`, `:text` (Markdown), `:number`, `:boolean`, `:enum`
      (`values`).
    * `:ref` and `:refs` - one or more names from the design (`of`:
      `:steps`, `:roles`, `:themes` or `{:scale, kind}`).
    * `:seed` - an OKLCH color, `:value` - a design value
      (`Pyro.Design.Value.from_json/1`), `:color_ref` - a step reference of a
      concept (`none: true` allows `"none"`).

    * `:preview` - not a key of the file: a picture of the object it sits in,
      from the last build (`kind`: `:role`, `:step`, `:separation`, `:tint`,
      `:icon`).
      Its key starts with `$`.

  `label` names a field in the page; `doc` explains it. A list with
  `item_style: :role` paints each item in the colors of the role it edits.
  """

  # pyro is a dev and test dependency of Studio.
  @compile {:no_warn_undefined, [Pyro.IR.Design]}

  @scale_kinds ~w(space radius font_size font_weight line_height duration easing size width border_width inset shadow z)
  @concept_states ~w(hover active pressed selected expanded focus_visible invalid read_only disabled busy)
  @types ~w(length color number percentage time any)

  @doc "The scale kinds, in file order."
  def scale_kinds, do: @scale_kinds

  @doc "The sections of the page: `{key, label, spec}`."
  def sections do
    [
      {"general", "General", general()},
      {"ladder", "Ladder", ladder()},
      {"roles", "Roles", roles()},
      {"themes", "Themes", themes()},
      {"scales", "Scales", scales()},
      {"modes", "Modes", modes()},
      {"intents", "Intents", intents()},
      {"concepts", "Concepts", concepts()},
      {"icons", "Icons", icons()},
      {"functions", "Functions", functions()},
      {"motion", "Motion", motion()}
    ]
  end

  @doc """
  The spec of the whole file. The `general` section is the top-level keys
  that are not a section of their own.
  """
  def root do
    general_fields = general().fields

    section_fields =
      for {key, _label, spec} <- sections(),
          key != "general",
          do: {key, Map.put(spec, :optional, true)}

    %{type: :object, fields: general_fields ++ section_fields}
  end

  @doc """
  The spec at `path` of the file (keys and list indexes), or nil. `data` is
  the design: a shadow value is a list with a spec of its own.
  """
  def at(path, data), do: at(root(), path, data)

  defp at(spec, [], _value), do: spec

  defp at(%{type: :value}, path, value) when is_list(value), do: at(shadow(), path, value)

  defp at(%{type: :object, fields: fields}, [key | rest], value) when is_binary(key) do
    case List.keyfind(fields, key, 0) do
      {_, spec} -> at(spec, rest, get(value, [key]))
      nil -> nil
    end
  end

  defp at(%{type: :list, of: of}, [index | rest], value) when is_integer(index),
    do: at(of, rest, get(value, [index]))

  defp at(%{type: :map} = spec, [key | rest], value) when is_binary(key),
    do: at(map_spec(spec, key), rest, get(value, [key]))

  defp at(_spec, _path, _value), do: nil

  @doc """
  The spec of the value at `key` of a `:map` spec: a fixed field, or an
  entry (`of`).
  """
  def map_spec(%{type: :map, of: of} = spec, key) do
    case List.keyfind(Map.get(spec, :fields, []), key, 0) do
      {_, field} -> field
      nil -> if is_function(of), do: of.(key), else: of
    end
  end

  @doc "The fixed keys of a `:map` spec."
  def fixed_keys(spec), do: spec |> Map.get(:fields, []) |> Enum.map(&elem(&1, 0))

  @doc "The spec of a shadow value: a list of layers."
  def shadow do
    %{
      type: :list,
      label: "Layers",
      new: fn _data, _list ->
        object(
          x: 0,
          y: "4px",
          blur: "16px",
          spread: 0,
          color: object(role: "neutral", step: "contrast", alpha: 18)
        )
      end,
      of: %{
        type: :object,
        fields: [
          {"x", %{type: :value, label: "X"}},
          {"y", %{type: :value, label: "Y"}},
          {"blur", %{type: :value, label: "Blur"}},
          {"spread", %{type: :value, label: "Spread"}},
          {"color",
           %{
             type: :object,
             label: "Color",
             fields: [
               {"role", %{type: :ref, of: :roles, label: "Role"}},
               {"step", %{type: :ref, of: :steps, label: "Step"}},
               {"alpha", %{type: :number, min: 0, max: 100, step: 1, label: "Alpha (%)"}}
             ]
           }}
        ]
      }
    }
  end

  # Shared pieces ---------------------------------------------------------------

  defp name, do: %{type: :string, label: "Name", doc: "Lowercase, with underscores."}

  defp docs do
    [
      {"description", %{type: :string, label: "Description", doc: "A one-line summary."}},
      {"guide", %{type: :text, label: "Guide", doc: "When to use it, in Markdown."}}
    ]
  end

  # The documentation of a design value: a required one-line description and
  # an optional guide.
  defp value_docs do
    [
      {"description",
       %{type: :string, label: "Description", doc: "A one-line summary of what the value is for."}},
      {"guide",
       %{type: :text, optional: true, label: "Guide", doc: "When to use it, in Markdown."}}
    ]
  end

  defp lightness(label),
    do: %{type: :number, label: label, min: 0, max: 100, step: 0.5, doc: "Lightness, 0 to 100."}

  # Sections --------------------------------------------------------------------

  defp general do
    %{
      type: :object,
      fields: [
        {"extends",
         %{
           type: :string,
           optional: true,
           label: "Extends",
           doc:
             "The design that this one extends: a package with a `design.json`, or a path to a design file. The page marks what is inherited; change a value to override it."
         }},
        {"prefix", %{type: :string, label: "Prefix", doc: "The prefix of every generated name."}},
        {"layer",
         %{
           type: :string,
           optional: true,
           label: "Cascade layer",
           doc:
             "A cascade layer that holds Pyro's layers: `vendor` gives `vendor.pyro.tokens`, `vendor.pyro.components`, ..."
         }},
        {"css_functions",
         %{
           type: :enum,
           values: ~w(expand native),
           optional: true,
           label: "CSS functions",
           doc: "How design functions become CSS: expanded inline, or native `@function`."
         }},
        {"theme_attribute",
         %{
           type: :string,
           optional: true,
           label: "Theme attribute",
           doc: "The attribute that selects a theme. Defaults to `data-<prefix>-theme`."
         }},
        {"default_theme",
         %{
           type: :enum,
           values: ~w(system),
           optional: true,
           label: "Default theme",
           doc:
             "`system` follows the platform's color scheme; no theme is then marked as the default. Without it, the theme marked as the default applies."
         }}
      ]
    }
  end

  defp ladder do
    %{
      type: :object,
      fields: [
        {"steps",
         %{
           type: :list,
           label: "Steps",
           new: &new_named(&1, &2, "step", light: 50, dark: 50, description: ""),
           of: %{
             type: :object,
             fields:
               [
                 {"name", name()},
                 {"light", lightness("Light")},
                 {"dark", lightness("Dark")}
               ] ++ value_docs() ++ [{"$preview", %{type: :preview, kind: :step}}]
           }
         }},
        {"separate",
         %{
           type: :list,
           optional: true,
           label: "Separations",
           doc: "Steps that appear together and must differ in lightness.",
           new: fn _data, _list -> object(steps: [], min_delta_l: 2, description: "") end,
           of: %{
             type: :object,
             fields:
               [
                 {"steps", %{type: :refs, of: :steps, label: "Steps"}},
                 {"min_delta_l",
                  %{
                    type: :number,
                    label: "Minimum difference",
                    min: 0,
                    max: 100,
                    step: 0.5,
                    optional: true
                  }}
               ] ++ value_docs() ++ [{"$preview", %{type: :preview, kind: :separation}}]
           }
         }},
        {"tints",
         %{
           type: :list,
           optional: true,
           label: "Tints",
           doc:
             "Steps that are the `of` step laid over a gray at the `over` step: fills behind content.",
           new: fn _data, _list ->
             object(steps: [], of: "accent", over: "surface", description: "")
           end,
           of: %{
             type: :object,
             fields:
               [
                 {"steps", %{type: :refs, of: :steps, label: "Steps"}},
                 {"of", %{type: :ref, of: :steps, label: "Of", optional: true}},
                 {"over", %{type: :ref, of: :steps, label: "Over", optional: true}}
               ] ++ value_docs() ++ [{"$preview", %{type: :preview, kind: :tint}}]
           }
         }}
      ]
    }
  end

  defp roles do
    %{
      type: :list,
      label: "Roles",
      item_style: :role,
      new:
        &new_named(&1, &2, "role",
          seed: object(l: 0.6, c: 0.1, h: 250),
          description: "",
          guide: ""
        ),
      of: %{
        type: :object,
        fields:
          [
            {"name", name()},
            {"seed", %{type: :seed, label: "Seed"}},
            {"$preview", %{type: :preview, kind: :role}}
          ] ++ docs()
      }
    }
  end

  defp themes do
    %{
      type: :list,
      label: "Themes",
      new: &new_named(&1, &2, "theme", ladder: "light", description: "", guide: ""),
      of: %{
        type: :object,
        fields:
          [
            {"name", name()},
            {"ladder",
             %{type: :enum, values: ~w(light dark), optional: true, label: "Ladder column"}},
            {"extends", %{type: :ref, of: :themes, optional: true, label: "Extends"}},
            {"default",
             %{
               type: :boolean,
               optional: true,
               label: "Default",
               doc:
                 "The theme that applies on `:root`. Mark one, or set the default theme to `system` in General."
             }}
          ] ++
            docs() ++
            [
              {"remaps",
               %{
                 type: :map,
                 optional: true,
                 label: "Remaps",
                 doc: "Use the colors of another role for a role.",
                 key: %{type: :ref, of: :roles},
                 of: %{type: :ref, of: :roles},
                 new: fn _key, data -> first_name(data, ["roles"]) end
               }},
              {"component_properties",
               %{
                 type: :list,
                 optional: true,
                 label: "Component properties",
                 doc: "Themeable custom properties of components, set in this theme.",
                 new: fn _data, _list -> object(component: "", name: "", value: 0) end,
                 of: %{
                   type: :object,
                   fields: [
                     {"component",
                      %{
                        type: :string,
                        label: "Component",
                        doc: "The module, such as `MyApp.Components.Button`."
                      }},
                     {"name", %{type: :string, label: "Property"}},
                     {"value", %{type: :value, label: "Value"}}
                   ]
                 }
               }}
            ]
      }
    }
  end

  defp scales do
    %{
      type: :map,
      label: "Scales",
      key: %{type: :enum, values: @scale_kinds},
      of: &scale/1,
      new: fn kind, _data -> new_scale(kind) end
    }
  end

  # The documentation of a scale: both optional, so a new scale has none.
  defp scale_docs do
    [
      {"description",
       %{type: :string, optional: true, label: "Description", doc: "What the scale is for."}},
      {"guide",
       %{type: :text, optional: true, label: "Guide", doc: "When to use it, in Markdown."}}
    ]
  end

  defp scale("space") do
    %{
      type: :object,
      fields:
        [
          {"base", %{type: :value, label: "Base"}},
          {"steps",
           %{
             type: :list,
             label: "Steps",
             doc: "Multiples of the base.",
             new: fn _data, _list -> 0 end,
             of: %{type: :number, step: 0.25}
           }}
        ] ++ scale_docs()
    }
  end

  defp scale(kind) do
    %{
      type: :map,
      key: %{type: :string},
      fields: scale_docs(),
      of: %{
        type: :object,
        fields: [{"value", %{type: :value, label: "Value"}}] ++ value_docs()
      },
      new: fn _key, _data -> new_entry(kind) end
    }
  end

  defp new_scale("space"), do: object(base: "0.25rem", steps: [0, 1, 2])
  defp new_scale(_kind), do: object([])

  defp new_entry(kind), do: object(value: new_value(kind), description: "")

  defp new_value(kind) when kind in ~w(line_height z), do: 1
  defp new_value("font_weight"), do: 400
  defp new_value("duration"), do: "100ms"
  defp new_value("easing"), do: "ease"

  defp new_value("shadow"),
    do: [
      object(
        x: 0,
        y: "4px",
        blur: "16px",
        spread: 0,
        color: object(role: "neutral", step: "contrast", alpha: 18)
      )
    ]

  defp new_value(_kind), do: "1rem"

  defp modes do
    %{
      type: :list,
      label: "Modes",
      new: &new_named(&1, &2, "mode", values: ["standard", "other"], description: "", guide: ""),
      of: %{
        type: :object,
        fields:
          [
            {"name", name()},
            {"values",
             %{
               type: :list,
               label: "Values",
               doc: "The first value is the default.",
               new: fn _data, _list -> "value" end,
               of: %{type: :string}
             }},
            {"media",
             %{
               type: :string,
               optional: true,
               label: "Media query",
               doc: "A media query that also selects the second value."
             }},
            {"attribute",
             %{
               type: :string,
               optional: true,
               label: "Attribute",
               doc: "Defaults to `data-<prefix>-<name>`."
             }},
            {"scale",
             %{
               type: :map,
               optional: true,
               label: "Scale multipliers",
               key: %{type: :enum, values: @scale_kinds},
               new: fn _kind, _data -> object([]) end,
               of: %{
                 type: :map,
                 key: %{type: :string, doc: "A value of the mode."},
                 new: fn _value, _data -> 1 end,
                 of: %{type: :number, step: 0.05}
               }
             }},
            {"ladder",
             %{
               type: :map,
               optional: true,
               label: "Ladder overrides",
               key: %{type: :string, doc: "A value of the mode."},
               new: fn _value, _data -> object([]) end,
               of: %{
                 type: :map,
                 key: %{type: :ref, of: :steps},
                 new: fn _step, _data -> object(light: 50, dark: 50) end,
                 of: %{
                   type: :object,
                   fields: [
                     {"light", Map.put(lightness("Light"), :optional, true)},
                     {"dark", Map.put(lightness("Dark"), :optional, true)}
                   ]
                 }
               }
             }}
          ] ++ docs()
      }
    }
  end

  defp intents do
    %{
      type: :list,
      label: "Intents",
      new:
        &new_named(&1, &2, "intent", role: first_name(&1, ["roles"]), description: "", guide: ""),
      of: %{
        type: :object,
        fields: [{"name", name()}, {"role", %{type: :ref, of: :roles, label: "Role"}}] ++ docs()
      }
    }
  end

  defp concept_sizes do
    property = fn key, scale, label ->
      {key, %{type: :ref, of: {:scale, scale}, optional: true, label: label}}
    end

    %{
      type: :list,
      optional: true,
      label: "Sizes",
      doc:
        "The sizes that a component picks with `size:`. The first one is the default. A size sets the properties it names.",
      new: &new_named(&1, &2, "size", description: ""),
      of: %{
        type: :object,
        fields:
          [
            {"name", name()},
            property.("block_size", "size", "Block size"),
            property.("padding_inline", "inset", "Inline padding"),
            property.("font_size", "font_size", "Font size"),
            property.("radius", "radius", "Radius"),
            property.("border_width", "border_width", "Border width"),
            property.("gap", "space", "Gap")
          ] ++ value_docs()
      }
    }
  end

  defp icons do
    %{
      type: :map,
      label: "Icons",
      doc:
        "Outline icons on a 24 by 24 grid, drawn with the text color. The name is what `icon` props take; an unknown name is a compile error.",
      key: %{type: :string, doc: "Lowercase letters, digits and dashes."},
      of: %{
        type: :object,
        fields: [
          {"path", %{type: :string, label: "Path", doc: "The `d` of the SVG path."}},
          {"description",
           %{type: :string, optional: true, label: "Description", doc: "What the icon shows."}},
          {"guide", %{type: :text, optional: true, label: "Guide", doc: "When to use it."}},
          {"$preview", %{type: :preview, kind: :icon}}
        ]
      },
      new: fn _key, _data -> object(path: "M12 5v14M5 12h14") end
    }
  end

  defp concept_state do
    %{
      type: :object,
      fields: [
        {"name", %{type: :enum, values: @concept_states, label: "State"}},
        {"role", %{type: :ref, of: :roles, optional: true, label: "Role"}},
        {"fill", %{type: :color_ref, optional: true, label: "Fill"}},
        {"text", %{type: :color_ref, optional: true, label: "Text"}},
        {"border", %{type: :color_ref, optional: true, label: "Border"}},
        {"cursor",
         %{
           type: :enum,
           values: ~w(not-allowed progress wait default pointer),
           optional: true,
           label: "Cursor"
         }}
      ]
    }
  end

  # The box of a concept's part, as `Pyro.Design.Build` reads it.
  defp concept_layout do
    enum = fn key, values, label ->
      {key, %{type: :enum, values: values, optional: true, label: label}}
    end

    %{
      type: :object,
      optional: true,
      label: "Layout",
      doc:
        "The box of every part that takes the concept: display, alignment, cursor and the transition of its state colors.",
      fields: [
        enum.("display", ~w(inline-flex flex inline-block block inline-grid grid), "Display"),
        enum.("align_items", ~w(center start end baseline stretch), "Align items"),
        enum.("justify_content", ~w(center start end space-between), "Justify content"),
        enum.("text_decoration", ~w(none underline), "Text decoration"),
        enum.("cursor", ~w(pointer default text), "Cursor"),
        {"transition",
         %{
           type: :object,
           optional: true,
           label: "Transition",
           fields: [
             {"property", %{type: :string, label: "Property"}},
             {"duration", %{type: :ref, of: {:scale, "duration"}, label: "Duration"}},
             {"easing", %{type: :ref, of: {:scale, "easing"}, label: "Easing"}}
           ]
         }}
      ]
    }
  end

  defp states do
    %{
      type: :list,
      optional: true,
      label: "States",
      new: fn _data, _list -> object(name: "hover") end,
      of: concept_state()
    }
  end

  defp concepts do
    property = fn key, scale, label ->
      {key, %{type: :ref, of: {:scale, scale}, optional: true, label: label}}
    end

    %{
      type: :list,
      label: "Concepts",
      new: &new_named(&1, &2, "concept", description: "", guide: "", variants: []),
      of: %{
        type: :object,
        fields:
          [{"name", name()}] ++
            docs() ++
            [
              property.("radius", "radius", "Radius"),
              property.("block_size", "size", "Block size"),
              property.("padding_inline", "inset", "Inline padding"),
              property.("border_width", "border_width", "Border width"),
              property.("font_size", "font_size", "Font size"),
              property.("gap", "space", "Gap"),
              {"single_line", %{type: :boolean, optional: true, label: "Single line"}},
              {"focus_ring", %{type: :boolean, optional: true, label: "Focus ring"}},
              {"layout", concept_layout()},
              {"states", states()},
              {"exposes",
               %{
                 type: :list,
                 optional: true,
                 label: "Exposed steps",
                 doc: "Steps that a component's style reads, such as `accent`.",
                 of: %{type: :string}
               }},
              {"variants",
               %{
                 type: :list,
                 optional: true,
                 label: "Variants",
                 new: &new_named(&1, &2, "variant", text: "contrast", description: "", guide: ""),
                 of: %{
                   type: :object,
                   fields:
                     [{"name", name()}] ++
                       docs() ++
                       [
                         {"role",
                          %{
                            type: :string,
                            optional: true,
                            label: "Role",
                            doc:
                              "The role whose colors the variant takes, instead of the intent's."
                          }},
                         {"icon", %{type: :string, optional: true, label: "Icon"}},
                         {"prefix",
                          %{
                            type: :string,
                            optional: true,
                            label: "Prefix",
                            doc: "The hidden prefix of the variant, such as \"Warning:\"."
                          }},
                         {"fill", %{type: :color_ref, none: true, optional: true, label: "Fill"}},
                         {"text", %{type: :color_ref, label: "Text"}},
                         {"border",
                          %{type: :color_ref, none: true, optional: true, label: "Border"}},
                         {"states", states()}
                       ]
                 }
               }},
              {"sizes", concept_sizes()}
            ]
      }
    }
  end

  defp functions do
    %{
      type: :list,
      label: "Functions",
      new:
        &new_named(&1, &2, "function", returns: "any", result: "0", description: "", guide: ""),
      of: %{
        type: :object,
        fields:
          [
            {"name", %{type: :string, label: "Name", doc: "Without `--`."}},
            {"returns", %{type: :enum, values: @types, optional: true, label: "Returns"}},
            {"result",
             %{type: :string, label: "Result", doc: "A CSS value that reads `var(--param)`."}},
            {"params",
             %{
               type: :list,
               optional: true,
               label: "Parameters",
               new: &new_named(&1, &2, "param", type: "any"),
               of: %{
                 type: :object,
                 fields: [
                   {"name", name()},
                   {"type", %{type: :enum, values: @types, label: "Type"}},
                   {"default",
                    %{type: :string, optional: true, label: "Default", doc: "A CSS value."}}
                 ]
               }
             }},
            {"media",
             %{
               type: :list,
               optional: true,
               label: "Media results",
               doc: "A different result while a media query matches.",
               new: fn _data, _list ->
                 object(query: "(prefers-reduced-motion: reduce)", result: "0")
               end,
               of: %{
                 type: :object,
                 fields: [
                   {"query", %{type: :string, label: "Query"}},
                   {"result", %{type: :string, label: "Result"}}
                 ]
               }
             }}
          ] ++ docs()
      }
    }
  end

  # The public motion tokens (`Pyro.IR.Design.motion_tokens/0`): each names
  # a role (its accent), a duration or an easing of the design.
  defp motion do
    fields =
      for {name, %{kind: kind} = token} <- motion_tokens() do
        of =
          case kind do
            :role -> :roles
            kind -> {:scale, Atom.to_string(kind)}
          end

        label = name |> Atom.to_string() |> String.replace("_", " ") |> String.capitalize()

        {Atom.to_string(name),
         %{type: :ref, of: of, optional: true, label: label, doc: token[:description]}}
      end

    %{
      type: :object,
      doc:
        "The motion of every component: what each component's `motion` reads. Unset, each component's own choice applies.",
      fields: fields
    }
  end

  defp motion_tokens do
    if Code.ensure_loaded?(Pyro.IR.Design), do: Pyro.IR.Design.motion_tokens(), else: []
  end

  # New values ------------------------------------------------------------------

  @doc false
  def object(pairs),
    do: %Jason.OrderedObject{values: Enum.map(pairs, fn {k, v} -> {to_string(k), v} end)}

  # A new named object, with a name that the list does not have yet.
  defp new_named(_data, list, base, fields) do
    names = list |> List.wrap() |> Enum.map(&get(&1, ["name"]))

    name =
      Enum.find(Stream.map(Stream.iterate(1, &(&1 + 1)), &"#{base}_#{&1}"), &(&1 not in names))

    object([name: name] ++ fields)
  end

  defp first_name(data, path) do
    case get(data, path) do
      [first | _] -> get(first, ["name"])
      _ -> ""
    end
  end

  @doc "The value at `path` of the data, or nil."
  def get(value, []), do: value
  def get(%Jason.OrderedObject{} = o, [key | rest]), do: get(o[key], rest)

  def get(list, [index | rest]) when is_list(list) and is_integer(index),
    do: get(Enum.at(list, index), rest)

  def get(_value, _path), do: nil
end
