defmodule PyroManiac.KanBan.AssignRank do
  @moduledoc """
  Ash resource change that assigns a fractional index rank on create
  if one is not already set. Appends the card to the end of its lane.

  The read of the last rank does not authorize. The rank is the order of
  all cards of the lane, and the actor can be permitted to read only some
  of them. A read with the actor would then give a rank that another card
  already has. The read uses the tenant of the changeset.

  ## Options

    * `:lane` — the attribute name for lane grouping (the scope of the order), or `nil`
    * `:priority` — the attribute name for the rank string
    * `:nil_scope?` — a nil lane is a scope of its own (the top level of a
      tree, `PyroManiac.Ordering`'s `parent`); without it a card without a
      lane gets the first rank
  """
  use Ash.Resource.Change

  alias PyroManiac.KanBan.FractionalIndex

  @impl true
  def change(changeset, opts, context) do
    lane_field = Keyword.fetch!(opts, :lane)
    priority_field = Keyword.fetch!(opts, :priority)

    if Ash.Changeset.get_attribute(changeset, priority_field) do
      changeset
    else
      Ash.Changeset.before_action(changeset, fn changeset ->
        rank = new_rank(changeset, lane_field, priority_field, opts[:nil_scope?], context)
        Ash.Changeset.force_change_attribute(changeset, priority_field, rank)
      end)
    end
  end

  defp new_rank(changeset, lane_field, priority_field, nil_scope?, context) do
    lane_value = lane_field && Ash.Changeset.get_attribute(changeset, lane_field)

    if is_nil(lane_value) and nil_scope?,
      do: rank_after_last_top(changeset, lane_field, priority_field, context),
      else: rank_after_last(changeset, lane_field, priority_field, lane_value, context)
  end

  @doc """
  Returns a rank after the last card of the lane `lane_value`. The card of
  the changeset is not included, so an update can move it to the end.
  """
  def rank_after_last(changeset, lane_field, priority_field, lane_value, context) do
    changeset
    |> last_rank(lane_field, priority_field, lane_value, context)
    |> FractionalIndex.generate_key_between(nil)
  end

  @doc "Returns a rank after the last record whose lane (a tree's parent) is nil."
  def rank_after_last_top(changeset, lane_field, priority_field, context) do
    changeset.resource
    |> Ash.Query.filter_input(%{lane_field => %{"is_nil" => true}})
    |> last(changeset, priority_field, context)
    |> FractionalIndex.generate_key_between(nil)
  end

  defp last_rank(_changeset, lane_field, _priority_field, nil, _context)
       when not is_nil(lane_field),
       do: nil

  # The actor goes with the read, because a domain can require an actor also
  # for a read that does not authorize.
  defp last_rank(changeset, lane_field, priority_field, lane_value, context) do
    changeset.resource
    |> filter_lane(lane_field, lane_value)
    |> last(changeset, priority_field, context)
  end

  defp last(query, changeset, priority_field, context) do
    query
    |> exclude_self(changeset)
    |> Ash.Query.sort([{priority_field, :desc}])
    |> Ash.Query.limit(1)
    |> Ash.Query.set_tenant(changeset.tenant)
    |> Ash.read!(actor: context && context.actor, authorize?: false)
    |> case do
      [record] -> Map.get(record, priority_field)
      _ -> nil
    end
  end

  # Without a lane (a `PyroManiac.Ordering` without `scope`), one order.
  defp filter_lane(query, nil, _value), do: query

  defp filter_lane(query, field, value),
    do: Ash.Query.filter_input(query, %{field => %{"eq" => value}})

  defp exclude_self(query, %{action_type: :update, data: data}) do
    pkey = Ash.Resource.Info.primary_key(query.resource)
    Ash.Query.filter_input(query, %{"not" => Map.new(pkey, &{&1, %{"eq" => Map.get(data, &1)}})})
  end

  defp exclude_self(query, _changeset), do: query
end
