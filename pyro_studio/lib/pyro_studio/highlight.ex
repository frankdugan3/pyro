defmodule Pyro.Studio.Highlight do
  @moduledoc """
  Syntax highlighting of the code tabs, with Lumis. Pyro templates, which
  Lumis has no language for, go through `Pyro.Studio.Highlight.Pyro`.

  `html/2` renders a file with the `:html_linked` formatter: token classes
  (`l-keyword`, `l-string`…) and a line-number gutter, no inline styles.
  `css/0` is the one stylesheet for those classes. It merges a light and a
  dark Lumis theme rule by rule into `light-dark()` colors, so the code
  follows the Studio color mode (`color-scheme` on `<html>`) like the rest
  of the UI. The router serves it at `/highlight.css`.

  The language comes from the file name. Each language needs its
  `lumis_wasm_*` dependency (see `mix.exs`); a file in a language without one
  renders as plain text.
  """

  @themes {"github_light", "github_dark"}

  # The languages of the tabs and those injected inside them. `warm/0`
  # compiles them at boot, so the first open tab does not wait.
  @languages ~w(elixir heex comment typescript tsx javascript css html json)

  # Generated components nest deeply; the default match bound drops matches
  # on the larger ones.
  @budget [match_limit: 65_536]

  @doc "Compiles the parsers in the background. Returns at once."
  def warm, do: Lumis.Languages.async_load(@languages)

  @doc """
  The highlighted HTML of a file: a `<pre class="lumis code">` block with one
  `<span class="l-line">` per line. `path` picks the language.
  """
  def html(contents, path) when is_binary(contents) and is_binary(path) do
    case pyro_language(contents, path) do
      nil ->
        Lumis.highlight(contents,
          formatter: {:html_linked, language: path, line_numbers: true, pre_class: "code"},
          budget: @budget
        )

      language ->
        {:ok,
         Pyro.Studio.Highlight.Pyro.html(contents,
           language: language,
           line_numbers: true,
           pre_class: "code"
         )}
    end
  end

  @doc """
  The `codefence_renderers` of MDEx: `pyro` fences, and `elixir` fences with
  a `~PYRO` sigil, highlighted by `Pyro.Studio.Highlight.Pyro`. Other
  fences keep the `syntax_highlight` of the options.
  """
  def codefence_renderers do
    if Pyro.Studio.Highlight.Pyro.available?(),
      do: %{"pyro" => &fence/3, "elixir" => &fence/3, "ex" => &fence/3},
      else: %{}
  end

  @doc false
  def fence(lang, _meta, code) do
    language = if lang == "pyro", do: "pyro", else: "elixir"

    if language == "pyro" or Pyro.Studio.Highlight.Pyro.template?(code),
      do: Pyro.Studio.Highlight.Pyro.html(code, language: language),
      else: Lumis.highlight!(code, formatter: {:html_linked, language: language}, budget: @budget)
  end

  # `.pyro` files are templates; Elixir files with a `~PYRO` sigil have
  # templates inside. Lumis has no language for either.
  defp pyro_language(contents, path) do
    cond do
      not Pyro.Studio.Highlight.Pyro.available?() ->
        nil

      Path.extname(path) == ".pyro" ->
        "pyro"

      Path.extname(path) in [".ex", ".exs"] and Pyro.Studio.Highlight.Pyro.template?(contents) ->
        "elixir"

      true ->
        nil
    end
  end

  @doc "The stylesheet of the highlight classes, with `light-dark()` colors. Built once."
  def css do
    case :persistent_term.get({__MODULE__, :css}, nil) do
      nil ->
        css = build_css()
        :persistent_term.put({__MODULE__, :css}, css)
        css

      css ->
        css
    end
  end

  @doc false
  def build_css do
    {light, dark} = @themes
    # The code block takes the Studio panel colors; the tokens take the themes'.
    container = [{"color", "var(--ink)"}, {"background-color", "var(--panel)"}]
    light_rules = light |> Lumis.Theme.build_css!(container_style: container) |> rules()

    dark_rules =
      for {selector, decls} when is_binary(selector) <-
            dark |> Lumis.Theme.build_css!(container_style: container) |> rules(),
          into: %{},
          do: {selector, Map.new(decls)}

    body =
      Enum.map_join(light_rules, "\n", fn
        {:raw, text} ->
          text

        {selector, decls} ->
          dark_decls = Map.get(dark_rules, selector, %{})

          decls =
            Enum.map_join(decls, "\n", fn {prop, value} ->
              "  #{prop}: #{merge(prop, value, Map.get(dark_decls, prop))};"
            end)

          "#{selector} {\n#{decls}\n}"
      end)

    "/* Lumis #{light} and #{dark}, merged into light-dark() by Pyro.Studio.Highlight. */\n" <>
      body <> "\n"
  end

  # Colors of the two themes become one light-dark() value. Other values, and
  # colors that only the light theme sets or that are the same, stay as they are.
  defp merge(prop, light, dark)
       when prop in ["color", "background-color"] and is_binary(dark) and dark != light and
              binary_part(light, 0, 1) == "#" and binary_part(dark, 0, 1) == "#",
       do: "light-dark(#{light}, #{dark})"

  defp merge(_prop, light, _dark), do: light

  # The top-level rules of a Lumis theme sheet, in order: `{selector, [{prop,
  # value}]}`, or `{:raw, text}` for an at-rule block (the layout layer), which
  # is kept as written. Comments are dropped.
  defp rules(css) when is_binary(css) do
    css
    |> String.replace(~r{/\*.*?\*/}s, "")
    |> top_level_blocks()
    |> Enum.map(fn {head, body} ->
      if String.starts_with?(head, "@") do
        {:raw, "#{head} {#{body}}"}
      else
        {head, declarations(body)}
      end
    end)
  end

  defp declarations(body) do
    body
    |> String.split(";", trim: true)
    |> Enum.flat_map(fn decl ->
      case String.split(decl, ":", parts: 2) do
        [prop, value] -> [{String.trim(prop), String.trim(value)}]
        _ -> []
      end
    end)
  end

  # Splits a sheet into `{head, body}` blocks at brace depth zero.
  defp top_level_blocks(css), do: blocks(css, 0, "", "", [])

  defp blocks("", _depth, _head, _body, acc), do: Enum.reverse(acc)

  defp blocks("{" <> rest, 0, head, _body, acc), do: blocks(rest, 1, head, "", acc)

  defp blocks("{" <> rest, depth, head, body, acc),
    do: blocks(rest, depth + 1, head, body <> "{", acc)

  defp blocks("}" <> rest, 1, head, body, acc),
    do: blocks(rest, 0, "", "", [{String.trim(head), body} | acc])

  defp blocks("}" <> rest, depth, head, body, acc),
    do: blocks(rest, depth - 1, head, body <> "}", acc)

  defp blocks(<<c::utf8, rest::binary>>, 0, head, body, acc),
    do: blocks(rest, 0, head <> <<c::utf8>>, body, acc)

  defp blocks(<<c::utf8, rest::binary>>, depth, head, body, acc),
    do: blocks(rest, depth, head, body <> <<c::utf8>>, acc)
end
