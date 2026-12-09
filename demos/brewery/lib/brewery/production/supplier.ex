defmodule Brewery.Production.Supplier do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "suppliers"
    repo Brewery.Repo
  end

  resource do
    description "The companies that sell the ingredients."
    plural_name :suppliers
  end

  pyro_maniac do
    default_label :name

    realtime do
      mode :auto
      prefix "supplier"
    end

    # Suppliers: the counts of the quick searches (`:pm-search-counts`).
    expose :read do
      aggregate? true
      loads [:*, :ingredients]
      filter [:*]
      sort [:*]
    end

    expose [:create, :update, :destroy]
  end

  typescript do
    type_name "Supplier"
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
      accept [:name, :code, :contact_email, :phone, :country, :rating, :active, :notes]
    end

    update :update do
      primary? true
      accept [:name, :code, :contact_email, :phone, :country, :rating, :active, :notes]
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
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager]}
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      public? true
      constraints max_length: 80
    end

    attribute :code, :string do
      allow_nil? false
      public? true
      constraints max_length: 8
      description "A short code for the orders."
    end

    attribute :contact_email, :ci_string, public?: true
    attribute :phone, :string, public?: true, constraints: [max_length: 24]
    attribute :country, :string, public?: true, constraints: [max_length: 40]

    attribute :rating, :integer do
      public? true
      constraints min: 1, max: 5
      description "From 1 (poor) to 5 (excellent)."
    end

    attribute :active, :boolean, allow_nil?: false, default: true, public?: true
    attribute :notes, :string, public?: true

    timestamps()
  end

  relationships do
    has_many :ingredients, Brewery.Production.Ingredient, public?: true
  end

  aggregates do
    count :ingredient_count, :ingredients, public?: true
  end

  identities do
    identity :unique_code, [:code]
  end
end
