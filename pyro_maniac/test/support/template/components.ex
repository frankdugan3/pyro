defmodule PyroManiac.Fixtures.Table do
  @moduledoc false
  # A list with a `collection`, which a `:pm-read` fills.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_table do
    description "A table."
    guide("A component with a collection, for the tests of the Ash directives.")

    prop(:label, :string, text?: true, default: "Rows", doc: "The accessible name.")

    collection :rows do
      doc("The rows.")
      key(:id)
      shape(id: :string)
      item_slot(:row)
      item_doc("A row.")
    end

    template(~PYRO"""
    <div>
      <ul :part="rows" aria-label={label}>
        <li :for={row <- rows} :key={row.id} :part="row"><:slot name="row" arg={row}>{row.id}</:slot></li>
      </ul>
    </div>
    """)
  end
end

defmodule PyroManiac.Fixtures.Link do
  @moduledoc false
  # A link: `:pm-to` fills its `href`.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_link do
    description "A link."
    guide("A component with an `href`, for the tests of `:pm-to`.")

    prop(:href, :string, required?: true, doc: "The target.")
    slot(:inner_block, required?: true, doc: "The text.")
    navigation(prop: :href)

    template(~PYRO"""
    <a href={href}><:slot /></a>
    """)
  end
end

defmodule PyroManiac.Fixtures.Button do
  @moduledoc false
  # A button that navigates by its event (`:pm-to`), and runs an action (`:pm-run`).
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_button do
    description "A button."
    guide("A component that navigates by an event, for the tests of `:pm-to` and `:pm-run`.")

    prop(:busy, :boolean, default: false, doc: "An action runs.")
    slot(:inner_block, required?: true, doc: "The text.")
    event(:click, native: true, doc: "The user pressed it.")
    navigation(event: :click)

    template(~PYRO"""
    <button type="button"><:slot /></button>
    """)
  end
end

defmodule PyroManiac.Fixtures.Card do
  @moduledoc false
  # A record that a card shows and edits in place (`editable`), as Pyro's
  # Card: `:pm-form` on it, with `:pm-edit-idle`.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_card do
    description "A card."
    guide("A component with `editable`, for the tests of `:pm-form` on a Card.")

    prop(:editing, :boolean, default: false, doc: "Edit mode.")
    slot(:inner_block, doc: "The fields.")
    event(:edit, doc: "Edit.")
    event(:save, doc: "Save.")
    event(:cancel, doc: "Cancel.")

    editable :editing do
      edit(:edit)
      save(:save)
      cancel(:cancel)
    end

    template(~PYRO"""
    <section><:slot /></section>
    """)
  end
end

defmodule PyroManiac.Fixtures.MenuItem do
  @moduledoc false
  # An item of a menu: an action by its `click` (`:pm-run`), or a link by its
  # `href` (`:pm-to`), as Pyro's MenuItem.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_menu_item do
    description "A menu item."
    guide("A component that runs an action on its `click`, for the tests of `:pm-run` in a menu.")

    prop(:value, :string, required?: true, doc: "The value.")
    prop(:href, :string, doc: "The target.")
    slot(:inner_block, required?: true, doc: "The text.")
    event(:click, native: true, doc: "The user chose it.")
    navigation(prop: :href)

    template(~PYRO"""
    <button type="button" data-value={value}><:slot /></button>
    """)
  end
end

defmodule PyroManiac.Fixtures.StageBadge do
  @moduledoc false
  # A component with a resource-typed prop: a read that renders it loads
  # what it reads of the record.
  use Pyro.Component,
    design: "test/support/template/design.json",
    template_extensions: [PyroManiac.Template.Ash]

  component :fixture_stage_badge do
    description "A stage."
    guide("A component with a resource prop, for the tests of the inferred loads.")

    prop(:batch, PyroManiac.Fixtures.Brew.Batch, required?: true, doc: "The batch.")

    template(~PYRO"""
    <span data-stage={batch.stage}>{batch.batch_number} {batch.recipe.name}</span>
    """)
  end
end

defmodule PyroManiac.Fixtures.Box do
  @moduledoc false
  # A component without a collection or a link.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_box do
    description "A box."
    guide("A component that declares nothing that the Ash directives fill.")

    prop(:total, :integer, doc: "A number.")
    slot(:inner_block, doc: "The content.")

    template(~PYRO"""
    <div data-total={total}><:slot /></div>
    """)
  end
end

