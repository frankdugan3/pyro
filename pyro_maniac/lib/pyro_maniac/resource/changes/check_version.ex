defmodule PyroManiac.Resource.Changes.CheckVersion do
  @moduledoc """
  The change of `conflicts version: :version` (`PyroManiac.Resource.Conflicts`)
  on each update: fails with an error on `expected_version` when the
  argument is given and the record's version differs from it, and
  increases the version.
  """

  use Ash.Resource.Change

  require Ash.Expr

  @message "was changed by someone else since it was opened"

  @impl true
  def change(changeset, opts, _context) do
    attribute = opts[:attribute]
    current = Map.get(changeset.data, attribute) || 0

    case Ash.Changeset.fetch_argument(changeset, :expected_version) do
      {:ok, expected} when not is_nil(expected) and expected != current ->
        Ash.Changeset.add_error(changeset, conflict())

      _ ->
        Ash.Changeset.force_change_attribute(changeset, attribute, current + 1)
    end
  end

  @impl true
  def atomic(changeset, opts, _context) do
    attribute = opts[:attribute]

    case Ash.Changeset.fetch_argument(changeset, :expected_version) do
      {:ok, expected} when not is_nil(expected) ->
        {:atomic,
         %{
           attribute =>
             Ash.Expr.expr(
               if ^Ash.Expr.ref(attribute) != ^expected do
                 error(Ash.Error.Changes.InvalidArgument, %{
                   field: :expected_version,
                   message: ^@message
                 })
               else
                 ^Ash.Expr.ref(attribute) + 1
               end
             )
         }}

      _ ->
        {:atomic, %{attribute => Ash.Expr.expr(^Ash.Expr.ref(attribute) + 1)}}
    end
  end

  defp conflict,
    do: Ash.Error.Changes.InvalidArgument.exception(field: :expected_version, message: @message)
end
