defmodule Pyro.Design do
  @moduledoc """
  A design is a JSON file, edited in Pyro Studio's design page (`/design`).
  Components and libraries name it by its path from the project root:

      use Pyro.Library, design: "design.json", components: [...]
      use Pyro.Component, design: "design.json"

  The file is an `@external_resource` of every module that names it, so a
  change recompiles them. `load!/1` reads it into a `%Pyro.IR.Design{}` and
  raises the first error or failed check (`Pyro.Design.Verify`), with the
  line of the file.

  ## The file

  ```json
  {
    "prefix": "pyro",
    "default_theme": "system",
    "ladder": {
      "steps": [{"name": "surface", "light": 99, "dark": 14, "description": "..."}, ...],
      "separate": [{"steps": ["surface", "hover"], "min_delta_l": 2, "description": "..."}],
      "tints": [{"steps": ["subtle", "hover"], "of": "accent", "over": "surface", "description": "..."}]
    },
    "roles": [
      {"name": "primary", "seed": {"l": 0.55, "c": 0.16, "h": 262},
       "description": "...", "guide": "..."}
    ],
    "themes": [
      {"name": "light", "ladder": "light", "description": "...", "guide": "..."},
      {"name": "dark", "ladder": "dark", "description": "...", "guide": "..."}
    ],
    "scales": {
      "space": {"base": "0.25rem", "steps": [0, 1, 2, 4], "description": "..."},
      "radius": {
        "description": "The corner radii.",
        "control": {"value": "0.375rem", "description": "The radius of controls and fields."},
        "pill": {"value": "infinite", "description": "A fully round end."}
      },
      "font_size": {"body": {"value": {"fluid": ["0.95rem", "1.05rem"]}, "description": "..."}}
    },
    "modes": [
      {"name": "density", "values": ["comfortable", "compact"],
       "scale": {"space": {"compact": 0.75}}, "description": "...", "guide": "..."}
    ],
    "intents": [{"name": "confirm", "role": "primary", "description": "...", "guide": "..."}],
    "concepts": [
      {"name": "control", "radius": "control", "focus_ring": true,
       "states": [{"name": "disabled", "text": {"step": "contrast", "alpha": 40}}],
       "variants": [
         {"name": "solid", "fill": "contrast", "text": "surface",
          "states": [{"name": "hover", "fill": {"mix": ["contrast", "surface"], "percent": 15}}],
          "description": "...", "guide": "..."}
       ],
       "sizes": [
         {"name": "md", "block_size": "control", "padding_inline": "control", "font_size": "control",
          "description": "..."},
         {"name": "sm", "block_size": "control_sm", "padding_inline": "control_sm", "font_size": "small",
          "description": "..."}
       ],
       "description": "...", "guide": "..."}
    ],
    "icons": {"plus": {"path": "M12 5v14M5 12h14", "description": "Adds an item."}},
    "motion": {"flash": "info", "slide_duration": "base"},
    "functions": []
  }
  ```

    * `prefix` (required) - the prefix of every generated name.
    * `css_functions` - `"expand"` (the default) or `"native"`: how design
      functions become CSS.
    * `layer` - a cascade layer that holds Pyro's layers (`"vendor"` gives
      `vendor.pyro.tokens`, `vendor.pyro.components`, ...), so an app
      orders Pyro among its own layers (`@layer base, vendor, app;`).
      `tokens.css`, `icons.css` and `components.css` of the design's
      library use it. An app's design (`mix pyro.design`) sets it for its
      own `tokens.css` and `icons.css`; it imports the library's
      `components.css` into the same layer, `@import
      "components.css" layer(vendor);`, which gives
      `vendor.pyro.components`.
    * `theme_attribute` - the attribute that selects a theme. Defaults to
      `data-<prefix>-theme`.
    * `default_theme` - `"system"`: with no theme attribute, the platform's
      color scheme picks the light or the dark theme, and the user
      preference defaults to `system`. Leave it out to make the theme with
      `"default": true` the default; with `"system"`, no theme is marked.
    * `ladder` - the lightness ladder that every role gets. Each step has a
      lightness (0 to 100) for the `light` and the `dark` column. It must
      define the steps of `Pyro.IR.Design.standard_steps/0`. `separate`
      lists steps that appear together and must differ in lightness. A
      `tints` step is the `of` step laid over a gray at the `over` step, with
      the opacity that gives its lightness: a fill behind content.
    * `roles` - the color roles. `seed` is OKLCH (`l` from 0 to 1) or a CSS
      color string; it sets the hue and chroma of the role's steps.
    * `themes` - one has `"default": true`, unless `default_theme` is
      `"system"`. A theme selects a `ladder`
      column, can `extends` another, `remaps` roles (`{"primary": "info"}`)
      and sets themeable component properties (`component_properties`:
      `[{"component": "MyApp.Components.Button", "name": "height",
      "value": "2.75rem"}]`).
    * `scales` - typed value scales: `space` (`base` and `steps`), `radius`,
      `font_size`, `font_weight`, `line_height`, `duration`, `easing`,
      `size`, `width`, `border_width`, `inset`, `shadow` and `z`. Each
      entry is an object with a `value` (in `Pyro.Design.Value.from_json/1`),
      a `description` and an optional `guide`; a scale has an optional
      `description` and `guide` of its own, and `space` documents its base
      and steps once. The density mode scales `space` and `size`, not
      `width`.
    * `modes` - runtime modes, such as density; the first value is the
      default. `scale` multiplies scales for a value, `ladder` overrides
      lightness (`{"more": {"contrast": {"light": 10, "dark": 99}}}`),
      `media` is a media query that also selects the second value.
    * `intents` - meanings mapped to roles. Components pick intents, never
      roles.
    * `concepts` - named parts of the design structure, with the scale
      names they own (`radius`, `block_size`, `padding_inline`,
      `border_width`, `font_size`), `single_line`, `focus_ring`, `states`
      (`hover`, `active`, `pressed`, `selected`, `expanded`,
      `focus_visible`, `disabled`; `pressed`, `selected` and `expanded` match
      `aria-pressed`, `aria-selected` and `aria-expanded` set to `"true"`),
      `variants` and `sizes`. A size sets some of the same properties; the
      first size is the default. A component picks a variant, an intent and
      a size with a prop (`concept :control, size: expr(size)`) or fixes
      them (`concept :control, variant: :ghost`). A step reference is a step
      name, `"none"`, `{"step": ..., "alpha": ...}` or
      `{"mix": [a, b], "percent": ...}`.
    * `icons` - the icons that `icon` props name (`prop :icon, :string,
      icon?: true`): an outline path on a 24 by 24 grid (`path`, the `d` of
      an SVG path) and an optional `description`. A story or a template that
      uses a name that is not here does not compile. The library's design
      ships the icons of its components; an application's design adds its
      own.
    * `motion` - the values of the public motion tokens
      (`Pyro.IR.Design.motion_tokens/0`), which every component's `motion`
      reads: `{"flash": "info", "flash_duration": "slow",
      "slide_duration": "base", "slide_easing": "standard"}`, a role (its
      accent), a duration and an easing of the design. Each is optional;
      unset, each component's own choice applies. They become
      `--<prefix>-motion-flash`, `--<prefix>-motion-flash-duration`,
      `--<prefix>-motion-slide-duration` and `--<prefix>-motion-slide-easing`,
      which any CSS can also set on the root or on a region.
    * `functions` - design functions, emitted as CSS `@function` or
      expanded inline: `name`, `returns`, `result` (CSS that reads
      `var(--param)`), `params` (`name`, `type`, `default`) and `media`
      (`query`, `result`).

  Every role, theme, mode, intent, concept and variant has a `description`
  (one line) and a `guide` (Markdown). Every ladder step, separation, tint,
  scale, scale entry and concept size has a `description` and an optional
  `guide`. The check `missing_documentation` covers them all. The
  descriptions go into `guidelines.md`, the DTCG export (`$description`),
  a comment before each custom property of `tokens.css`, and the design
  page of Studio.

  """

  alias Pyro.Design.Build
  alias Pyro.Design.Verify
  alias Pyro.Dsl.Error

  @doc """
  Reads the design file at `path` (from the project root). Returns
  `{:ok, design, problems}`, where `problems` are the failed checks, or
  `{:error, opts}` for a file that cannot be read or built. Errors and
  problems are in the form of `Pyro.Dsl.Error.build/1`.
  """
  def load(path) when is_binary(path) do
    case File.read(path) do
      {:ok, text} ->
        parse(text, path)

      {:error, reason} ->
        {:error,
         [
           code: :design_invalid,
           module: nil,
           path: [],
           location: Error.source_location(path, 1),
           why: "the design file #{path} cannot be read: #{:file.format_error(reason)}."
         ]}
    end
  end

  @doc """
  Builds a design from the text of a design file. `source` is the path that
  errors name. Returns what `load/1` returns.
  """
  def parse(text, source) when is_binary(text) and is_binary(source) do
    with {:ok, data} <- decode(text, source),
         {:ok, data, layers} <- Pyro.Design.Extend.resolve(data, source, text),
         {:ok, design} <- Build.build(data, source, text, layers) do
      {:ok, design, Verify.problems(design)}
    end
  end

  @doc """
  Decodes the text of a design file, keeping the order of keys
  (`Jason.OrderedObject`). Returns `{:ok, data}` or `{:error, opts}`.
  """
  def decode(text, source \\ "design.json") do
    case Jason.decode(text, objects: :ordered_objects) do
      {:ok, data} ->
        {:ok, data}

      {:error, %Jason.DecodeError{position: position} = error} ->
        line =
          text |> binary_part(0, min(position, byte_size(text))) |> String.split("\n") |> length()

        {:error,
         [
           code: :design_invalid,
           module: nil,
           path: [],
           location: Error.source_location(source, line),
           why: "the design file #{source} is not valid JSON: #{Exception.message(error)}."
         ]}
    end
  end

  @doc """
  Encodes design data (from `decode/2`) as the text of a design file:
  indented JSON with a final newline, so the file diffs well.
  """
  def encode(data), do: Jason.encode!(data, pretty: true) <> "\n"

  @doc """
  The design file at `path` with the designs that it extends merged in,
  as the text of one design file (`encode/1`), or nil when it cannot be
  read. The generated LiveView package ships it (`priv/design.json`), so
  an app's design extends the library by its name (`Pyro.Design.Extend`).
  """
  def resolved(path) do
    with {:ok, text} <- File.read(path),
         {:ok, data} <- decode(text, path),
         {:ok, merged, _layers} <- Pyro.Design.Extend.resolve(data, path, text) do
      encode(merged)
    else
      _ -> nil
    end
  end

  # The texts of the designs that `text` extends, so a change to a base
  # misses the cache.
  defp extends_stamp(text, path) do
    if String.contains?(text, ~s("extends")) do
      with {:ok, data} <- decode(text, path),
           {:ok, _merged, layers} <- Pyro.Design.Extend.resolve(data, path, text) do
        Enum.map(layers, &elem(&1, 1))
      else
        _ -> nil
      end
    end
  end

  @doc """
  Loads the design file at `path` and raises the first error or failed
  check as a DSL error. A loaded design is cached by its text, so the
  components of a library read it once.
  """
  def load!(path) when is_binary(path) do
    text = File.read!(path)
    # A design that extends another depends on that file too. The design
    # records `path` as given (its `source`, which errors name), so a
    # relative and an absolute path are two entries.
    key = {__MODULE__, path, Path.expand(path), :erlang.phash2({text, extends_stamp(text, path)})}

    case :persistent_term.get(key, nil) do
      nil ->
        case parse(text, path) do
          {:ok, design, []} ->
            :persistent_term.put(key, design)
            design

          {:ok, _design, [problem | _]} ->
            Error.raise!(problem)

          {:error, opts} ->
            Error.raise!(opts)
        end

      design ->
        design
    end
  end
end