defmodule PyroManiac.Fixtures.Fold do
  @moduledoc false
  # A component that the caller opens (a Section, a Popover): `open` closes
  # its content, not its `actions`.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_fold do
    description "A fold."
    guide("A component with `open`, for the tests of reads in closed content.")

    prop(:open, :boolean, doc: "Whether the content shows.")
    slot(:actions, doc: "The actions.")
    slot(:inner_block, doc: "The content.")

    template(~PYRO"""
    <div><:slot name="actions" /><div hidden={open == false}><:slot /></div></div>
    """)
  end
end

defmodule PyroManiac.Fixtures.Pop do
  @moduledoc false
  # A popover that a button's `popovertarget` opens, or the caller (`open`).
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_pop do
    description "A popover."
    guide("A popover, for the tests of reads that wait for its first open.")

    popover on: :root, open: :open, dismiss: :close

    prop(:open, :boolean, doc: "Whether the panel shows.")
    slot(:inner_block, doc: "The content.")
    event(:close, doc: "The panel closed.")

    template(~PYRO"""
    <div popover="auto"><:slot /></div>
    """)
  end
end

defmodule PyroManiac.Fixtures.ExpandTable do
  @moduledoc false
  # A list with row expansions (a DataTable's `expansion` and `expand`).
  use Pyro.Component, design: "test/support/template/design.json"

  @row {:map, [id: :string, expanded: {:optional, :boolean}], open: true}

  component :fixture_expand_table do
    description "A table with expansions."
    guide("A component with row expansions, for the tests of `:pm-preload`.")

    collection :rows do
      doc("The rows.")
      shape(id: :string, expanded: {:optional, :boolean})
      whole(true)
    end

    slot(:expansion, arg: @row, doc: "The details of an open row.")

    prop(:hidden_columns, {:list, :string}, doc: "The hidden columns.")

    event(:expand,
      detail: [id: :string, expanded: :boolean],
      doc: "The user opened or closed a row."
    )

    event(:columns_change,
      detail: [ids: {:list, :string}, hidden: {:list, :string}],
      doc: "The user hid or showed a column."
    )

    list_value(:columns,
      prop: :hidden_columns,
      event: :columns_change,
      doc: "The hidden columns."
    )

    template(~PYRO"""
    <ul>
      <li :for={row <- rows} :key={row.id}>{row.id}<div :if={row.expanded == true}><:slot name="expansion" arg={row} /></div></li>
    </ul>
    """)
  end
end

defmodule PyroManiac.Fixtures.BatchPage do
  @moduledoc false
  # The target of a `:pm-to`: a page with a route.
  def route, do: "/batches/:id"
end

defmodule PyroManiac.Fixtures.BatchesPage do
  @moduledoc false
  def route, do: "/batches"
end

defmodule PyroManiac.Fixtures.Filter do
  @moduledoc false
  # A filter bar: `:pm-bind` binds its filter, and its `search` entries are the
  # searches.
  use Pyro.Component, design: "test/support/template/design.json"

  @value {:map,
          [
            conditions:
              {:list,
               {:map,
                [
                  id: :string,
                  field: {:optional, :string},
                  operator: {:optional, :string},
                  value: {:optional, :string}
                ]}},
            searches:
              {:list,
               {:map,
                [
                  id: :string,
                  query: {:optional, :string},
                  inputs: {:optional, {:list, {:map, [name: :string, value: :string]}}}
                ]}}
          ]}

  component :fixture_filter do
    description "A filter."
    guide("A component with a `list_value :filter`, for the tests of `:pm-bind`.")

    prop(:value, @value, doc: "The filter.")

    slot(:search,
      texts: [:label, :placeholder],
      entry: [
        name: :string,
        label: :string,
        placeholder: {:optional, :string},
        input: {:optional, :boolean},
        inputs: {:optional, {:list, {:map, [name: :string, label: :string, type: :string]}}},
        count: {:optional, :float}
      ],
      doc: "A search."
    )

    event(:change, detail: [value: @value], doc: "The new filter.")
    event(:chip_remove, detail: [id: :string], doc: "A chip's removal.")

    list_value(:filter, prop: :value, event: :change, events: [:chip_remove], doc: "The filter.")

    template(~PYRO"""
    <div>
      <span :for={s <- search} :part="search"><:slot name="search" entry={s}>{s.label}</:slot></span>
    </div>
    """)
  end
end

