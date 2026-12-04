defmodule Pyro.Formatter.CSS.OrderTest do
  use ExUnit.Case, async: true

  alias Pyro.Formatter.CSS.Order

  test "the groups come in their fixed order" do
    assert Order.groups() ==
             [
               :custom,
               :position,
               :layout,
               :box,
               :border,
               :surface,
               :typography,
               :interaction,
               :motion
             ]
  end

  test "group/1 and known?/1" do
    assert Order.group("--_bg") == :custom
    assert Order.group("inset-inline-start") == :position
    assert Order.group("anchor-name") == :position
    assert Order.group("position-area") == :position
    assert Order.group("grid-template-areas") == :layout
    assert Order.group("min-block-size") == :box
    assert Order.group("overscroll-behavior-inline") == :box
    assert Order.group("overscroll-behavior-block") == :box
    assert Order.group("border-radius") == :border
    assert Order.group("outline-offset") == :border
    assert Order.group("backdrop-filter") == :surface
    assert Order.group("TEXT-WRAP") == :typography
    assert Order.group("touch-action") == :interaction
    assert Order.group("will-change") == :motion
    assert Order.known?("color")
    refute Order.known?("width")
    refute Order.known?("zoom")
    assert Order.group("zoom") == nil
  end

  test "a shorthand sorts before its longhands" do
    for {shorthand, longhand} <- [
          {"border", "border-color"},
          {"border", "border-inline-start-width"},
          {"padding", "padding-inline"},
          {"margin-inline", "margin-inline-start"},
          {"flex", "flex-grow"},
          {"flex-flow", "flex-wrap"},
          {"grid", "grid-template-columns"},
          {"place-items", "align-items"},
          {"background", "background-color"},
          {"font", "font-size"},
          {"font", "line-height"},
          {"transition", "transition-duration"},
          {"overflow", "overflow-x"},
          {"gap", "row-gap"},
          {"outline", "outline-color"}
        ] do
      assert Order.key(shorthand) < Order.key(longhand),
             "#{shorthand} must sort before #{longhand}"

      assert Order.family(shorthand) == Order.family(longhand)
    end
  end

  test "overlapping properties share a family" do
    assert Order.family("margin-block") == Order.family("margin-top")
    assert Order.family("border-color") == Order.family("border-top")
    assert Order.family("inset") == Order.family("left")
    assert Order.family("white-space") == Order.family("text-wrap-mode")
    assert Order.family("-webkit-mask") == Order.family("mask-image")
    assert Order.family("color") != Order.family("background-color")
  end
end
