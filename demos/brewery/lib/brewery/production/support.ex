defmodule Brewery.Production.FilterPreset do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, PyroManiac.FilterPresets, AshTypescript.Resource]

  postgres do
    table "filter_presets"
    repo Brewery.Repo
  end

  resource do
    description "The saved filters of the users. A shared preset shows for every user."
  end

  pyro_maniac do
    default_label :name

    expose :for_page do
      loads [:*]
    end

    expose [:create, :update, :destroy]
  end

  filter_presets do
    owner Brewery.Accounts.User
  end

  typescript do
    type_name "FilterPreset"
  end

  policies do
    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end

    policy action_type(:read) do
      authorize_if expr(owner_id == ^actor(:id))
      authorize_if expr(shared? == true)
    end

    policy action_type(:create) do
      authorize_if Brewery.Checks.ActorRole
    end

    policy action_type([:update, :destroy]) do
      authorize_if expr(owner_id == ^actor(:id))
    end
  end
end

defmodule Brewery.Production.StorageBlob do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshStorage.BlobResource, AshTypescript.Resource]

  postgres do
    table "storage_blobs"
    repo Brewery.Repo
  end

  blob do
  end

  typescript do
    type_name "StorageBlob"
  end

  attributes do
    uuid_primary_key :id
  end
end

defmodule Brewery.Production.StorageAttachment do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshStorage.AttachmentResource, AshTypescript.Resource]

  postgres do
    table "storage_attachments"
    repo Brewery.Repo

    # AshStorage purges the file after its row is gone.
    references do
      reference :export_file, on_delete: :nilify
    end
  end

  attachment do
    blob_resource(Brewery.Production.StorageBlob)
    belongs_to_resource(:recipe, Brewery.Production.Recipe)
    belongs_to_resource(:export_file, Brewery.Production.ExportFile)
  end

  typescript do
    type_name "StorageAttachment"
  end

  attributes do
    uuid_primary_key :id
  end
end
