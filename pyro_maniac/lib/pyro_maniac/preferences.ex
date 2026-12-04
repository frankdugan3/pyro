defmodule PyroManiac.Preferences do
  @moduledoc """
  An Ash resource extension that keeps each user's settings (the choices of
  the Preferences menu: the theme and the modes of the design, the language
  and the time zone; and the user's keys of KeyboardHelp, `pyro-shortcuts`)
  on the server, so they follow the user to another browser.

      defmodule MyApp.Accounts.UserPreferences do
        use Ash.Resource,
          domain: MyApp.Accounts,
          data_layer: AshPostgres.DataLayer,
          extensions: [PyroManiac.Resource, PyroManiac.Preferences],
          authorizers: [Ash.Policy.Authorizer]

        preferences do
          owner MyApp.Accounts.User
        end
      end

  The extension adds (unless the resource has them):

  - the attributes `id` and `values` (a map of the choices by their key:
    `"data-theme" => "dark"`, `"pyro-locale" => "de"`, `"pyro-shortcuts" =>
    ~s({"PyroManiac:record_next":"N"})`), and the timestamps;
  - `belongs_to :owner` (the actor), unique;
  - the actions `read` (primary), `mine` (the actor's) and `save` (an
    upsert of the actor's values: the given keys replace theirs, an empty
    value removes its key);
  - policies (with `Ash.Policy.Authorizer`): users read and save their own.

  The page that loads the app embeds the user's values (`values/2`), and
  the client applies them before its first render and saves each choice
  (`preferences` of pyro-maniac-solid's `PyroManiacProvider`).
  """
  @moduledoc group: "PyroManiac.Resource"

  @preferences %Spark.Dsl.Section{
    name: :preferences,
    describe: "Keep the settings of each user in this resource.",
    schema: [
      owner: [
        type: :atom,
        required: true,
        doc: "The resource of the users (the actors). Adds `belongs_to :owner`, unique."
      ]
    ]
  }

  use Spark.Dsl.Extension,
    sections: [@preferences],
    transformers: [PyroManiac.Preferences.Transformers.Setup]

  @doc """
  The values of `actor` in `resource` (a resource with this extension), an
  empty map when there are none or there is no actor. Read with the actor.
  """
  def values(_resource, nil), do: %{}

  def values(resource, actor) do
    case Ash.read(resource, action: :mine, actor: actor) do
      {:ok, [%{values: %{} = values} | _]} -> values
      _ -> %{}
    end
  end
end

defmodule PyroManiac.Preferences.Transformers.Setup do
  @moduledoc false

  use Spark.Dsl.Transformer

  import Ash.Expr, only: [expr: 1, actor: 1]

  alias Ash.Resource.Builder
  alias PyroManiac.Dsl.Policies
  alias Spark.Dsl.Transformer

  @impl true
  def before?(Ash.Resource.Transformers.DefaultAccept), do: true
  def before?(Ash.Resource.Transformers.SetPrimaryActions), do: true
  def before?(Ash.Resource.Transformers.BelongsToAttribute), do: true
  def before?(Ash.Resource.Transformers.SetRelationshipSource), do: true
  def before?(Ash.Resource.Transformers.ValidateRelationshipAttributes), do: true
  def before?(module), do: Policies.authorizer_transformer?(module)

  @impl true
  def transform(dsl) do
    owner = Transformer.get_option(dsl, [:preferences], :owner)

    {:ok, relate} =
      Builder.build_action_change(
        Ash.Resource.Change.Builtins.relate_actor(:owner, allow_nil?: false)
      )

    {:ok, merge} = Builder.build_action_change(PyroManiac.Preferences.MergeValues)

    dsl
    |> Builder.add_new_attribute(:id, :uuid,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true,
      writable?: false
    )
    |> Builder.add_new_attribute(:values, :map, allow_nil?: false, default: %{}, public?: true)
    |> Builder.add_new_create_timestamp(:inserted_at)
    |> Builder.add_new_update_timestamp(:updated_at)
    |> Builder.add_new_relationship(:belongs_to, :owner, owner, public?: true, allow_nil?: false)
    |> Builder.add_new_identity(:unique_owner, [:owner_id])
    |> Builder.add_new_action(:read, :read, primary?: true)
    |> Builder.add_new_action(:read, :mine,
      description: "The actor's preferences.",
      preparations: [
        Builder.build_preparation(
          {Ash.Resource.Preparation.Build, options: [filter: expr(owner_id == ^actor(:id))]}
        )
      ]
    )
    |> Builder.add_new_action(:create, :save,
      primary?: true,
      description: "Saves the actor's choices: the given keys replace theirs.",
      accept: [:values],
      upsert?: true,
      upsert_identity: :unique_owner,
      upsert_fields: [:values, :updated_at],
      changes: [relate, merge]
    )
    |> policies()
  end

  defp policies({:ok, dsl}), do: policies(dsl)
  defp policies({:error, _} = error), do: error

  defp policies(dsl) do
    Policies.add(dsl, [
      {[{Ash.Policy.Check.ActionType, type: [:read]}],
       [{Ash.Policy.Check.Expression, expr: expr(owner_id == ^actor(:id))}],
       "Users read their own preferences."},
      {[{Ash.Policy.Check.Action, action: [:save]}], [Ash.Policy.Check.ActorPresent],
       "Users save their own preferences (the owner is the actor)."}
    ])
  end
end

defmodule PyroManiac.Preferences.MergeValues do
  @moduledoc """
  The `save` action of `PyroManiac.Preferences`: the given values are
  merged over the actor's saved ones (an empty value removes its key), so
  a choice saves alone.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, context) do
    given = Ash.Changeset.get_attribute(changeset, :values) || %{}
    saved = PyroManiac.Preferences.values(changeset.resource, context.actor)

    values =
      Enum.reduce(given, saved, fn {key, value}, acc ->
        key = to_string(key)
        if value in [nil, ""], do: Map.delete(acc, key), else: Map.put(acc, key, to_string(value))
      end)

    Ash.Changeset.force_change_attribute(changeset, :values, values)
  end
end
