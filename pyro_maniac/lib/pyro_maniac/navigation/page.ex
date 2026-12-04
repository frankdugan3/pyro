defmodule PyroManiac.Navigation.Page do
  @moduledoc """
  A page that a `page` item or a `page` command of the navigation opens: a
  module that exports `route/0`, its URL path (a string that starts with
  `/`). A navigation link has no parameters, so the route of a page that
  the navigation opens has none.

      defmodule MyAppWeb.BatchesPage do
        def route, do: "/batches"
        def authorize_with, do: {MyApp.Batch, :read}
      end

  The optional `authorize_with/0` names the read that decides whether the
  actor may open the page: `{resource, action}` (a read action of the
  resource). `PyroManiac.Navigation.Authorization` checks it with
  `Ash.can?/3` (`maybe_is: true, run_queries?: false`). Without it, the
  item is visible to every actor that its `authorizer` allows.
  """
  @moduledoc group: "PyroManiac.Navigation"

  # A page of a `PyroManiac.App` (an app component with `route` and
  # `authorize_with`) exports both functions.

  @doc "Whether `module` is a page: it is compiled and exports `route/0`."
  def page?(module) when is_atom(module) do
    compiled?(module) and function_exported?(module, :route, 0)
  end

  def page?(_module), do: false

  # A hard wait for the module: pages link to each other, so their own
  # checks wait softly and give way (`Code.ensure_compiled/1` gives
  # `:unavailable` in a deadlock), while the navigation waits for the page.
  defp compiled?(module) do
    Code.ensure_compiled!(module)
    true
  rescue
    ArgumentError -> false
  end

  @doc "The route of a page, or `nil` if `module` is not a page."
  def route(module), do: if(page?(module), do: module.route())

  @doc """
  The read that authorizes a page: `{resource, action}`, or `nil` (the
  page does not name one, or `module` is not a page).
  """
  def authorize_with(module) do
    if page?(module) and function_exported?(module, :authorize_with, 0) do
      case module.authorize_with() do
        {resource, action} when is_atom(resource) and is_atom(action) -> {resource, action}
        _ -> nil
      end
    end
  end
end
