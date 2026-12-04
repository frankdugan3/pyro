defmodule PyroManiac.Resource.Transformers.AddBulkActions do
  @moduledoc false

  # For each action exposed with `bulk? true` on a resource with
  # `AshTypescript.Resource`: the generic actions that run it over RPC
  # (`PyroManiac.Bulk.Rpc`), and a bypass policy for them. They only call
  # `PyroManiac.Bulk`, whose reads and changes run with the actor and the
  # policies of the resource. Refer to `PyroManiac.Resource.Expose`.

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

    names =
      for %Expose{bulk?: true, name: names} <- Transformer.get_entities(dsl, [:pyro_maniac]),
          name <- List.wrap(names),
          do: name

    if names != [] and Code.ensure_loaded?(AshTypescript.Resource) and
         AshTypescript.Resource in extensions do
      with {:ok, dsl} <- add_actions(dsl, names) do
        {:ok, add_bypass(dsl, names, Ash.Policy.Authorizer in extensions)}
      end
    else
      {:ok, dsl}
    end
  end

  defp add_actions(dsl, names) do
    Enum.reduce_while(names, {:ok, dsl}, fn name, {:ok, dsl} ->
      case add_action(dsl, name) do
        {:ok, dsl} -> {:cont, {:ok, dsl}}
        error -> {:halt, error}
      end
    end)
  end

  defp add_action(dsl, name) do
    case Ash.Resource.Info.action(dsl, name) do
      %{type: type} = action when type in [:update, :destroy] ->
        {run, confirm} = PyroManiac.Resource.Info.bulk_rpc_actions(name)
        arguments = arguments(dsl, action)

        with {:ok, dsl} <-
               Builder.add_new_action(dsl, :action, run,
                 description: "Runs #{inspect(name)} in bulk (`PyroManiac.Bulk.Rpc`).",
                 returns: :map,
                 constraints: [fields: result_fields()],
                 arguments: arguments,
                 run: {PyroManiac.Bulk.Rpc, action: name, mode: :run}
               ) do
          Builder.add_new_action(dsl, :action, confirm,
            description: "The confirmation of #{inspect(name)} in bulk (`PyroManiac.Bulk.Rpc`).",
            returns: :map,
            constraints: [fields: confirm_fields()],
            arguments: arguments,
            run: {PyroManiac.Bulk.Rpc, action: name, mode: :confirm}
          )
        end

      # `VerifyExpose` explains it.
      _ ->
        {:ok, dsl}
    end
  end

  defp arguments(dsl, action) do
    input = input_fields(dsl, action)

    [
      argument(:read_action, :string, allow_nil?: true),
      argument(:selection, :map, allow_nil?: false, constraints: [fields: selection_fields()])
    ] ++
      if input == [],
        do: [],
        else: [argument(:input, input_type(dsl, action, input), constraints: [fields: input])]
  end

  # The type of the input: a map of the inputs of the action, with the client
  # names of AshTypescript (`typescript_field_names/0`): the `field_names` of
  # the resource (with the names that `TypescriptFieldNames` adds) and the
  # `argument_names` of the action. AshTypescript names the TypeScript type
  # after the last part of the module, thus the type name of the resource is
  # in it.
  defp input_type(dsl, action, fields) do
    module = Module.concat(Transformer.get_persisted(dsl, :module), input_type_name(dsl, action))
    names = client_names(dsl, action, Keyword.keys(fields))

    Module.create(
      module,
      quote do
        @moduledoc false
        use Ash.Type.NewType,
          subtype_of: :map,
          constraints: [fields: unquote(Macro.escape(fields))]

        @doc false
        def typescript_field_names, do: unquote(names)
      end,
      Macro.Env.location(__ENV__)
    )

    module
  end

  defp input_type_name(dsl, action) do
    resource =
      Transformer.get_option(dsl, [:typescript], :type_name) ||
        dsl |> Transformer.get_persisted(:module) |> Module.split() |> List.last()

    "#{resource}Bulk#{Macro.camelize(to_string(action.name))}Input"
  end

  defp client_names(dsl, action, fields) do
    field_names = Transformer.get_option(dsl, [:typescript], :field_names) || []

    argument_names =
      Keyword.get(
        Transformer.get_option(dsl, [:typescript], :argument_names) || [],
        action.name,
        []
      )

    names = Keyword.merge(field_names, argument_names)
    for field <- fields, Keyword.has_key?(names, field), do: {field, Keyword.fetch!(names, field)}
  end

  defp argument(name, type, opts) do
    {:ok, argument} = Builder.build_action_argument(name, type, opts)
    argument
  end

  # The records of the run: their ids, or every record that the list
  # matches (its filter, and a filter of the renderer).
  defp selection_fields do
    [
      ids: [type: {:array, :string}, allow_nil?: true],
      filter: [type: :map, allow_nil?: true],
      extra: [type: :map, allow_nil?: true]
    ]
  end

  # Every public input of the action, optional: a bulk form sets only some.
  defp input_fields(dsl, action) do
    attributes =
      for name <- action.accept || [],
          attribute = Ash.Resource.Info.attribute(dsl, name),
          do: {name, [type: attribute.type, constraints: attribute.constraints, allow_nil?: true]}

    arguments =
      for argument <- action.arguments,
          Map.get(argument, :public?, true),
          do:
            {argument.name,
             [type: argument.type, constraints: argument.constraints, allow_nil?: true]}

    attributes ++ arguments
  end

  defp result_fields do
    [
      total: [type: :integer, allow_nil?: false],
      ok: [type: :integer, allow_nil?: false],
      rolled_back: [type: :boolean, allow_nil?: false],
      errors: [
        type: {:array, :map},
        allow_nil?: false,
        constraints: [
          items: [
            fields: [
              id: [type: :string, allow_nil?: true],
              message: [type: :string, allow_nil?: false]
            ]
          ]
        ]
      ]
    ]
  end

  defp confirm_fields do
    [
      total: [type: :integer, allow_nil?: false],
      messages: [
        type: {:array, :map},
        allow_nil?: false,
        constraints: [
          items: [
            fields: [
              message: [type: :string, allow_nil?: false],
              count: [type: :integer, allow_nil?: false]
            ]
          ]
        ]
      ]
    ]
  end

  defp add_bypass(dsl, _names, false), do: dsl

  defp add_bypass(dsl, names, true) do
    actions =
      Enum.flat_map(names, fn name ->
        name |> PyroManiac.Resource.Info.bulk_rpc_actions() |> Tuple.to_list()
      end)

    check =
      Transformer.build_entity!(Ash.Policy.Authorizer, [:policies, :bypass], :authorize_if,
        check: {Ash.Policy.Check.Static, result: true}
      )

    bypass =
      Transformer.build_entity!(Ash.Policy.Authorizer, [:policies], :bypass,
        condition: [{Ash.Policy.Check.Action, action: actions}],
        description: "PyroManiac: a bulk action runs with the actor and the policies",
        policies: [check]
      )

    Transformer.add_entity(dsl, [:policies], bypass)
  end
end
