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
    extensions: [AshStorage.BlobResource, AshTypescript.Resource, AshOban]

  postgres do
    table "storage_blobs"
    repo Brewery.Repo
  end

  blob do
  end

  typescript do
    type_name "StorageBlob"
  end

  oban do
    triggers do
      # With AshOban on the blob, AshStorage purges the files of a destroyed
      # record (an expired export) in a job: the blob is marked, this purges it.
      trigger :purge_blob do
        action :purge_blob
        read_action :read_blobs
        where expr(state == :purging)
        scheduler_cron("* * * * *")
        max_attempts(3)
        queue(:storage)
        actor_persister(:none)
        worker_module_name(Brewery.Production.StorageBlob.AshOban.Worker.PurgeBlob)
        scheduler_module_name(Brewery.Production.StorageBlob.AshOban.Scheduler.PurgeBlob)
      end
    end

    scheduled_actions do
      # The files of a comment that was never posted go after a day.
      schedule :purge_unposted, "@hourly" do
        action :purge_unposted
        queue(:storage)
        actor_persister(:none)
        worker_module_name(Brewery.Production.StorageBlob.AshOban.ActionWorker.PurgeUnposted)
      end
    end
  end

  actions do
    action :purge_unposted do
      description "Purges the uploads of comments that were never posted, a day old."

      run fn _input, context ->
        opts = [older_than: {24, :hour}] ++ Ash.Context.to_opts(context)

        with {:ok, _count} <- PyroManiac.Storage.purge_unattached(__MODULE__, opts), do: :ok
      end
    end
  end

  attributes do
    uuid_primary_key :id
    # `PyroManiac.Storage.purge_unattached/2` purges the old unposted uploads.
    create_timestamp :inserted_at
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
      reference :comment, on_delete: :nilify
    end
  end

  attachment do
    blob_resource(Brewery.Production.StorageBlob)
    belongs_to_resource(:recipe, Brewery.Production.Recipe)
    belongs_to_resource(:export_file, Brewery.Production.ExportFile)
    belongs_to_resource(:comment, Brewery.Production.Comment)
  end

  typescript do
    type_name "StorageAttachment"
  end

  attributes do
    uuid_primary_key :id
    # When a file was attached: `:pm-activity` shows it.
    create_timestamp :inserted_at, public?: true
  end
end
