defmodule Pyro.Test.NPM do
  @moduledoc false
  # The tests that compile TypeScript need esbuild and tsc. `test_helper.exs`
  # installs them once, before the async tests start, so no two tests unpack
  # the same package. The first run fetches them from the registry.

  def install! do
    for tool <- [:esbuild, :typescript], do: Pyro.Tools.bin!(tool)

    :ok
  end
end
