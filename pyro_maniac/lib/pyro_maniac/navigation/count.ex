defmodule PyroManiac.Navigation.Count do
  @moduledoc """
  The count badge of a navigation item: the number of records of a resource
  that match a filter expression, counted with the actor's scope (the
  policies apply) and counted again when the resource changes. No badge
  when the actor may not read the resource, or when nothing matches,
  unless `show_zero? true`: a count whose zero tells something (no late
  batches: all on time) shows "0".

      item :batches do
        page MyAppWeb.BatchesPage

        count MyApp.Batch do
          filter expr(late?)
          label "late"
          decoration :warning
        end
      end

      item :quality_tests do
        page MyAppWeb.QualityTestsPage

        count MyApp.QualityTest do
          filter expr(result == :fail)
          label "failed"
          show_zero? true
        end
      end

  The count of a `PyroManiac.Notifications` resource is the actor's unread
  notifications (its `:unread` read), unless `read_action` names another:

      item :today do
        page MyAppWeb.TodayPage
        count MyApp.Accounts.Notification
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
        doc:
          "The read action that counts. When omitted, `:unread` of a `PyroManiac.Notifications` resource, else the primary read action.",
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
      ],
      show_zero?: [
        doc:
          "Whether a count of zero shows a badge (\"0\"). By default nothing to count shows no badge (no unread notifications: no \"0\").",
        type: :boolean,
        default: false
      ]
    ]

  @doc """
  The read action that counts: `read_action`, else `:unread` of a
  `PyroManiac.Notifications` resource (the actor's unread notifications),
  else the primary read action.
  """
  def read_action(%__MODULE__{read_action: nil, resource: resource}) do
    if PyroManiac.Notifications.notifications?(resource),
      do: :unread,
      else: Ash.Resource.Info.primary_action!(resource, :read).name
  end

  def read_action(%__MODULE__{read_action: action}), do: action
end
