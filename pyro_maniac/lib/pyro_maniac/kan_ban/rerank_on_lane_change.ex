defmodule PyroManiac.KanBan.RerankOnLaneChange do
  @moduledoc """
  Ash resource change for the updates that change the lane of a card but not
  its priority, for example a form or a bulk update. It puts the card at the
  end of its new lane.

  Without it, the card keeps its old priority. That key can already be in
  use in the new lane, and then the unique index on the lane and the
  priority refuses the update.

  The ranks are assigned in `before_batch/3`, which runs once for the
  changesets of a batch, just before they are written (for a single update,
  Ash runs it in a `before_action` hook). The cards of a batch that go to
  the same lane get successive ranks after its last card, in the order of
  the batch; a later batch reads the ranks that the earlier ones wrote.

  The move action sets the priority itself (`PyroManiac.KanBan.MoveCard`),
  so the change does nothing for it. An update that does not change the lane
  stays atomic, and so does an update of one record that does: the rank is
  computed in the UPDATE. A bulk update that changes the lane needs the
  `:stream` strategy.

  ## Options

    * `:lane` — the attribute name for lane grouping
    * `:priority` — the attribute name for the rank string
    * `:move_action` — the name of the move action
  """
  use Ash.Resource.Change

  require Ash.Expr
  import Ash.Expr, only: [expr: 1]

  alias PyroManiac.KanBan.AssignRank

  @impl true
  def batch_change(changesets, _opts, _context), do: changesets

  @impl true
  def before_batch(changesets, opts, context) do
    lane_field = Keyword.fetch!(opts, :lane)
    priority_field = Keyword.fetch!(opts, :priority)

    AssignRank.put_ranks(
      changesets,
      lane_field,
      priority_field,
      &rerank?(&1, opts),
      fn changeset ->
        lane = Ash.Changeset.get_attribute(changeset, lane_field)
        AssignRank.rank_after_last(changeset, lane_field, priority_field, lane, context)
      end
    )
  end

  # An atomic update of one record ranks it after the last card of its new
  # lane in the UPDATE (`pyro_kanban_compute_rank`, `PyroManiac.KanBan.PostgresExtension`).
  # The function is `STABLE`: the cards of an atomic bulk update would all get
  # the same rank, so a bulk update takes the stream strategy (`before_batch/3`).
  @impl true
  def atomic(changeset, opts, _context) do
    cond do
      not rerank?(changeset, opts) ->
        {:ok, changeset}

      match?(%Ash.Changeset.OriginalDataNotAvailable{}, changeset.data) ->
        {:not_atomic,
         "a bulk change of the kanban lane ranks each card after the last of its lane: " <>
           "use the stream strategy"}

      true ->
        {:ok, atomic_rank(changeset, opts)}
    end
  end

  defp atomic_rank(changeset, opts) do
    lane_field = Keyword.fetch!(opts, :lane)
    priority_field = Keyword.fetch!(opts, :priority)

    lane =
      case Keyword.fetch(changeset.atomics, lane_field) do
        {:ok, value} -> value
        :error -> Ash.Changeset.get_attribute(changeset, lane_field)
      end

    lane = if Ash.Expr.expr?(lane), do: lane, else: lane && to_string(lane)
    pkey = Ash.Resource.Info.primary_key(changeset.resource)
    record_id = changeset.data |> Map.get(hd(pkey)) |> to_string()

    rank_expr =
      expr(
        fragment(
          "pyro_kanban_compute_rank(?, ?, ?, (?)::text, ?, NULL, 'last')",
          ^AshPostgres.DataLayer.Info.table(changeset.resource),
          ^Atom.to_string(lane_field),
          ^Atom.to_string(priority_field),
          ^lane,
          ^record_id
        )
      )

    Ash.Changeset.atomic_update(changeset, priority_field, rank_expr)
  end

  defp rerank?(changeset, opts) do
    lane_field = Keyword.fetch!(opts, :lane)
    priority_field = Keyword.fetch!(opts, :priority)

    changeset.action && changeset.action.name != Keyword.fetch!(opts, :move_action) &&
      changing?(changeset, lane_field) && !changing?(changeset, priority_field)
  end

  defp changing?(changeset, field) do
    Ash.Changeset.changing_attribute?(changeset, field) or
      Keyword.has_key?(changeset.atomics, field)
  end
end
