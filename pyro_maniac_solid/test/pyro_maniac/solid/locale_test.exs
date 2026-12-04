defmodule PyroManiac.Solid.LocaleTest do
  use ExUnit.Case, async: true

  import Plug.Test
  import Plug.Conn

  alias PyroManiac.Solid.{Locale, Rpc}

  defp request(locale) do
    conn = conn(:post, "/rpc/run")
    if locale, do: put_req_header(conn, "x-pyro-locale", locale), else: conn
  end

  test "the page's locale goes into the Ash context, beside the context there" do
    conn =
      "pt-BR"
      |> request()
      |> Ash.PlugHelpers.set_context(%{source: :test})
      |> Locale.call(Locale.init([]))

    assert Ash.PlugHelpers.get_context(conn) == %{source: :test, locale: "pt-BR"}
  end

  test "a header that is not a locale tag is ignored" do
    for given <- [nil, "", "de;q=1", "../etc", "<b>"] do
      conn = given |> request() |> Locale.call([])
      assert Ash.PlugHelpers.get_context(conn) == nil
    end
  end

  # Without ash_localize the RPC's results are AshTypescript's.
  test "without ash_localize, a result stays as it is" do
    result = %{
      "success" => false,
      "errors" => [%{"message" => "must be %{x}", "vars" => %{x: 1}}]
    }

    assert Rpc.present(result, "de") == result
  end
end
