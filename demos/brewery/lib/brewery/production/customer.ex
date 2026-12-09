defmodule Brewery.Production.Customer do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "customers"
    repo Brewery.Repo
  end

  resource do
    description "The taprooms, the restaurants, the shops, and the distributors that buy the beer."
    plural_name :customers
  end

  pyro_maniac do
    default_label :name

    realtime do
      mode :auto
      prefix "customer"
    end

    # Customers: the counts of the quick searches (`:pm-search-counts`).
    expose :read do
      aggregate? true
      loads [:*, :shipments]
      filter [:*]
      sort [:*]
    end

    expose [:create, :update, :destroy]
  end

  typescript do
    type_name "Customer"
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
      accept [:name, :kind, :city, :country, :email, :phone, :credit_limit, :active]
    end

    update :update do
      primary? true
      accept [:name, :kind, :city, :country, :email, :phone, :credit_limit, :active]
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
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager, :sales]}
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      public? true
      constraints max_length: 80
    end

    attribute :kind, Brewery.Production.CustomerKind do
      allow_nil? false
      default :taproom
      public? true
    end

    attribute :city, :string, public?: true, constraints: [max_length: 40]
    attribute :country, :string, public?: true, constraints: [max_length: 40]
    attribute :email, :ci_string, public?: true
    attribute :phone, :string, public?: true, constraints: [max_length: 24]
    attribute :credit_limit, :decimal, public?: true
    attribute :active, :boolean, allow_nil?: false, default: true, public?: true

    timestamps()
  end

  relationships do
    has_many :shipments, Brewery.Production.Shipment, public?: true
  end

  aggregates do
    count :shipment_count, :shipments, public?: true
  end
end
