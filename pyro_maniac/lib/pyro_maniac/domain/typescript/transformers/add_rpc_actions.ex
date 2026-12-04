if Code.ensure_loaded?(AshTypescript.Rpc) do
  defmodule PyroManiac.Domain.Typescript.Transformers.AddRpcActions do
    @moduledoc false
    use Spark.Dsl.Transformer

    alias PyroManiac.Domain.Typescript.Info
    alias Spark.Dsl.Transformer

    @impl true
    def transform(dsl) do
      case Transformer.get_option(dsl, [:pyro_maniac_typescript], :mode, :validate) do
        :auto -> {:ok, add_rpc_actions(dsl)}
        _ -> {:ok, dsl}
      end
    end

    defp add_rpc_actions(dsl) do
      rpc_name = Info.rpc_name_fun(dsl)

      dsl
      |> Ash.Domain.Info.resource_references()
      |> Enum.map(& &1.resource)
      |> Enum.filter(&surface_or_typescript?/1)
      |> Enum.reduce(dsl, &add_resource(&2, &1, rpc_name))
    end

    # A resource with `AshTypescript.Resource` is listed in `typescript_rpc`
    # also when it exposes no action: then it has TypeScript types (for
    # example, the destination of an exposed relationship load).
    defp surface_or_typescript?(resource) do
      Code.ensure_compiled!(resource)
      extensions = Spark.extensions(resource)
      PyroManiac.Resource in extensions or AshTypescript.Resource in extensions
    end

    defp add_resource(dsl, resource, rpc_name) do
      existing =
        dsl
        |> Transformer.get_entities([:typescript_rpc])
        |> Enum.find(&(&1.resource == resource))

      written = MapSet.new((existing && existing.rpc_actions) || [], & &1.action)
      new_rpc_actions = new_rpc_actions(resource, written, rpc_name)
      typescript? = AshTypescript.Resource in Spark.extensions(resource)

      cond do
        new_rpc_actions == [] and (existing || not typescript?) ->
          dsl

        existing ->
          Transformer.replace_entity(
            dsl,
            [:typescript_rpc],
            %{existing | rpc_actions: existing.rpc_actions ++ new_rpc_actions},
            &(&1 == existing)
          )

        true ->
          entity =
            Transformer.build_entity!(AshTypescript.Rpc, [:typescript_rpc], :resource,
              resource: resource
            )

          Transformer.add_entity(
            dsl,
            [:typescript_rpc],
            %{entity | rpc_actions: new_rpc_actions},
            type: :append
          )
      end
    end

    # The rpc actions of the resource that the domain does not write itself:
    # the exposed actions, the bulk actions and the generated ones.
    defp new_rpc_actions(resource, written, rpc_name) do
      exposed = exposed(resource)

      exposed_actions =
        for expose <- exposed, not MapSet.member?(written, expose.name) do
          rpc_action(resource, expose, rpc_name)
        end

      bulk_actions =
        for expose <- exposed,
            Map.get(expose, :bulk?) == true,
            {action, name} <- bulk_rpc_actions(resource, expose.name) do
          {action, name,
           "#{if confirm?(name), do: "The confirmation of", else: "Runs"} " <>
             "`#{expose.name}` on a selection in one call (PyroManiac.Bulk.Rpc)."}
        end

      generated =
        for {action, name, description} <-
              bulk_actions ++ generated_rpc_actions(resource, exposed),
            not MapSet.member?(written, action),
            Ash.Resource.Info.action(resource, action) do
          Transformer.build_entity!(
            AshTypescript.Rpc,
            [:typescript_rpc, :resource],
            :rpc_action,
            name: name,
            action: action,
            description: description
          )
        end

      exposed_actions ++ generated
    end

    @preset_actions [:for_page, :create, :update, :destroy]

    # The exposed actions; for a filter preset storage with TypeScript types,
    # its actions (the renderers read and save the presets with them).
    defp exposed(resource) do
      extensions = Spark.extensions(resource)

      cond do
        PyroManiac.Resource in extensions ->
          PyroManiac.Resource.Info.exposed(resource)

        PyroManiac.FilterPresets in extensions and AshTypescript.Resource in extensions ->
          for name <- @preset_actions, Ash.Resource.Info.action(resource, name) do
            %{name: name, loads: [], filter: [], sort: []}
          end

        true ->
          []
      end
    end

    # The generic actions of an action exposed with `bulk? true`
    # (`PyroManiac.Bulk.Rpc`), with their rpc names.
    defp bulk_rpc_actions(resource, name) do
      {run, confirm} = PyroManiac.Resource.Info.bulk_rpc_actions(name)
      {run_name, confirm_name} = PyroManiac.Domain.Typescript.bulk_rpc_names(resource, name)
      [{run, run_name}, {confirm, confirm_name}]
    end

    # The generic actions of the exposed reads (aggregates and export) and
    # of the imports, with their rpc names.
    defp generated_rpc_actions(resource, exposed) do
      Enum.flat_map(exposed, fn expose ->
        case Ash.Resource.Info.action(resource, expose.name) do
          %{type: :read} ->
            read_rpc_actions(resource, expose)

          %{type: :create} ->
            import_rpc_actions(resource, expose)

          _ ->
            []
        end
      end)
    end

    # The import action of a create exposed with `import? true`.
    defp import_rpc_actions(resource, %{import?: true} = expose),
      do: [
        {PyroManiac.Resource.Info.import_rpc_action(expose.name),
         PyroManiac.Domain.Typescript.import_rpc_name(resource, expose.name),
         "Imports records with `#{expose.name}` (PyroManiac.Import)."}
      ]

    defp import_rpc_actions(_resource, _expose), do: []

    # The aggregate action of a read exposed with `aggregate? true`, the
    # export action of one with `export? true`.
    defp read_rpc_actions(resource, expose) do
      {aggregate, export} = PyroManiac.Resource.Info.read_rpc_actions(expose.name)

      {aggregate_name, export_name} =
        PyroManiac.Domain.Typescript.read_rpc_names(resource, expose.name)

      [
        {:aggregate?, aggregate, aggregate_name,
         "The aggregates of `#{expose.name}` (PyroManiac.Aggregate)."},
        {:export?, export, export_name,
         "Every record of `#{expose.name}` as a file (PyroManiac.Export)."}
      ]
      |> Enum.filter(fn {option, _, _, _} -> Map.get(expose, option) == true end)
      |> Enum.map(fn {_option, action, name, description} -> {action, name, description} end)
    end

    defp confirm?(name), do: String.ends_with?(Atom.to_string(name), "_confirm")

    defp rpc_action(resource, expose, rpc_name) do
      Transformer.build_entity!(AshTypescript.Rpc, [:typescript_rpc, :resource], :rpc_action,
        name: rpc_name.(resource, expose.name),
        action: expose.name,
        allowed_loads: Info.allowed_loads(resource, expose.loads),
        enable_filter?: expose.filter != [],
        enable_sort?: expose.sort != []
      )
    end
  end
end
