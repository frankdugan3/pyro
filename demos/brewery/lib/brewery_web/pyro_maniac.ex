defmodule BreweryWeb.PyroManiac do
  @moduledoc "The configuration of PyroManiac.Solid that is a function of the app."

  @doc "The name and the initials of a user, for the presence."
  def identity(user) do
    # `name` is a `:ci_string`.
    name =
      case user do
        %{name: name} when not is_nil(name) and name != "" -> to_string(name)
        %{email: email} -> email |> to_string() |> String.split("@") |> hd()
        _ -> "Someone"
      end

    initials =
      name
      |> String.split(~r/[\s._-]+/, trim: true)
      |> Enum.take(2)
      |> Enum.map_join(&String.first/1)
      |> String.upcase()

    %{name: name, initials: initials}
  end

  @doc """
  The preview of a Markdown input: paragraphs, `**bold**`, and `_italic_`,
  on the escaped text. The client sanitizes the HTML again.

      iex> BreweryWeb.PyroManiac.markdown("**Hops** <b>", %{})
      "<p><strong>Hops</strong> &lt;b&gt;</p>"
  """
  def markdown(text, _scope) do
    text
    |> String.split(~r/\n\s*\n/, trim: true)
    |> Enum.map_join(fn paragraph ->
      html =
        paragraph
        |> Phoenix.HTML.html_escape()
        |> Phoenix.HTML.safe_to_string()
        |> String.replace(~r/\*\*(.+?)\*\*/, "<strong>\\1</strong>")
        |> String.replace(~r/(?<![\w])_(.+?)_(?![\w])/, "<em>\\1</em>")

      "<p>#{html}</p>"
    end)
  end
end
