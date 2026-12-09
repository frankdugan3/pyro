defmodule Brewery.Production.Tank do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  require Ash.Query

  postgres do
    table "tanks"
    repo Brewery.Repo
  end

  resource do
    description "The vessels of the brewhouse and the cellar."
    plural_name :tanks
  end

  pyro_maniac do
    default_label :name

    # The probe of a tank records its temperature every few minutes: the
    # pages read it when they load, and the readings send no notification
    # (a list does not reload for each one).
    realtime do
      mode :auto
      prefix "tank"
      except [:record_temperature]
    end

    expose :read do
      aggregate? true
      loads [:*, :batches]
      filter [:*]
      sort [:*]
    end

    expose [:create, :update, :start_cleaning, :mark_available, :count_ready]
  end

  typescript do
    type_name "Tank"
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

    create :create do
      primary? true
      accept [:name, :kind, :capacity_l, :location, :status, :last_cleaned_on]
    end

    update :update do
      primary? true
      accept [:name, :kind, :capacity_l, :location, :status, :last_cleaned_on]
    end

    update :start_cleaning do
      accept []
      change set_attribute(:status, :cleaning)
    end

    update :mark_available do
      accept []
      change set_attribute(:status, :available)
      change set_attribute(:last_cleaned_on, &Date.utc_today/0)
    end

    update :record_temperature do
      description "A reading of the tank's probe."
      accept [:temperature_c]
      change set_attribute(:temperature_at, &DateTime.utc_now/0)
    end

    # A generic action of the page (a toolbar button): the number of the
    # tanks that are ready, for the actor.
    action :count_ready, :integer do
      run fn _input, context ->
        __MODULE__
        |> Ash.Query.filter(status == :available)
        |> Ash.count(Ash.Context.to_opts(context))
      end
    end
  end

  policies do
    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end

    policy action_type([:read, :action]) do
      authorize_if Brewery.Checks.ActorRole
    end

    policy action_type([:create, :update]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager, :brewer]}
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      public? true
      constraints max_length: 24
    end

    attribute :kind, Brewery.Production.TankKind do
      allow_nil? false
      default :fermenter
      public? true
    end

    attribute :capacity_l, :decimal,
      allow_nil?: false,
      public?: true,
      description: "The volume, in liters."

    attribute :location, :string, public?: true, constraints: [max_length: 40]

    attribute :status, Brewery.Production.TankStatus do
      allow_nil? false
      default :available
      public? true
    end

    attribute :last_cleaned_on, :date, public?: true

    attribute :temperature_c, :decimal do
      public? true
      description "The last reading of the probe, in °C."
    end

    attribute :temperature_at, :utc_datetime do
      public? true
      description "When the probe read the temperature."
    end
  end

  relationships do
    has_many :batches, Brewery.Production.Batch, public?: true
  end

  calculations do
    calculate :status_tone,
              :atom,
              expr(
                cond do
                  status == :available -> :success
                  status == :in_use -> :warning
                  status == :cleaning -> :info
                  true -> :warning
                end
              ) do
      public? true
      allow_nil? false
      constraints one_of: [:success, :warning, :info]
      description "The status color of the status."
    end
  end

  aggregates do
    count :active_batch_count, :batches do
      public? true
      filter expr(stage in [:brewing, :fermenting, :conditioning])
    end
  end
end
