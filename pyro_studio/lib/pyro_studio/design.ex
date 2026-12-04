defmodule Pyro.Studio.Design do
  @moduledoc """
  The design page's model: the library's design file (`Pyro.Design`), drafts
  of it, and saving.

  A draft is the decoded file (`Pyro.Design.decode/2`, which keeps the key
  order). The page changes it with `set/3`, `add/3`, `remove/2` and
  `move/4`, by the specs of `Pyro.Studio.Design.Schema`, or replaces it
  with edited JSON, and builds it with
  `Pyro.Design.parse/2` after every change, so the page shows what the
  generator would build before anything is written. `save/2` writes the
  draft (`Pyro.Design.encode/1`) and asks the generator for a run
  (`Pyro.Studio.Generator`), which updates `dist/`.

  The file is `config :pyro_studio, :design_path`, or else `design.json` in
  the library's project.
  """

  # pyro is a dev and test dependency of Studio; without it, `decode/1` says so.
  @compile {:no_warn_undefined,
            [
              Pyro.Design,
              Pyro.Design.Color,
              Pyro.Design.Value,
              Pyro.Design.Verify,
              Pyro.Dsl.Error
            ]}

  alias Jason.OrderedObject
  alias Pyro.Design.Color
  alias Pyro.Design.Value
  alias Pyro.Design.Verify
  alias Pyro.Dsl.Error
  alias Pyro.Studio.Design.Schema
  alias Pyro.Studio.Generator

  @doc "The path of the design file."
  def source_path do
    case Application.get_env(:pyro_studio, :design_path) do
      nil -> Path.join(Application.get_env(:pyro_studio, :library_path, "."), "design.json")
      path -> Path.expand(path)
    end
  end

  @doc "Reads the design file. Returns `{:ok, path, text}` or `{:error, reason}`."
  def read do
    path = source_path()

    with {:ok, text} <- File.read(path), do: {:ok, path, text}
  end

  @doc """
  Decodes the text of a design file. Returns `{:ok, data}` or
  `{:error, message}`.
  """
  def decode(text) do
    if Code.ensure_loaded?(Pyro.Design) do
      case Pyro.Design.decode(text) do
        {:ok, data} -> {:ok, data}
        {:error, opts} -> {:error, message(opts)}
      end
    else
      {:error, "Studio was built without pyro, so it cannot read a design."}
    end
  end

  @doc "The text of a draft, as `save/2` writes it."
  def encode(data), do: Pyro.Design.encode(data)

  @doc """
  Builds a draft. Returns `{:ok, view}`, where `view` is what the page shows
  (see `view/2`), or `{:error, message}` for a design that cannot be built.
  `source` is the path that messages name.
  """
  def build(data, source \\ "design.json") do
    case Pyro.Design.parse(encode(data), source) do
      {:ok, ir, problems} -> {:ok, view(ir, Enum.map(problems, &message/1))}
      {:error, opts} -> {:error, message(opts)}
    end
  end

  defp message(opts), do: opts |> Error.build() |> Exception.message()

  @doc """
  Writes the draft when the file still holds `loaded` (the text the page
  started from), then asks the generator for a run. Returns `:ok`,
  `{:error, :conflict}` (the file changed on disk) or `{:error, reason}`.
  """
  def save(data, loaded) do
    with {:ok, path, current} <- read(),
         :ok <- if(current == loaded, do: :ok, else: {:error, :conflict}),
         :ok <- File.write(path, encode(data)) do
      Generator.request()
      :ok
    end
  end

  # Edits -----------------------------------------------------------------------
  #
  # A path is a list of keys and list indexes, such as ["roles", 1, "seed"].
  # `set/3` converts the params of an input by the spec at the path
  # (`Pyro.Studio.Design.Schema`), so the page sends only raw input values.

  @doc """
  Sets the value at `path` from the params of its input. An empty optional
  input removes the key. Renaming a step, a role or a theme renames every
  reference to it (`rename/4`). Returns `{:ok, data}` or `{:error, reason}`.
  """
  def set(data, path, params) do
    with %{} = spec <- Schema.at(path, data) || {:error, {:unknown_path, path}},
         {:ok, value} <- convert(spec, params) do
      case value do
        :remove -> {:ok, delete_at(data, path)}
        value -> {:ok, data |> put_at(path, value) |> rename_refs(data, path, value)}
      end
    end
  end

  # The lists whose item names other values refer to.
  @named %{["ladder", "steps"] => :steps, ["roles"] => :roles, ["themes"] => :themes}

  defp rename_refs(new_data, old_data, path, new_name) do
    with {list, [index, "name"]} when is_integer(index) <- Enum.split(path, -2),
         {:ok, kind} <- Map.fetch(@named, list),
         old when is_binary(old) and old != new_name <- Schema.get(old_data, path),
         names = new_data |> Schema.get(list) |> Enum.map(&Schema.get(&1, ["name"])),
         false <- old in names do
      rename(new_data, kind, old, new_name)
    else
      _ -> new_data
    end
  end

  @doc """
  Renames every reference to the `kind` name `old` (`:steps`, `:roles` or
  `:themes`) to `new`: refs, lists of refs, the steps of step references and
  of shadows, and map keys that name one (remaps, mode ladder overrides).
  """
  def rename(data, kind, old, new), do: walk(Schema.root(), data, &swap(&1, &2, kind, old, new))

  # Applies `fun.(spec, value)` to every value that the spec describes, from
  # the leaves up, so `fun` sees values and map keys.
  defp walk(%{type: :object, fields: fields}, %OrderedObject{} = object, fun) do
    values =
      Enum.map(object.values, fn {key, value} ->
        case List.keyfind(fields, key, 0) do
          {_, spec} -> {key, walk(spec, value, fun)}
          nil -> {key, value}
        end
      end)

    fun.(nil, %{object | values: values})
  end

  defp walk(%{type: :list, of: of} = spec, list, fun) when is_list(list),
    do: fun.(spec, Enum.map(list, &walk(of, &1, fun)))

  defp walk(%{type: :map} = spec, %OrderedObject{} = object, fun) do
    values =
      Enum.map(object.values, fn {key, value} ->
        {key, walk(Schema.map_spec(spec, key), value, fun)}
      end)

    fun.(spec, %{object | values: values})
  end

  defp walk(%{type: :value}, list, fun) when is_list(list), do: walk(Schema.shadow(), list, fun)
  defp walk(spec, value, fun), do: fun.(spec, value)

  defp swap(%{type: :ref, of: kind}, old, kind, old, new), do: new

  defp swap(%{type: :refs, of: kind}, list, kind, old, new) when is_list(list),
    do: Enum.map(list, &if(&1 == old, do: new, else: &1))

  defp swap(%{type: :color_ref}, value, :steps, old, new), do: swap_step(value, old, new)

  defp swap(
         %{type: :map, key: %{type: :ref, of: kind}},
         %OrderedObject{} = object,
         kind,
         old,
         new
       ),
       do: %{
         object
         | values: Enum.map(object.values, fn {k, v} -> {if(k == old, do: new, else: k), v} end)
       }

  defp swap(_spec, value, _kind, _old, _new), do: value

  defp swap_step(old, old, new), do: new

  defp swap_step(%OrderedObject{} = object, old, new) do
    replace = fn name -> if name == old, do: new, else: name end

    cond do
      is_binary(object["step"]) -> put(object, "step", replace.(object["step"]))
      is_list(object["mix"]) -> put(object, "mix", Enum.map(object["mix"], replace))
      true -> object
    end
  end

  defp swap_step(value, _old, _new), do: value

  @doc """
  Adds an item to the list at `path`, or the entry `key` to the map at
  `path`, with the spec's new value. A missing list or map is created.
  """
  def add(data, path, key \\ nil) do
    case Schema.at(path, data) do
      %{type: :list, new: new} ->
        list = Schema.get(data, path) || []
        {:ok, put_at(data, path, list ++ [new.(data, list)])}

      %{type: :map, new: new} = spec ->
        with {:ok, key} <- map_key(spec, key, Schema.get(data, path)) do
          map = Schema.get(data, path) || Schema.object([])
          {:ok, put_at(data, path, put(map, key, new.(key, data)))}
        end

      _ ->
        {:error, {:unknown_path, path}}
    end
  end

  defp map_key(spec, key, map) do
    key = if is_binary(key), do: String.trim(key), else: ""
    keys = if map, do: Enum.map(map.values, &elem(&1, 0)), else: []

    cond do
      key == "" -> {:error, :empty_key}
      key in Schema.fixed_keys(spec) -> {:error, {:reserved_key, key}}
      key in keys -> {:error, {:duplicate_key, key}}
      spec.key.type == :enum and key not in spec.key.values -> {:error, {:invalid_key, key}}
      true -> {:ok, key}
    end
  end

  @doc "Removes the value at `path`."
  def remove(data, path), do: {:ok, delete_at(data, path)}

  @doc """
  Moves the item at index `from` of the list at `path` to index `to` (its
  index after the move). Indexes outside the list leave it as it is.
  """
  def move(data, path, from, to) when is_integer(from) and is_integer(to) do
    with list when is_list(list) <- Schema.get(data, path),
         true <- from in 0..(length(list) - 1)//1 and to in 0..(length(list) - 1)//1 do
      item = Enum.at(list, from)
      {:ok, put_at(data, path, list |> List.delete_at(from) |> List.insert_at(to, item))}
    else
      _ -> {:ok, data}
    end
  end

  @doc false
  def put_at(_value, [], new), do: new

  def put_at(%OrderedObject{} = object, [key | rest], new),
    do: put(object, key, put_at(object[key] || container(rest), rest, new))

  def put_at(nil, [key | _] = path, new) when is_binary(key),
    do: put_at(Schema.object([]), path, new)

  def put_at(list, [index | rest], new) when is_list(list) and is_integer(index),
    do: List.update_at(list, index, &put_at(&1, rest, new))

  defp container([key | _]) when is_binary(key), do: Schema.object([])
  defp container([index | _]) when is_integer(index), do: []
  defp container([]), do: nil

  @doc false
  def delete_at(%OrderedObject{values: values} = object, [key]),
    do: %{object | values: List.keydelete(values, key, 0)}

  def delete_at(list, [index]) when is_list(list) and is_integer(index),
    do: List.delete_at(list, index)

  def delete_at(%OrderedObject{} = object, [key | rest]) do
    case object[key] do
      nil -> object
      inner -> put(object, key, delete_at(inner, rest))
    end
  end

  def delete_at(list, [index | rest]) when is_list(list),
    do: List.update_at(list, index, &delete_at(&1, rest))

  def delete_at(value, _path), do: value

  # Replaces the value of `key`, or appends it.
  defp put(%OrderedObject{values: values} = object, key, value) do
    if List.keymember?(values, key, 0),
      do: %{object | values: List.keystore(values, key, 0, {key, value})},
      else: %{object | values: values ++ [{key, value}]}
  end

  # Inputs ----------------------------------------------------------------------

  @length_units ~w(rem em px ch ex vw vh vi vb cqi cqb lh rlh)
  @time_units ~w(ms s)
  @easings ~w(linear ease ease_in ease_out ease_in_out)

  @doc "The units of a length value."
  def length_units, do: @length_units
  @doc "The units of a time value."
  def time_units, do: @time_units
  @doc "The named easings."
  def easings, do: @easings

  defp blank?(params), do: String.trim(params["value"] || "") == ""

  defp convert(%{optional: true, type: type} = _spec, params)
       when type in [:string, :text, :number, :enum, :ref] and is_map(params) do
    if blank?(params), do: {:ok, :remove}, else: convert_value(type, params)
  end

  defp convert(%{type: type} = spec, params), do: convert_value(type, params, spec)

  defp convert_value(type, params, spec \\ %{})

  defp convert_value(type, %{"value" => v}, _spec) when type in [:string, :text], do: {:ok, v}
  defp convert_value(:number, params, _spec), do: number(params["value"])

  defp convert_value(:boolean, params, spec) do
    on = params["value"] == "true"
    if Map.get(spec, :optional, false) and not on, do: {:ok, :remove}, else: {:ok, on}
  end

  defp convert_value(:enum, %{"value" => v}, %{values: values}) do
    if v in values, do: {:ok, v}, else: {:error, {:invalid, v}}
  end

  defp convert_value(:enum, %{"value" => v}, _spec), do: {:ok, v}
  defp convert_value(:ref, %{"value" => v}, _spec), do: {:ok, v}

  defp convert_value(:refs, params, _spec),
    do: {:ok, params |> Map.get("values", []) |> List.wrap() |> Enum.reject(&(&1 == ""))}

  defp convert_value(:seed, params, _spec) do
    with {:ok, l} <- number(params["l"]),
         {:ok, c} <- number(params["c"]),
         {:ok, h} <- number(params["h"]) do
      {:ok, Schema.object(l: round_to(l, 4), c: round_to(c, 4), h: round_to(h, 1))}
    end
  end

  defp convert_value(:value, params, _spec), do: value(params["kind"], params)

  defp convert_value(:color_ref, params, spec) do
    none? = Map.get(spec, :none, false)
    optional? = Map.get(spec, :optional, false)

    case params["kind"] do
      "none" when none? -> {:ok, "none"}
      "unset" when optional? -> {:ok, :remove}
      "step" -> nonempty(params["step"])
      "alpha" -> alpha(params)
      "mix" -> mix(params)
      other -> {:error, {:invalid, other}}
    end
  end

  defp convert_value(_type, _params, _spec), do: {:error, :invalid_input}

  defp alpha(params) do
    with {:ok, a} <- number(params["alpha"]),
         {:ok, step} <- nonempty(params["step"]),
         do: {:ok, Schema.object(step: step, alpha: a)}
  end

  defp mix(params) do
    with {:ok, a} <- nonempty(params["step"]),
         {:ok, b} <- nonempty(params["step_b"]),
         {:ok, pct} <- number(params["percent"]) do
      {:ok, Schema.object(mix: [a, b], percent: pct)}
    end
  end

  defp value("number", params), do: number(params["number"])
  defp value("infinite", _params), do: {:ok, "infinite"}

  defp value("easing", %{"easing" => e}) when e in @easings, do: {:ok, e}

  defp value(kind, params) when kind in ["length", "time"] do
    units = if kind == "length", do: @length_units, else: @time_units

    unit = params["unit"]

    with {:ok, n} <- number(params["number"]),
         true <- unit in units || {:error, {:invalid_unit, unit}} do
      {:ok, Value.num(n) <> unit}
    end
  end

  defp value("fluid", params) do
    with {:ok, min} <- value("length", %{"number" => params["min"], "unit" => params["unit"]}),
         {:ok, max} <- value("length", %{"number" => params["max"], "unit" => params["unit"]}) do
      {:ok, Schema.object(fluid: [min, max])}
    end
  end

  defp value("cubic_bezier", params) do
    points = Enum.map(~w(x1 y1 x2 y2), &number(params[&1]))

    if Enum.all?(points, &match?({:ok, _}, &1)),
      do: {:ok, Schema.object(cubic_bezier: Enum.map(points, &elem(&1, 1)))},
      else: {:error, :invalid_number}
  end

  defp value("shadow", _params) do
    {:ok,
     [
       Schema.object(
         x: 0,
         y: "4px",
         blur: "16px",
         spread: 0,
         color: Schema.object(role: "neutral", step: "contrast", alpha: 18)
       )
     ]}
  end

  defp value(kind, _params), do: {:error, {:invalid_kind, kind}}

  defp nonempty(v) when is_binary(v) and v != "", do: {:ok, v}
  defp nonempty(_), do: {:error, :empty}

  defp number(text) when is_binary(text) do
    text = String.trim(text)

    case Integer.parse(text) do
      {n, ""} ->
        {:ok, n}

      _ ->
        case Float.parse(text) do
          {n, ""} -> {:ok, round_to(n, 4)}
          _ -> {:error, {:invalid_number, text}}
        end
    end
  end

  defp number(n) when is_number(n), do: {:ok, n}
  defp number(other), do: {:error, {:invalid_number, other}}

  defp round_to(n, _decimals) when is_integer(n), do: n

  defp round_to(n, decimals) do
    rounded = Float.round(n / 1, decimals)
    if rounded == Float.round(rounded), do: trunc(rounded), else: rounded
  end

  @doc """
  The parts of a design value, for its inputs: `%{kind:, ...}` with `kind`
  one of `number`, `length`, `time`, `infinite`, `easing`, `fluid`,
  `cubic_bezier` and `shadow`.
  """
  def value_parts(n) when is_number(n), do: %{kind: "number", number: n}
  def value_parts("infinite"), do: %{kind: "infinite"}
  def value_parts(e) when e in @easings, do: %{kind: "easing", easing: e}

  def value_parts(text) when is_binary(text) do
    case Regex.run(~r/^(-?\d+(?:\.\d+)?)([a-z]+)$/, text) do
      [_, n, unit] when unit in @time_units -> %{kind: "time", number: n, unit: unit}
      [_, n, unit] -> %{kind: "length", number: n, unit: unit}
      _ -> %{kind: "length", number: "", unit: "rem"}
    end
  end

  def value_parts(list) when is_list(list), do: %{kind: "shadow"}

  def value_parts(%OrderedObject{} = o) do
    cond do
      o["fluid"] ->
        [min, max] = Enum.map(o["fluid"], &value_parts/1)
        %{kind: "fluid", min: min[:number], max: max[:number], unit: min[:unit]}

      o["cubic_bezier"] ->
        Map.put(Enum.zip(~w(x1 y1 x2 y2)a, o["cubic_bezier"]) |> Map.new(), :kind, "cubic_bezier")

      true ->
        %{kind: "number", number: ""}
    end
  end

  def value_parts(_), do: %{kind: "number", number: ""}

  @doc "The parts of a step reference, for its inputs."
  def color_ref_parts(nil), do: %{kind: "unset"}
  def color_ref_parts("none"), do: %{kind: "none"}
  def color_ref_parts(step) when is_binary(step), do: %{kind: "step", step: step}

  def color_ref_parts(%OrderedObject{} = o) do
    case o["mix"] do
      [a, b] -> %{kind: "mix", step: a, step_b: b, percent: o["percent"]}
      _ -> %{kind: "alpha", step: o["step"], alpha: o["alpha"]}
    end
  end

  @doc """
  The names that refs can choose from: `%{steps:, roles:, themes:,
  scales: %{kind => names}}`.
  """
  def names(data) do
    names = fn path ->
      data |> Schema.get(path) |> List.wrap() |> Enum.map(&Schema.get(&1, ["name"]))
    end

    scales =
      case Schema.get(data, ["scales"]) do
        %OrderedObject{values: values} ->
          Map.new(values, fn
            {"space", v} ->
              {"space", v |> Schema.get(["steps"]) |> List.wrap() |> Enum.map(&to_string/1)}

            {kind, %OrderedObject{values: entries}} ->
              {kind, for({key, _} <- entries, key not in ~w(description guide), do: key)}

            {kind, _} ->
              {kind, []}
          end)

        _ ->
          %{}
      end

    %{
      steps: names.(["ladder", "steps"]),
      icons:
        case Schema.get(data, ["icons"]) do
          %OrderedObject{values: values} -> Enum.map(values, &elem(&1, 0))
          _ -> []
        end,
      roles: names.(["roles"]),
      themes: names.(["themes"]),
      scales: scales
    }
  end

  # The view --------------------------------------------------------------------

  @doc """
  The page's view of a design IR:

    * `steps` - `%{name, light, dark, tint}` in ladder order; `tint` is
      `{of, over}` or nil.
    * `roles` - `%{name, seed: {l, c, h}, css, description}`.
    * `themes` - `%{name, ladder, colors}`, where `colors` maps
      `{role, step}` to a CSS color (without a mode).
    * `pairs` - the contrast pairs of `Pyro.Design.Verify` with `:ok`,
      lowest margin first.
    * `problems` - the messages of the failed checks.
  """
  def view(ir, problems \\ []) do
    %{
      prefix: ir.prefix,
      problems: problems,
      steps: Enum.map(ir.steps, &Map.take(&1, [:name, :light, :dark, :tint])),
      roles:
        Enum.map(ir.roles, fn role ->
          %{
            name: role.name,
            seed: {role.seed.l, role.seed.c, role.seed.h},
            css: Color.to_css(role.seed),
            description: role.description
          }
        end),
      themes:
        Enum.map(ir.themes, fn theme ->
          colors = Map.get(ir.colors, {theme.name, nil}, %{})

          %{
            name: theme.name,
            ladder: theme.ladder,
            colors: Map.new(colors, fn {key, color} -> {key, Color.to_css(color)} end),
            tints: tints(ir, theme)
          }
        end),
      pairs:
        ir
        |> Verify.contrast_pairs()
        |> Enum.map(&Map.put(&1, :ok, &1.ratio >= &1.needed))
        |> Enum.sort_by(&(&1.ratio / &1.needed))
    }
  end

  # How each tint step of a theme is made: `{role, step}` to `%{alpha:, of:,
  # over:}`, the opacity of the `of` step's color over the gray at the
  # `over` step (`Pyro.Design.Color.tint_alpha/4`), with both as CSS colors.
  defp tints(ir, theme) do
    lightness = fn name ->
      ir.steps |> Enum.find(&(&1.name == name)) |> Map.fetch!(theme.ladder)
    end

    colors = Map.get(ir.colors, {theme.name, nil}, %{})

    for role <- ir.roles,
        %{tint: {of, over}} = step <- ir.steps,
        source = Map.get(theme.remaps, role.name, role.name),
        seed = Enum.find(ir.roles, &(&1.name == source)).seed,
        alpha = Color.tint_alpha(seed, lightness.(step.name), lightness.(of), lightness.(over)),
        into: %{} do
      gray = struct(Elixir.Color.Oklch, l: lightness.(over) / 100, c: 0.0, h: seed.h)

      {{role.name, step.name},
       %{
         alpha: alpha,
         of: Color.to_css(colors[{role.name, of}]),
         over: Color.to_css(gray),
         of_name: of,
         over_name: over
       }}
    end
  end
end
