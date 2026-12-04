defmodule PyroManiac.Navigation.Count do
  @moduledoc """
  The count badge of a navigation item: the number of records of a resource
  that match a filter expression, counted with the actor's scope (the
  policies apply) and counted again when the resource changes. No badge
  when the actor may not read the resource.

      item :batches do
        page MyAppWeb.BatchesPage

        count MyApp.Batch do
          filter expr(late?)
          label "late"
          decoration :warning
        end
      end
  """

  use PyroManiac.Dsl.Entity,
    name: :count,
    args: [:resource],
    imports: [Ash.Expr],
    describe: "Declare the count badge of a navigation item.",
    schema: [
      resource: [
        doc: "The Ash resource whose records are counted.",
        required: true,
        type: :atom
      ],
      filter: [
        doc: "The records that count, an expression (`expr(late?)`). Every record without one.",
        type: :any
      ],
      read_action: [
        doc: "The read action that counts. The primary read action when omitted.",
        type: :atom
      ],
      label: [
        doc:
          "What the count counts, for assistive technology and the tooltip (`\"late\"`: \"3 late\").",
        type: :string
      ],
      decoration: [
        doc:
          "The meaning of the badge: `:neutral` (the default), `:info`, `:success`, `:warning`, or `:danger`.",
        type: {:one_of, PyroManiac.Dsl.Type.decorations()},
        default: :neutral
      ]
    ]
end
