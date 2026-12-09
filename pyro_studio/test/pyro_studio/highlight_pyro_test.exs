defmodule Pyro.Studio.Highlight.PyroTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Highlight

  @source ~S'''
  defmodule Demo do
    use Pyro.Component

    component do
      template ~PYRO"""
      <span :if={label != nil} class="x">{label}</span>
      """

      style ~CSS"""
      :host { color: red; }
      """
    end
  end
  '''

  test "a component file highlights its template, its CSS and its Elixir" do
    {:ok, html} = Highlight.html(@source, "demo.ex")

    assert html =~
             ~r/<span class="l-keyword-directive" title="Renders the node only while[^"]*">:if<\/span>/

    assert html =~ ~s(<span class="l-tag">span</span>)
    assert html =~ ~s(<span class="l-tag-attribute">class</span>)
    assert html =~ ~s(<span class="l-variable">label</span>)
    assert html =~ ~s(<span class="l-property">color</span>)
    assert html =~ ~s(<span class="l-keyword-function">defmodule</span>)
    assert html =~ ~s(<span class="l-line-number" aria-hidden="true">5</span>)

    # Every byte of the source is in the output, once.
    text = html |> String.replace(~r/<span class="l-line-number"[^>]*>\d+<\/span>/, "") |> strip()
    assert text == String.trim_trailing(@source, "\n")
  end

  test "pyro fences in Markdown" do
    html =
      Pyro.Studio.Markdown.html("```pyro\n<.link navigate={@to}>Go</.link>\n```")
      |> Phoenix.HTML.safe_to_string()

    assert html =~ ~s(<code class="language-pyro")
    assert html =~ ~s(<span class="l-function">link</span>)
    assert html =~ ~s(<span class="l-tag-attribute">navigate</span>)
  end

  test "an Elixir file without sigils stays with Lumis" do
    {:ok, html} = Highlight.html("x = 1\n", "a.ex")
    assert html =~ ~s(<span class="l-operator">=</span>)
  end

  defp strip(html) do
    html
    |> String.replace(~r/<[^>]+>/, "")
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&quot;", "\"")
    |> String.replace("&#39;", "'")
    |> String.replace("&amp;", "&")
  end
end
