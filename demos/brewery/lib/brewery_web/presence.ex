defmodule BreweryWeb.Presence do
  @moduledoc "The presence of the users on the pages (PyroManiac.Solid.Channel)."
  use Phoenix.Presence, otp_app: :brewery, pubsub_server: Brewery.PubSub
end
