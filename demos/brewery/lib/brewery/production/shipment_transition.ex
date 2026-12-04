defmodule Brewery.Production.ShipmentTransition do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshTypescript.Resource]

  postgres do
    table "shipment_transitions"
    repo Brewery.Repo
  end

  resource do
    description "The history of the workflow of a shipment: one row for each transition."
  end

  typescript do
    type_name "ShipmentTransition"
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:workflow_id, :from_state, :to_state, :transition_name, :occurred_at, :triggered_by]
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
  end

  attributes do
    uuid_primary_key :id
    attribute :from_state, :atom, public?: true
    attribute :to_state, :atom, allow_nil?: false, public?: true
    attribute :transition_name, :atom, allow_nil?: false, public?: true
    attribute :occurred_at, :utc_datetime_usec, allow_nil?: false, public?: true
    attribute :triggered_by, :atom, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :workflow, Brewery.Production.Shipment, allow_nil?: false, public?: true
  end
end
