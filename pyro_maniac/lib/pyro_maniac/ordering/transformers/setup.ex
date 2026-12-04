defmodule PyroManiac.Ordering.Transformers.Setup do
  @moduledoc false

  use Spark.Dsl.Transformer

  alias PyroManiac.Dsl.Error
  alias PyroManiac.Ordering.Setup
  alias Spark.Dsl.Transformer

  @ash_resource_transformers Ash.Resource.Dsl.transformers()

  @impl true
  def after?(transformer) when transformer in @ash_resource_transformers, do: true
  def after?(_), do: false

  @impl true
  def transform(dsl) do
    module = Transformer.get_persisted(dsl, :module, nil)
    attribute = Transformer.get_option(dsl, [:ordering], :attribute)
    move = Transformer.get_option(dsl, [:ordering], :move_action, :move)

    case Transformer.get_option(dsl, [:ordering], :parent) do
      nil ->
        scope = Transformer.get_option(dsl, [:ordering], :scope)

        dsl =
          dsl
          |> setup(attribute, scope, module)
          |> Setup.add_assign_rank(scope, attribute)
          |> Setup.add_move_action(
            move,
            List.wrap(scope),
            {PyroManiac.Ordering.MoveRank, scope: scope, attribute: attribute},
            module,
            [:ordering, :move_action]
          )

        {:ok, dsl}

      parent ->
        scope = parent_attribute!(dsl, parent, module)

        dsl =
          dsl
          |> setup(attribute, scope, module)
          |> Setup.add_assign_rank(scope, attribute, nil_scope?: true)
          |> Setup.add_move_action(
            move,
            [],
            [
              {PyroManiac.Ordering.Reparent, parent: parent, attribute: scope},
              {PyroManiac.Ordering.MoveRank, scope: scope, attribute: attribute}
            ],
            module,
            [:ordering, :move_action],
            Setup.placements() ++ [:inside]
          )

        {:ok, dsl}
    end
  end

  defp setup(dsl, attribute, scope, module) do
    dsl
    |> Setup.ensure_rank_attribute(attribute, module, [:ordering, :attribute])
    |> Setup.set_column_collation(attribute)
    |> Setup.ensure_unique_index(List.wrap(scope) ++ [attribute], "#{attribute}_order_index")
  end

  # The attribute of a `belongs_to` of the resource to itself.
  defp parent_attribute!(dsl, parent, module) do
    fail = fn why, fix ->
      Error.raise!(
        module: module,
        location: Transformer.get_opt_anno(dsl, [:ordering], :parent),
        path: [:ordering, :parent],
        why: why,
        fix: fix
      )
    end

    if Transformer.get_option(dsl, [:ordering], :scope),
      do:
        fail.("`parent` and `scope` are both set", "remove `scope`: a tree's scope is its parent")

    case Enum.find(Transformer.get_entities(dsl, [:relationships]), &(&1.name == parent)) do
      %{type: :belongs_to, destination: ^module, source_attribute: attribute} ->
        attribute

      nil ->
        fail.(
          "#{inspect(module)} has no relationship #{inspect(parent)}",
          "add `belongs_to #{inspect(parent)}, __MODULE__`, or name the one it has"
        )

      _ ->
        fail.(
          "`#{parent}` is not a `belongs_to` of #{inspect(module)} to itself",
          "name the `belongs_to` of a record to its parent record"
        )
    end
  end
end
