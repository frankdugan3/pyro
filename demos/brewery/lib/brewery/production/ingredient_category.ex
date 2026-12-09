defmodule Brewery.Production.IngredientCategory do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, PyroManiac.Ordering, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "ingredient_categories"
    repo Brewery.Repo
  end

  resource do
    description "The categories of the ingredients, in a tree (Malts › Base malts › Pilsner)."
    plural_name :ingredient_categories
  end

  pyro_maniac do
    default_label :name

    realtime do
      mode :auto
      prefix "ingredient_category"
    end

    expose :read do
      loads [:*, :parent]
      filter [:*]
      sort [:*]
    end

    expose [:create, :update, :destroy, :move]
  end

  # A tree: each category has its place among its siblings, and a move takes
  # it into another parent (`PyroManiac.Ordering`'s `parent`).
  ordering do
    attribute :position
    parent :parent
  end

  typescript do
    type_name "IngredientCategory"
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
      accept [:name, :description, :parent_id]
    end

    # The parent changes with `move` (its place among the new siblings too).
    update :update do
      primary? true
      accept [:name, :description]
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

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      public? true
      constraints max_length: 60
    end

    attribute :description, :string, public?: true
  end

  relationships do
    belongs_to :parent, __MODULE__, public?: true
    has_many :children, __MODULE__, destination_attribute: :parent_id, public?: true

    has_many :ingredients, Brewery.Production.Ingredient,
      destination_attribute: :category_id,
      public?: true
  end

  aggregates do
    count :ingredient_count, :ingredients, public?: true
  end
end
