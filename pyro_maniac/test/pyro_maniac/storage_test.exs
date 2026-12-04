defmodule PyroManiac.StorageTest do
  # The upload endpoint finds the attachment among the AshStorage attachments
  # of a resource of the application; the names of the client never make an
  # atom. (A real upload is in the browser tests of the demo.)
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias PyroManiac.Storage

  doctest PyroManiac.Storage

  @scope %{actor: nil, tenant: nil, context: %{}}

  test "only a resource of the application with PyroManiac.Resource and AshStorage" do
    assert {:error, 404, "no resource \"Elixir.Nope\""} =
             Storage.attach(:pyro_maniac, %{"resource" => "Elixir.Nope"}, @scope)

    assert {:error, 404, "no resource \"Brewery.Batch\""} =
             Storage.attach(:pyro_maniac, %{"resource" => "Brewery.Batch"}, @scope)

    assert {:error, 400, "resource is required"} = Storage.attach(:pyro_maniac, %{}, @scope)

    assert Storage.find_resource(:pyro_maniac, "Brewery.Recipe") == Brewery.Recipe
  end

  test "only an attachment of the resource" do
    params = %{"resource" => "Brewery.Recipe"}

    assert {:error, 404, "no attachment \"nope\""} =
             Storage.attach(:pyro_maniac, Map.put(params, "attachment", "nope"), @scope)

    assert {:error, 400, "attachment is required"} = Storage.attach(:pyro_maniac, params, @scope)

    assert {:error, 400, "file is required"} =
             Storage.attach(:pyro_maniac, Map.put(params, "attachment", "photos"), @scope)
  end

  test "the plug answers JSON" do
    opts = PyroManiac.Storage.Plug.init(otp_app: :pyro_maniac)

    conn =
      conn(:post, "/attach", %{"resource" => "Elixir.Nope"})
      |> PyroManiac.Storage.Plug.call(opts)

    assert conn.status == 404
    assert get_resp_header(conn, "content-type") |> hd() =~ "application/json"
    assert Jason.decode!(conn.resp_body) == %{"error" => "no resource \"Elixir.Nope\""}

    assert %{status: 404} = conn(:get, "/attach") |> PyroManiac.Storage.Plug.call(opts)
  end
end
