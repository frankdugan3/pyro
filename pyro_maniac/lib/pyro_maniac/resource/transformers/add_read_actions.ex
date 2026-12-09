defmodule PyroManiac.Resource.Transformers.AddReadActions do
  @moduledoc false

  # On a resource with `AshTypescript.Resource`: for each read action
  # exposed with `aggregate? true`, the generic action of its aggregates
  # (`PyroManiac.Aggregate`), with `export? true` that of its export
  # (`PyroManiac.Export`); for each create action exposed
  # with `import? true`, the generic action of its import
  # (`PyroManiac.Import`). A bypass policy lets the actor call them: each
  # read and create that they make runs with the actor and the policies of
  # the resource. Refer to `PyroManiac.Resource.Expose`.

  use Spark.Dsl.Transformer

  alias Ash.Resource.Builder
  alias PyroManiac.Resource.Expose
  alias Spark.Dsl.Transformer

  @impl true
  def after?(Ash.Resource.Transformers.DefaultAccept), do: true
  def after?(PyroManiac.Resource.Transformers.TypescriptFieldNames), do: true
  def after?(_), do: false

  @impl true
  def transform(dsl) do
    extensions = Transformer.get_persisted(dsl, :extensions, [])

    if Code.ensure_loaded?(AshTypescript.Resource) and AshTypescript.Resource in extensions do
      exposes = for %Expose{} = e <- Transformer.get_entities(dsl, [:pyro_maniac]), do: e

      aggregates = reads(dsl, exposes, :aggregate?)
      exports = reads(dsl, exposes, :export?)

      imports =
        for %Expose{import?: true, name: names} <- exposes,
            name <- List.wrap(names),
            match?(%{type: :create}, Ash.Resource.Info.action(dsl, name)),
            uniq: true,
            do: name

      with {:ok, dsl} <- reduce(aggregates, dsl, &add_aggregate/2),
           {:ok, dsl} <- reduce(exports, dsl, &add_export/2),
           {:ok, dsl} <- reduce(imports, dsl, &add_import/2) do
        names =
          Enum.map(aggregates, &elem(PyroManiac.Resource.Info.read_rpc_actions(&1), 0)) ++
            Enum.map(exports, &elem(PyroManiac.Resource.Info.read_rpc_actions(&1), 1)) ++
            Enum.map(imports, &PyroManiac.Resource.Info.import_rpc_action/1)

        {:ok, add_bypass(dsl, names, Ash.Policy.Authorizer in extensions)}
      end
    else
      {:ok, dsl}
    end
  end

  # The read actions exposed with `option` true.
  defp reads(dsl, exposes, option) do
    for %Expose{name: names} = e <- exposes,
        Map.get(e, option) == true,
        name <- List.wrap(names),
        match?(%{type: :read}, Ash.Resource.Info.action(dsl, name)),
        uniq: true,
        do: name
  end

  defp reduce(names, dsl, fun) do
    Enum.reduce_while(names, {:ok, dsl}, fn name, {:ok, dsl} ->
      case fun.(dsl, name) do
        {:ok, dsl} -> {:cont, {:ok, dsl}}
        error -> {:halt, error}
      end
    end)
  end

  defp add_aggregate(dsl, name) do
    {aggregate, _export} = PyroManiac.Resource.Info.read_rpc_actions(name)

    Builder.add_new_action(dsl, :action, aggregate,
      description: "The aggregates of the query of #{inspect(name)} (`PyroManiac.Aggregate`).",
      returns: :map,
      constraints: [fields: aggregate_result()],
      arguments: [
        argument(:input, :map, allow_nil?: true),
        argument(:filter, :map, allow_nil?: true),
        argument(:measures, {:array, :map},
          allow_nil?: false,
          constraints: [items: [fields: measure_fields()]]
        )
      ],
      run: {PyroManiac.Aggregate.Rpc, action: name}
    )
  end

  defp add_export(dsl, name) do
    {_aggregate, export} = PyroManiac.Resource.Info.read_rpc_actions(name)

    Builder.add_new_action(dsl, :action, export,
      description: "Every record of #{inspect(name)} as a file (`PyroManiac.Export`).",
      returns: :map,
      constraints: [fields: export_result()],
      arguments: [
        argument(:input, :map, allow_nil?: true),
        argument(:filter, :map, allow_nil?: true),
        argument(:sort, :string, allow_nil?: true),
        argument(:ids, {:array, :string}, allow_nil?: true),
        argument(:format, :string, allow_nil?: false),
        argument(:columns, {:array, :map},
          allow_nil?: false,
          constraints: [
            items: [
              fields: [
                field: [type: :string, allow_nil?: false],
                label: [type: :string, allow_nil?: false]
              ]
            ]
          ]
        )
      ],
      run: {PyroManiac.Export.Rpc, action: name}
    )
  end

  defp add_import(dsl, name) do
    Builder.add_new_action(dsl, :action, PyroManiac.Resource.Info.import_rpc_action(name),
      description: "Imports records with #{inspect(name)} (`PyroManiac.Import`).",
      returns: :map,
      constraints: [fields: import_result()],
      arguments: [
        argument(:rows, {:array, :map}, allow_nil?: true, default: []),
        argument(:mode, :string, allow_nil?: false),
        argument(:file, :string, allow_nil?: true, sensitive?: true),
        argument(:upsert, :boolean, allow_nil?: false, default: false)
      ],
      run: {PyroManiac.Import.Rpc, action: name}
    )
  end

  defp argument(name, type, opts) do
    {:ok, argument} = Builder.build_action_argument(name, type, opts)
    argument
  end

  defp measure_fields do
    [
      name: [type: :string, allow_nil?: false],
      kind: [type: :string, allow_nil?: false],
      field: [type: :string, allow_nil?: true],
      rows: [type: :string, allow_nil?: true],
      columns: [type: :string, allow_nil?: true],
      read: [type: :string, allow_nil?: true],
      period: [type: :string, allow_nil?: true],
      periods: [type: :integer, allow_nil?: true],
      filter: [type: :map, allow_nil?: true]
    ]
  end

  defp aggregate_result do
    [
      points: [
        type: {:array, :map},
        allow_nil?: false,
        constraints: [
          items: [
            fields: [
              measure: [type: :string, allow_nil?: false],
              row: [type: :string, allow_nil?: true],
              row_label: [type: :string, allow_nil?: true],
              column: [type: :string, allow_nil?: true],
              column_label: [type: :string, allow_nil?: true],
              value: [type: :float, allow_nil?: true]
            ]
          ]
        ]
      ]
    ]
  end

  defp export_result do
    [
      filename: [type: :string, allow_nil?: true],
      content_type: [type: :string, allow_nil?: true],
      data: [type: :string, allow_nil?: true],
      queued: [type: :boolean, allow_nil?: false],
      id: [type: :string, allow_nil?: true]
    ]
  end

  defp import_result do
    [
      total: [type: :integer, allow_nil?: false],
      ok: [type: :integer, allow_nil?: false],
      cells: [type: {:array, {:array, :string}}, allow_nil?: true],
      errors: [
        type: {:array, :map},
        allow_nil?: false,
        constraints: [
          items: [
            fields: [
              row: [type: :integer, allow_nil?: false],
              message: [type: :string, allow_nil?: false]
            ]
          ]
        ]
      ]
    ]
  end

  defp add_bypass(dsl, [], _policies?), do: dsl
  defp add_bypass(dsl, _names, false), do: dsl

  defp add_bypass(dsl, names, true) do
    check =
      Transformer.build_entity!(Ash.Policy.Authorizer, [:policies, :bypass], :authorize_if,
        check: {Ash.Policy.Check.Static, result: true}
      )

    bypass =
      Transformer.build_entity!(Ash.Policy.Authorizer, [:policies], :bypass,
        condition: [{Ash.Policy.Check.Action, action: names}],
        description:
          "PyroManiac: aggregates, exports and imports run with the actor and the policies",
        policies: [check]
      )

    Transformer.add_entity(dsl, [:policies], bypass)
  end
end
