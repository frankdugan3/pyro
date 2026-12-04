defmodule Brewery.Repo.Migrations.AddObanJobs do
  @moduledoc "The jobs table of Oban (the automatic steps of AshWorkflow)."
  use Ecto.Migration

  def up, do: Oban.Migration.up(version: 14)
  def down, do: Oban.Migration.down(version: 1)
end
