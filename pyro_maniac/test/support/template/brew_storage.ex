defmodule PyroManiac.Fixtures.Brew.Blob do
  @moduledoc false
  # The files of the attachments (AshStorage).
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshStorage.BlobResource, AshTypescript.Resource]

  blob do
  end

  typescript do
    type_name("FixtureBlob")
  end

  attributes do
    uuid_primary_key :id
  end
end

defmodule PyroManiac.Fixtures.Brew.StampedAttachment do
  @moduledoc false
  # The attachments of a tasting, with the time they were attached, which
  # `:pm-activity` shows.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshStorage.AttachmentResource, AshTypescript.Resource]

  attachment do
    blob_resource(PyroManiac.Fixtures.Brew.Blob)
    belongs_to_resource(:tasting, PyroManiac.Fixtures.Brew.Tasting)
  end

  typescript do
    type_name("FixtureStampedAttachment")
  end

  attributes do
    uuid_primary_key :id
    create_timestamp :inserted_at, public?: true
  end
end

defmodule PyroManiac.Fixtures.Brew.Tasting do
  @moduledoc false
  # A tasting with its photos (`:pm-activity` shows who attached them).
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource, AshStorage]

  pyro_maniac do
    default_label :notes

    expose :read do
      loads [:*, :photos]
    end
  end

  typescript do
    type_name("FixtureTasting")
  end

  storage do
    service({AshStorage.Service.Disk, root: "tmp/fixture_attachments"})
    blob_resource(PyroManiac.Fixtures.Brew.Blob)
    attachment_resource(PyroManiac.Fixtures.Brew.StampedAttachment)
    has_many_attached(:photos)
  end

  attributes do
    uuid_primary_key :id
    attribute :notes, :string, public?: true
  end

  actions do
    defaults [:read, :create]
  end
end

defmodule PyroManiac.Fixtures.Brew.Attachment do
  @moduledoc false
  # The attachments of a quality test (AshStorage).
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshStorage.AttachmentResource, AshTypescript.Resource]

  attachment do
    blob_resource(PyroManiac.Fixtures.Brew.Blob)
    belongs_to_resource(:quality_test, PyroManiac.Fixtures.Brew.QualityTest)
  end

  typescript do
    type_name("FixtureAttachment")
  end

  attributes do
    uuid_primary_key :id
  end
end
