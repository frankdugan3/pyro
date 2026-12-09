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

  test "detach checks the resource, the attachment and the blob" do
    params = %{"resource" => "Brewery.Recipe"}

    assert {:error, 404, "no resource \"Elixir.Nope\""} =
             Storage.detach(:pyro_maniac, %{"resource" => "Elixir.Nope"}, @scope)

    assert {:error, 404, "no attachment \"nope\""} =
             Storage.detach(:pyro_maniac, Map.put(params, "attachment", "nope"), @scope)

    assert {:error, 400, "blob_id is required"} =
             Storage.detach(:pyro_maniac, Map.put(params, "attachment", "photos"), @scope)

    assert {:error, 400, "id is required"} =
             Storage.detach(
               :pyro_maniac,
               Map.merge(params, %{"attachment" => "photos", "blob_id" => "b1"}),
               @scope
             )
  end

  test "an upload before the record needs an action that attaches the blobs" do
    params = %{"resource" => "Brewery.Recipe", "attachment" => "photos"}

    assert {:error, 400, "file is required"} = Storage.upload(:pyro_maniac, params, @scope)

    upload = %Plug.Upload{path: "/dev/null", filename: "hops.png", content_type: "image/png"}

    assert {:error, 404, "no action attaches uploaded files to :photos"} =
             Storage.upload(:pyro_maniac, Map.put(params, "file", upload), @scope)

    assert {:error, 404, "no resource \"Elixir.Nope\""} =
             Storage.upload(:pyro_maniac, %{"resource" => "Elixir.Nope"}, @scope)
  end

  test "discard checks the resource, the attachment and the blob" do
    params = %{"resource" => "Brewery.Recipe", "attachment" => "photos"}

    assert {:error, 404, "no resource \"Elixir.Nope\""} =
             Storage.discard(:pyro_maniac, %{"resource" => "Elixir.Nope"}, @scope)

    assert {:error, 404, "no attachment \"nope\""} =
             Storage.discard(:pyro_maniac, Map.put(params, "attachment", "nope"), @scope)

    assert {:error, 400, "blob_id is required"} = Storage.discard(:pyro_maniac, params, @scope)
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

    assert %{status: 400} =
             conn(:post, "/detach", %{"resource" => "Brewery.Recipe", "attachment" => "photos"})
             |> PyroManiac.Storage.Plug.call(opts)

    assert %{status: 400} =
             conn(:post, "/discard", %{"resource" => "Brewery.Recipe", "attachment" => "photos"})
             |> PyroManiac.Storage.Plug.call(opts)
  end
end
