defmodule PyroManiac.Directives.OpenIn do
  @moduledoc """
  `:pm-open-in` says where `:pm-to` or `:pm-run` opens its target.

      :pm-open-in="modal"

  The value is `page` (the default), `modal` or `drawer`. A modal or a
  drawer stacks the target over the page as a layer (`layer=<url>~modal`
  in the URL; the runtime's `LayerHost` renders it); `:pm-run` opens its
  form there. A link in the rows of a read, whose param is the row's id,
  names that read, so the layer has Previous and Next through its rows.

  **Where:** beside `:pm-to` or `:pm-run`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <Link :pm-to="BatchPage(id: {b.id})" :pm-open-in="modal">{b.batch_number}</Link>

  **Errors:** neither `:pm-to` nor `:pm-run` beside it; a `:pm-to` of a
  route of the server; an unknown value.

  **Runtime:** `layers.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"open-in",
    syntax: PyroManiac.Template.Ash.OpenSyntax,
    on: [:element, :component],
    group: :pages,
    host: [:to, :run],
    runtime: ["layers.tsx"],
    doc: "Where `:pm-to` or `:pm-run` opens its target: `page`, `modal` or `drawer`."

  import PyroManiac.Directive, only: [error: 2]

  @impl true
  def check(d, node, _env) do
    if Enum.any?(node.ext, &(&1.name in [:to, :run])),
      do: {:ok, node},
      else:
        {:error,
         [
           error(
             d,
             "`:pm-open-in` says where `:pm-to` or `:pm-run` opens its target; this node has neither."
           )
         ]}
  end

  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
