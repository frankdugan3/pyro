defmodule Pyro.Design.Color do
  @moduledoc """
  Color math for the design layer, built on the `color` package.

  Pyro converts every color to OKLCH and maps it into the sRGB gamut before
  it checks contrast. The emitted CSS uses the mapped value, so the checked
  color and the rendered color are the same.
  """

  @doc """
  Converts a design color value to `%Color.Oklch{}`.

  Accepts `{:oklch, l, c, h}` (with `l` from 0 to 1), a CSS color string or a
  struct from the `color` package.
  """
  def to_oklch({:oklch, l, c, h}) when is_number(l) and is_number(c) and is_number(h),
    do: {:ok, %Color.Oklch{l: l / 1, c: c / 1, h: h / 1}}

  def to_oklch(%Color.Oklch{} = c), do: {:ok, c}

  def to_oklch(value) do
    with {:ok, color} <- Color.new(value),
         {:ok, oklch} <- Color.convert(color, Color.Oklch) do
      {:ok, oklch}
    else
      _ -> :error
    end
  rescue
    _ -> :error
  end

  @doc "Maps an OKLCH color into the sRGB gamut, keeping lightness and hue."
  def gamut(%Color.Oklch{} = color) do
    with {:ok, srgb} <- Color.Gamut.to_gamut(color, :SRGB),
         {:ok, oklch} <- Color.convert(srgb, Color.Oklch) do
      %{oklch | l: clamp(oklch.l), h: (is_number(oklch.h) && oklch.h) || 0.0, alpha: color.alpha}
    else
      _ -> color
    end
  end

  @doc "Builds a ladder color: lightness from the ladder (0 to 100), chroma and hue from the seed."
  def step(%Color.Oklch{c: c, h: h}, lightness) do
    # Chroma fades at the ends of the ladder, where sRGB has little room.
    l = lightness / 100
    taper = :math.sin(:math.pi() * min(max(l, 0.0), 1.0))
    gamut(%Color.Oklch{l: l, c: c * max(taper, 0.0), h: h})
  end

  @doc """
  Builds a tint: the ladder color of the seed at lightness `of_l` (such as
  the accent), laid with an opacity over a gray at lightness `over_l` (such
  as the surface), as an overlay on the page looks. The opacity is the one
  that gives `lightness`; the result has that lightness exactly, and the hue
  of the seed with less chroma, so a dark tint is a dim version of the
  color, not a saturated one.

  A lightness that is not between `over_l` and `of_l` gives the ladder color
  (`step/2`).
  """
  def tint(%Color.Oklch{h: h} = seed, lightness, of_l, over_l) do
    case tint_alpha(seed, lightness, of_l, over_l) do
      nil ->
        step(seed, lightness)

      alpha ->
        base = %Color.Oklch{l: over_l / 100, c: 0.0, h: h}
        %Color.Oklch{} = mixed = over(step(seed, of_l), alpha, base)
        gamut(%{mixed | l: lightness / 100})
    end
  end

  @doc """
  The opacity (0 to 1) of the `of_l` color over the gray at `over_l` that
  gives a tint of `lightness` (`tint/4`), or nil when the lightness is not
  between them, so the step is not a tint.
  """
  def tint_alpha(%Color.Oklch{h: h} = seed, lightness, of_l, over_l) do
    if between?(lightness, over_l, of_l) and of_l != over_l do
      base = %Color.Oklch{l: over_l / 100, c: 0.0, h: h}
      solve_alpha(step(seed, of_l), base, lightness / 100, 0.0, 1.0, 40)
    end
  end

  @doc """
  The color of a ladder step (`%Pyro.IR.Design.Step{}`) for a seed:
  `step/2`, or `tint/4` for a tint. `lightness` gives the lightness of a step
  by name, in the column (and mode) of the color.
  """
  def ladder(seed, %{name: name, tint: tint}, lightness) do
    case tint do
      {of, over} -> tint(seed, lightness.(name), lightness.(of), lightness.(over))
      nil -> step(seed, lightness.(name))
    end
  end

  defp between?(l, a, b), do: l >= min(a, b) and l <= max(a, b)

  # Bisection on the opacity; the lightness of the overlay moves monotonically with it.
  defp solve_alpha(_color, _base, _target, lo, hi, 0), do: (lo + hi) / 2

  defp solve_alpha(color, base, target, lo, hi, n) do
    mid = (lo + hi) / 2
    l = over(color, mid, base).l
    towards_color? = (color.l > base.l and l < target) or (color.l < base.l and l > target)

    if towards_color?,
      do: solve_alpha(color, base, target, mid, hi, n - 1),
      else: solve_alpha(color, base, target, lo, mid, n - 1)
  end

  @doc "The WCAG 2.2 contrast ratio of two opaque colors."
  def contrast(a, b), do: Color.Contrast.wcag_ratio(a, b)

  @doc "Mixes `a` and `b` in OKLab, with `percent` of `b`, like `color-mix(in oklab, a, b percent)`."
  def mix(%Color.Oklch{} = a, %Color.Oklch{} = b, percent) do
    {:ok, la} = Color.convert(a, Color.Oklab)
    {:ok, lb} = Color.convert(b, Color.Oklab)
    t = percent / 100

    mixed = %Color.Oklab{
      l: la.l * (1 - t) + lb.l * t,
      a: la.a * (1 - t) + lb.a * t,
      b: la.b * (1 - t) + lb.b * t
    }

    {:ok, oklch} = Color.convert(mixed, Color.Oklch)
    gamut(oklch)
  end

  @doc "Composites `fg` with `alpha` (0 to 1) over the opaque `bg`, in sRGB, as browsers do."
  def over(%Color.Oklch{} = fg, alpha, %Color.Oklch{} = bg) do
    {:ok, f} = Color.convert(fg, Color.SRGB)
    {:ok, b} = Color.convert(bg, Color.SRGB)

    out = %Color.SRGB{
      r: f.r * alpha + b.r * (1 - alpha),
      g: f.g * alpha + b.g * (1 - alpha),
      b: f.b * alpha + b.b * (1 - alpha)
    }

    {:ok, oklch} = Color.convert(out, Color.Oklch)
    gamut(oklch)
  end

  @doc "Prints the color as a CSS `oklch()` value."
  def to_css(%Color.Oklch{l: l, c: c, h: h}) do
    "oklch(#{fmt(l * 100, 2)}% #{fmt(c, 4)} #{fmt(h || 0.0, 2)})"
  end

  @doc "Returns `{l, c, h}` rounded for display."
  def components(%Color.Oklch{l: l, c: c, h: h}),
    do: {Float.round(l, 4), Float.round(c, 4), Float.round(h || 0.0, 2)}

  defp fmt(value, digits) do
    value
    |> Float.round(digits)
    |> :erlang.float_to_binary([:short])
    |> String.trim_trailing(".0")
  end

  defp clamp(l) when l < 0, do: 0.0
  defp clamp(l) when l > 1, do: 1.0
  defp clamp(l), do: l
end
