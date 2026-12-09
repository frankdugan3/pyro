defmodule PyroManiac.Directives.Options do
  @moduledoc """
  `:pm-options` reads the options of an input's `belongs_to` key: the
  records of a read of the key's destination, instead of its primary read.

      :pm-options="o <- Resource.action where ... sort ..."

  The value is a query, as `:pm-read`'s (`PyroManiac.Template.Ash.Query`),
  of the destination of the `belongs_to` whose key the input binds; it
  takes no `page`.

  **Where:** an input component with `:pm-field` (a Select, a Combobox).

  **Companions:** it goes beside `:pm-field`, whose lowering reads it.

  **Example** (Brewery, `forms/batch_fields.ex`): the brewer is one of
  the active staff.

      <Combobox :pm-field={:brewer_id} :pm-options="brewers <- Staff.read where active == true sort name" />

  **Errors:** no `:pm-field` beside it; a field that is not a `belongs_to`
  key with an exposed read; a read of another resource than the key's
  destination; a read of a relationship; a `page`.

  **Runtime:** the input's options object (`form.tsx`), read through
  `read.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :options,
    syntax: PyroManiac.Template.Ash.ReadSyntax,
    on: [:component],
    group: :lists,
    host: [:field],
    runtime: ["form.tsx", "read.ts"],
    doc:
      "The options of an input's `belongs_to` key: `<Combobox :pm-field={:brewer_id} :pm-options=\"s <- Staff.read where active == true\" />`."

  alias PyroManiac.Template.Ash.{Check, Query}

  import PyroManiac.Directive, only: [error: 2]

  @impl true
  def check(%Directive{value: %Query{} = q} = d, node, env) do
    if Enum.any?(node.ext, &(&1.name == :field)) do
      with {:ok, q} <- Check.query(q, env), do: {:ok, Extension.put(node, %{d | value: q})}
    else
      {:error,
       [
         error(
           d,
           "`:pm-options` gives the options of an input with `:pm-field`: `<Combobox :pm-field={:brewer_id} :pm-options=\"s <- Staff.read\" />`."
         )
       ]}
    end
  end

  # The input's lowering reads it (`PyroManiac.Template.Ash.Solid.relation_options/2`).
  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
