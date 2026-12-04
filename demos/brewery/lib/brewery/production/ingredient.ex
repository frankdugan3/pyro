defmodule Brewery.Production.Ingredient do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "ingredients"
    repo Brewery.Repo
  end

  resource do
    description "The malts, the hops, the yeasts, and the adjuncts in stock."
    plural_name :ingredients
  end

  pyro_maniac do
    default_label :name
    # A full export is a file that a job writes (PyroManiac.Exports).
    export_files Brewery.Production.ExportFile

    realtime do
      mode :auto
      prefix "ingredient"
    end

    expose :read do
      aggregate? true
      export? true
      loads [:*, :supplier, :category]
      filter [:*, :supplier, :category]
      sort [:*, :supplier, :category]
    end

    expose [:destroy, :receive]
    # An import updates the ingredient of the same name, and creates the others.
    expose :create, import?: true, import_upsert: :unique_name
    expose :update, bulk?: true
  end

  typescript do
    type_name "Ingredient"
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
        :name,
        :kind,
        :category_id,
        :supplier_id,
        :stock_kg,
        :reorder_level_kg,
        :cost_per_kg,
        :alpha_acid,
        :lot_number,
        :origin,
        :notes
      ]
    end

    update :update do
      primary? true

      accept [
        :name,
        :kind,
        :category_id,
        :supplier_id,
        :stock_kg,
        :reorder_level_kg,
        :cost_per_kg,
        :alpha_acid,
        :lot_number,
        :origin,
        :notes
      ]
    end

    update :receive do
      description "A delivery: adds the quantity to the stock."
      require_atomic? false
      accept [:lot_number]
      argument :quantity_kg, :decimal, allow_nil?: false, constraints: [greater_than: 0]

      # Without a quantity (a check of the policies, a form not yet filled),
      # the stock stays: the argument has its own validation.
      change fn changeset, _context ->
        case Ash.Changeset.get_argument(changeset, :quantity_kg) do
          nil ->
            changeset

          quantity ->
            stock = Ash.Changeset.get_attribute(changeset, :stock_kg) || Decimal.new(0)

            Ash.Changeset.force_change_attribute(
              changeset,
              :stock_kg,
              Decimal.add(stock, quantity)
            )
        end
      end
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
      constraints max_length: 80
    end

    attribute :kind, Brewery.Production.IngredientKind do
      allow_nil? false
      default :malt
      public? true
    end

    attribute :stock_kg, :decimal do
      allow_nil? false
      default Decimal.new(0)
      public? true
      description "The quantity in stock."
    end

    attribute :reorder_level_kg, :decimal do
      allow_nil? false
      default Decimal.new(0)
      public? true
      description "Order again under this quantity."
    end

    attribute :cost_per_kg, :decimal, public?: true

    attribute :alpha_acid, :decimal,
      public?: true,
      description: "The alpha acid of a hop, in percent."

    attribute :lot_number, :string, public?: true, constraints: [max_length: 10]
    attribute :origin, :string, public?: true, constraints: [max_length: 40]
    attribute :notes, :string, public?: true

    timestamps()
  end

  relationships do
    belongs_to :supplier, Brewery.Production.Supplier, public?: true
    belongs_to :category, Brewery.Production.IngredientCategory, public?: true
  end

  calculations do
    calculate :low_stock?, :boolean, expr(stock_kg < reorder_level_kg) do
      public? true
      description "Under the reorder level."
    end

    calculate :stock_value, :decimal, expr(stock_kg * cost_per_kg) do
      public? true
    end
  end

  identities do
    identity :unique_name, [:name]
  end
end
