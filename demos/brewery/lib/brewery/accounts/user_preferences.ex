defmodule Brewery.Accounts.UserPreferences do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Preferences, AshTypescript.Resource]

  postgres do
    table "user_preferences"
    repo Brewery.Repo

    references do
      reference :owner, on_delete: :delete
    end
  end

  resource do
    description "The settings of a user (the theme, the density, the language, the time zone), on every device."
    plural_name :user_preferences
  end

  preferences do
    owner Brewery.Accounts.User
  end

  typescript do
    type_name "UserPreferences"
  end

  policies do
    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end
  end
end