defmodule PyroManiac.Fixtures.ChipFilter do
  @moduledoc false
  # A filter bar with chips (a family), an `editor` and a `presets` slot,
  # which sends `add` and `chip_edit`: `:pm-bind` adds the chips of the
  # conditions and the condition editor, and `:pm-saved-filters` wires a preset menu.
  use Pyro.Component, design: "test/support/template/design.json"

  @value {:map,
          [
            conditions:
              {:list,
               {:map,
                [
                  id: :string,
                  field: {:optional, :string},
                  operator: {:optional, :string},
                  value: {:optional, :string}
                ]}},
            searches: {:list, {:map, [id: :string, query: {:optional, :string}]}}
          ]}

  component :fixture_chip_filter do
    description "A filter with chips."

    guide(
      "A component with a `list_value :filter`, chips and an editor, for the tests of `:pm-bind`."
    )

    prop(:value, @value, doc: "The filter.")

    slot(:search,
      texts: [:label],
      entry: [name: :string, label: :string, count: {:optional, :float}],
      doc: "A search."
    )

    slot(:extra, doc: "More controls.")
    slot(:editor, doc: "The condition editor.")
    slot(:presets, doc: "The presets menu.")

    event(:change, detail: [value: @value], doc: "The new filter.")
    event(:chip_remove, detail: [id: :string], doc: "A chip's removal.")
    event(:chip_edit, detail: [id: :string, anchor_id: :string], doc: "A chip's edit.")
    event(:add, detail: [anchor_id: :string], doc: "Filter.")

    family do
      member(PyroManiac.Fixtures.Chip, as: :chip)
    end

    list_value(:filter,
      prop: :value,
      event: :change,
      events: [:add, :chip_edit, :chip_remove],
      doc: "The filter."
    )

    template(~PYRO"""
    <div>
      <ul><:slot name="chip" /></ul>
      <span :for={s <- search} :part="search"><:slot name="search" entry={s}>{s.label}</:slot></span>
      <:slot name="presets" />
      <:slot name="extra" />
      <:slot name="editor" />
    </div>
    """)
  end
end

defmodule PyroManiac.Fixtures.PresetPicker do
  @moduledoc false
  # A preset menu: `list_value :presets`, which a filter with `:pm-saved-filters` wires.
  use Pyro.Component, design: "test/support/template/design.json"

  @preset {:map,
           [
             id: :string,
             name: :string,
             owner: {:optional, :string},
             shared: :boolean,
             can_change: :boolean
           ]}

  component :fixture_preset_picker do
    description "Presets."
    guide("A component with a `list_value :presets`, for the tests of `:pm-saved-filters`.")

    prop(:presets, {:list, @preset}, default: [], doc: "The presets.")
    prop(:active, :string, doc: "The active preset.")
    prop(:changed, :boolean, default: false, doc: "Whether the filter changed.")
    prop(:can_share, :boolean, default: false, doc: "Whether presets can be shared.")

    event(:apply, detail: [id: :string], doc: "Apply.")
    event(:save, detail: [name: :string, interactive: :boolean, shared: :boolean], doc: "Save.")
    event(:update, detail: [id: :string], doc: "Update.")
    event(:rename, detail: [id: :string, name: :string], doc: "Rename.")
    event(:share, detail: [id: :string, shared: :boolean], doc: "Share.")
    event(:delete, detail: [id: :string], doc: "Delete.")

    list_value(:presets,
      prop: :presets,
      event: :apply,
      events: [:save, :update, :rename, :share, :delete],
      doc: "The presets."
    )

    template(~PYRO"""
    <ul>
      <li :for={preset <- presets}>{preset.name}</li>
    </ul>
    """)
  end
end

defmodule PyroManiac.Fixtures.Pager do
  @moduledoc false
  # Pages: `:pm-bind` binds the page, a read fills the count of pages.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_pager do
    description "Pages."
    guide("A component with a `list_value :page`, for the tests of `:pm-bind`.")

    prop(:page, :integer, doc: "The page.")
    prop(:page_count, :integer, doc: "The number of pages.")
    prop(:page_size, :integer, default: 25, doc: "The size.")
    prop(:page_href, :string, doc: "The URL of a page, with `{page}` for its number.")
    prop(:has_previous, :boolean, default: false, doc: "There is a page before.")
    prop(:has_next, :boolean, default: false, doc: "There is a page after.")

    event(:page, detail: [page: :integer], doc: "A page.")
    event(:previous, doc: "The page before.")
    event(:next, doc: "The page after.")

    list_value(:page,
      prop: :page,
      size: :page_size,
      total: :page_count,
      event: :page,
      events: [:previous, :next],
      doc: "The page."
    )

    template(~PYRO"""
    <nav data-page={page} data-count={page_count} data-size={page_size} data-href={page_href}></nav>
    """)
  end
end

