defmodule PyroManiac.Resource.Expose do
  @moduledoc """
  One action of the surface of a resource: the action that a UI can run, and
  the fields that the UI can load, filter on, and sort on.

  The surface is the complete list of what a PyroManiac page can use. A page
  that uses an action or a field that is not exposed does not compile.

  ```elixir
  pyro_maniac do
    default_label :name

    expose :read do
      loads [:name, :style, recipe_ingredients: [:quantity]]
      filter [:name, :style]
      sort [:name]
    end

    expose [:create, :update] do
      loads [:name]
    end

    expose :activate
  end
  ```

  `loads`, `filter`, and `sort` are field lists. An item is:

  - `:*`: all the public attributes, calculations, and aggregates of the
    resource (not its relationships). In `filter`, `:*` has no field with
    `filterable? false`; in `sort`, no field with `sortable? false` (Ash
    refuses them). Set these options on a field (for example a password)
    that no filter or sort may use.
  - A field: an attribute, a calculation, or an aggregate.
  - A relationship: `:batches` is the relationship with `:*` of its resource,
    one level deep (the same as `batches: [:*]`).
  - A relationship with a field list: `recipe_ingredients: [:quantity, ingredient: [:name]]`. A
    deeper load is always explicit.

  All the fields and relationships must be public.

  ```elixir
  expose :read do
    loads [:*, :batches, recipe_ingredients: [:quantity]]
    sort [:name]
  end
  ```

  Each option defaults to `[:*]` (`filter` and `sort` only for a read action).
  To opt out of one, set it:

  ```elixir
  # loads, filter, and sort: all the fields
  expose :read

  # loads: all the fields
  expose [:create, :update]

  # loads [:name], filter all the fields, no sort
  expose :list do
    loads [:name]
    sort []
  end
  ```

  The Ash actions and fields are explicit about `public?`, so `:*` exposes
  only what the resource already makes public.

  A persister unrolls an `expose` with more than one action into one entity
  for each action, applies the defaults, and expands the `:*` of the
  resource, after all the transformers (thus also the fields that other
  extensions add). `PyroManiac.Resource.Info.exposed/1` also expands the
  relationships (`:batches`, and `:*` in `batches: [...]`): that needs the fields
  of other resources, which a resource cannot read while it compiles (two
  related resources would wait for each other).

  ## Bulk actions

  A `bulk_action` of a page runs an update or destroy action on many
  records in one call (`PyroManiac.Bulk`). The action is exposed with
  `bulk? true`:

  ```elixir
  expose :retire, bulk?: true
  ```

  A resource with `AshTypescript.Resource` then gets two generic actions for
  an RPC client (`PyroManiac.Bulk.Rpc`): `pyro_maniac_bulk_<action>` runs the
  action on a selection, and `pyro_maniac_bulk_<action>_confirm` evaluates
  the `confirm` expression of the bulk action on it. A bypass policy lets
  the actor call them: each read and change that they make runs with the
  actor and the policies of the resource. `PyroManiac.Domain.Typescript`
  gives them the rpc names `bulk_<action>_<plural name>` and
  `bulk_<action>_<plural name>_confirm`.

  ## Grouped numbers and export

  On a resource with `AshTypescript.Resource`, a read action exposed with
  `aggregate? true` gets the generic action `pyro_maniac_aggregate_<read>`,
  which computes the aggregates of the read's query, grouped by fields
  (`PyroManiac.Aggregate`: column summaries, group subtotals, charts, pivot
  tables, metrics), and one exposed with `export? true` gets
  `pyro_maniac_export_<read>`, which writes every matching record as a CSV
  or an XLSX file (`PyroManiac.Export`). Their rpc names are
  `aggregate_<read>_<plural name>` and `export_<read>_<plural name>`. Both
  read with the actor and the policies of the resource, and only the
  fields that `expose` loads. A page that uses them on a read without the
  option does not compile.

  ```elixir
  expose :read, aggregate?: true, export?: true
  ```

  ## Import

  A create action exposed with `import? true` imports records from a file
  that the browser reads: `pyro_maniac_import_<action>` checks each row
  (`preview`) or creates them in bulk (`run`; `PyroManiac.Import`), with the
  rpc name `import_<action>_<plural name>`.

  ```elixir
  expose :create, import?: true
  ```

  Without `import_upsert`, an import only creates. `import_upsert` names an
  identity of the resource, and the import's dialog then has a checkbox,
  off by default, "Update existing records": only when the user checks it
  does a row whose identity matches a record update it (the fields of the
  row's columns; an empty cell changes nothing), the other rows being
  created (`Ash.bulk_create/4` with `upsert?`). The action's policies
  apply, as to any upsert. The identity's keys are inputs of the action.

  ```elixir
  expose :create, import?: true, import_upsert: :unique_name
  ```
  """
  @moduledoc group: "PyroManiac"

  @field_list {:wrap_list, {:or, [:atom, {:tuple, [:atom, :any]}]}}

  use PyroManiac.Dsl.Entity,
    name: :expose,
    args: [:name],
    describe: "Expose one or more actions of the resource to the UI.",
    schema: [
      name: [
        doc:
          "The action names. Each action in the list gets the same options. After the persister, one action name.",
        required: true,
        type: {:wrap_list, :atom}
      ],
      loads: [
        doc: "The fields that a UI can load. Defaults to `[:*]`; `[]` for none.",
        type: @field_list
      ],
      filter: [
        doc:
          "The fields that a UI can filter on. Read actions only. Defaults to `[:*]` for a read action; `[]` for none.",
        type: @field_list
      ],
      sort: [
        doc:
          "The fields that a UI can sort on. Read actions only. Defaults to `[:*]` for a read action; `[]` for none.",
        type: @field_list
      ],
      bulk?: [
        doc:
          "A page can run the action in bulk (`bulk_action`). Update and destroy actions only. Refer to [Bulk actions](#module-bulk-actions).",
        type: :boolean,
        default: false
      ],
      import?: [
        doc:
          "A page can import records with the action from a CSV file (`:pm-run={import(create, read)}`). Create actions only. Refer to [Import](#module-import).",
        type: :boolean,
        default: false
      ],
      import_upsert: [
        doc:
          "The identity by which an import updates the record that a row names, and creates the others (an upsert). Create actions with `import? true` only. Refer to [Import](#module-import).",
        type: :atom
      ],
      aggregate?: [
        doc:
          "A page can show grouped numbers of the action's records (`:pm-aggregate`, a chart's or a pivot's `:pm-read`, a column's `summary`, a table's `:pm-group`). Read actions only. Refer to [Grouped numbers and export](#module-grouped-numbers-and-export).",
        type: :boolean,
        default: false
      ],
      export?: [
        doc:
          "A page can export the action's records as a file (`:pm-run={export(read, :csv)}`). Read actions only. Refer to [Grouped numbers and export](#module-grouped-numbers-and-export).",
        type: :boolean,
        default: false
      ]
    ]
end
