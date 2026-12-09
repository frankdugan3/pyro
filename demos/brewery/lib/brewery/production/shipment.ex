defmodule Brewery.Production.Shipment do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource, AshWorkflow, AshOban],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "shipments"
    repo Brewery.Repo
  end

  resource do
    description "An order on its way to a customer: approved, shipped, and delivered."
    plural_name :shipments
  end

  pyro_maniac do
    default_label :number

    realtime do
      mode :auto
      prefix "shipment"
    end

    # Reports: the shipments by month and customer, and by carrier.
    expose :read do
      aggregate? true
      loads [:*, :customer, :transitions, lines: [:*, :batch]]
      filter [:*, :customer]
      sort [:*, :customer]
    end

    expose [:create, :update] do
      loads [:*, :customer, lines: [:*, :batch]]
    end

    expose [:destroy, :submit, :approve, :reject, :ship, :deliver]
  end

  typescript do
    type_name "Shipment"
  end

  workflow do
    state_attribute :status
    transition_log(Brewery.Production.ShipmentTransition)

    step :draft do
      transition :submit, to: :awaiting_approval
    end

    step :awaiting_approval do
      transition :approve, to: :approved
      transition :reject, to: :rejected
    end

    step :approved do
      transition :ship, to: :shipped
    end

    step :shipped do
      transition :deliver, to: :delivered
    end

    step :delivered, terminal: true
    step :rejected, terminal: true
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
      accept [:number, :customer_id, :ship_date, :delivery_date, :carrier, :notes]
      argument :lines, {:array, :map}
      change manage_relationship(:lines, type: :direct_control)
    end

    update :update do
      primary? true
      require_atomic? false
      accept [:number, :customer_id, :ship_date, :delivery_date, :carrier, :notes]
      argument :lines, {:array, :map}
      change manage_relationship(:lines, type: :direct_control)
    end
  end

  policies do
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end

    policy action_type(:read) do
      authorize_if Brewery.Checks.ActorRole
    end

    policy action([:create, :update, :submit, :ship, :deliver, :destroy]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager, :sales]}
    end

    policy action([:approve, :reject]) do
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager]}
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :number, :string do
      allow_nil? false
      public? true
      constraints max_length: 10
      description "S-2026-018."
    end

    attribute :ship_date, :date, public?: true
    attribute :delivery_date, :date, public?: true

    attribute :carrier, Brewery.Production.Carrier do
      allow_nil? false
      default :truck
      public? true
    end

    attribute :notes, :string, public?: true

    timestamps()
  end

  relationships do
    belongs_to :customer, Brewery.Production.Customer, allow_nil?: false, public?: true
    has_many :lines, Brewery.Production.ShipmentLine, public?: true
    has_many :comments, Brewery.Production.Comment, public?: true

    has_many :transitions, Brewery.Production.ShipmentTransition do
      destination_attribute :workflow_id
      public? true
    end
  end

  calculations do
    calculate :status_tone,
              :atom,
              expr(
                cond do
                  status == :delivered -> :success
                  status == :rejected -> :danger
                  status == :awaiting_approval -> :warning
                  true -> :info
                end
              ) do
      public? true
      constraints one_of: [:success, :danger, :warning, :info]
      description "The status color of the status."
    end
  end

  aggregates do
    sum :keg_count, :lines, :kegs, public?: true
    sum :case_count, :lines, :cases, public?: true
  end

  identities do
    identity :unique_number, [:number]
  end
end
