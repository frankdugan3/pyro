defmodule Brewery.Production.QualityTest do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "quality_tests"
    repo Brewery.Repo
  end

  resource do
    description "A measure or a tasting of a batch."
    plural_name :quality_tests
  end

  pyro_maniac do
    default_label :summary

    realtime do
      mode :auto
      prefix "quality_test"
    end

    # Reports: the lowest and highest pH by week; the facet count of Failed.
    expose :read do
      aggregate? true
      loads [:*, :batch, :tester]
      filter [:*, :batch, :tester]
      sort [:*, :batch, :tester]
    end

    # Today: the tests failed in the last seven days, against the seven before.
    expose [:this_week, :last_week] do
      aggregate? true
      loads [:*, :batch, :tester]
      filter [:*, :batch, :tester]
      sort [:*, :batch, :tester]
    end

    expose [:create, :update, :destroy]
  end

  typescript do
    type_name "QualityTest"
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

    read :this_week do
      description "The tests of the last seven days."
      filter expr(tested_at >= ago(7, :day))

      pagination offset?: true,
                 keyset?: true,
                 countable: true,
                 required?: false,
                 default_limit: 25
    end

    read :last_week do
      description "The tests of the seven days before the last seven."
      filter expr(tested_at >= ago(14, :day) and tested_at < ago(7, :day))

      pagination offset?: true,
                 keyset?: true,
                 countable: true,
                 required?: false,
                 default_limit: 25
    end

    create :create do
      primary? true
      accept [:batch_id, :kind, :tested_at, :value, :unit, :passed, :tester_id, :notes]
    end

    update :update do
      primary? true
      accept [:kind, :tested_at, :value, :unit, :passed, :tester_id, :notes]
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
      authorize_if {Brewery.Checks.ActorRole, roles: [:admin, :manager, :quality]}
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :kind, Brewery.Production.TestKind do
      allow_nil? false
      default :gravity
      public? true
    end

    attribute :tested_at, :utc_datetime do
      allow_nil? false
      default &DateTime.utc_now/0
      public? true
    end

    attribute :value, :decimal, public?: true
    attribute :unit, :string, public?: true, constraints: [max_length: 10]

    attribute :passed, :boolean do
      allow_nil? false
      default true
      public? true
    end

    attribute :notes, :string, public?: true
  end

  relationships do
    belongs_to :batch, Brewery.Production.Batch, allow_nil?: false, public?: true
    belongs_to :tester, Brewery.Production.Staff, public?: true
  end

  calculations do
    calculate :summary,
              :string,
              expr(type(kind, :string) <> " " <> fragment("to_char(?, 'YYYY-MM-DD')", tested_at)) do
      public? true
    end
  end
end
