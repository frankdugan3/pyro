defmodule PyroManiac.Fixtures.Brew.Recipe do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  pyro_maniac do
    default_label :name
    expose :read
    expose :plan
  end

  typescript do
    type_name("FixtureRecipe")
  end

  resource do
    plural_name :recipes
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true
    attribute :style, :atom, public?: true, constraints: [one_of: [:ipa, :stout, :lager]]
  end

  relationships do
    has_many :batches, PyroManiac.Fixtures.Brew.Batch, public?: true

    # The way back of `Taster.recipes`, through which a read of it filters.
    many_to_many :tasters, PyroManiac.Fixtures.Brew.Taster,
      through: PyroManiac.Fixtures.Brew.TasterRecipe,
      source_attribute_on_join_resource: :recipe_id,
      destination_attribute_on_join_resource: :taster_id,
      public?: true
  end

  actions do
    defaults [:create]

    read :read do
      primary? true
      pagination offset?: true, countable: true, required?: false
    end

    # A managed argument: the rows of `:pm-each-input`.
    update :plan do
      require_atomic? false
      accept [:name]
      argument :batches, {:array, :map}
      change manage_relationship(:batches, type: :direct_control)
    end

    # The other types of `manage_relationship`, for the rows that a form sends.
    update :append_batches do
      require_atomic? false
      argument :batches, {:array, :map}
      change manage_relationship(:batches, type: :append)
    end

    update :append_and_remove_batches do
      require_atomic? false
      argument :batches, {:array, :map}
      change manage_relationship(:batches, type: :append_and_remove)
    end

    update :remove_batches do
      require_atomic? false
      argument :batches, {:array, :map}
      change manage_relationship(:batches, type: :remove)
    end

    update :create_batches do
      require_atomic? false
      argument :batches, {:array, :map}
      change manage_relationship(:batches, type: :create)
    end
  end
end

defmodule PyroManiac.Fixtures.Brew.Staff do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  pyro_maniac do
    default_label :name
    expose :read
  end

  typescript do
    type_name("FixtureStaff")
  end

  resource do
    plural_name :staff
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true
    attribute :active, :boolean, allow_nil?: false, default: true, public?: true
  end

  actions do
    defaults [:read]
  end
end

defmodule PyroManiac.Fixtures.Brew.Batch do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  pyro_maniac do
    default_label :batch_number
    input :stage, :select

    expose [:read, :late] do
      aggregate? true
      export? true
      loads [:*, :recipe, :brewer, :quality_tests]

      filter [
        :batch_number,
        :stage,
        :brew_date,
        :volume_l,
        :late?,
        :tags,
        :test_count,
        :recipe,
        :brewer
      ]

      sort [:batch_number, :brew_date, :stage, :volume_l]
    end

    expose :list

    expose :by_recipe do
      loads [:batch_number]
    end

    expose [:create, :update, :destroy, :dump, :reschedule]
    expose :advance, bulk?: true
    expose [:stats, :late_count, :touch]
    conflicts version: :version
  end

  typescript do
    type_name("FixtureBatch")
  end

  resource do
    plural_name :batches
  end

  attributes do
    uuid_primary_key :id
    attribute :batch_number, :string, allow_nil?: false, public?: true

    attribute :stage, :atom,
      allow_nil?: false,
      default: :planned,
      public?: true,
      constraints: [one_of: [:planned, :brewing, :fermenting, :complete, :dumped]]

    attribute :brew_date, :date, public?: true
    attribute :package_date, :date, public?: true
    attribute :volume_l, :integer, public?: true
    attribute :notes, :string, public?: true
    attribute :tags, {:array, :string}, public?: true, default: []

    # An enum of more values than a field's groups (`PyroManiac.Aggregate`).
    attribute :lot, :atom,
      public?: true,
      constraints: [one_of: Enum.map(1..60, &:"lot_#{&1}")]

    attribute :version, :integer, public?: true, allow_nil?: false, default: 1

    # A field that a template cannot read, which a column still loads.
    attribute :extras, :map, public?: true
  end

  relationships do
    belongs_to :recipe, PyroManiac.Fixtures.Brew.Recipe, allow_nil?: false, public?: true
    belongs_to :brewer, PyroManiac.Fixtures.Brew.Staff, public?: true
    has_many :quality_tests, PyroManiac.Fixtures.Brew.QualityTest, public?: true
  end

  aggregates do
    count :test_count, :quality_tests, public?: true
    # An aggregate whose type is its field's (`Ash.Resource.Info.aggregate_type/2`).
    first :recipe_name, :recipe, :name, public?: true
  end

  calculations do
    calculate :late?, :boolean, expr(package_date < today()), public?: true
  end

  actions do
    defaults [:destroy]

    create :create do
      primary? true
      accept [:batch_number, :stage, :brew_date, :volume_l, :notes, :recipe_id]
    end

    update :update do
      primary? true
      accept [:batch_number, :stage, :brew_date, :notes, :recipe_id, :brewer_id]
    end

    update :advance do
      accept []
    end

    update :dump do
      accept [:notes]
      require_attributes [:notes]
    end

    # The prediction of an update (`PyroManiac.Template.Ash.Prediction`): an
    # argument with an attribute's name, one of another name (which a
    # template binds to a field, the end of a `:pm-visible-range`), and a fixed value.
    update :reschedule do
      require_atomic? false
      argument :brew_date, :date, public?: true
      argument :finish, :date, public?: true
      change set_attribute(:stage, :planned)

      change fn changeset, _context ->
        changeset
        |> Ash.Changeset.change_attribute(
          :brew_date,
          Ash.Changeset.get_argument(changeset, :brew_date)
        )
        |> Ash.Changeset.change_attribute(
          :package_date,
          Ash.Changeset.get_argument(changeset, :finish)
        )
      end
    end

    read :read do
      primary? true
      pagination offset?: true, keyset?: true, countable: true, required?: false
    end

    read :late do
      filter expr(late?)
      pagination offset?: true, keyset?: true, countable: true, required?: false
    end

    read :list

    read :by_recipe do
      argument :recipe_id, :uuid, allow_nil?: false
      filter expr(recipe_id == ^arg(:recipe_id))
      pagination offset?: true, required?: false
    end

    read :hidden

    # The generic actions of `:pm-call`.
    action :stats, :map do
      constraints fields: [
                    late: [type: :integer, allow_nil?: false],
                    volume: [type: :float],
                    by_stage: [
                      type: {:array, :map},
                      constraints: [
                        items: [fields: [stage: [type: :string], n: [type: :integer]]]
                      ]
                    ]
                  ]

      argument :days, :integer, allow_nil?: false
      run fn _input, _context -> {:ok, %{late: 1, volume: 2.5, by_stage: []}} end
    end

    action :late_count, :integer do
      run fn _input, _context -> {:ok, 1} end
    end

    action :touch do
      run fn _input, _context -> :ok end
    end
  end
