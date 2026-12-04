defmodule Pyro.Exemplars.Formats do
  @moduledoc false
  # `format(value, kind, options)` for numbers, amounts, measures, lists and
  # relative times: `localize` in LiveView, `Intl` in Solid, in the page's
  # locale. A relative time that follows the clock (`live: true`) is a
  # `<time data-live="relative">`, which one shared clock rerenders: a
  # signal in Solid, the root's hook in LiveView.
  use Pyro.Component, design: "../design.json"

  component :ex_formats do
    description "Numbers, amounts, measures, lists and relative times in the locale."
    guide "An exemplar of `format/3` for the kinds that are not dates."

    prop :count, :integer, default: 1234, doc: "A count."
    prop :ratio, :float, default: 0.256, doc: "A ratio."
    prop :price, :float, default: 4.5, doc: "A price."
    prop :code, :string, default: "EUR", doc: "The price's currency, an ISO 4217 code."
    prop :volume, :float, default: 0.5, doc: "A volume, in liters."
    prop :hops, {:list, :string}, default: ["Citra", "Mosaic", "Simcoe"], doc: "The hops."
    prop :brewed, :string, default: "2020-01-01T00:00:00Z", doc: "When it was brewed."

    template ~PYRO"""
    <p>
      <span :part="count">{format(count, :number)}</span>
      <span :part="compact">{format(count, :number, notation: :compact)}</span>
      <span :part="ratio">{format(ratio, :number, style: :percent, max_fraction: 1)}</span>
      <span :part="price">{format(price, :currency, currency: code)}</span>
      <span :part="volume">{format(volume, :unit, unit: :liter, display: :long)}</span>
      <span :part="hops">{format(hops, :list)}</span>
      <span :part="either">{format(hops, :list, type: :disjunction)}</span>
      <span :part="brewed">{format(brewed, :relative, live: true)}</span>
    </p>
    """

    stories do
      story :default do
        props count: 1234
        text :count, "1,234"
        text :compact, "1.2K"
        text :ratio, "25.6%"
        text :price, "€4.50"
        text :volume, "0.5 liters"
        text :hops, "Citra, Mosaic, and Simcoe"
        text :either, "Citra, Mosaic, or Simcoe"
        part :brewed
      end

      story :dollars do
        props price: 12.0, code: "USD", hops: ["Citra"]
        text :price, "$12.00"
        text :hops, "Citra"
      end

      story :german do
        locale "de"
        props count: 1234
        text :count, "1.234"
        text :ratio, "25,6 %"
        text :price, "4,50 €"
        text :volume, "0,5 Liter"
        text :hops, "Citra, Mosaic und Simcoe"
      end
    end
  end
end
