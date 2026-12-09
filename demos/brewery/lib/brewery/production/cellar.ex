defmodule Brewery.Production.CellarStage do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, PyroManiac.KanBan.Lanes, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "cellar_stages"
    repo Brewery.Repo
  end

  resource do
    description "The lanes of the board of the cellar tasks: the team adds, renames, and orders them."
    plural_name :cellar_stages
  end

  pyro_maniac do
    default_label :name

    realtime do
      mode :auto
      prefix "cellar_stage"
    end

    # The lanes of the board: read for the board and the comboboxes, and the
    # lane controls (add, rename, delete, move) through RPC.
    expose :read do
      loads [:*]
      filter [:*]
      sort [:*]
    end

    expose [:create, :update, :destroy, :move]
  end

  # Each lane may have a limit of tasks (`wip_limit`): a full lane takes no
  # more.
  kan_ban_lanes do
    limit :wip_limit
  end

  typescript do
    type_name "CellarStage"
  end

  policies do
    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end

    policy action_type(:read) do
      authorize_if Brewery.Checks.ActorRole
    end

    policy action_type([:create, :update, :destroy]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager]}
    end
  end

  relationships do
    has_many :tasks, Brewery.Production.CellarTask,
      destination_attribute: :stage_id,
      public?: true
  end
end

defmodule Brewery.Production.CellarTask do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, PyroManiac.KanBan, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "cellar_tasks"
    repo Brewery.Repo

    references do
      reference :stage, on_delete: :nilify
    end
  end

  resource do
    description "The work of the cellar: dry hops, transfers, cleaning, and repairs."
    plural_name :cellar_tasks
  end

  pyro_maniac do
    default_label :title

    realtime do
      mode :auto
      prefix "cellar_task"
    end

    expose [:read, :board] do
      loads [:*, :stage, :assignee, :tank]
      filter [:*, :stage, :assignee, :tank]
      sort [:*, :stage, :assignee, :tank]
    end

    expose [:create, :update, :destroy, :move_card, :schedule]
  end

  kan_ban do
    lane :stage do
      destroy_confirm "Delete the lane? Its tasks go to No lane."
    end

    priority :rank
    # The board's swimlanes: a task moves to another lane and assignee at once.
    rows [:assignee]
    count? true
    per_lane 20
    move_action :move_card
    read_action :board
  end

  typescript do
    type_name "CellarTask"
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

    create :create do
      primary? true

      accept [
        :title,
        :description,
        :stage_id,
        :assignee_id,
        :tank_id,
        :due_on,
        :starts_at,
        :ends_at,
        :priority
      ]
    end

    update :update do
      primary? true

      accept [
        :title,
        :description,
        :stage_id,
        :assignee_id,
        :tank_id,
        :due_on,
        :starts_at,
        :ends_at,
        :priority
      ]
    end

    update :schedule do
      description "Moves the hours of the task (the schedule of the cellar)."
      accept [:starts_at, :ends_at]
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

    policy action_type([:create, :update, :destroy]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager, :brewer]}
    end
  end

  validations do
    validate compare(:ends_at, greater_than: :starts_at),
      where: [present([:starts_at, :ends_at])],
      message: "must be after the start"
  end

  attributes do
    uuid_primary_key :id

    attribute :title, :string do
      allow_nil? false
      public? true
      constraints max_length: 80
    end

    attribute :description, :string, public?: true
    attribute :due_on, :date, public?: true

    # The hours of a task on its day (a brew day's mash, boil and
    # transfer), for the schedule; a task without them has a due day only.
    attribute :starts_at, :utc_datetime, public?: true
    attribute :ends_at, :utc_datetime, public?: true

    attribute :priority, Brewery.Production.Priority do
      allow_nil? false
      default :normal
      public? true
    end

    timestamps()
  end

  relationships do
    belongs_to :stage, Brewery.Production.CellarStage, public?: true
    belongs_to :assignee, Brewery.Production.Staff, public?: true
    belongs_to :tank, Brewery.Production.Tank, public?: true
  end

  calculations do
    calculate :overdue?, :boolean, expr(not is_nil(due_on) and due_on < today()) do
      public? true
    end
  end
end
