defmodule Brewery.Production.ExportFile do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Exports, AshStorage, AshOban]

  postgres do
    table "export_files"
    repo Brewery.Repo

    references do
      reference :owner, on_delete: :delete
    end
  end

  resource do
    description "The files of full exports: a job writes each, its owner downloads it, and it expires after a week."
    plural_name :export_files
  end

  exports do
    owner Brewery.Accounts.User
    notifications(Brewery.Production.Notification)
    download_path("/exports")
    retention_days(7)
  end

  # The files are on disk (AshStorage), not in the database and its backups;
  # the purge deletes a file with its row.
  storage do
    service({AshStorage.Service.Disk, root: "priv/exports", base_url: "/exports"})
    blob_resource(Brewery.Production.StorageBlob)
    attachment_resource(Brewery.Production.StorageAttachment)
    has_one_attached(:file)
  end

  oban do
    triggers do
      # Writes the file as the user who asked (`request` runs it at once).
      trigger :generate do
        action :generate
        where expr(state == :pending)
        scheduler_cron(false)
        queue(:exports)
        actor_persister(Brewery.ActorPersister)
        worker_module_name(Brewery.Production.ExportFile.AshOban.Worker.Generate)
        scheduler_module_name(Brewery.Production.ExportFile.AshOban.Scheduler.Generate)
      end

      # The retention policy: the expired files go, every hour.
      trigger :purge do
        action :purge
        read_action :expired
        worker_read_action(:expired)
        where expr(expires_at < now())
        scheduler_cron("@hourly")
        queue(:exports)
        actor_persister(:none)
        worker_module_name(Brewery.Production.ExportFile.AshOban.Worker.Purge)
        scheduler_module_name(Brewery.Production.ExportFile.AshOban.Scheduler.Purge)
      end
    end
  end

  policies do
    # The jobs: the purge and the reads of the triggers (the export itself
    # runs as its owner).
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end
  end
end
