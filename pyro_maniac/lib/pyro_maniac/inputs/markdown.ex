defmodule PyroManiac.Inputs.Markdown do
  @moduledoc """
  The input type of a Markdown text (`PyroManiac.Inputs.InputType`): a text
  area, with a preview.

  `preview` names a function of the app, `render(markdown, scope)`, that
  gives the HTML of the preview, as the app renders the text elsewhere (its
  mentions, its links to records). The renderer calls it on the server with
  the scope of the request (`%{actor:, tenant:, context:}`) and sanitizes
  the HTML before it shows it. Without `preview`, the preview is the plain
  text.
  """
  @moduledoc group: "PyroManiac"

  @behaviour PyroManiac.Inputs.InputType

  @schema [
    preview: [
      type: {:tuple, [:atom, :atom]},
      doc:
        "A function `{Module, :function}` of arity 2 (`markdown`, `scope`) that gives the HTML of the preview."
    ],
    rows: [
      type: :pos_integer,
      default: 8,
      doc: "The number of rows of the text area."
    ]
  ]

  @impl true
  def schema, do: @schema

  @impl true
  def default_size, do: :prose

  @doc """
  The HTML of the preview of `markdown`: the `preview` function of the
  options, else `nil`. A result that is not a binary is `nil`.
  """
  def preview(opts, markdown, scope) when is_binary(markdown) do
    case Keyword.get(opts, :preview) do
      {module, fun} ->
        case apply(module, fun, [markdown, scope]) do
          html when is_binary(html) -> html
          _ -> nil
        end

      _ ->
        nil
    end
  end
end
