defmodule Pyro.Formatter.CSS.Order do
  @moduledoc """
  The design order of CSS properties.

  The formatter sorts declarations into these groups, in this order:

    1. `:custom` - custom properties such as `--_bg`, in source order.
    2. `:position` - `position`, `inset*`, `z-index`, `isolation`, `anchor-*`, `position-*`.
    3. `:layout` - `display`, `container*`, `flex*`, `grid*`, `gap`, `place-*`, `align-*`, `justify-*`, `order`.
    4. `:box` - `box-sizing`, `inline-size`, `block-size` and their `min-` and
       `max-` forms, `aspect-ratio`, `margin*`, `padding*`, `overflow*`.
    5. `:border` - `border*`, `border-radius`, `outline*`.
    6. `:surface` - `background*`, `color`, `opacity`, `box-shadow`, `filter`, `backdrop-filter`, `mask*`.
    7. `:typography` - `font*`, `line-height`, `letter-spacing`, `text-*`, `white-space`, `word-*`.
    8. `:interaction` - `cursor`, `pointer-events`, `user-select`, `touch-action`, `appearance`.
    9. `:motion` - `transition*`, `animation*`, `transform*`, `translate`, `scale`, `rotate`, `will-change`.

  In a group, properties have the fixed order of the list in this module. A
  shorthand always comes before its longhands. A property that is not in the
  list is unknown: `known?/1` returns `false` and `group/1` returns `nil`.
  """

  @groups [
    position: ~w(
      position
      inset inset-block inset-block-start inset-block-end inset-inline inset-inline-start inset-inline-end
      z-index isolation
      anchor-name anchor-scope
      position-anchor position-area position-try position-try-order position-try-fallbacks position-visibility
    ),
    layout: ~w(
      display
      container container-name container-type
      flex flex-flow flex-direction flex-wrap flex-grow flex-shrink flex-basis
      grid grid-template grid-template-areas grid-template-columns grid-template-rows
      grid-auto-flow grid-auto-columns grid-auto-rows
      grid-area grid-row grid-row-start grid-row-end grid-column grid-column-start grid-column-end
      gap row-gap column-gap
      place-content place-items place-self
      align-content align-items align-self
      justify-content justify-items justify-self
      order
      float clear vertical-align table-layout
      contain content-visibility
    ),
    box: ~w(
      box-sizing
      inline-size min-inline-size max-inline-size
      block-size min-block-size max-block-size
      aspect-ratio
      margin margin-block margin-block-start margin-block-end
      margin-inline margin-inline-start margin-inline-end
      margin-top margin-right margin-bottom margin-left
      padding padding-block padding-block-start padding-block-end
      padding-inline padding-inline-start padding-inline-end
      padding-top padding-right padding-bottom padding-left
      overflow overflow-x overflow-y overflow-block overflow-inline overflow-clip-margin overflow-wrap
      overscroll-behavior overscroll-behavior-x overscroll-behavior-y
      overscroll-behavior-block overscroll-behavior-inline
      scroll-behavior scroll-snap-type scroll-snap-align scroll-snap-stop
      scroll-margin scroll-margin-block scroll-margin-inline scroll-margin-top scroll-margin-bottom
      scroll-padding scroll-padding-block scroll-padding-inline scroll-padding-top scroll-padding-bottom
      scrollbar-width scrollbar-gutter scrollbar-color
      field-sizing
    ),
    border: ~w(
      border border-width border-style border-color
      border-block border-block-width border-block-style border-block-color
      border-block-start border-block-start-width border-block-start-style border-block-start-color
      border-block-end border-block-end-width border-block-end-style border-block-end-color
      border-inline border-inline-width border-inline-style border-inline-color
      border-inline-start border-inline-start-width border-inline-start-style border-inline-start-color
      border-inline-end border-inline-end-width border-inline-end-style border-inline-end-color
      border-top border-top-width border-top-style border-top-color
      border-right border-right-width border-right-style border-right-color
      border-bottom border-bottom-width border-bottom-style border-bottom-color
      border-left border-left-width border-left-style border-left-color
      border-image border-image-source border-image-slice border-image-width border-image-outset border-image-repeat
      border-collapse border-spacing
      border-radius
      border-start-start-radius border-start-end-radius border-end-start-radius border-end-end-radius
      border-top-left-radius border-top-right-radius border-bottom-right-radius border-bottom-left-radius
      outline outline-width outline-style outline-color outline-offset
    ),
    surface: ~w(
      background background-color background-image background-position background-position-x
      background-position-y background-size background-repeat background-attachment
      background-origin background-clip background-blend-mode
      color opacity box-shadow filter backdrop-filter visibility clip-path
      accent-color caret-color color-scheme forced-color-adjust object-fit object-position
      mask mask-image mask-mode mask-position mask-size mask-repeat mask-origin mask-clip
      mask-composite mask-type
      fill fill-opacity stroke stroke-width stroke-dasharray stroke-dashoffset stroke-linecap
      stroke-linejoin stroke-opacity
    ),
    typography: ~w(
      font font-family font-size font-weight font-style font-stretch font-width
      font-variant font-variant-caps font-variant-numeric font-variant-ligatures
      font-variant-east-asian font-variant-alternates font-variant-position font-variant-emoji
      font-feature-settings font-variation-settings font-kerning font-optical-sizing
      font-synthesis font-size-adjust font-palette
      line-height letter-spacing
      text-align text-align-last text-justify text-indent text-transform
      text-decoration text-decoration-line text-decoration-color text-decoration-style text-decoration-thickness
      text-underline-offset text-underline-position
      text-emphasis text-emphasis-style text-emphasis-color text-emphasis-position
      text-shadow text-overflow
      text-wrap text-wrap-mode text-wrap-style
      text-box text-box-trim text-box-edge
      text-rendering text-orientation text-combine-upright
      white-space white-space-collapse
      word-break word-spacing word-wrap
      list-style list-style-type list-style-position list-style-image
      content quotes counter-reset counter-increment tab-size hyphens
      writing-mode direction unicode-bidi
    ),
    interaction: ~w(cursor pointer-events user-select touch-action appearance resize),
    motion: ~w(
      transition transition-property transition-duration transition-timing-function transition-delay transition-behavior
      animation animation-name animation-duration animation-timing-function animation-delay
      animation-iteration-count animation-direction animation-fill-mode animation-play-state
      animation-composition animation-timeline animation-range animation-range-start animation-range-end
      transform transform-origin transform-box transform-style
      translate scale rotate
      will-change
    )
  ]

  @group_names [:custom | Keyword.keys(@groups)]

  @keys for {{_group, names}, g} <- Enum.with_index(@groups, 1),
            {name, i} <- Enum.with_index(names),
            into: %{},
            do: {name, {g, i}}

  @group_of for {group, names} <- @groups, name <- names, into: %{}, do: {name, group}

  # Property families. Two properties of one family can set the same value, so
  # the sort never changes their order. The names are prefixes at a `-` boundary.
  @family_prefixes ~w(
    inset margin padding overflow border outline background mask font text-decoration
    text-emphasis text-box transition animation transform container flex grid columns column
    list-style scroll-margin scroll-padding overscroll-behavior contain-intrinsic position-try
    text-align anchor
  )
  @family_exact %{
    "top" => "inset",
    "right" => "inset",
    "bottom" => "inset",
    "left" => "inset",
    "line-height" => "font",
    "gap" => "gap",
    "row-gap" => "gap",
    "column-gap" => "gap",
    "grid-gap" => "gap",
    "grid-row-gap" => "gap",
    "grid-column-gap" => "gap",
    "white-space" => "white-space",
    "white-space-collapse" => "white-space",
    "text-wrap" => "white-space",
    "text-wrap-mode" => "white-space",
    "text-wrap-style" => "white-space",
    "word-wrap" => "overflow",
    "width" => "size",
    "height" => "size",
    "min-width" => "size",
    "max-width" => "size",
    "min-height" => "size",
    "max-height" => "size",
    "inline-size" => "size",
    "block-size" => "size",
    "min-inline-size" => "size",
    "max-inline-size" => "size",
    "min-block-size" => "size",
    "max-block-size" => "size"
  }
  @alignment_prefixes ~w(place align justify)

  @doc """
  Returns the group names in sort order.
  """
  def groups, do: @group_names

  @doc """
  Returns the property names of a group in sort order. `:custom` returns `[]`.
  """
  def properties(group) when group in @group_names, do: Keyword.get(@groups, group, [])

  @doc """
  Returns `true` when the property is in the list or is a custom property.
  """
  def known?(name), do: group(name) != nil

  @doc """
  Returns the group of a property, or `nil` for an unknown property.
  """
  def group("--" <> _), do: :custom
  def group(name) when is_binary(name), do: Map.get(@group_of, String.downcase(name))

  @doc """
  Returns the sort key of a property. Unknown properties sort last.
  """
  def key("--" <> _), do: {0, 0}
  def key(name) when is_binary(name), do: Map.get(@keys, String.downcase(name), {100, 0})

  @doc """
  Returns the family of a property.

  Two properties of one family can set the same value, for example `border`
  and `border-top-color`, or `margin-block` and `margin-top`. The sort keeps
  the source order of properties in one family, so it never changes meaning.
  """
  def family("--" <> _ = name), do: {:custom, name}

  def family(name) when is_binary(name) do
    name = name |> String.downcase() |> strip_vendor()

    cond do
      name == "all" -> :all
      Map.has_key?(@family_exact, name) -> Map.fetch!(@family_exact, name)
      Enum.any?(@alignment_prefixes, &prefix?(name, &1)) -> "alignment"
      prefix = Enum.find(@family_prefixes, &prefix?(name, &1)) -> prefix
      true -> name
    end
  end

  defp prefix?(name, prefix), do: name == prefix or String.starts_with?(name, prefix <> "-")

  defp strip_vendor("-" <> rest = name) do
    case String.split(rest, "-", parts: 2) do
      [vendor, base] when vendor in ["webkit", "moz", "ms", "o"] -> base
      _ -> name
    end
  end

  defp strip_vendor(name), do: name
end
