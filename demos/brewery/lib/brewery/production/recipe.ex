defmodule Brewery.Production.Recipe do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource, AshStateMachine, AshStorage],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "recipes"
    repo Brewery.Repo
  end

  resource do
    description "The beers that the brewery makes: the targets, the ingredients, and the batches."
    plural_name :recipes
  end

  pyro_maniac do
    default_label :name

    realtime do
      mode :auto
      prefix "recipe"
    end

    expose :read do
      loads [:*, :batches, photos: [:*, :url, :blob], recipe_ingredients: [:*, :ingredient]]
      filter [:*]
      sort [:*]
    end

    expose [:create, :update, :destroy, :activate, :revise, :purge_photos]
    expose :retire, bulk?: true
  end

  typescript do
    type_name "Recipe"
  end

  state_machine do
    initial_states [:draft]
    default_initial_state :draft
    state_attribute :status

    transitions do
      transition :activate, from: :draft, to: :active
      transition :retire, from: :active, to: :retired
      transition :revise, from: [:active, :retired], to: :draft
    end
  end

  storage do
    service({AshStorage.Service.Disk, root: "priv/storage", base_url: "/storage"})
    blob_resource(Brewery.Production.StorageBlob)
    attachment_resource(Brewery.Production.StorageAttachment)
    has_many_attached(:photos)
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
        :style,
        :target_abv,
        :target_og,
        :target_fg,
        :ibu,
        :srm,
        :batch_size_l,
        :description,
        :tasting_notes
      ]
    end

    update :update do
      primary? true
      require_atomic? false

      accept [
        :name,
        :style,
        :target_abv,
        :target_og,
        :target_fg,
        :ibu,
        :srm,
        :batch_size_l,
        :description,
        :tasting_notes
      ]
    end

    update :activate do
      description "The recipe is ready to brew."
      accept []
      change transition_state(:active)
    end

    update :retire do
      description "The brewery does not brew it any more."
      accept []
      change transition_state(:retired)
    end

    update :revise do
      description "Back to a draft, to change it."
      accept []
      change transition_state(:draft)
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

    policy action([:create, :update, :revise, :purge_photos, :attach_photos, :detach_photos]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager, :brewer]}
    end

    policy action([:activate, :retire, :destroy]) do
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

    attribute :style, Brewery.Production.BeerStyle do
      allow_nil? false
      default :ipa
      public? true
    end

    attribute :status, :atom do
      allow_nil? false
      default :draft
      public? true
      constraints one_of: [:draft, :active, :retired]
      description "Draft, active (brewed), or retired."
    end

    attribute :target_abv, :decimal,
      public?: true,
      description: "The alcohol by volume, in percent."

    attribute :target_og, :decimal, public?: true, description: "The original gravity."
    attribute :target_fg, :decimal, public?: true, description: "The final gravity."

    attribute :ibu, :integer,
      public?: true,
      constraints: [min: 0, max: 150],
      description: "The bitterness."

    attribute :srm, :integer,
      public?: true,
      constraints: [min: 1, max: 60],
      description: "The color."

    attribute :batch_size_l, :decimal,
      public?: true,
      description: "The volume of a batch, in liters."

    attribute :description, :string, public?: true
    attribute :tasting_notes, :string, public?: true

    timestamps()
  end

  relationships do
    has_many :recipe_ingredients, Brewery.Production.RecipeIngredient, public?: true
    has_many :batches, Brewery.Production.Batch, public?: true
  end

  calculations do
    calculate :status_tone,
              :atom,
              expr(
                cond do
                  status == :active -> :success
                  status == :retired -> nil
                  true -> :neutral
                end
              ) do
      public? true
      constraints one_of: [:success, :neutral]
      description "The status color of the status."
    end

    calculate :gravity_spread, :decimal, expr(target_og - target_fg) do
      public? true
    end
  end

  aggregates do
    count :batch_count, :batches, public?: true
    count :ingredient_count, :recipe_ingredients, public?: true

    max :last_brewed_on, :batches, :brew_date do
      public? true
    end
  end

  identities do
    identity :unique_name, [:name]
  end
end
