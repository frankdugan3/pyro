defmodule Pyro.IR.Design do
  @moduledoc """
  The resolved design: ladder, roles, themes, modes, scales, intents, concepts
  and functions.

  `colors` maps `{theme, mode}` to a map of `{role, step}` to `%Color.Oklch{}`.
  `mode` is `nil` for the base colors, or `{mode_name, value}` for a mode value
  that overrides the ladder.
  """

  alias Pyro.IR.Names

  @enforce_keys [:prefix]
  defstruct [
    # The design file, relative to the project root, such as "design.json".
    :source,
    :prefix,
    :theme_attribute,
    # The theme that applies with no attribute: `nil` (the theme with
    # `default: true`) or `:system`, which follows the color scheme of the
    # platform.
    :default_theme,
    css_functions: :expand,
    # The cascade layer that holds Pyro's layers, or nil: `"vendor"` gives
    # `vendor.pyro.tokens` (`layer_root/1`).
    layer: nil,
    steps: [],
    separations: [],
    # The tints of the ladder: `%{steps:, of:, over:, description:, guide:}`.
    tints: [],
    roles: [],
    themes: [],
    modes: [],
    intents: [],
    concepts: [],
    functions: [],
    scales: %{},
    # The documentation of each scale, `%{kind => %{description:, guide:}}`,
    # and of each scale entry, `%{{kind, name} => %{description:, guide:}}`.
    scale_docs: %{},
    entry_docs: %{},
    # The icons, `%{name => %{path: d, description: text}}`.
    icons: %{},
    # The values that the design gives the public motion tokens
    # (`motion_tokens/0`), in their order: `[flash: "info",
    # slide_duration: "base"]`, a role, a duration or an easing of the
    # design. A token that is not here is unset.
    motion: [],
    colors: %{}
  ]

  @motion_tokens [
    flash: %{
      kind: :role,
      description:
        "The glow of an item that another user moved (a `motion`'s `flash`): the accent step of a role."
    },
    flash_duration: %{
      kind: :duration,
      description: "The duration of that glow; the glow lasts three times as long."
    },
    slide_duration: %{
      kind: :duration,
      description: "The duration of the slide of an item to its new place (a `motion`'s `slide`)."
    },
    slide_easing: %{
      kind: :easing,
      description: "The easing of that slide."
    }
  ]

  @doc """
  The name that Pyro's cascade layers start with: the prefix (`pyro.tokens`,
  `pyro.components`), inside the design's `layer` when it has one
  (`vendor.pyro.tokens`).

      iex> Pyro.IR.Design.layer_root(%Pyro.IR.Design{prefix: "pyro"})
      "pyro"
      iex> Pyro.IR.Design.layer_root(%Pyro.IR.Design{prefix: "pyro", layer: "vendor"})
      "vendor.pyro"
  """
  def layer_root(%__MODULE__{prefix: p, layer: nil}), do: p
  def layer_root(%__MODULE__{prefix: p, layer: layer}), do: "#{layer}.#{p}"

  @doc """
  The public motion tokens, `--<prefix>-motion-<name>`: each component's
  `motion` reads them (`Pyro.Motion`), so a theme sets the motion of every
  component in one place. Unset (the default), each component's own choice
  in its `motion` applies. A design sets them in `motion`; any CSS can set
  them too, on the root or on a region. `kind` is what the design's value
  names: a `:role` (its accent step), a `:duration` or an `:easing`.
  """
  def motion_tokens, do: @motion_tokens

  @doc "The CSS value of a motion token that the design sets: a reference to the design's token."
  def motion_value(%__MODULE__{prefix: p}, name, value) do
    case Keyword.fetch!(@motion_tokens, name).kind do
      :role -> "var(--#{p}-color-#{Names.kebab(value)}-accent)"
      :duration -> "var(--#{p}-duration-#{Names.kebab(value)})"
      :easing -> "var(--#{p}-easing-#{Names.kebab(value)})"
    end
  end

  @doc "The fixed color steps, in ladder order."
  def standard_steps,
    do:
      ~w(surface zebra subtle muted hover active selected selected_hover accent contrast contrast_muted)a

  @doc """
  Returns the default theme: the theme whose colors apply with no theme
  attribute. With `"default_theme": "system"`, it is the light theme, and
  `light-dark()` gives the dark colors when the platform prefers them.
  """
  def default_theme(%__MODULE__{themes: themes}),
    do: Enum.find(themes, & &1.default) || Enum.find(themes, &(&1.ladder == :light)) || hd(themes)

  @doc "True when the default theme follows the color scheme of the platform."
  def system_default?(%__MODULE__{default_theme: default}), do: default == :system

  @doc """
  The preferences that a user can choose at runtime: the theme, then each
  mode. Each has the HTML attribute that selects it, its values and its
  default. The default value removes the attribute, so the design default
  applies, or the media query of a mode. A mode with a media query has the
  default value `"system"`. A design with a light and a dark theme has the
  theme value `"system"`, which follows the color scheme of the platform.

      iex> design = %Pyro.IR.Design{prefix: "x", theme_attribute: "data-x-theme",
      ...>   themes: [%Pyro.IR.Design.Theme{name: :light, ladder: :light, default: true}]}
      iex> Pyro.IR.Design.preferences(design)
      [%{name: "theme", attribute: "data-x-theme", default: "light", values: ["light"]}]
  """
  def preferences(%__MODULE__{} = design) do
    theme_names = Enum.map(design.themes, &to_string(&1.name))
    ladders = design.themes |> Enum.map(& &1.ladder) |> Enum.uniq()
    system = if :light in ladders and :dark in ladders, do: ["system"], else: []

    themes =
      if design.themes == [],
        do: [],
        else: [
          %{
            name: "theme",
            attribute: design.theme_attribute,
            default:
              if(system_default?(design),
                do: "system",
                else: to_string(default_theme(design).name)
              ),
            values: theme_names ++ system
          }
        ]

    modes =
      for mode <- design.modes do
        values = Enum.map(mode.values, &Names.kebab/1)

        %{
          name: Names.kebab(mode.name),
          attribute: mode.attribute,
          default: if(mode.media, do: "system", else: hd(values)),
          values: if(mode.media, do: ["system" | values], else: values)
        }
      end

    themes ++ modes
  end

  @doc "Returns the color of `role` and `step` in `theme`, with no mode."
  def color(%__MODULE__{colors: colors}, theme, role, step, mode \\ nil) do
    get_in(colors, [{theme, mode}, {role, step}])
  end

  @doc "Returns the names of every step."
  def step_names(%__MODULE__{steps: steps}), do: Enum.map(steps, & &1.name)

  @doc "Returns the names of every role."
  def role_names(%__MODULE__{roles: roles}), do: Enum.map(roles, & &1.name)

  @doc "Finds a concept by name."
  def concept(%__MODULE__{concepts: concepts}, name), do: Enum.find(concepts, &(&1.name == name))

  @doc "Finds a function by name."
  def function(%__MODULE__{functions: functions}, name),
    do: Enum.find(functions, &(&1.name == name))
