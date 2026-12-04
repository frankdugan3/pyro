defmodule Brewery.Repo do
  use AshPostgres.Repo,
    otp_app: :brewery

  @impl true
  def installed_extensions do
    # Add extensions here, and the migration generator will install them.
    # The rank of the ordered records and of the kanban cards (PyroManiac).
    ["ash-functions", "citext", PyroManiac.KanBan.PostgresExtension]
  end

  # Don't open unnecessary transactions
  # will default to `false` in 4.0
  @impl true
  def prefer_transaction? do
    false
  end

  @impl true
  def min_pg_version do
    %Version{major: 16, minor: 0, patch: 0}
  end
end