end

defmodule PyroManiac.Fixtures.Brew.QualityTest do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource, AshStorage]

  pyro_maniac do
    default_label :kind
    expose [:create, :update]

    expose :read do
      loads [:*, :reports]
      filter [:passed]
      aggregate? true
    end
  end

  typescript do
    type_name("FixtureQualityTest")
  end

  # The lab reports: an attachment's files (`:pm-field={:reports}`).
  storage do
    service({AshStorage.Service.Disk, root: "tmp/fixture_attachments"})
    blob_resource(PyroManiac.Fixtures.Brew.Blob)
    attachment_resource(PyroManiac.Fixtures.Brew.Attachment)
    has_many_attached(:reports)
  end

  resource do
    plural_name :quality_tests
  end

  attributes do
    uuid_primary_key :id
    attribute :kind, :string, allow_nil?: false, public?: true
    attribute :passed, :boolean, allow_nil?: false, default: true, public?: true
    attribute :tested_at, :utc_datetime, public?: true
  end

  relationships do
    belongs_to :batch, PyroManiac.Fixtures.Brew.Batch, allow_nil?: false, public?: true
  end

  actions do
    defaults [:read, create: :*, update: :*]
  end
end

defmodule PyroManiac.Fixtures.Brew.FilterPreset do
  @moduledoc false
  # The saved filters of `:pm-saved-filters={{:server, ...}}`.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, PyroManiac.FilterPresets, AshTypescript.Resource]

  pyro_maniac do
    default_label :name
    expose :for_page
    expose [:create, :update, :destroy]
  end

  typescript do
    type_name("FixtureFilterPreset")
  end
end

defmodule PyroManiac.Fixtures.Brew.Unsaved do
  @moduledoc false
  # A preset resource without RPC actions.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.FilterPresets]
end

defmodule PyroManiac.Fixtures.Brew.Task do
  @moduledoc false
  # A board (`PyroManiac.KanBan`) whose read paginates: `:pm-lanes` reads its
  # lanes page by page.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, PyroManiac.KanBan, AshTypescript.Resource]

  pyro_maniac do
    default_label :title
    expose [:read, :move_card]
  end

  kan_ban do
    lane :stage
    priority :rank
    count? true
    per_lane 10
    move_action :move_card
    read_action :board
  end

  typescript do
    type_name("FixtureTask")
  end

  attributes do
    uuid_primary_key :id
    attribute :title, :string, public?: true

    attribute :stage, :atom,
      allow_nil?: false,
      default: :todo,
      public?: true,
      constraints: [one_of: [:todo, :done]]
  end

  actions do
    defaults create: :*, update: :*

    read :read do
      primary? true
      pagination keyset?: true, countable: true, required?: false
    end
  end
end

