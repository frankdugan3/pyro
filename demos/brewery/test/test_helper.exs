# The browser tests (`@moduletag :playwright`) run with BREWERY_BROWSER_TESTS=1:
# the endpoint serves on its port (config/test.exs), and Playwright drives
# headless Chromium (`mise run browsers`) against the test bundles
# (`npm --prefix assets run build:test`).
if System.get_env("BREWERY_BROWSER_TESTS") == "1" do
  {:ok, _} = PhoenixTest.Playwright.Supervisor.start_link()
  Application.put_env(:phoenix_test, :base_url, BreweryWeb.Endpoint.url())
  ExUnit.start()
else
  ExUnit.start(exclude: [:playwright])
end

AshStorage.Service.Test.start()
Ecto.Adapters.SQL.Sandbox.mode(Brewery.Repo, :manual)
