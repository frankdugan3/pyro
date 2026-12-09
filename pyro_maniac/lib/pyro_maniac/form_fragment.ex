defmodule PyroManiac.FormFragment do
  @moduledoc """
  A form fragment (`form_fragment`, `PyroManiac.Page`): an app component
  that holds the inputs of the forms of some actions of a resource.

      defmodule MyAppWeb.BatchFields do
        use MyAppWeb.UI, :component
        alias MyApp.Production.Batch

        component :batch_fields do
          form_fragment Batch, actions: [:create, :update], as: :form

          template ~PYRO\"\"\"
          <TextInput :pm-field={:batch_number} />
          <Section :if={form.stage != :planned} title="Measures">...</Section>
          \"\"\"
        end
      end

  The component gets the required prop `as` (default `form`): the form's
  current values (`PyroManiac.Template.Ash.Actions.form_type/2`), which
  its template reads (`form.stage`) and whose inputs `:pm-field` fills. A
  `:pm-form` passes its values to each form fragment inside it; `:pm-run` with
  `:pm-run-form={MyAppWeb.BatchFields}` renders it in the action's form.

  The values hold the inputs that every one of `actions` takes, so a
  `:pm-field` that one of them does not take is an error that names it. A
  Steps in the template is the steps of the form around it.
  """

  defstruct [:resource, :actions, :as, :__identifier__, :__spark_metadata__]

  @doc false
  def entity,
    do: %Spark.Dsl.Entity{
      name: :form_fragment,
      describe: """
      Makes the component a form fragment of actions of a resource: it gets
      the prop `as` (the form's values), and `:pm-field` fills its inputs.
      """,
      examples: ["form_fragment Batch, actions: [:create, :update], as: :form"],
      target: __MODULE__,
      args: [:resource],
      schema: [
        resource: [type: :atom, required: true, doc: "The resource."],
        actions: [
          type: {:list, :atom},
          default: [:create, :update],
          doc: "The create and update actions whose forms render the fragment."
        ],
        as: [type: :atom, default: :form, doc: "The prop of the form's values."]
      ]
    }
end

defmodule PyroManiac.FormFragment.Transformer do
  @moduledoc false
  # Checks `form_fragment` and adds its prop, before Pyro builds the IR.
  use Spark.Dsl.Transformer

  alias PyroManiac.Dsl.Error
  alias PyroManiac.FormFragment
  alias Spark.Dsl.Transformer

  @impl true
  def before?(Pyro.Component.Transformers.BuildIR), do: true
  def before?(_), do: false

  @impl true
  def transform(dsl) do
    case for(%FormFragment{} = f <- Transformer.get_entities(dsl, [:component]), do: f) do
      [] ->
        {:ok, dsl}

      [f] ->
        check!(f, dsl)

        prop =
          Transformer.build_entity!(Pyro.Component.Dsl, [:component], :prop,
            name: f.as,
            type: {:form, f.resource, f.actions},
            required?: true,
            doc: "The values of the form (`form_fragment`)."
          )

        dsl = Transformer.add_entity(dsl, [:component], prop)

        # A Steps in the fragment is the steps of the form around it.
        dsl =
          case Transformer.get_option(dsl, [:component], :template) do
            %Pyro.Template{nodes: nodes} = template ->
              marked = PyroManiac.Template.Ash.Actions.mark_steps(nodes)
              Transformer.set_option(dsl, [:component], :template, %{template | nodes: marked})

            _ ->
              dsl
          end

        {:ok, dsl}

      [_, f | _] ->
        error!(f, dsl, "`form_fragment` is given twice.", "keep one.")
    end
  end

  defp check!(%FormFragment{resource: resource} = f, dsl) do
    if !PyroManiac.Template.Ash.Schema.resource?(resource),
      do: error!(f, dsl, "`#{inspect(resource)}` is not an Ash resource.", nil)

    for name <- f.actions do
      case Ash.Resource.Info.action(resource, name) do
        %{type: type} when type in [:create, :update, :action] ->
          :ok

        _ ->
          error!(
            f,
            dsl,
            "`#{name}` is not a create, an update or a generic action of #{inspect(resource)}.",
            nil
          )
      end
    end
  end

  defp error!(f, dsl, why, fix) do
    Error.raise!(
      module: Transformer.get_persisted(dsl, :module),
      path: [:component, :form_fragment],
      location: Spark.Dsl.Entity.anno(f),
      why: why,
      fix: fix
    )
  end
end
