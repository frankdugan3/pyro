defmodule Brewery.Production.Staff do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "staff"
    repo Brewery.Repo
  end

  resource do
    description "The people of the brewery."
    short_name :staff_member
    plural_name :staff
  end

  pyro_maniac do
    default_label :name

    realtime do
      mode :auto
      prefix "staff_member"
    end

    expose :read do
      loads [:*, :batches]
      filter [:*]
      sort [:*]
    end

    # The team's page: the people with their phones and their hire days,
    # for the managers.
    expose :team do
      aggregate? true
      loads [:*, :batches, :user]
      filter [:*]
      sort [:*]
    end

    expose [:create, :update, :deactivate]
  end

  typescript do
    type_name "Staff"
  end

  actions do
    read :read do
      primary? true

      pagination offset?: true,
                 keyset?: true,
                 countable: true,
                 required?: false,
                 default_limit: 25
    end

    read :team do
      description "The members of the brewery, for the managers."

      pagination offset?: true,
                 keyset?: true,
                 countable: true,
                 required?: false,
                 default_limit: 25
    end

    create :create do
      primary? true
      accept [:name, :email, :role, :phone, :hired_on, :bio, :active, :user_id]
    end

    update :update do
      primary? true
      accept [:name, :email, :role, :phone, :hired_on, :bio, :active, :user_id]
    end

    update :deactivate do
      description "The member leaves the brewery: no new batches."
      accept []
      change set_attribute(:active, false)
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

    # Strict: a read of another role is forbidden, not empty, so the menu
    # knows without a query that the page is not theirs.
    policy action(:team) do
      access_type :strict
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager]}
    end

    policy action_type([:create, :update]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager]}
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      public? true
      constraints max_length: 80
      description "The full name."
    end

    attribute :email, :ci_string do
      public? true
      description "The work email."
    end

    attribute :role, Brewery.Production.StaffRole do
      allow_nil? false
      default :brewer
      public? true
      description "The job."
    end

    attribute :phone, :string do
      public? true
      constraints max_length: 24
    end

    attribute :hired_on, :date do
      public? true
      description "The first day at the brewery."
    end

    attribute :bio, :string do
      public? true
      description "What the member does, and their favorite beer."
    end

    attribute :active, :boolean do
      allow_nil? false
      default true
      public? true
    end

    timestamps()
  end

  relationships do
    # The account of the member, who gets the notifications of their batches.
    belongs_to :user, Brewery.Accounts.User, public?: true

    has_many :batches, Brewery.Production.Batch do
      destination_attribute :brewer_id
      public? true
    end
  end

  aggregates do
    count :batch_count, :batches do
      public? true
      description "The batches that the member brewed."
    end
  end

  identities do
    identity :unique_email, [:email]
  end
end
