defmodule Pyro.Studio.MarkdownTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Markdown

  test "html/1 renders Markdown and escapes raw HTML" do
    html =
      "Use `variant` and **one** button.\n\nA <b>raw</b> tag."
      |> Markdown.html()
      |> Phoenix.HTML.safe_to_string()

    assert html =~ "<p>Use <code>variant</code> and <strong>one</strong> button.</p>"
    assert html =~ "&lt;b&gt;raw&lt;/b&gt;"
  end

  test "html/1 gives nil for no text" do
    assert Markdown.html(nil) == nil
    assert Markdown.html("  \n") == nil
  end
end
