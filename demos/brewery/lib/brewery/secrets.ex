defmodule Brewery.Secrets do
  use AshAuthentication.Secret

  def secret_for(
        [:authentication, :tokens, :signing_secret],
        Brewery.Accounts.User,
        _opts,
        _context
      ) do
    Application.fetch_env(:brewery, :token_signing_secret)
  end
end
