defmodule Pyro.Studio.HighlightTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Highlight

  test "html/2 highlights by file name, with token classes and line numbers" do
    {:ok, html} = Highlight.html("defmodule A do\nend\n", "lib/a.ex")
    assert html =~ ~s(<pre class="lumis code">)
    assert html =~ ~s(<code class="language-elixir")
    assert html =~ ~s(<span class="l-line" data-line="2">)
    assert html =~ ~s(<span class="l-line-number" aria-hidden="true">1</span>)
    assert html =~ ~s(<span class="l-keyword-function">defmodule</span>)
    refute html =~ "style="

    {:ok, ts} = Highlight.html("const a: number = 1;\n", "src/x.tsx")
    assert ts =~ ~s(class="language-tsx")
  end

  test "html/2 escapes the source" do
    {:ok, html} = Highlight.html(~s(const a = "<script>";\n), "a.ts")
    refute html =~ "<script>"
    assert html =~ "&lt;script&gt;"
  end

  test "css/0 merges the light and dark themes into light-dark() and keeps the layout layer" do
    css = Highlight.css()
    assert css =~ ~r/\.l-string \{\n  color: light-dark\(#[0-9a-f]{6}, #[0-9a-f]{6}\);\n\}/
    assert css =~ ".lumis {\n  color: var(--ink);\n  background-color: var(--panel);\n}"
    assert css =~ "@layer lumis {"
    assert css =~ "pre.lumis > code > span.l-line {"
    refute css =~ "/* github_light"
  end
end
