defmodule PyroManiac.Page.Transformer do
  @moduledoc false
  # Checks `authorize_with` and defines `authorize_with/0`.
  use Spark.Dsl.Transformer

  alias PyroManiac.Dsl.Error
  alias PyroManiac.Page.AuthorizeWith
  alias Spark.Dsl.Transformer

  @impl true
  def transform(dsl) do
    case for(%AuthorizeWith{} = a <- Transformer.get_entities(dsl, [:component]), do: a) do
      [] ->
        {:ok, dsl}

      [a] ->
        {resource, action} = read!(a, dsl)

        if !Transformer.get_option(dsl, [:component], :route),
          do:
            error!(
              a,
              dsl,
              "`authorize_with` authorizes a page, but the component has no `route`.",
              ~s(add `route "/..."`, or remove `authorize_with`.)
            )

        {:ok,
         Transformer.eval(
           dsl,
           [],
           quote(do: def(authorize_with, do: {unquote(resource), unquote(action)}))
         )}

      [_, a | _] ->
        error!(a, dsl, "`authorize_with` is given twice.", "keep one.")
    end
  end

  defp read!(%AuthorizeWith{resource: resource} = a, dsl) do
    if !PyroManiac.Template.Ash.Schema.resource?(resource),
      do: error!(a, dsl, "`#{inspect(resource)}` is not an Ash resource.", nil)

    action =
      a.action ||
        case Ash.Resource.Info.primary_action(resource, :read) do
          %{name: name} ->
            name

          nil ->
            error!(
              a,
              dsl,
              "#{inspect(resource)} has no primary read action.",
              "name the read: `authorize_with #{inspect(resource)}, :read`."
            )
        end

    case Ash.Resource.Info.action(resource, action) do
      %{type: :read} ->
        {resource, action}

      _ ->
        error!(a, dsl, "`#{action}` is not a read action of #{inspect(resource)}.", nil)
    end
  end

  defp error!(a, dsl, why, fix) do
    Error.raise!(
      module: Transformer.get_persisted(dsl, :module),
      path: [:component, :authorize_with],
      location: Spark.Dsl.Entity.anno(a),
      why: why,
      fix: fix
    )
  end
end
