defmodule PyroManiac.Navigation.Authorization do
  @moduledoc """
  Authorization filtering for navigation trees.

  Filters navigation items based on the current user's scope: an item
  with an `authorizer` calls it; a `page` item checks the read that its
  page names (`PyroManiac.Navigation.Page.authorize_with/1`) with
  `Ash.can?/3` and `maybe_is: true, run_queries?: false`: the strict check
  of the policies, with no query. Groups with no visible children after
  filtering are removed.

  The answer is exact only when the strict check decides the read policy
  (simple checks of the actor). Refer to the Policies guide.
  """

  alias PyroManiac.Navigation.{Group, Item}

  @doc """
  Filters a navigation tree, removing items the given scope is not authorized to see.

  Recursively filters group children and removes empty groups. A `nil` scope
  is passed through to `Ash.can?/3` as a `nil` actor — items whose policies
  require an authenticated actor are filtered out.
  """

  def filter_authorized(entities, scope) do
    entities
    |> Enum.map(fn
      %Group{items: items} = group ->
        filtered = filter_authorized(items || [], scope)
        %{group | items: filtered}

      %Item{} = item ->
        item
    end)
    |> Enum.filter(fn
      %Group{items: []} -> false
      %Group{} -> true
      %Item{authorizer: fun} when is_function(fun, 1) -> fun.(scope)
      %Item{page: page} when not is_nil(page) -> authorized?(page, scope)
      %Item{} -> true
    end)
  end

  @doc """
  Whether `scope` may open a page: the read that the page names
  (`PyroManiac.Navigation.Page.authorize_with/1`) is authorized. A page
  that names no read is allowed.
  """

  def authorized?(page_module, scope) do
    case PyroManiac.Navigation.Page.authorize_with(page_module) do
      {resource, action} ->
        Ash.can?({resource, action}, scope, maybe_is: true, run_queries?: false)

      nil ->
        true
    end
  rescue
    _ -> true
  end

  @doc """
  Whether the actor may open a page: no `page` item of a navigation module
  of `otp_app` opens it, or an item that opens it has no `authorizer`, or
  its `authorizer` is true for the actor. The `authorizer` of an item hides
  it in the navigation; this keeps its page closed too, for a renderer
  that checks it. The data stays protected by the policies in any case.
  """

  def page_allowed?(otp_app, page, actor) do
    otp_app
    |> navigations()
    |> Enum.flat_map(&(&1 |> PyroManiac.Navigation.Info.nav_tree() |> nav_items()))
    |> Enum.filter(&(&1.page == page))
    |> case do
      [] -> true
      items -> Enum.any?(items, &item_allowed?(&1, actor))
    end
  end

  @doc "The navigation modules (`use PyroManiac.Navigation`) of `otp_app`, sorted."

  def navigations(otp_app) do
    otp_app
    |> PyroManiac.Helpers.app_modules()
    |> Enum.filter(fn module ->
      Code.ensure_loaded?(module) and function_exported?(module, :spark_is, 0) and
        Spark.Dsl.is?(module, PyroManiac.Navigation)
    end)
  end

  defp item_allowed?(%Item{authorizer: fun}, actor) when is_function(fun, 1),
    do: fun.(actor) == true

  defp item_allowed?(_item, _actor), do: true

  defp nav_items(entities) do
    Enum.flat_map(entities, fn
      %Group{items: items} -> nav_items(items || [])
      %Item{} = item -> [item]
    end)
  end
end
