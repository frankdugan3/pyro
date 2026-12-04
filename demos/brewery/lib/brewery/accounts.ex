defmodule Brewery.Accounts do
  @moduledoc false
  use Ash.Domain,
    otp_app: :brewery,
    extensions: [AshTypescript.Rpc]

  # The types of the users: the owners of the presets, and the presence;
  # the users that a comment may mention.
  typescript_rpc do
    resource Brewery.Accounts.User do
      rpc_action :list_users, :read
    end

    # The user's settings (Preferences), saved from the browser.
    resource Brewery.Accounts.UserPreferences do
      rpc_action :save_user_preferences, :save
    end
  end

  resources do
    resource Brewery.Accounts.Token
    resource Brewery.Accounts.User
    resource Brewery.Accounts.UserPreferences
  end

  domain do
    description "The users of the brewery and their tokens."
  end
end
