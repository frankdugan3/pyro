defmodule Pyro.Template.HighlightTest do
  use ExUnit.Case, async: true

  alias Pyro.Template.Highlight

  doctest Highlight

  defp scoped(source) do
    for {start, stop, scope} <- Highlight.tokens(source),
        do: {binary_part(source, start, stop - start), scope}
  end

  test "components, slots, directives and expressions" do
    source = ~S"""
    <!-- the icon -->
    <span :if={not busy and (icon != nil or slotted?(:leading))} :part="icon" {@rest}>
      <:slot name="leading"><Pyro.Components.Icon name={icon} size={size} /></:slot>
      <.link navigate={"/a/#{x}"}>{label}</.link>
    </span>
    """

    assert scoped(source) == [
             {"<!-- the icon -->", "comment"},
             {"<", "tag.delimiter"},
             {"span", "tag"},
             {":if", "keyword.directive"},
             {"=", "operator"},
             {"{", "punctuation.special"},
             {"not busy and (icon != nil or slotted?(:leading))", :elixir},
             {"}", "punctuation.special"},
             {":part", "keyword.directive"},
             {"=", "operator"},
             {~s("icon"), "string"},
             {"{", "punctuation.special"},
             {"@rest", :elixir},
             {"}", "punctuation.special"},
             {">", "tag.delimiter"},
             {"<:", "tag.delimiter"},
             {"slot", "tag"},
             {"name", "tag.attribute"},
             {"=", "operator"},
             {~s("leading"), "string"},
             {">", "tag.delimiter"},
             {"<", "tag.delimiter"},
             {"Pyro", "type"},
             {".", "punctuation.delimiter"},
             {"Components", "type"},
             {".", "punctuation.delimiter"},
             {"Icon", "type"},
             {"name", "tag.attribute"},
             {"=", "operator"},
             {"{", "punctuation.special"},
             {"icon", :elixir},
             {"}", "punctuation.special"},
             {"size", "tag.attribute"},
             {"=", "operator"},
             {"{", "punctuation.special"},
             {"size", :elixir},
             {"}", "punctuation.special"},
             {"/>", "tag.delimiter"},
             {"</:", "tag.delimiter"},
             {"slot", "tag"},
             {">", "tag.delimiter"},
             {"<", "tag.delimiter"},
             {".", "punctuation.delimiter"},
             {"link", "function"},
             {"navigate", "tag.attribute"},
             {"=", "operator"},
             {"{", "punctuation.special"},
             {~S("/a/#{x}"), :elixir},
             {"}", "punctuation.special"},
             {">", "tag.delimiter"},
             {"{", "punctuation.special"},
             {"label", :elixir},
             {"}", "punctuation.special"},
             {"</", "tag.delimiter"},
             {".", "punctuation.delimiter"},
             {"link", "function"},
             {">", "tag.delimiter"},
             {"</", "tag.delimiter"},
             {"span", "tag"},
             {">", "tag.delimiter"}
           ]
  end

  test "an unfinished template still lexes" do
    assert [{"<", _}, {"div", "tag"}, {"class", _}, {"=", _}, {"{", _}, {"@x + ", :elixir}] =
             scoped("<div class={@x + ")
  end
end
