defmodule PyroManiac.ServerRoute do
  @moduledoc """
  A route of the server (a LiveView, a controller) that `:pm-to` links to
  with its params, as it links to a page of the app:

      defmodule MyAppWeb.InterfaceDashboard do
        use PyroManiac.ServerRoute, route: "/workcenters/interfaces/:id"
      end

      <Link :pm-to="InterfaceDashboard(id: {i.id})">{i.label}</Link>

  The link checks the params as for a page (each param of the route is
  given and typed) and fills the path; a click loads it in full, past the
  app's router. `:pm-open-in` is refused, since the app cannot stack a
  route of the server over a page. The route stays in one place: the
  module that the router (`live "/workcenters/interfaces/:id", ...`) and
  the links agree on.
  """
  @moduledoc group: "PyroManiac"

  @doc false
  defmacro __using__(opts) do
    route = Keyword.fetch!(opts, :route)

    unless is_binary(route) and String.starts_with?(route, "/") do
      raise ArgumentError,
            "`use PyroManiac.ServerRoute` takes `route:`, a path that starts with `/`: `route: \"/interfaces/:id\"`."
    end

    quote do
      @doc "The route of the server: #{unquote(route)}."
      def route, do: unquote(route)

      @doc false
      def __pyro_maniac_server_route__, do: true
    end
  end

  @doc "Whether `module` is a route of the server (`use PyroManiac.ServerRoute`)."
  def server_route?(module) when is_atom(module),
    do: PyroManiac.Template.Ash.Check.exports?(module, :__pyro_maniac_server_route__, 0)

  def server_route?(_module), do: false
end
