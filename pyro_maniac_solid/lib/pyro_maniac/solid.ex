defmodule PyroManiac.Solid do
  @moduledoc """
  The server side of the Solid client of PyroManiac.

  - **The runtime.** The npm package `pyro-maniac-solid` (in `assets/` of
    this library) has the Pyro component adapters, the RPC and the companion
    clients, the realtime channel, the list state, the filters, the boards,
    the layers, and the guard of the forms. It runs each read and action
    through the RPC functions that AshTypescript generates.
  - **The companion.** `PyroManiac.Solid.Plug` answers what only the server
    knows, for the actor of the request, by resource: `Ash.can?/3`, the
    chips of a filter, the kanban lanes, the options of a filter on a
    relationship, the filter presets, the Markdown preview, and the
    navigation for the user. `PyroManiac.Solid.Channel` pushes the realtime
    notifications and the presence.

  ## Configuration

      config :pyro_maniac_solid,
        # The application of the resources and the navigations (the
        # companion and the channel).
        otp_app: :my_app,
        # The Phoenix.Presence module of the application (presence).
        presence: MyAppWeb.Presence,
        # The name and the initials of an actor, for the presence.
        identity: {MyAppWeb.PyroManiac, :identity}
  """
  @moduledoc group: "PyroManiac"

  alias PyroManiac.Resource
  alias PyroManiac.Solid.Json

  @messages_path Path.expand("../../assets/src/messages.json", __DIR__)
  @external_resource @messages_path
  @runtime_messages @messages_path |> File.read!() |> Jason.decode!() |> Map.values()

  # The texts that the companion builds on the server (`PyroManiac.Solid.Plug`).
  @companion_messages ["The preview failed.", "You cannot do this.", "The action failed."]

  @doc """
  The msgids of the Solid runtime (`messages.json`) and of the companion.
  `PyroManiac.Gettext.msgids/1` lists them, so `mix
  pyro_maniac.gettext.extract` writes them into the app's POT file.
  """

  def msgids, do: Enum.uniq(@runtime_messages ++ @companion_messages)

  @doc "Returns the navigation modules (`use PyroManiac.Navigation`) of `otp_app`, sorted."

  defdelegate navigations(otp_app), to: PyroManiac.Navigation.Authorization

  @doc "The navigation module of `otp_app` with the name `name`, or `nil`."

  def find_navigation(otp_app, name) when is_binary(name) do
    Enum.find(navigations(otp_app), &(Json.atom(&1) == name))
  end

  def find_navigation(_otp_app, _name), do: nil

  @doc """
  The resource of `otp_app` with the name `name` (`"MyApp.Batch"`): an Ash
  resource with `PyroManiac.Resource`, else `nil`. The input of a client
  never makes an atom. A resource compiled since the application started
  (the code reloader) is found too (`PyroManiac.Helpers.app_modules/1`).
  """

  def find_resource(otp_app, name) when is_binary(name) do
    otp_app
    |> PyroManiac.Helpers.app_modules()
    |> Enum.find(&(Json.atom(&1) == name and resource?(&1)))
  end

  def find_resource(_otp_app, _name), do: nil

  @doc "Whether `module` is an Ash resource with the `PyroManiac.Resource` extension."

  def resource?(module) do
    Ash.Resource.Info.resource?(module) and
      Resource in Spark.extensions(module)
  end

  @doc "The application of the resources (`config :pyro_maniac_solid, :otp_app`)."

  def otp_app, do: Application.get_env(:pyro_maniac_solid, :otp_app)
end
