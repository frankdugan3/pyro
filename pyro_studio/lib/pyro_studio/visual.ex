defmodule Pyro.Studio.Visual do
  @moduledoc """
  Visual baselines, pixel diffs and contact sheets, built on Vix.
  Baselines live under `test/snapshots/<component>/<story>/<cell>.png` in the library.
  """

  alias Vix.Vips.Image
  alias Vix.Vips.Operation

  @label_height 22
  @gap 12

  @doc "The baseline path of one cell."
  def baseline_path(component, story, cell, root \\ Pyro.Studio.snapshots_path()) do
    Path.join([root, safe(component), safe(story), safe(cell) <> ".png"])
  end

  defp safe(segment) do
    segment = to_string(segment)

    if segment == "" or segment in [".", ".."] or String.contains?(segment, ["/", "\\", <<0>>]) do
      raise ArgumentError, "invalid path segment: #{inspect(segment)}"
    end

    segment
  end

  @doc "Reads an accepted baseline PNG."
  def read_baseline(component, story, cell, root \\ Pyro.Studio.snapshots_path()) do
    path = baseline_path(component, story, cell, root)

    case File.read(path) do
      {:ok, png} -> {:ok, png, path}
      {:error, :enoent} -> {:error, {:no_baseline, path}}
      {:error, reason} -> {:error, {reason, path}}
    end
  end

  @doc "Stores a PNG as the accepted baseline and returns its path."
  def accept(component, story, cell, png, root \\ Pyro.Studio.snapshots_path())
      when is_binary(png) do
    path = baseline_path(component, story, cell, root)

    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, png) do
      {:ok, path}
    end
  end

  @doc """
  Compares two PNGs pixel by pixel.

  Returns `{:ok, %{diff_png:, changed_pixels:, total_pixels:, changed_percent:, width:, height:,
  size_changed:}}`. Changed pixels are red over a faded copy of the current image.
  Option `:tolerance` (0 to 255, default 0) ignores small channel differences.
  """
  def compare(current_png, baseline_png, opts \\ []) do
    tolerance = Keyword.get(opts, :tolerance, 0) * 1.0

    with {:ok, a} <- load(current_png),
         {:ok, b} <- load(baseline_png) do
      width = max(Image.width(a), Image.width(b))
      height = max(Image.height(a), Image.height(b))

      with {:ok, a2} <- pad(a, width, height),
           {:ok, b2} <- pad(b, width, height),
           {:ok, delta} <- Operation.subtract(a2, b2),
           {:ok, delta} <- Operation.abs(delta),
           {:ok, mask} <-
             Operation.relational_const(delta, :VIPS_OPERATION_RELATIONAL_MORE, [tolerance]),
           {:ok, mask} <- Operation.bandbool(mask, :VIPS_OPERATION_BOOLEAN_OR),
           {:ok, avg} <- Operation.avg(mask),
           {:ok, diff} <- diff_image(a2, mask, width, height),
           {:ok, diff_png} <- Image.write_to_buffer(diff, ".png") do
        total = width * height
        changed = round(avg / 255 * total)

        {:ok,
         %{
           diff_png: diff_png,
           changed_pixels: changed,
           total_pixels: total,
           changed_percent: Float.round(changed * 100 / max(total, 1), 4),
           width: width,
           height: height,
           size_changed: {Image.width(a), Image.height(a)} != {Image.width(b), Image.height(b)}
         }}
      end
    end
  end

  defp diff_image(current, mask, width, height) do
    with {:ok, gray} <- Operation.colourspace(current, :VIPS_INTERPRETATION_B_W),
         {:ok, faded} <- Operation.linear(gray, [0.35], [165.0]),
         {:ok, faded} <- Operation.cast(faded, :VIPS_FORMAT_UCHAR),
         {:ok, faded} <- Operation.extract_band(faded, 0),
         {:ok, faded} <- Operation.bandjoin([faded, faded, faded]),
         {:ok, faded} <- Operation.bandjoin_const(faded, [255.0]),
         {:ok, faded} <- Operation.copy(faded, interpretation: :VIPS_INTERPRETATION_sRGB),
         {:ok, red} <- Image.build_image(width, height, [230, 0, 30, 255]) do
      Operation.ifthenelse(mask, red, faded)
    end
  end

  @doc "Loads a PNG into a 4-band sRGB image."
  def load(png) when is_binary(png) do
    with {:ok, img} <- Image.new_from_buffer(png) do
      rgba(img)
    end
  end

  defp rgba(img) do
    with {:ok, img} <- Operation.colourspace(img, :VIPS_INTERPRETATION_sRGB),
         {:ok, img} <- Operation.cast(img, :VIPS_FORMAT_UCHAR) do
      case Image.bands(img) do
        4 -> {:ok, img}
        3 -> Operation.bandjoin_const(img, [255.0])
        n when n > 4 -> Operation.extract_band(img, 0, n: 4)
        _ -> {:error, :unsupported_bands}
      end
    end
  end

  defp pad(img, width, height) do
    if Image.width(img) == width and Image.height(img) == height do
      {:ok, img}
    else
      Operation.embed(img, 0, 0, width, height,
        extend: :VIPS_EXTEND_BACKGROUND,
        background: [0.0, 0.0, 0.0, 0.0]
      )
    end
  end

  @doc """
  Composes labelled PNG cells into one grid image.

  Takes `[{label, png}]` and returns `{:ok, %{png:, legend:, labels?:}}`. The legend lists
  each label with its rectangle. Labels are drawn with Vix text when available.
  Option `:columns` sets the grid width.
  """
  def contact_sheet(cells, opts \\ []) when is_list(cells) and cells != [] do
    with {:ok, images} <- load_all(cells) do
      columns = Keyword.get(opts, :columns) || ceil(:math.sqrt(length(images)))
      cell_w = images |> Enum.map(fn {_, img} -> Image.width(img) end) |> Enum.max()
      cell_h = images |> Enum.map(fn {_, img} -> Image.height(img) end) |> Enum.max()
      rows = ceil(length(images) / columns)
      width = columns * cell_w + (columns + 1) * @gap
      height = rows * (cell_h + @label_height) + (rows + 1) * @gap

      {:ok, canvas} = Image.build_image(width, height, [255, 255, 255, 255])

      {canvas, legend, labels?} =
        images
        |> Enum.with_index()
        |> Enum.reduce({canvas, [], true}, fn {{label, img}, index}, {canvas, legend, labels?} ->
          col = rem(index, columns)
          row = div(index, columns)
          x = @gap + col * (cell_w + @gap)
          y = @gap + row * (cell_h + @label_height + @gap)

          {canvas, drawn?} = draw_label(canvas, label, cell_w, x, y)

          canvas = insert!(canvas, img, x, y + @label_height)

          entry = %{
            label: label,
            x: x,
            y: y + @label_height,
            width: Image.width(img),
            height: Image.height(img)
          }

          {canvas, [entry | legend], labels? and drawn?}
        end)

      with {:ok, png} <- Image.write_to_buffer(canvas, ".png") do
        {:ok,
         %{png: png, legend: Enum.reverse(legend), labels?: labels?, width: width, height: height}}
      end
    end
  end

  defp draw_label(canvas, label, cell_w, x, y) do
    case label_image(label, cell_w) do
      {:ok, text} -> {insert!(canvas, text, x, y), true}
      _ -> {canvas, false}
    end
  end

  defp load_all(cells) do
    Enum.reduce_while(cells, {:ok, []}, fn {label, png}, {:ok, acc} ->
      case load(png) do
        {:ok, img} -> {:cont, {:ok, [{to_string(label), img} | acc]}}
        {:error, reason} -> {:halt, {:error, {label, reason}}}
      end
    end)
    |> case do
      {:ok, list} -> {:ok, Enum.reverse(list)}
      error -> error
    end
  end

  defp insert!(canvas, img, x, y) do
    {:ok, out} = Operation.insert(canvas, img, x, y)
    out
  end

  # Black text on white, clipped to the cell width. Fails when libvips has no text support.
  defp label_image(label, max_width) do
    with {:ok, {mask, _}} <-
           Operation.text(label, font: "sans 11", dpi: 72, width: max(max_width, 40)),
         true <- Image.width(mask) > 1 || :empty,
         {:ok, inverted} <- Operation.invert(mask),
         {:ok, rgb} <- Operation.bandjoin([inverted, inverted, inverted]),
         {:ok, rgba} <- Operation.bandjoin_const(rgb, [255.0]),
         {:ok, rgba} <- Operation.copy(rgba, interpretation: :VIPS_INTERPRETATION_sRGB) do
      w = min(Image.width(rgba), max(max_width, 1))
      h = min(Image.height(rgba), @label_height)
      Operation.extract_area(rgba, 0, 0, w, h)
    else
      _ -> :error
    end
  rescue
    _ -> :error
  end
end
