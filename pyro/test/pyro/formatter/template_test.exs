defmodule Pyro.Formatter.TemplateTest do
  use ExUnit.Case, async: true

  alias Pyro.Formatter.Template

  defp format(source), do: Template.format(source, [])

  test "attributes that do not fit go one per line, with :if first" do
    source = ~S"""
    <button :concept={control(variant, intent, size)} type={type} disabled={disabled or busy} title={tooltip} aria-busy={busy}>
      <span  :part="icon" :if={not   busy}>x</span>
    </button>
    """

    assert format(source) == ~S"""
           <button
             :concept={control(variant, intent, size)}
             type={type}
             disabled={disabled or busy}
             title={tooltip}
             aria-busy={busy}
           >
             <span :if={not busy} :part="icon">x</span>
           </button>
           """
  end

  test "inline elements keep the whitespace around them" do
    assert format("<p>Hello <b>{name}</b>!</p>\n") == "<p>Hello <b>{name}</b>!</p>\n"
    assert format("<span>a</span><span>b</span>\n") == "<span>a</span><span>b</span>\n"
  end

  test "blank lines collapse to one, and a string expression becomes a string" do
    source = "<div>\n  <i title={\"x\"}>a</i>\n\n\n  <i>b</i>\n</div>\n"
    assert format(source) == "<div>\n  <i title=\"x\">a</i>\n\n  <i>b</i>\n</div>\n"
  end

  test "comments, slots and fragments stay" do
    source =
      "<div>\n  <!-- note -->\n  <:slot name=\"x\"><em>none</em></:slot>\n  <.content />\n  <b :else>y</b>\n</div>\n"

    assert format(source) == source
  end

  test "an element with :no-format stays as written, and its siblings are formatted" do
    source =
      "<div>\n<p   class=\"x\">a</p>\n  <pre :no-format   class=\"code\">  a  b\n    <b  title={ x }>c</b>   \n</pre>\n</div>\n"

    assert format(source) ==
             "<div>\n  <p class=\"x\">a</p>\n  <pre :no-format   class=\"code\">  a  b\n    <b  title={ x }>c</b>   \n</pre>\n</div>\n"

    assert format(format(source)) == format(source)
  end

  test "an inline element with :no-format stays on the line of its text" do
    source = "<p>Hello <span :no-format>a   b\n  c</span>!</p>\n"
    assert format(source) == source
  end

  test "a template that does not parse is left unchanged" do
    assert format("<div><span></div>") == "<div><span></div>"
  end

  test "formatting is idempotent" do
    source = ~S"""
    <a :concept={control(variant, intent, size)} href={href}   title={tooltip}>
      <span :if={icon != nil or slotted?(:leading)} :part="icon"><:slot name="leading"><Pyro.Components.Icon name={icon} size={size} /></:slot></span>
      <span :part="label"><:slot>{label}</:slot></span>
    </a>
    """

    once = format(source)
    assert format(once) == once
  end
end