defmodule PyroManiac.Fixtures.Grid do
  @moduledoc false
  # A table of columns: `:pm-bind` binds its sort and its hidden columns,
  # `:pm-selectable` its selection.
  use Pyro.Component, design: "test/support/template/design.json"

  @fields [id: :string, label: :string, selected: {:optional, :boolean}]
  @row {:map, @fields, open: true}

  component :fixture_grid do
    description "A grid."

    guide(
      "A component with sort, columns and selection list values, for the tests of `:pm-bind`."
    )

    prop(:label, :string, text?: true, default: "Rows", doc: "The accessible name.")

    collection :rows do
      doc("The rows.")
      shape(@fields)
      whole(true)
    end

    prop(:hidden_columns, {:list, :string}, doc: "The hidden columns.")
    prop(:column_order, {:list, :string}, default: [], doc: "The order of the columns.")
    prop(:all_matching, :boolean, default: false, doc: "Every matching record is selected.")
    prop(:more_matching, :boolean, default: false, doc: "More records match.")
    prop(:matching_count, :integer, doc: "The number of matching records.")

    slot(:col,
      arg: @row,
      texts: [:label],
      entry: [
        id: :string,
        label: :string,
        sortable: {:optional, :boolean},
        sort: {:optional, {:enum, [:asc, :desc]}},
        sort_position: {:optional, :integer},
        nils: {:optional, {:enum, [:first, :last]}},
        show: {:optional, {:enum, [:always, :default, :optional]}},
        align: {:optional, {:enum, [:start, :end, :center]}}
      ],
      doc: "A column."
    )

    event(:sort,
      detail: [column: :string, multiple: :boolean, toggle_nil: :boolean],
      doc: "A sort."
    )

    event(:columns_change,
      detail: [ids: {:list, :string}, hidden: {:list, :string}],
      doc: "Columns."
    )

    event(:column_move,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:enum, [:before, :after, :last]}
      ],
      doc: "A column's move."
    )

    event(:selection_toggle, detail: [id: :string], doc: "A row's checkbox.")
    event(:selection_toggle_all, doc: "The header's checkbox.")
    event(:select_all_matching, doc: "Every matching record.")

    list_value(:sort,
      slot: :col,
      fields: [:sort, :sort_position, :nils],
      event: :sort,
      doc: "The sort."
    )

    list_value(:columns,
      prop: :hidden_columns,
      event: :columns_change,
      doc: "The hidden columns."
    )

    list_value(:column_order, prop: :column_order, event: :column_move, doc: "The order.")

    list_value(:selection,
      prop: :rows,
      fields: [:selected],
      event: :selection_toggle,
      events: [:selection_toggle_all, :select_all_matching],
      doc: "The selection."
    )

    template(~PYRO"""
    <table aria-label={label} data-all={all_matching and ""} data-more={more_matching and ""} data-count={matching_count}>
      <tr :for={row <- rows} :key={row.id} data-selected={row.selected == true and ""}>
        <td :for={c <- col} :key={c.id} data-hidden={Enum.any?(hidden_columns || [], &(&1 == c.id)) and ""} data-sort={c.sort} data-show={c.show} data-sortable={c.sortable == true and ""}>
          <:slot name="col" entry={c} arg={row}></:slot>
        </td>
      </tr>
    </table>
    """)
  end
end

defmodule PyroManiac.Fixtures.Time do
  @moduledoc false
  # A moment: a `:pm-field` column of a date-time shows it as a date.
  use Pyro.Component, design: "test/support/template/design.json"

  component :time do
    description "A moment."
    guide("A component of a date-time, for the default display of `:pm-field`.")

    prop(:value, :string, required?: true, doc: "The moment.")

    prop(:display, {:enum, [:relative, :datetime, :date]},
      default: :relative,
      doc: "How it reads."
    )

    template(~PYRO"""
    <time datetime={value} data-display={display}>{value}</time>
    """)
  end
end

defmodule PyroManiac.Fixtures.AttachmentBadge do
  @moduledoc false
  # A file: a `:pm-field` column of an attachment shows one for each file.
  use Pyro.Component, design: "test/support/template/design.json"

  component :attachment_badge do
    description "A file."
    guide("A component of a file, for the default display of `:pm-field`.")

    prop(:name, :string, required?: true, doc: "The file's name.")
    prop(:size, :integer, doc: "The size.")
    prop(:content_type, :string, doc: "The type.")
    prop(:url, :string, doc: "The address.")

    template(~PYRO"""
    <a href={url} data-size={size} data-type={content_type}>{name}</a>
    """)
  end
end

