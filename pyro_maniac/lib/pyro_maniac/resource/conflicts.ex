defmodule PyroManiac.Resource.Conflicts do
  @moduledoc """
  The edit conflicts of a resource: its version attribute, an integer that
  each update increases.

  ```elixir
  pyro_maniac do
    default_label :name
    conflicts version: :version
  end
  ```

  Each update action gets a change that increases the version
  (`PyroManiac.Resource.Changes.CheckVersion`); each exposed update also
  gets the optional argument `expected_version`. A form of an update sends
  the version it was opened with, and the update fails with an error on
  `expected_version` when the record changed since: the form then shows
  the record's current values next to the user's. Every other update of a
  record in the client (an inline edit, `pm_run(...)` on an event, a card's
  move) sends the version of the record that it shows; on a conflict the
  record shows as it is now, and a toast lists theirs and mine with Apply
  mine again.

  Ash's `optimistic_lock` does not work through AshTypescript (its updates
  read the record again, so the version always matches), hence this check.
  Its error (`Ash.Error.Changes.StaleRecord`, the RPC error `stale_record`)
  is the same conflict to the client.
  """
  @moduledoc group: "PyroManiac"

  use PyroManiac.Dsl.Entity,
    name: :conflicts,
    describe: "The version attribute that detects edit conflicts.",
    schema: [
      version: [
        doc: "The integer attribute that each update increases.",
        required: true,
        type: :atom
      ]
    ]
end
