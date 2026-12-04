defmodule Pyro.Components.ChartPaletteTest do
  # The categorical palette of the charts: the roles chart_1 to chart_8 of
  # the design, `accent` for the odd series and `contrast_muted` for the
  # even ones. Each color is a mark that is not text, so it meets WCAG 2.2's
  # 3:1 (1.4.11) on the surface, in the light and the dark theme; neighbors
  # differ in lightness and in color, so two series that meet stay apart.
  use ExUnit.Case, async: true

  alias Pyro.Design.{Build, Color}

  @charts [
    Pyro.Components.LineChart,
    Pyro.Components.AreaChart,
    Pyro.Components.StackedBarChart,
    Pyro.Components.DonutChart
  ]

  defp palette(colors) do
    for i <- 1..8 do
      colors[
        {String.to_atom("chart_#{i}"), if(rem(i, 2) == 1, do: :accent, else: :contrast_muted)}
      ]
    end
  end

  defp distance(a, b) do
    {:ok, x} = Elixir.Color.convert(a, Elixir.Color.Oklab)
    {:ok, y} = Elixir.Color.convert(b, Elixir.Color.Oklab)
    :math.sqrt((x.l - y.l) ** 2 + (x.a - y.a) ** 2 + (x.b - y.b) ** 2)
  end

  setup_all do
    %{colors: Build.resolve_colors(Pyro.Design.load!("design.json"))}
  end

  for theme <- [:light, :dark] do
    test "each series meets 3:1 on the surface in the #{theme} theme", %{colors: colors} do
      colors = colors[{unquote(theme), nil}]
      surface = colors[{:neutral, :surface}]

      for {color, i} <- Enum.with_index(palette(colors), 1) do
        ratio = Color.contrast(color, surface)
        assert ratio >= 3.0, "chart_#{i} is #{Float.round(ratio, 2)}:1 on the surface"
      end
    end

    test "neighbors differ in lightness and color in the #{theme} theme", %{colors: colors} do
      pal = palette(colors[{unquote(theme), nil}])

      for {a, i} <- Enum.with_index(pal), b = Enum.at(pal, rem(i + 1, 8)) do
        assert Color.contrast(a, b) >= 1.5,
               "chart_#{i + 1} and its neighbor: #{Float.round(Color.contrast(a, b), 2)}:1"

        assert distance(a, b) >= 0.15
      end

      # Any two are apart (OKLab distance; 0.02 is about the least that shows).
      for a <- pal, b <- pal, a != b, do: assert(distance(a, b) >= 0.07)
    end
  end

  test "the charts draw their series from the palette, in order" do
    for chart <- @charts do
      source = chart.module_info(:compile)[:source] |> to_string() |> File.read!()

      for i <- 1..8 do
        step = if rem(i, 2) == 1, do: "accent", else: "contrast_muted"
        assert source =~ "--color(chart_#{i}, #{step})", "#{inspect(chart)} lacks chart_#{i}"
      end

      assert source =~ "data-series={rem(i, 8)}"
    end
  end
end