defmodule PyroManiac.Fixtures.Input do
  @moduledoc false
  # A text input of a form (`form_field`), which `:pm-field` fills.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_input do
    description "An input."
    guide("A component with `form_field`, for the tests of `:pm-field`.")

    prop(:label, :string, text?: true, required?: true, doc: "The label.")
    prop(:name, :string, doc: "The name.")
    prop(:value, :string, doc: "The value.")
    prop(:errors, {:list, :string}, default: [], doc: "The errors.")
    prop(:required, :boolean, default: false, doc: "Required.")
    event(:input, detail: [value: :string], doc: "The value changed.")
    form_field(name: :name, value: :value, errors: :errors)

    template(~PYRO"""
    <div><label for={id_of(:control)}>{label}</label><input :part="control" id={id_of(:control)} name={name} value={value} required={required} /></div>
    """)
  end
end

defmodule PyroManiac.Fixtures.Switch do
  @moduledoc false
  # A tab list: `:pm-bind` keeps its selected value in the URL.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_switch do
    description "Tabs."
    guide("A component with a `list_value :selected`, for the tests of `:pm-bind`.")

    prop(:label, :string, text?: true, required?: true, doc: "The name.")
    prop(:selected, :string, doc: "The selected value.")
    slot(:inner_block, doc: "The tabs.")
    event(:select, detail: [id: :string], doc: "A tab was chosen.")
    list_value(:selected, prop: :selected, event: :select, doc: "The selected value.")

    template(~PYRO"""
    <div role="tablist" aria-label={label} data-selected={selected}><:slot /></div>
    """)
  end
end

defmodule PyroManiac.Fixtures.Tab do
  @moduledoc false
  # A tab of `Switch`.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_tab do
    description "A tab."
    guide("A tab, for the tests of `:pm-bind`.")

    prop(:value, :string, required?: true, doc: "The value.")
    slot(:inner_block, doc: "The label.")

    template(~PYRO"""
    <button type="button" role="tab" data-value={value}><:slot /></button>
    """)
  end
end

defmodule PyroManiac.Fixtures.Sorter do
  @moduledoc false
  # A sort menu: `:pm-bind` binds its sort, a read's `sort {s}` gives its fields.
  use Pyro.Component, design: "test/support/template/design.json"

  @item {:map,
         [
           key: :string,
           direction: {:enum, [:asc, :desc]},
           nils: {:optional, {:enum, [:first, :last]}}
         ]}

  component :fixture_sorter do
    description "A sort menu."
    guide("A component with a `list_value :sort` in a prop, for the tests of `:pm-bind`.")

    collection :fields do
      doc("The fields.")
      key(:key)
      shape({:map, [key: :string, label: :string]})
      whole(true)
    end

    prop(:value, {:list, @item}, default: [], doc: "The sort.")
    event(:change, detail: [value: {:list, @item}], doc: "The new sort.")
    list_value(:sort, prop: :value, event: :change, doc: "The sort.")

    template(~PYRO"""
    <ul><li :for={f <- fields} :key={f.key}>{f.label}</li></ul>
    """)
  end
end

defmodule PyroManiac.Fixtures.Display do
  @moduledoc false
  # The components of the default display of `:pm-field` (Time,
  # AttachmentBadge), a second library of the fixture app.
  use Pyro.Library,
    design: "./design.json",
    components: [PyroManiac.Fixtures.Time, PyroManiac.Fixtures.AttachmentBadge]

  description "The fixture components of the default display."
  guide "A test library."
  npm_scope "@fixtures-display"
end

defmodule PyroManiac.Fixtures.BatchDashboard do
  @moduledoc false
  # A route of the server with a param: the target of a `:pm-to` that
  # loads in full.
  use PyroManiac.ServerRoute, route: "/batches/:id/dashboard"
end

defmodule PyroManiac.Fixtures.OpenTable do
  @moduledoc false
  # A table of an open map, as Pyro.Components.Table: it hands each row of
  # `rows` to the `col` slot, and reads no field of it.
  use Pyro.Component, design: "test/support/template/design.json"

  @row {:map, [], open: true}

  component :fixture_open_table do
    description "A table of open rows."
    guide("A component that gives its rows to a slot, for the tests of the loads.")

    prop(:label, :string, text?: true, default: "Rows", doc: "The accessible name.")
    prop(:rows, {:list, @row}, default: [], doc: "The rows.")
    slot(:col, arg: @row, entry: [label: :string], doc: "A column.")

    template(~PYRO"""
    <table aria-label={label}>
      <tr :for={row <- rows}><td :for={c <- col}><:slot name="col" entry={c} arg={row}></:slot></td></tr>
    </table>
    """)
  end
end
