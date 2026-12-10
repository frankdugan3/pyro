defmodule PyroManiac.Fixtures.Brew.Celsius do
  @moduledoc false
  # A type of the app's own, stored as a decimal: a template reads it as
  # its storage.
  use Ash.Type

  @impl true
  def storage_type(_constraints), do: :decimal

  @impl true
  def cast_input(nil, _), do: {:ok, nil}
  def cast_input(value, _), do: Ash.Type.cast_input(Ash.Type.Decimal, value, [])

  @impl true
  def cast_stored(value, _), do: Ash.Type.cast_stored(Ash.Type.Decimal, value, [])

  @impl true
  def dump_to_native(value, _), do: Ash.Type.dump_to_native(Ash.Type.Decimal, value, [])
end

defmodule PyroManiac.Fixtures.Brew.Check do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :passed, :boolean, allow_nil?: false, public?: true
    attribute :note, :string, public?: true
  end
end

defmodule PyroManiac.Fixtures.Brew.Reading do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :gravity, :decimal, public?: true
    attribute :taken_on, :date, allow_nil?: false, public?: true
    attribute :temperature, PyroManiac.Fixtures.Brew.Celsius, public?: true
    attribute :checks, {:array, PyroManiac.Fixtures.Brew.Check}, public?: true, default: []
  end
end

defmodule PyroManiac.Fixtures.Brew.Summary do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :readings, :integer, public?: true
    attribute :final_gravity, :decimal, public?: true
  end
end

defmodule PyroManiac.Fixtures.Brew.Fermentation do
  @moduledoc false
  # A fermentation with embedded records (its readings, each with checks,
  # and its summary), a map with `fields` constraints, and a type of the
  # app's own: a template reads them as maps and values.
  use Ash.Resource,
    domain: PyroManiac.Fixtures.Brew,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  pyro_maniac do
    default_label :name
    expose :read
  end

  typescript do
    type_name("FixtureFermentation")
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true
    attribute :readings, {:array, PyroManiac.Fixtures.Brew.Reading}, public?: true, default: []
    attribute :summary, PyroManiac.Fixtures.Brew.Summary, public?: true

    attribute :totals, :map,
      public?: true,
      constraints: [fields: [days: [type: :integer, allow_nil?: false], abv: [type: :float]]]
  end

  actions do
    defaults [:read]
  end
end
