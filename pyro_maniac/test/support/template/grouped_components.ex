defmodule PyroManiac.Fixtures.Number do
  @moduledoc false
  # A number of a measure (`measure :value`), which `:pm-aggregate` fills.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_number do
    description "A number."
    guide("A component with a measure, for the tests of `:pm-aggregate`.")

    prop(:label, :string, text?: true, required?: true, doc: "The name.")
    prop(:value, :float, doc: "The value.")
    prop(:previous, :float, doc: "The value of the previous period.")
    prop(:loading, :boolean, default: false, doc: "The value loads.")
    measure(:value)

    template(~PYRO"""
    <p aria-label={label} data-busy={loading and ""}></p>
    """)
  end
end

defmodule PyroManiac.Fixtures.Bars do
  @moduledoc false
  # A series of a measure (`measure :data`): a chart's `:pm-read`.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_bars do
    description "Bars."
    guide("A component with a series, for the tests of a chart's `:pm-read`.")

    prop(:label, :string, text?: true, required?: true, doc: "The name.")

    prop(
      :data,
      {:list,
       {:map,
        [id: :string, label: :string, value: {:optional, :float}, href: {:optional, :string}]}},
      default: [],
      doc: "The bars."
    )

    prop(:loading, :boolean, default: false, doc: "The bars load.")
    measure(:data)

    template(~PYRO"""
    <ul aria-label={label}><li :for={d <- data} :key={d.id}>{d.label}</li></ul>
    """)
  end
end

defmodule PyroManiac.Fixtures.Pivot do
  @moduledoc false
  # A measure by rows and columns (`measure :cells`): a pivot's `:pm-read`.
  use Pyro.Component, design: "test/support/template/design.json"

  @header {:map, [id: :string, label: :string]}
  @total {:map, [id: :string, value: {:optional, :float}]}

  component :fixture_pivot do
    description "A pivot."

    guide(
      "A component with rows and columns of a measure, for the tests of a pivot's `:pm-read`."
    )

    prop(:label, :string, text?: true, required?: true, doc: "The name.")
    prop(:row_headers, {:list, @header}, default: [], doc: "The rows.")
    prop(:column_headers, {:list, @header}, default: [], doc: "The columns.")

    prop(:cells, {:list, {:map, [row: :string, column: :string, value: {:optional, :float}]}},
      default: [],
      doc: "The values."
    )

    prop(:row_totals, {:list, @total}, default: [], doc: "The totals of the rows.")
    prop(:column_totals, {:list, @total}, default: [], doc: "The totals of the columns.")
    prop(:total, :float, doc: "The total.")
    measure(:cells)

    template(~PYRO"""
    <table aria-label={label}><tr :for={r <- row_headers} :key={r.id}><th>{r.label}</th></tr></table>
    """)
  end
end

defmodule PyroManiac.Fixtures.GroupTable do
  @moduledoc false
  # A table with column summaries and groups of rows.
  use Pyro.Component, design: "test/support/template/design.json"

  @fields [id: :string, label: :string, group: {:optional, :string}]
  @row {:map, @fields, open: true}

  component :fixture_group_table do
    description "A grouped table."
    guide("A table with summaries and groups, for the tests of `summary` and `:pm-group`.")

    prop(:label, :string, text?: true, default: "Rows", doc: "The name.")

    collection :rows do
      doc("The rows.")
      shape(@fields)
      whole(true)
    end

    prop(
      :groups,
      {:list,
       {:map,
        [
          id: :string,
          label: :string,
          count: {:optional, :integer},
          summaries: {:optional, {:list, {:map, [column: :string, value: :string]}}}
        ]}},
      default: [],
      doc: "The groups."
    )

    prop(:collapsed, {:list, :string}, default: [], doc: "The closed groups.")

    slot(:col,
      arg: @row,
      texts: [:label],
      entry: [id: :string, label: :string, summary: {:optional, :string}],
      doc: "A column."
    )

    event(:group_toggle, detail: [id: :string], doc: "A group opens or closes.")

    template(~PYRO"""
    <table aria-label={label}>
      <tr :for={row <- rows} :key={row.id}>
        <td :for={c <- col} :key={c.id}><:slot name="col" entry={c} arg={row}></:slot></td>
      </tr>
      <tr><td :for={c <- col} :key={c.id}>{c.summary}</td></tr>
    </table>
    """)
  end
end

defmodule PyroManiac.Fixtures.Lines do
  @moduledoc false
  # A chart of series (pivot-shaped, with a `period`): a LineChart's `:pm-read`.
  use Pyro.Component, design: "test/support/template/design.json"

  @header {:map, [id: :string, label: :string, href: {:optional, :string}]}
  @cell {:map,
         [row: :string, column: :string, value: {:optional, :float}, href: {:optional, :string}]}

  component :fixture_lines do
    description "Lines."
    guide("A chart of series over dates, for the tests of a chart's `:pm-read`.")

    prop(:label, :string, text?: true, required?: true, doc: "The name.")
    prop(:row_headers, {:list, @header}, default: [], doc: "The dates.")
    prop(:column_headers, {:list, @header}, default: [], doc: "The series.")
    prop(:cells, {:list, @cell}, default: [], doc: "The values.")
    prop(:period, {:enum, [:day, :week, :month]}, doc: "The bucket of the dates.")
    prop(:loading, :boolean, default: false, doc: "The lines load.")
    prop(:zero, :boolean, default: false, doc: "The value axis starts at 0.")
    measure(:cells)

    template(~PYRO"""
    <table aria-label={label}><tr :for={r <- row_headers} :key={r.id}><th>{r.label}</th></tr></table>
    """)
  end
end
