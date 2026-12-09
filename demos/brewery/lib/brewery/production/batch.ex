defmodule Brewery.Production.Batch do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [
      PyroManiac.Resource,
      PyroManiac.KanBan,
      AshTypescript.Resource,
      AshPaperTrail.Resource
    ],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "batches"
    repo Brewery.Repo
  end

  resource do
    description "One brew of a recipe, from the brew day to the packaging."
    plural_name :batches
  end

  @loads [:*, :recipe, :brewer, :tank, :quality_tests]
  @fields [:*, :recipe, :brewer, :tank]

  pyro_maniac do
    default_label :batch_number
    # A full export is a file that a job writes (PyroManiac.Exports).
    export_files Brewery.Production.ExportFile

    realtime do
      mode :auto
      prefix "batch"
    end

    # Batches has grouped numbers and exports; Today the numbers of the
    # late batches and of this month against the last one.
    expose :read do
      aggregate? true
      export? true
      loads @loads
      filter @fields
      sort @fields
    end

    expose [:late, :this_month, :last_month] do
      aggregate? true
      loads @loads
      filter @fields
      sort @fields
    end

    expose :board do
      loads @loads
      filter @fields
      sort @fields
    end

    expose [:create, :destroy, :start_brewing, :dump, :move_card, :schedule]
    expose [:update, :advance], bulk?: true

    conflicts version: :version
  end

  kan_ban do
    # The brewhouse brews two batches at a time, and the canning line
    # packages three: the board takes no more into those lanes.
    lane :stage do
      limits brewing: 2, packaging: 3
    end

    priority :kanban_priority
    count? true
    per_lane 25
    move_action :move_card
    read_action :board
  end

  typescript do
    type_name "Batch"
  end

  # The batch's versions: who changed what (BatchPage's `:pm-activity`). A version is read by who may read the batch.
  paper_trail do
    change_tracking_mode :changes_only
    store_action_name? true
    public_timestamps? true
    apply_can_read_policy? true
    ignore_attributes [:inserted_at, :updated_at, :version, :kanban_priority]
    create_version_on_destroy? false

    belongs_to_actor :user, Brewery.Accounts.User,
      domain: Brewery.Accounts,
      public?: true,
      on_delete: :nilify

    version_extensions extensions: [PyroManiac.Resource, AshTypescript.Resource]
    mixin {Brewery.Production.BatchVersionMixin, :mixin, []}
  end

  actions do
    defaults [:destroy]

    read :read do
      primary? true

      pagination offset?: true,
                 keyset?: true,
                 countable: true,
                 required?: false,
                 default_limit: 25
    end

    read :late do
      description "The batches that are not packaged on their planned day."
      filter expr(late?)

      pagination offset?: true,
                 keyset?: true,
                 countable: true,
                 required?: false,
                 default_limit: 25
    end

    read :this_month do
      description "The batches brewed this month."
      prepare Brewery.Production.BrewedInMonth

      pagination offset?: true,
                 keyset?: true,
                 countable: true,
                 required?: false,
                 default_limit: 25
    end

    read :last_month do
      description "The batches brewed last month."
      prepare {Brewery.Production.BrewedInMonth, months_ago: 1}

      pagination offset?: true,
                 keyset?: true,
                 countable: true,
                 required?: false,
                 default_limit: 25
    end

    create :create do
      primary? true

      accept [
        :batch_number,
        :recipe_id,
        :brewer_id,
        :tank_id,
        :stage,
        :brew_date,
        :package_date,
        :volume,
        :notes
      ]
    end

    update :update do
      primary? true

      accept [
        :batch_number,
        :recipe_id,
        :brewer_id,
        :tank_id,
        :stage,
        :brew_date,
        :package_date,
        :volume,
        :actual_og,
        :actual_fg,
        :notes
      ]
    end

    update :schedule do
      description "Moves the dates of the batch (the schedule)."
      accept [:brew_date, :package_date]
    end

    update :start_brewing do
      description "The brew day starts today."
      accept []
      change set_attribute(:stage, :brewing)
      change set_attribute(:brew_date, &Date.utc_today/0)
    end

    update :advance do
      description "Moves the batch to the next stage."
      require_atomic? false
      accept []

      change fn changeset, _context ->
        order = [:planned, :brewing, :fermenting, :conditioning, :packaging, :complete]
        stage = Ash.Changeset.get_attribute(changeset, :stage)

        case Enum.drop_while(order, &(&1 != stage)) do
          [_current, next | _] -> Ash.Changeset.force_change_attribute(changeset, :stage, next)
          _ -> Ash.Changeset.add_error(changeset, field: :stage, message: "is the last stage")
        end
      end
    end

    update :dump do
      description "The batch failed and is dumped."
      accept [:notes]
      change set_attribute(:stage, :dumped)
    end
  end

  policies do
    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end

    policy action_type(:read) do
      authorize_if Brewery.Checks.ActorRole
    end

    policy action([:create, :update, :schedule, :start_brewing, :advance, :move_card]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager, :brewer]}
    end

    policy action([:dump, :destroy]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager]}
    end
  end

  # A brewer assigned to a batch hears of it (the brewer's account).
  changes do
    change {PyroManiac.Notifications.Notify,
            in: Brewery.Production.Notification,
            kind: "assigned",
            to: [:brewer, :user],
            changing: :brewer_id},
           on: [:create, :update]
  end

  attributes do
    uuid_primary_key :id

    attribute :batch_number, :string do
      allow_nil? false
      public? true
      constraints max_length: 10
      description "B-2026-042."
    end

    attribute :stage, Brewery.Production.BatchStage do
      allow_nil? false
      default :planned
      public? true
    end

    attribute :brew_date, :date, public?: true, description: "The brew day."
    attribute :package_date, :date, public?: true, description: "The planned packaging day."
    # A unit of ash_localize: stored in liters, shown with its unit.
    attribute :volume, :volume do
      public? true
      constraints base_unit: "liter"
      description "The volume of the batch."
    end

    attribute :actual_og, :decimal, public?: true, description: "The measured original gravity."
    attribute :actual_fg, :decimal, public?: true, description: "The measured final gravity."
    attribute :notes, :string, public?: true

    attribute :version, :integer do
      allow_nil? false
      default 1
      public? true
      description "Increased by each update (`conflicts`)."
    end

    timestamps()
  end

  relationships do
    belongs_to :recipe, Brewery.Production.Recipe, allow_nil?: false, public?: true
    belongs_to :brewer, Brewery.Production.Staff, public?: true
    belongs_to :tank, Brewery.Production.Tank, public?: true
    has_many :quality_tests, Brewery.Production.QualityTest, public?: true
    has_many :comments, Brewery.Production.Comment, public?: true
  end

  calculations do
    calculate :stage_tone,
              :atom,
              expr(
                cond do
                  stage == :complete -> :success
                  stage == :dumped -> :danger
                  stage == :planned -> :neutral
                  true -> :warning
                end
              ) do
      public? true
      allow_nil? false
      constraints one_of: [:success, :danger, :neutral, :warning]
      description "The status color of the stage."
    end

    calculate :stage_step,
              :integer,
              expr(
                cond do
                  stage == :brewing -> 1
                  stage == :fermenting -> 2
                  stage == :conditioning -> 3
                  stage == :packaging -> 4
                  stage == :complete -> 5
                  true -> 0
                end
              ) do
      public? true
      allow_nil? false

      description "The place of the stage in the production line, from 0 (planned) to 5 (complete)."
    end

    # A percentage of ash_localize: a fraction of 1 (0.052 is 5.2 %).
    calculate :actual_abv, :percentage, expr((actual_og - actual_fg) * 1.3125) do
      public? true
      description "The ABV from the measured gravities, a fraction of 1."
    end

    calculate :late?,
              :boolean,
              expr(stage not in [:complete, :dumped] and package_date < today()) do
      public? true
      description "Not packaged on the planned day."
    end
  end

  aggregates do
    count :test_count, :quality_tests, public?: true

    count :comment_count, :comments do
      public? true
      filter expr(is_nil(deleted_at))
      description "The comments on the batch, without the deleted ones."
    end

    count :failed_test_count, :quality_tests do
      public? true
      filter expr(passed == false)
    end
  end

  identities do
    identity :unique_batch_number, [:batch_number]
  end
end
