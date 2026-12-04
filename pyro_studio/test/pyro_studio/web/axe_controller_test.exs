defmodule Pyro.Studio.Web.AxeControllerTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.Axe
  alias Pyro.Studio.Fixtures

  test "serves axe.min.js from the package directory", %{conn: conn} do
    conn = get(conn, "/vendor/axe-core/axe.min.js?v=4.14.0")

    assert response(conn, 200) =~ "window.axe"
    assert [type] = get_resp_header(conn, "content-type")
    assert type =~ "text/javascript"
    assert get_resp_header(conn, "cache-control") == ["private, max-age=86400"]
  end

  test "a missing package is a 404 that says how to install it", %{conn: conn} do
    Fixtures.put_env(:axe_dir, Path.join(System.tmp_dir!(), "pyro-no-axe"))

    body = conn |> get("/vendor/axe-core/axe.min.js") |> response(404)
    assert body =~ "axe-core is not installed"
    assert body =~ "axe_install: false"
    assert body =~ ~s(config :pyro, :npm, "axe-core": "4.14.0")
    assert body =~ "mix pyro.npm.install"
  end

  test "another installed version counts as missing" do
    dir = Path.join(System.tmp_dir!(), "pyro-old-axe-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "package.json"), ~s({"version": "4.0.0"}))
    File.write!(Path.join(dir, "axe.min.js"), "window.axe = {};")
    on_exit(fn -> File.rm_rf(dir) end)
    Fixtures.put_env(:axe_dir, dir)

    assert {:error, message} = Axe.ensure()
    assert message =~ "not installed"
    assert Axe.url() == "/vendor/axe-core/axe.min.js?v=4.0.0"
  end
end
