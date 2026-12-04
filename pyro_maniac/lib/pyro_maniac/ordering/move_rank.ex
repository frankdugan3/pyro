defmodule PyroManiac.Ordering.MoveRank do
  @moduledoc """
  The change of the move action of `PyroManiac.Ordering`: the new rank of the
  record, computed atomically in the database by `pyro_order_compute_rank`
  (from `PyroManiac.KanBan.PostgresExtension`, version 3).

  Reads the arguments of the move action: `:target_id` (the record to move
  before or after) and `:placement` (`:before`, `:after`, or `:last`; a
  tree's `:inside` is the last of the new siblings). A nil scope (the top
  level of a tree) is a scope of its own.

  ## Options

    * `:scope` — the attribute whose records have their own order, or `nil`
    * `:attribute` — the rank attribute
  """
  use Ash.Resource.Change

  require Ash.Expr

  @impl true
  def change(changeset, opts, _context) do
    scope = Keyword.get(opts, :scope)
    attribute = Keyword.fetch!(opts, :attribute)
    table = AshPostgres.DataLayer.Info.table(changeset.resource)
    scope_value = scope && Ash.Changeset.get_attribute(changeset, scope)
    scope_value = scope_value && to_string(scope_value)
    placement = placement(changeset)

    target_id =
      if placement == "last", do: nil, else: Ash.Changeset.get_argument(changeset, :target_id)

    rank =
      Ash.Expr.expr(
        fragment(
          "pyro_order_compute_rank(?, ?, ?, ?, ?, ?, ?)",
          ^table,
          ^(scope && Atom.to_string(scope)),
          ^Atom.to_string(attribute),
          ^scope_value,
          ^to_string(changeset.data.id),
          ^(target_id && to_string(target_id)),
          ^placement
        )
      )

    Ash.Changeset.atomic_update(changeset, attribute, rank)
  end

  @doc false
  # `inside` (a tree's `PyroManiac.Ordering.Reparent` set the parent) is the
  # last of the new siblings.
  def placement(changeset) do
    case Ash.Changeset.get_argument(changeset, :placement) do
      nil -> "last"
      :inside -> "last"
      placement -> to_string(placement)
    end
  end
end
