defmodule Brewery.ExportTest do
  @moduledoc """
  Exports: a few selected rows download at once; a full export is a file
  that a job writes as the user who asked (`PyroManiac.Exports`, AshOban),
  which its owner downloads and hears of, and which goes after its
  retention.
  """
  use Brewery.DataCase, async: false

  alias Brewery.Factory
  alias Brewery.Production.{Batch, ExportFile, Notification}

  require Ash.Query

  setup do
    admin = Factory.user(:admin)
    one = Factory.batch(admin, %{batch_number: "B-EXP-1"})
    two = Factory.batch(admin, %{batch_number: "B-EXP-2"})
    %{admin: admin, one: one, two: two}
  end

  defp export(actor, input) do
    Batch
    |> Ash.ActionInput.for_action(
      :pyro_maniac_export_read,
      Map.merge(%{format: "csv", columns: [%{field: "batch_number", label: "Batch"}]}, input),
      actor: actor
    )
    |> Ash.run_action()
  end

  test "selected rows download at once", %{admin: admin, one: one} do
    assert {:ok, %{queued: false, data: data}} = export(admin, %{ids: [one.id]})
    assert Base.decode64!(data) == "﻿Batch\r\nB-EXP-1\r\n"
    assert Ash.read!(ExportFile, authorize?: false) == []
  end

  test "a full export is a job that writes the file as the user who asked", %{admin: admin} do
    assert {:ok, %{queued: true, id: id}} = export(admin, %{sort: "batchNumber"})

    assert %{state: :pending, owner_id: owner_id} = Ash.get!(ExportFile, id, actor: admin)
    assert owner_id == admin.id

    assert %{success: 1} = Oban.drain_queue(queue: :exports)

    # The file is in AshStorage, not in the row.
    file = Ash.get!(ExportFile, id, actor: admin, load: [file: :blob])
    assert file.state == :ready
    assert file.filename == "batches.csv"
    assert {:ok, data} = AshStorage.Operations.download(file.file.blob)
    assert data =~ "B-EXP-1\r\nB-EXP-2"
    assert DateTime.diff(file.expires_at, DateTime.utc_now(), :day) in 6..7

    assert [notification] =
             Notification
             |> Ash.Query.filter(recipient_id == ^admin.id and kind == "export_ready")
             |> Ash.read!(authorize?: false)

    assert inspect(notification) =~ "/exports/#{id}"

    # Another user does not see it.
    assert {:error, _} = Ash.get(ExportFile, id, actor: Factory.user(:admin))
  end

  test "the owner downloads the file; nobody else", %{admin: admin} do
    {:ok, %{id: id}} = export(admin, %{})
    Oban.drain_queue(queue: :exports)

    download = fn actor ->
      Plug.Test.conn(:get, "/#{id}")
      |> Ash.PlugHelpers.set_actor(actor)
      |> PyroManiac.Exports.Plug.call(
        PyroManiac.Exports.Plug.init(resource: Brewery.Production.ExportFile)
      )
    end

    conn = download.(admin)
    assert conn.status == 200
    assert conn.resp_body =~ "B-EXP-1"

    assert Plug.Conn.get_resp_header(conn, "content-disposition") == [
             ~s(attachment; filename="batches.csv")
           ]

    assert download.(Factory.user(:admin)).status == 404
    assert download.(nil).status == 404
  end

  test "an export of a read without `export? true`, or without a user, is refused" do
    assert {:error, _} =
             ExportFile
             |> Ash.Changeset.for_create(
               :request,
               %{resource: "Brewery.Production.Batch", read_action: "late", format: "csv"},
               actor: Factory.user(:admin)
             )
             |> Ash.create()

    assert {:error, _} =
             ExportFile
             |> Ash.Changeset.for_create(
               :request,
               %{resource: "Brewery.Production.Batch", read_action: "read", format: "csv"},
               actor: nil
             )
             |> Ash.create()
  end

  test "the retention policy drops the expired files, with their stored file", %{admin: admin} do
    {:ok, %{id: id}} = export(admin, %{})
    Oban.drain_queue(queue: :exports)

    file = Ash.get!(ExportFile, id, actor: admin, load: [file: :blob])
    blob = file.file.blob
    Ash.Seed.update!(file, %{expires_at: DateTime.add(DateTime.utc_now(), -60, :second)})

    AshOban.Test.schedule_and_run_triggers({ExportFile, :purge}, drain_queues?: true)
    # The blob's job purges the stored file (AshOban on the blob resource).
    Oban.drain_queue(queue: :storage)

    assert Ash.read!(ExportFile, authorize?: false) == []
    assert {:error, _} = Ash.get(Brewery.Production.StorageBlob, blob.id, authorize?: false)
    assert {:error, _} = AshStorage.Operations.download(blob)
  end
end