defmodule PyroManiac.Fixtures.Brew.Chore do
  @moduledoc false
  # A board of dynamic lanes (a `belongs_to`, the staff) whose read
  # paginates: `:pm-lanes` reads the companion's lanes and "No lane" page by
  # page.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, PyroManiac.KanBan, AshTypescript.Resource]

  pyro_maniac do
    default_label :title
    expose [:read, :move_card]
  end

  kan_ban do
    lane :brewer
    priority :rank
    count? true
    per_lane 5
    move_action :move_card
    read_action :board
  end

  typescript do
    type_name("FixtureChore")
  end

  attributes do
    uuid_primary_key :id
    attribute :title, :string, public?: true
  end

  relationships do
    belongs_to :brewer, PyroManiac.Fixtures.Brew.Staff, public?: true
  end

  actions do
    defaults create: :*, update: :*

    read :read do
      primary? true
      pagination keyset?: true, countable: true, required?: false
    end
  end
end

defmodule PyroManiac.Fixtures.Brew.Taster do
  @moduledoc false
  # A resource with a capitalized `short_name` and `plural_name`, and a
  # calculation as its label (`mix pyro_maniac.gen.page`).
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  pyro_maniac do
    default_label :full_name
    expose :read
  end

  typescript do
    type_name("FixtureTaster")
  end

  resource do
    short_name :Taster
    plural_name :Tasters
  end

  attributes do
    uuid_primary_key :id
    attribute :first_name, :string, allow_nil?: false, public?: true
    attribute :last_name, :string, allow_nil?: false, public?: true
  end

  relationships do
    has_one :card, PyroManiac.Fixtures.Brew.TasterCard, public?: true

    # A many-to-many that a read follows (`{taster}.recipes`).
    many_to_many :recipes, PyroManiac.Fixtures.Brew.Recipe,
      through: PyroManiac.Fixtures.Brew.TasterRecipe,
      source_attribute_on_join_resource: :taster_id,
      destination_attribute_on_join_resource: :recipe_id,
      public?: true
  end

  calculations do
    calculate :full_name, :string, expr(first_name <> " " <> last_name), public?: true

    # A condition with an argument (`where named?(first: {name})`).
    calculate :named?, :boolean, expr(first_name == ^arg(:first)) do
      public? true
      argument :first, :string, allow_nil?: false
    end
  end

  actions do
    defaults [:read]
  end
end

defmodule PyroManiac.Fixtures.Brew.TasterCard do
  @moduledoc false
  # The one card of a taster (`has_one`): a `:pm-get` reads it by
  # `taster_id`, which is unique through the relationship.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  pyro_maniac do
    default_label :code
    expose :read
  end

  typescript do
    type_name("FixtureTasterCard")
  end

  attributes do
    uuid_primary_key :id
    attribute :code, :string, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :taster, PyroManiac.Fixtures.Brew.Taster, allow_nil?: false, public?: true
  end

  actions do
    defaults [:read]
  end
end

defmodule PyroManiac.Fixtures.Brew.TasterRecipe do
  @moduledoc false
  # The join of `Taster.recipes`.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets

  attributes do
    uuid_primary_key :id
  end

  relationships do
    belongs_to :taster, PyroManiac.Fixtures.Brew.Taster, allow_nil?: false, public?: true
    belongs_to :recipe, PyroManiac.Fixtures.Brew.Recipe, allow_nil?: false, public?: true
  end

  actions do
    defaults [:read, :create]
  end
end

defmodule PyroManiac.Fixtures.Brew.Cellar do
  @moduledoc false
  # Cellars in cellars: a `belongs_to` of the resource to itself without an
  # Ordering, a tree by `:pm-tree={:parent}` sorted by name.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  pyro_maniac do
    default_label :name

    expose :read do
      sort [:name]
    end
  end

  typescript do
    type_name("FixtureCellar")
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :parent, __MODULE__, public?: true
    belongs_to :keeper, PyroManiac.Fixtures.Brew.Staff, public?: true
  end

  actions do
    defaults [:read]
  end
end

defmodule PyroManiac.Fixtures.Brew.Supplier do
  @moduledoc false
  # A supplier and its one address (`has_one`), which its create and update
  # take as a map: the nested form of `:pm-input={a <- :address}`. Its tags
  # (texts) and grades (enum values) are list fields.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  pyro_maniac do
    default_label :name
    expose [:read, :create, :update]
  end

  typescript do
    type_name("FixtureSupplier")
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true
    attribute :tags, {:array, :string}, public?: true, default: []

    attribute :grades, {:array, :atom},
      public?: true,
      default: [],
      constraints: [items: [one_of: [:malt, :hops, :yeast]]]
  end

  relationships do
    has_one :address, PyroManiac.Fixtures.Brew.SupplierAddress, public?: true
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:name]
      argument :address, :map
      change manage_relationship(:address, type: :create)
    end

    update :update do
      primary? true
      require_atomic? false
      accept [:name, :tags, :grades]
      argument :address, :map
      change manage_relationship(:address, type: :direct_control)
    end
  end
end

defmodule PyroManiac.Fixtures.Brew.SupplierAddress do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets

  attributes do
    uuid_primary_key :id
    attribute :street, :string, allow_nil?: false, public?: true
    attribute :city, :string, public?: true
  end

  relationships do
    belongs_to :supplier, PyroManiac.Fixtures.Brew.Supplier, public?: true
  end

  actions do
    defaults [:read, :destroy, create: [:street, :city], update: [:street, :city]]
  end
end
