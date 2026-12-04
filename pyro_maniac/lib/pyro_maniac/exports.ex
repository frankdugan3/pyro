if Code.ensure_loaded?(AshStorage) do
  defmodule PyroManiac.Exports do
    @moduledoc """
    An Ash resource extension for the files of exports that run as jobs: the
    app owns the resource, and the extension adds what an export needs. The
    file is stored with AshStorage (`has_one_attached :file`), not in the
    database. Available only when AshStorage is a dependency.

        defmodule MyApp.Accounts.ExportFile do
          use Ash.Resource,
            domain: MyApp.Accounts,
            data_layer: AshPostgres.DataLayer,
            extensions: [PyroManiac.Exports, AshStorage, AshOban],
            authorizers: [Ash.Policy.Authorizer]

          storage do
            service {AshStorage.Service.Disk, root: "priv/exports"}
            blob_resource MyApp.StorageBlob
            attachment_resource MyApp.StorageAttachment
            has_one_attached :file
          end

          exports do
            owner MyApp.Accounts.User
            notifications MyApp.Accounts.Notification
            download_path "/exports"
            retention_days 7
          end

          oban do
            triggers do
              trigger :generate do
                action :generate
                where expr(state == :pending)
                scheduler_cron false
                actor_persister MyApp.ActorPersister
              end

              trigger :purge do
                action :purge
                read_action :expired
                where expr(expires_at < now())
                scheduler_cron "@hourly"
              end
            end
          end

          policies do
            bypass AshOban.Checks.AshObanInteraction do
              authorize_if always()
            end
          end
        end

    An exported resource names it (`export_files` of its `pyro_maniac`
    section, `PyroManiac.Resource`): a full export of it
    (`PyroManiac.Export.Rpc` without `ids`) then requests a file instead of
    answering with it. An export of a few selected rows still answers at
    once.

    The resource has AshStorage with `has_one_attached :file` (a compile
    error otherwise); the attachment resource has a `belongs_to_resource` to
    it, whose reference nilifies on delete (AshStorage removes the
    attachment after the row).

    An export file has an owner (the actor who asked), the export (the
    exported resource and read action, the format, the columns, the read's
    arguments, filter and sort), a `state` (`:pending`, `:ready` or
    `:failed`), the file (the attachment `file`, and `filename`,
    `content_type`, `size`) and `expires_at`. The extension adds (unless the
    resource has them):

    - the attributes, and `belongs_to :owner`;
    - the actions `read` (primary), `expired` (the files past
      `expires_at`), `request` (a create: the owner is the actor; checks
      that the read is exposed and that the actor may run it, then
      schedules `generate`), `generate` (an update: writes the file with
      `PyroManiac.Export`, with the actor, so the read's policies apply,
      attaches it, and notifies the owner) and `purge` (a destroy, of the
      retention policy; AshStorage purges the file with the row);
    - policies (with `Ash.Policy.Authorizer`): owners read their own files,
      generate them and attach their file; a signed-in user requests one.
      The app authorizes
      `purge` and the reads of the jobs (AshOban's
      `AshOban.Checks.AshObanInteraction`).

    `request` runs the resource's AshOban trigger of `generate` with the
    actor (its `actor_persister` stores them; the job runs as the actor who
    asked). Without AshOban, `generate` runs at once, in the request.

    With `notifications`, a resource with `PyroManiac.Notifications`, the
    owner gets a notification when the file is ready (`kind`
    `"export_ready"`) or failed (`"export_failed"`), whose values have the
    file's `label` and its download `url` (`download_path` and the id).
    `PyroManiac.Exports.Plug` serves the file there, to its owner.
    """
    @moduledoc group: "PyroManiac.Resource"

    @exports %Spark.Dsl.Section{
      name: :exports,
      describe: "Store the files of exports in this resource.",
      schema: [
        owner: [
          type: :atom,
          required: true,
          doc: "The resource of the owners (the actors). Adds `belongs_to :owner`."
        ],
        notifications: [
          type: :atom,
          doc:
            "A resource with `PyroManiac.Notifications`: the owner hears when the file is ready."
        ],
        download_path: [
          type: :string,
          default: "/exports",
          doc: "The path where `PyroManiac.Exports.Plug` is forwarded; a file is `<path>/<id>`."
        ],
        retention_days: [
          type: :pos_integer,
          default: 7,
          doc: "How long a file is kept: `expires_at` is this many days after the request."
        ]
      ]
    }

    use Spark.Dsl.Extension,
      sections: [@exports],
      transformers: [PyroManiac.Exports.Transformers.Setup]

    @doc "Whether a module is a resource with `PyroManiac.Exports`."
    def exports?(module) do
      Code.ensure_loaded?(module) and Ash.Resource.Info.resource?(module) and
        __MODULE__ in Spark.extensions(module)
    end

    @doc "The option `name` of the `exports` section of `resource`."
    def option(resource, name) do
      default = Keyword.get(@exports.schema[name] || [], :default)
      Spark.Dsl.Extension.get_opt(resource, [:exports], name, default)
    end

    @doc "The download URL of an export file."
    def url(resource, %{id: id}),
      do: String.trim_trailing(option(resource, :download_path), "/") <> "/" <> id
  end

  defmodule PyroManiac.Exports.Transformers.Setup do
    @moduledoc false

    use Spark.Dsl.Transformer

    import Ash.Expr, only: [expr: 1, actor: 1]

    alias Ash.Resource.Builder
    alias PyroManiac.Dsl.Policies
    alias Spark.Dsl.Transformer

    @impl true
    def before?(Ash.Resource.Transformers.DefaultAccept), do: true
    def before?(Ash.Resource.Transformers.SetPrimaryActions), do: true
    def before?(Ash.Resource.Transformers.BelongsToAttribute), do: true
    def before?(Ash.Resource.Transformers.SetRelationshipSource), do: true
    def before?(Ash.Resource.Transformers.ValidateRelationshipAttributes), do: true
    def before?(module), do: Policies.authorizer_transformer?(module)

    @impl true
    def transform(dsl) do
      owner = Transformer.get_option(dsl, [:exports], :owner)

      with :ok <- verify_storage(dsl) do
        setup(dsl, owner)
      end
    end

    # The file is an AshStorage `has_one_attached :file`.
    defp verify_storage(dsl) do
      extensions = Transformer.get_persisted(dsl, :extensions, [])

      file? =
        AshStorage in extensions and
          Enum.any?(
            Transformer.get_entities(dsl, [:storage]),
            &match?(%AshStorage.AttachmentDefinition{name: :file, type: :one}, &1)
          )

      if file?,
        do: :ok,
        else:
          {:error,
           Spark.Error.DslError.exception(
             module: Transformer.get_persisted(dsl, :module),
             path: [:exports],
             message:
               "an export file resource stores its file with AshStorage: add `AshStorage` to its extensions and `has_one_attached :file` to its `storage` section"
           )}
    end

    defp setup(dsl, owner) do
      dsl
      |> Builder.add_new_attribute(:id, :uuid,
        primary_key?: true,
        allow_nil?: false,
        default: &Ash.UUID.generate/0,
        public?: true,
        writable?: false
      )
      |> Builder.add_new_attribute(:resource, :string, allow_nil?: false, public?: true)
      |> Builder.add_new_attribute(:read_action, :string, allow_nil?: false, public?: true)
      |> Builder.add_new_attribute(:format, :string, allow_nil?: false, public?: true)
      |> Builder.add_new_attribute(:columns, {:array, :map}, allow_nil?: false, default: [])
      |> Builder.add_new_attribute(:input, :map)
      |> Builder.add_new_attribute(:filter, :map)
      |> Builder.add_new_attribute(:sort, :string)
      |> Builder.add_new_attribute(:name, :string,
        public?: true,
        description: "The file name without its extension."
      )
      |> Builder.add_new_attribute(:state, :atom,
        allow_nil?: false,
        default: :pending,
        public?: true,
        constraints: [one_of: [:pending, :ready, :failed]]
      )
      |> Builder.add_new_attribute(:error, :string, public?: true)
      |> Builder.add_new_attribute(:filename, :string, public?: true)
      |> Builder.add_new_attribute(:content_type, :string, public?: true)
      |> Builder.add_new_attribute(:size, :integer, public?: true)
      |> Builder.add_new_attribute(:expires_at, :utc_datetime_usec,
        allow_nil?: false,
        public?: true
      )
      |> Builder.add_new_create_timestamp(:inserted_at, public?: true)
      |> Builder.add_new_update_timestamp(:updated_at, public?: true)
      |> Builder.add_new_relationship(:belongs_to, :owner, owner,
        public?: true,
        allow_nil?: false
      )
      |> actions()
      |> policies()
    end

    defp actions(dsl) do
      {:ok, owner} =
        Builder.build_action_change(
          Ash.Resource.Change.Builtins.relate_actor(:owner, allow_nil?: false)
        )

      {:ok, request} = Builder.build_action_change(PyroManiac.Exports.Request)
      {:ok, generate} = Builder.build_action_change(PyroManiac.Exports.Generate)

      dsl
      |> Builder.add_new_action(:read, :read, primary?: true, pagination: pagination())
      |> Builder.add_new_action(:read, :expired,
        description: "The files past their retention (`expires_at`).",
        preparations: [
          Builder.build_preparation(
            {Ash.Resource.Preparation.Build, options: [filter: expr(expires_at < now())]}
          )
        ],
        pagination: pagination()
      )
      |> Builder.add_new_action(:create, :request,
        primary?: true,
        description: "The actor asks for a file of an export; a job writes it.",
        accept: [:resource, :read_action, :format, :columns, :input, :filter, :sort, :name],
        changes: [owner, request]
      )
      |> Builder.add_new_action(:update, :generate,
        description: "Writes the file of the export, with the actor, and notifies the owner.",
        accept: [],
        require_atomic?: false,
        changes: [generate]
      )
      |> Builder.add_new_action(:destroy, :purge,
        primary?: true,
        description: "Drops a file (the retention policy); AshStorage purges its file.",
        # AshStorage deletes the file in hooks of the action.
        require_atomic?: false
      )
    end

    # Keyset, as AshOban's triggers read with it; optional.
    defp pagination do
      Builder.build_pagination(keyset?: true, offset?: true, required?: false, default_limit: 25)
    end

    defp policies({:ok, dsl}), do: policies(dsl)
    defp policies({:error, _} = error), do: error

    defp policies(dsl) do
      Policies.add(dsl, [
        {[{Ash.Policy.Check.ActionType, type: [:read]}],
         [{Ash.Policy.Check.Expression, expr: expr(owner_id == ^actor(:id))}],
         "Owners read their own export files."},
        {[{Ash.Policy.Check.Action, action: [:request]}], [Ash.Policy.Check.ActorPresent],
         "A signed-in user requests an export file."},
        {[{Ash.Policy.Check.Action, action: [:generate, :attach_file]}],
         [{Ash.Policy.Check.RelatesToActorVia, relationship_path: [:owner]}],
         "Owners generate their own export files and attach them."}
      ])
    end
  end
end
