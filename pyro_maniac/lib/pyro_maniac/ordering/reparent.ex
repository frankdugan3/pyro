defmodule PyroManiac.Ordering.Reparent do
  @moduledoc """
  The change of the move action of a tree (`PyroManiac.Ordering` with
  `parent`): the record's new parent, from the `:target_id` and the
  `:placement` of the move.

    * `:inside` - the target is the new parent (the record goes last);
    * `:before`, `:after` - the record takes the target's parent;
    * `:last`, or no target - the top level.

  A move that would put the record inside itself or one of its descendants
  is refused with an error on `:target_id`, "a record cannot move into
  itself", whatever the check found. The target is read with the actor of
  the action (the policies apply), by the primary read. The check reads the
  ids of the new parent's ancestors without authorization (an accepted
  exception to the scope rule, as the count of a lane's limit): a record
  that the actor may not read can still be an ancestor, and nothing but
  the ids (and the parent ids) is read, so the refusal reveals nothing
  about it.

  ## Options

    * `:parent` - the `belongs_to` of the record to its parent
    * `:attribute` - its attribute
  """
  use Ash.Resource.Change

  require Ash.Query

  # Deeper than any tree that a user drags.
  @max_depth 100

  @impl true
  def change(changeset, opts, context) do
    attribute = Keyword.fetch!(opts, :attribute)
    target_id = Ash.Changeset.get_argument(changeset, :target_id)
    placement = Ash.Changeset.get_argument(changeset, :placement) || :last

    if placement == :last or is_nil(target_id) do
      Ash.Changeset.force_change_attribute(changeset, attribute, nil)
    else
      reparent(changeset, attribute, target_id, placement, read_opts(changeset, context))
    end
  end

  defp reparent(changeset, attribute, target_id, placement, opts) do
    case get(changeset.resource, target_id, opts) do
      nil ->
        Ash.Changeset.add_error(changeset, field: :target_id, message: "the target was not found")

      target ->
        parent = if placement == :inside, do: target_id, else: Map.get(target, attribute)

        if parent != nil and cycle?(changeset, attribute, parent),
          do:
            Ash.Changeset.add_error(changeset,
              field: :target_id,
              message: "a record cannot move into itself"
            ),
          else: Ash.Changeset.force_change_attribute(changeset, attribute, parent)
    end
  end

  # Whether the new parent is the record or one of its descendants: the
  # record is among the parent's ancestors (or is the parent).
  defp cycle?(changeset, attribute, parent) do
    id = changeset.data.id
    changeset |> ancestors(attribute, parent, @max_depth) |> Enum.member?(id)
  end

  defp ancestors(_changeset, _attribute, nil, _depth), do: []
  defp ancestors(_changeset, _attribute, id, 0), do: [id]

  defp ancestors(changeset, attribute, id, depth) do
    [id | ancestors(changeset, attribute, parent_id(changeset, attribute, id), depth - 1)]
  end

  # The parent id of a record, read without authorization (only the ids).
  defp parent_id(changeset, attribute, id) do
    changeset.resource
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.select([attribute])
    |> Ash.Query.set_tenant(changeset.tenant)
    |> Ash.Query.limit(1)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %{} = record} -> Map.get(record, attribute)
      _ -> nil
    end
  end

  defp get(resource, id, opts) do
    read = Ash.Resource.Info.primary_action!(resource, :read).name

    case Ash.get(resource, id, Keyword.put(opts, :action, read)) do
      {:ok, record} -> record
      _ -> nil
    end
  end

  defp read_opts(changeset, context) do
    [
      actor: context && context.actor,
      tenant: changeset.tenant,
      authorize?: (context && context.authorize?) != false
    ]
  end
end
