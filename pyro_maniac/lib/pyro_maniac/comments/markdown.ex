defmodule PyroManiac.Comments.Markdown do
  @moduledoc """
  The HTML of a comment body (`PyroManiac.Comments`): Markdown rendered
  with MDEx and sanitized (MDEx's default sanitizer: no scripts, no event
  handlers, no `style`), so the client may put it into the page as it is.
  Raw HTML in the body is escaped. Each mention, `@Name` of a mentioned
  person, is a link to the comment resource's `mention_href`; without
  one it is plain text.

  Without the `mdex` package, the body is escaped text in paragraphs.

      iex> PyroManiac.Comments.Markdown.html("**Dry hop** now, @Ana Lima", [{"u1", "Ana Lima"}], "/people/:id")
      ~s(<p><strong>Dry hop</strong> now, <a href="/people/u1" rel="noopener noreferrer">@Ana Lima</a></p>)
  """
  @moduledoc group: "PyroManiac.Resource"

  @doc """
  The sanitized HTML of `body`, with the `@Name` of each mention
  (`[{id, name}]`) a link to `href` (`:id` is the person's id, URL-encoded);
  with a nil `href` a mention is plain text. `nil` for a nil or blank body.

      iex> PyroManiac.Comments.Markdown.html("Hi @Ana", [{"u1", "Ana"}])
      "<p>Hi @Ana</p>"
  """
  def html(body, mentions \\ [], href \\ nil)
  def html(nil, _mentions, _href), do: nil

  def html(body, mentions, href) when is_binary(body) do
    if String.trim(body) == "", do: nil, else: markdown(body, mentions, href)
  end

  if Code.ensure_loaded?(MDEx) do
    defp markdown(body, mentions, href) do
      {:ok, doc} = MDEx.parse_document(body, render: [escape: true])
      doc = if mentions == [] or is_nil(href), do: doc, else: link_mentions(doc, mentions, href)

      case MDEx.to_html(doc,
             render: [escape: true],
             sanitize: MDEx.Document.default_sanitize_options()
           ) do
        {:ok, html} -> html
        {:error, _} -> plain(body)
      end
    end

    defp link_mentions(doc, mentions, href) do
      names =
        mentions |> Enum.sort_by(&(-String.length(elem(&1, 1)))) |> Enum.uniq_by(&elem(&1, 1))

      pattern =
        ~r/@(#{Enum.map_join(names, "|", &Regex.escape(elem(&1, 1)))})/u

      by_name = Map.new(names, fn {id, name} -> {name, id} end)

      MDEx.traverse_and_update(doc, fn
        %MDEx.Link{} = link ->
          link

        %{nodes: nodes} = node when is_list(nodes) ->
          %{node | nodes: Enum.flat_map(nodes, &split(&1, pattern, by_name, href))}

        node ->
          node
      end)
    end

    defp split(%MDEx.Text{literal: text}, pattern, by_name, href) do
      pattern
      |> Regex.split(text, include_captures: true, trim: true)
      |> Enum.map(fn part ->
        case Regex.run(pattern, part) do
          [^part, name] ->
            %MDEx.Link{
              url: url(href, by_name[name]),
              title: "",
              nodes: [%MDEx.Text{literal: part}]
            }

          _ ->
            %MDEx.Text{literal: part}
        end
      end)
    end

    defp split(node, _pattern, _by_name, _href), do: [node]

    defp url(href, id), do: String.replace(href, ":id", URI.encode_www_form(to_string(id)))
  else
    defp markdown(body, _mentions, _href), do: plain(body)
  end

  defp plain(body) do
    body
    |> String.split(~r/\n\s*\n/, trim: true)
    |> Enum.map_join("\n", fn paragraph ->
      escaped =
        paragraph
        |> Phoenix.HTML.html_escape()
        |> Phoenix.HTML.safe_to_string()
        |> String.replace("\n", "<br>")

      "<p>#{escaped}</p>"
    end)
  end
end
