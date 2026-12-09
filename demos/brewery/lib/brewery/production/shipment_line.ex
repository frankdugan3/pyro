defmodule Brewery.Production.ShipmentLine do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "shipment_lines"
    repo Brewery.Repo

    references do
      reference :shipment, on_delete: :delete
    end
  end

  resource do
    description "The beer of a batch in a shipment: kegs and cases."
    plural_name :shipment_lines
  end

  pyro_maniac do
    default_label :description

    expose :read do
      loads [:*, :batch]
    end

    expose [:create, :update, :destroy]

    realtime do
      mode :auto
      prefix "shipment_line"
    end
  end

  typescript do
    type_name "ShipmentLine"
  end

  actions do
    defaults [
      :read,
      :destroy,
      create: [:shipment_id, :batch_id, :description, :kegs, :cases],
      update: [:batch_id, :description, :kegs, :cases]
    ]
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
    attribute :description, :string, public?: true, constraints: [max_length: 80]
    attribute :kegs, :integer, allow_nil?: false, default: 0, public?: true, constraints: [min: 0]

    attribute :cases, :integer,
      allow_nil?: false,
      default: 0,
      public?: true,
      constraints: [min: 0]
  end

  relationships do
    belongs_to :shipment, Brewery.Production.Shipment, allow_nil?: false, public?: true
    belongs_to :batch, Brewery.Production.Batch, public?: true
  end
end
