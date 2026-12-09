defmodule Brewery.Production.RecipeIngredient do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, PyroManiac.Ordering, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "recipe_ingredients"
    repo Brewery.Repo
  end

  resource do
    description "An ingredient of a recipe, in the order of the brew day."
    plural_name :recipe_ingredients
  end

  pyro_maniac do
    default_label :label

    realtime do
      mode :auto
      prefix "recipe_ingredient"
    end

    expose :read do
      loads [:*, :ingredient, :recipe]
      filter [:*, :ingredient, :recipe]
      sort [:*, :ingredient]
    end

    expose [:create, :update, :destroy, :move]
  end

  ordering do
    attribute :position
    scope :recipe_id
  end

  typescript do
    type_name "RecipeIngredient"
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
      accept [:recipe_id, :ingredient_id, :quantity, :unit, :addition, :minute, :notes]
    end

    update :update do
      primary? true
      accept [:ingredient_id, :quantity, :unit, :addition, :minute, :notes]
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

    attribute :quantity, :decimal do
      allow_nil? false
      public? true
    end

    attribute :unit, Brewery.Production.Unit do
      allow_nil? false
      default :kg
      public? true
    end

    attribute :addition, Brewery.Production.Addition do
      allow_nil? false
      default :mash
      public? true
    end

    attribute :minute, :integer, public?: true, description: "The minute of the boil."
    attribute :notes, :string, public?: true
  end

  relationships do
    belongs_to :recipe, Brewery.Production.Recipe, allow_nil?: false, public?: true
    belongs_to :ingredient, Brewery.Production.Ingredient, allow_nil?: false, public?: true
  end

  calculations do
    calculate :label,
              :string,
              expr(
                ingredient.name <>
                  " (" <> type(quantity, :string) <> " " <> type(unit, :string) <> ")"
              ) do
      public? true
    end
  end
end