end

defmodule Pyro.IR.Design.Step do
  @moduledoc """
  One ladder step with its lightness in each column. `tint` is `nil`, or
  `{of, over}` for a tint: the `of` step laid over a gray at the `over` step
  (`Pyro.Design.Color.tint/4`).
  """
  @enforce_keys [:name, :light, :dark]
  defstruct [:name, :light, :dark, :description, :guide, :location, locations: %{}, tint: nil]
end

defmodule Pyro.IR.Design.Role do
  @moduledoc "A color role with its OKLCH seed."
  @enforce_keys [:name, :seed]
  defstruct [:name, :seed, :description, :guide, :location]
end

defmodule Pyro.IR.Design.Theme do
  @moduledoc "A theme. `remaps` maps a role to the role that supplies its colors."
  @enforce_keys [:name, :ladder]
  defstruct [
    :name,
    :ladder,
    :extends,
    :description,
    :guide,
    :location,
    default: false,
    remaps: %{},
    component_properties: []
  ]
end

defmodule Pyro.IR.Design.Mode do
  @moduledoc "A runtime mode. The first value is the default."
  @enforce_keys [:name, :values]
  defstruct [
    :name,
    :values,
    :media,
    :attribute,
    :description,
    :guide,
    :location,
    scale: [],
    ladder: []
  ]
end

defmodule Pyro.IR.Design.Intent do
  @moduledoc "Maps a meaning to a role."
  @enforce_keys [:name, :role]
  defstruct [:name, :role, :description, :guide, :location]
end

defmodule Pyro.IR.Design.Concept do
  @moduledoc """
  A design concept. `properties` holds the scale names for each owned
  property, such as `radius: :control`.
  """
  @enforce_keys [:name]
  defstruct [
    :name,
    :description,
    :guide,
    :location,
    # The annotation of each property, such as `radius: anno`.
    property_locations: %{},
    properties: [],
    single_line: false,
    focus_ring: false,
    # The box of the concept: `display`, `align_items`, `justify_content`,
    # `text_decoration`, `cursor` and `transition`, as CSS values.
    layout: [],
    states: [],
    variants: [],
    sizes: [],
    # Steps that the component's own `~CSS` reads (`var(--_status-accent)`),
    # beyond those of the variants' colors.
    exposes: []
  ]
end

defmodule Pyro.IR.Design.ConceptSize do
  @moduledoc """
  One size of a concept. `properties` holds the scale name of each property
  that the size sets, such as `block_size: :control_sm`.
  """
  @enforce_keys [:name]
  defstruct [:name, :description, :guide, :location, properties: []]
end

defmodule Pyro.IR.Design.ConceptVariant do
  @moduledoc """
  One look of a concept. A variant with a `role` takes its colors from
  that role, not from the `intent` (a status: `warning` is a meaning
  itself). `icon` and `prefix` are the icon and the hidden prefix of the
  variant ("Warning:"), which templates read with `variant_icon/2` and
  `variant_prefix/2`.
  """
  @enforce_keys [:name]
  defstruct [
    :name,
    :description,
    :guide,
    :location,
    :role,
    :icon,
    :prefix,
    fill: :none,
    text: nil,
    border: :none,
    states: []
  ]
end

defmodule Pyro.IR.Design.ConceptState do
  @moduledoc """
  Colors for one interaction state of a concept. A state with a `role`
  reads that role's steps, not the intent's: an `invalid` field's border
  is the `danger` accent.
  """
  @enforce_keys [:name]
  defstruct [:name, :fill, :text, :border, :cursor, :role]
end

defmodule Pyro.IR.Design.Function do
  @moduledoc """
  A design function. `result` and the `media` results are CSS values that
  read parameters with `var(--name)`.
  """
  @enforce_keys [:name, :result]
  defstruct [
    :name,
    :result,
    :description,
    :guide,
    returns: :any,
    params: [],
    media: [],
    builtin: false
  ]
end

defmodule Pyro.IR.Design.Param do
  @moduledoc "A typed parameter of a design function."
  @enforce_keys [:name, :type]
  defstruct [:name, :type, :default]
end
