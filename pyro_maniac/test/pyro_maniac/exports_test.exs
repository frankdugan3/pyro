defmodule PyroManiac.ExportsTest do
  @moduledoc false
  # The files of exports (`PyroManiac.Exports`) without AshOban: `request`
  # writes the file at once, with the actor.
  use ExUnit.Case, async: false

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      allow_unregistered? true
    end
  end

  defmodule User do
    @moduledoc false
    use Ash.Resource, domain: PyroManiac.ExportsTest.Domain, data_layer: Ash.DataLayer.Ets

    ets do
      private? true
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read, :create]
    end
  end

  defmodule Blob do
    @moduledoc false
    use Ash.Resource,
      domain: PyroManiac.ExportsTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshStorage.BlobResource]

    ets do
      private? true
    end

    blob do
    end

    attributes do
      uuid_primary_key :id
    end
  end

  defmodule Attachment do
    @moduledoc false
    use Ash.Resource,
      domain: PyroManiac.ExportsTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshStorage.AttachmentResource]

    ets do
      private? true
    end

    attachment do
      blob_resource(PyroManiac.ExportsTest.Blob)
      host("export_file", PyroManiac.ExportsTest.ExportFile)
    end

    attributes do
      uuid_primary_key :id
    end
  end

  defmodule ExportFile do
    @moduledoc false
    use Ash.Resource,
      domain: PyroManiac.ExportsTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      authorizers: [Ash.Policy.Authorizer],
      extensions: [PyroManiac.Exports, AshStorage]

    ets do
      private? true
    end

    storage do
      service({AshStorage.Service.Test, []})
      blob_resource(PyroManiac.ExportsTest.Blob)
      attachment_resource(PyroManiac.ExportsTest.Attachment)
      has_one_attached(:file)
    end

    exports do
      owner PyroManiac.ExportsTest.User
      retention_days(2)
    end
  end

  defmodule Brew do
    @moduledoc false
    use Ash.Resource,
      domain: PyroManiac.ExportsTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [PyroManiac.Resource]

    pyro_maniac do
      default_label :number
      export_files(PyroManiac.ExportsTest.ExportFile)
      expose :read, export?: true
      expose :hidden
    end

    ets do
      private? true
    end

    resource do
      plural_name :brews
    end

    attributes do
      uuid_primary_key :id
      attribute :number, :string, public?: true, allow_nil?: false
    end

    actions do
      defaults [:read, create: [:number]]
      read :hidden
    end
  end

  setup do
    for r <- [Brew, User, ExportFile, Attachment, Blob], do: Ash.DataLayer.Ets.stop(r)
    for number <- ["B-2", "B-1"], do: Ash.create!(Brew, %{number: number})
    user = Ash.create!(User, %{})

    %{user: user}
  end

  defp request(input, actor) do
    ExportFile
    |> Ash.Changeset.for_create(
      :request,
      Map.merge(
        %{
          resource: inspect(Brew),
          read_action: "read",
          format: "csv",
          columns: [%{"field" => "number", "label" => "Number"}],
          sort: "number"
        },
        input
      ),
      actor: actor
    )
    |> Ash.create()
  end

  test "a request writes the file with the actor; the owner reads it", %{user: user} do
    assert {:ok, %{id: id}} = request(%{}, user)

    file = Ash.get!(ExportFile, id, actor: user, load: [file: :blob])
    assert file.state == :ready
    assert {:ok, "﻿Number\r\nB-1\r\nB-2\r\n"} = AshStorage.Operations.download(file.file.blob)
    assert file.size == byte_size("﻿Number\r\nB-1\r\nB-2\r\n")
    assert file.filename == "brews.csv"
    assert DateTime.diff(file.expires_at, DateTime.utc_now(), :hour) in 47..48
    assert PyroManiac.Exports.url(ExportFile, file) == "/exports/" <> id

    assert {:error, _} = Ash.get(ExportFile, id, actor: Ash.create!(User, %{}))
  end

  test "a read without `export? true`, a format or a resource that is not one", %{user: user} do
    assert {:error, error} = request(%{read_action: "hidden"}, user)
    assert Exception.message(error) =~ "no exposed read action"

    assert {:error, error} = request(%{format: "pdf"}, user)
    assert Exception.message(error) =~ "the format is"

    assert {:error, _} = request(%{resource: "Nope.Nothing"}, user)
    assert {:error, _} = request(%{}, nil)
  end

  test "the purge drops the file with the row", %{user: user} do
    {:ok, %{id: id}} = request(%{}, user)
    file = Ash.get!(ExportFile, id, actor: user, load: [file: :blob])
    blob = file.file.blob

    Ash.destroy!(file, action: :purge, authorize?: false)

    assert Ash.read!(Blob, page: [limit: 10]).results == []
    assert {:error, _} = AshStorage.Operations.download(blob)
  end

  test "a resource names its export file resource" do
    assert PyroManiac.Resource.Info.export_files(Brew) == ExportFile
  end

  test "an export file resource stores its file with AshStorage" do
    assert_raise Spark.Error.DslError, ~r/has_one_attached :file/, fn ->
      defmodule NoStorage do
        use Ash.Resource,
          domain: PyroManiac.ExportsTest.Domain,
          data_layer: Ash.DataLayer.Ets,
          authorizers: [Ash.Policy.Authorizer],
          extensions: [PyroManiac.Exports]

        exports do
          owner PyroManiac.ExportsTest.User
        end
      end
    end
  end
end
