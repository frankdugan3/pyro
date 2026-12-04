defmodule PyroManiac.KanBan.LaneLimit do
  @moduledoc """
  Ash resource change of the move action of a board: a card does not move
  into a lane that has its limit of cards (a work-in-progress limit,
  `PyroManiac.KanBan.Info.lane_limit/2`). A move in the same lane (also
  to another row of a board with `rows`), a lane without a limit, or "No
  lane" is never refused.

  The count does not authorize: the limit is of all the cards of the lane,
  and the actor can be permitted to read only some of them (as
  `PyroManiac.KanBan.AssignRank` reads the ranks). The count uses the
  tenant of the changeset.

  ## Options

    * `:lane` — the attribute name for lane grouping
    * `:move_action` — the name of the move action
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, opts, context) do
    lane_field = Keyword.fetch!(opts, :lane)

    if (changeset.action && changeset.action.name == Keyword.fetch!(opts, :move_action)) and
         Ash.Changeset.changing_attribute?(changeset, lane_field) do
      Ash.Changeset.before_action(changeset, &refuse_full(&1, lane_field, context))
    else
      changeset
    end
  end

  @impl true
  def atomic(changeset, opts, context) do
    lane_field = Keyword.fetch!(opts, :lane)

    if (changeset.action && changeset.action.name == Keyword.fetch!(opts, :move_action)) and
         Ash.Changeset.changing_attribute?(changeset, lane_field),
       do: {:not_atomic, "a move into another lane counts the cards of the lane"},
       else: {:ok, change(changeset, opts, context)}
  end

  defp refuse_full(changeset, lane_field, context) do
    value = Ash.Changeset.get_attribute(changeset, lane_field)

    with false <- is_nil(value),
         limit when is_integer(limit) <-
           PyroManiac.KanBan.Info.lane_limit(changeset.resource, value),
         true <- count(changeset, lane_field, value, context) >= limit do
      Ash.Changeset.add_error(
        changeset,
        Ash.Error.Changes.InvalidAttribute.exception(
          field: lane_field,
          message: "the lane is full: it has its limit of %{limit} cards",
          vars: [limit: limit]
        )
      )
    else
      _ -> changeset
    end
  end

  defp count(changeset, lane_field, value, context) do
    changeset.resource
    |> Ash.Query.filter_input(%{lane_field => %{"eq" => value}})
    |> Ash.Query.set_tenant(changeset.tenant)
    |> Ash.count!(actor: context && context.actor, authorize?: false)
  end
end
