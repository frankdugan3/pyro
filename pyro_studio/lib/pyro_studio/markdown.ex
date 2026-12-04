defmodule Pyro.Studio.Markdown do
  @moduledoc """
  Renders short Markdown from the library, such as a component's description and guide.

  Raw HTML in the text is escaped, and code blocks are highlighted by Lumis with the classes
  of `/highlight.css`.
  """

  @options [
    extension: [strikethrough: true, table: true, autolink: true, tasklist: true],
    parse: [smart: false],
    render: [unsafe: false, escape: true],
    syntax_highlight: [engine: :lumis, opts: [formatter: :html_linked]]
  ]

  @doc "The text as safe HTML. `nil` and blank text give `nil`."
  def html(nil), do: nil

  def html(text) when is_binary(text) do
    if String.trim(text) == "" do
      nil
    else
      case MDEx.to_html(
             text,
             @options ++ [codefence_renderers: Pyro.Studio.Highlight.codefence_renderers()]
           ) do
        {:ok, html} -> Phoenix.HTML.raw(html)
        {:error, _} -> text
      end
    end
  end
end
