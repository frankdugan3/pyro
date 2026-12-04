defmodule Pyro.Design.Value do
  @moduledoc """
  Typed design values and their CSS form.

    * `{0.25, :rem}`, `{1, :px}` - lengths
    * `{120, :ms}`, `{0.2, :s}` - times
    * `1.5`, `10` - numbers
    * `:infinite` - an infinite length, for pill radii
    * `{:fluid, min, max}` - a length that grows with the viewport
    * `{:cubic_bezier, x1, y1, x2, y2}` - an easing curve
    * a list of `{x, y, blur, spread, {role, step, alpha}}` - shadow layers
  """

  @length_units ~w(rem em px ch ex vw vh vi vb cqi cqb lh rlh)a
  @time_units ~w(ms s)a

  # The viewport range for fluid values, in rem.
  @fluid_min_vw 20
  @fluid_max_vw 80

  @doc "The viewport width, in rem, where a fluid value reaches its maximum."
  def fluid_max_viewport, do: @fluid_max_vw

  @doc "Returns the type of a value: `:length`, `:time`, `:number`, `:easing`, `:shadow` or `:error`."
  def type({n, unit}) when is_number(n) and unit in @length_units, do: :length
  def type({n, unit}) when is_number(n) and unit in @time_units, do: :time
  def type(:infinite), do: :length

  def type({:fluid, min, max}),
    do: if(type(min) == :length and type(max) == :length, do: :length, else: :error)

  def type({:cubic_bezier, _, _, _, _}), do: :easing
  def type(easing) when easing in [:linear, :ease, :ease_in, :ease_out, :ease_in_out], do: :easing
  def type(n) when is_number(n), do: :number
  def type([{_, _, _, _, _} | _]), do: :shadow
  def type(_), do: :error

  @doc "The CSS `@property` syntax for a type, or `nil` when the type is not registered."
  def syntax(:length), do: "<length>"
  def syntax(:time), do: "<time>"
  def syntax(:number), do: "<number>"
  def syntax(_), do: nil

  @doc """
  Whether a value is computationally independent, so it can be the
  `initial-value` of an `@property` rule. Relative lengths (`rem`, `em`,
  `ch`, viewport and container units) are not: a browser drops a rule
  that uses one.
  """
  def computationally_independent?({n, unit}) when is_number(n) and unit in @length_units,
    do: unit == :px

  def computationally_independent?({n, unit}) when is_number(n) and unit in @time_units,
    do: true

  def computationally_independent?(:infinite), do: true
  def computationally_independent?(n) when is_number(n), do: true
  def computationally_independent?(_), do: false

  @doc "Prints a value as CSS. `prefix` names the color tokens that shadows read."
  def to_css(value, prefix \\ "pyro")

  def to_css({n, unit}, _) when is_number(n) and is_atom(unit), do: num(n) <> Atom.to_string(unit)
  def to_css(:infinite, _), do: "calc(infinity * 1px)"
  def to_css(n, _) when is_number(n), do: num(n)

  def to_css({:cubic_bezier, a, b, c, d}, _),
    do: "cubic-bezier(#{Enum.map_join([a, b, c, d], ", ", &num/1)})"

  def to_css(easing, _) when is_atom(easing),
    do: easing |> Atom.to_string() |> String.replace("_", "-")

  def to_css({:fluid, min, max}, _), do: fluid(min, max)

  def to_css([{_, _, _, _, _} | _] = layers, prefix) do
    Enum.map_join(layers, ", ", fn {x, y, blur, spread, {role, step, alpha}} ->
      color =
        "oklab(from var(--#{prefix}-color-#{kebab(role)}-#{kebab(step)}) l a b / #{num(alpha / 100)})"

      Enum.map_join([x, y, blur, spread], " ", &length_or_zero/1) <> " " <> color
    end)
  end

  defp length_or_zero(0), do: "0"
  defp length_or_zero(v), do: to_css(v)

  @doc "Builds the `clamp()` form of a fluid value."
  def fluid({min, unit}, {max, unit}) do
    {lo, hi} =
      if unit == :px,
        do: {@fluid_min_vw * 16, @fluid_max_vw * 16},
        else: {@fluid_min_vw, @fluid_max_vw}

    slope = (max - min) / (hi - lo)
    intercept = min - slope * lo
    u = Atom.to_string(unit)

    "clamp(#{num(min)}#{u}, calc(#{num(intercept)}#{u} + #{num(slope * 100)}vw), #{num(max)}#{u})"
  end

  def fluid(min, max), do: "clamp(#{to_css(min)}, 50vw, #{to_css(max)})"

  @easings ~w(linear ease ease_in ease_out ease_in_out)

  @doc """
  Reads a value of the design file (`Pyro.Design`). Returns `{:ok, value}`
  or `:error`.

    * `1.5`, `0` - numbers
    * `"0.25rem"`, `"120ms"` - lengths and times
    * `"infinite"`, `"ease_in"` - an infinite length, a named easing
    * `{"fluid": ["0.95rem", "1.05rem"]}`
    * `{"cubic_bezier": [0.2, 0, 0, 1]}`
    * `[{"x": 0, "y": "4px", "blur": "16px", "spread": 0,
      "color": {"role": "neutral", "step": "contrast", "alpha": 18}}]` -
      shadow layers
  """
  def from_json(n) when is_number(n), do: {:ok, n}
  def from_json("infinite"), do: {:ok, :infinite}
  def from_json(easing) when easing in @easings, do: {:ok, String.to_atom(easing)}

  def from_json(text) when is_binary(text) do
    with [_, number, unit] <- Regex.run(~r/^(-?\d+(?:\.\d+)?)([a-z]+)$/, text),
         unit when unit in @length_units or unit in @time_units <- unit_atom(unit) do
      {:ok, {parse_number(number), unit}}
    else
      _ -> :error
    end
  end

  def from_json([_ | _] = layers) do
    layers
    |> Enum.map(&shadow_layer/1)
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, layer}, {:ok, acc} -> {:cont, {:ok, acc ++ [layer]}}
      :error, _ -> {:halt, :error}
    end)
  end

  def from_json(object) do
    case entries(object) do
      [{"fluid", [min, max]}] ->
        fluid_json(from_json(min), from_json(max))

      [{"cubic_bezier", [a, b, c, d] = points}] ->
        bezier_json(points, {:cubic_bezier, a, b, c, d})

      _ ->
        :error
    end
  end

  defp fluid_json({:ok, min}, {:ok, max}),
    do: if(type({:fluid, min, max}) == :length, do: {:ok, {:fluid, min, max}}, else: :error)

  defp fluid_json(_min, _max), do: :error

  defp bezier_json(points, curve),
    do: if(Enum.all?(points, &is_number/1), do: {:ok, curve}, else: :error)

  defp shadow_layer(layer) do
    with %{"x" => x, "y" => y, "blur" => blur, "spread" => spread, "color" => color} <-
           Map.new(entries(layer)),
         %{"role" => role, "step" => step, "alpha" => alpha} when is_number(alpha) <-
           Map.new(entries(color)),
         true <- is_binary(role) and is_binary(step),
         [{:ok, x}, {:ok, y}, {:ok, blur}, {:ok, spread}] <-
           Enum.map([x, y, blur, spread], &from_json/1) do
      {:ok, {x, y, blur, spread, {String.to_atom(role), String.to_atom(step), alpha}}}
    else
      _ -> :error
    end
  end

  # The key and value pairs of a decoded JSON object, in order.
  defp entries(%Jason.OrderedObject{values: values}), do: values
  defp entries(%{} = map), do: Map.to_list(map)
  defp entries(_), do: []

  defp unit_atom(unit) do
    Enum.find(@length_units ++ @time_units, &(Atom.to_string(&1) == unit))
  end

  defp parse_number(text) do
    if String.contains?(text, "."), do: String.to_float(text), else: String.to_integer(text)
  end

  @doc "Multiplies a length or number by `factor`."
  def scale({n, unit}, factor) when is_number(n), do: {n * factor, unit}
  def scale(n, factor) when is_number(n), do: n * factor
  def scale({:fluid, a, b}, factor), do: {:fluid, scale(a, factor), scale(b, factor)}
  def scale(other, _factor), do: other

  @doc "Prints a number without trailing zeros."
  def num(n) when is_integer(n), do: Integer.to_string(n)

  def num(n) when is_float(n) do
    rounded = Float.round(n, 4)

    if rounded == trunc(rounded),
      do: Integer.to_string(trunc(rounded)),
      else: :erlang.float_to_binary(rounded, [:short])
  end

  defp kebab(name), do: name |> to_string() |> String.replace("_", "-")
end
