defmodule PyroManiac.Ordering.Info do
  @moduledoc "Introspection of `PyroManiac.Ordering`."
  @moduledoc group: "PyroManiac.Resource"

  @doc "Whether a resource has `PyroManiac.Ordering`."

  def ordered?(resource), do: PyroManiac.Ordering in Spark.extensions(resource)

  @doc """
  The ordering of a resource: `%{attribute:, scope:, move_action:,
  algorithm:}` and, from `PyroManiac.Ordering`, `parent` (the `belongs_to`
  of a tree, or nil; `scope` is then its attribute), from
  `PyroManiac.Ordering` (or the lane and the priority of
  `PyroManiac.KanBan`), or `nil`.
  """

  def ordering(resource) do
    cond do
      ordered?(resource) ->
        opt = &Spark.Dsl.Extension.get_opt(resource, [:ordering], &1, &2)

        parent = opt.(:parent, nil)

        %{
          attribute: opt.(:attribute, nil),
          scope: parent_attribute(resource, parent) || opt.(:scope, nil),
          parent: parent,
          move_action: opt.(:move_action, :move),
          algorithm: opt.(:algorithm, :fractional_index)
        }

      PyroManiac.KanBan.Lanes.lanes?(resource) ->
        opt = &Spark.Dsl.Extension.get_opt(resource, [:kan_ban_lanes], &1, &2)

        %{
          attribute: opt.(:position, :position),
          scope: opt.(:scope, nil),
          move_action: opt.(:move_action, :move),
          algorithm: :fractional_index
        }

      PyroManiac.KanBan.Info.has_kanban?(resource) ->
        %{
          attribute: PyroManiac.KanBan.Info.priority!(resource),
          scope: PyroManiac.KanBan.Info.lane_attribute!(resource),
          move_action: PyroManiac.KanBan.Info.move_action!(resource),
          algorithm: :fractional_index
        }

      true ->
        nil
    end
  rescue
    _ -> nil
  end

  @doc "The attribute of the `parent` relationship of a tree (`PyroManiac.Ordering`), or nil."
  def parent_attribute(_resource, nil), do: nil

  def parent_attribute(resource, parent) do
    case Ash.Resource.Info.relationship(resource, parent) do
      %{source_attribute: attribute} -> attribute
      _ -> nil
    end
  end
end
