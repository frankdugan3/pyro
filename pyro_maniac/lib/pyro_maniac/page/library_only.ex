defmodule PyroManiac.Page.LibraryOnly do
  @moduledoc false
  # An app component composes library components: helpers, a controller,
  # `messages`, roving focus, `modal` and families belong to a library
  # component, whose contract the conformance tests check.
  use Spark.Dsl.Transformer

  alias Pyro.Component.Dsl, as: D
  alias PyroManiac.Dsl.Error
  alias Spark.Dsl.Transformer

  @fix "make it a component of a library (`Pyro.Library`), and use that component in this one."

  @impl true
  def before?(Pyro.Component.Transformers.BuildIR), do: true
  def before?(_), do: false

  @impl true
  def transform(dsl) do
    entities =
      Transformer.get_entities(dsl, [:component]) ++
        Transformer.get_entities(dsl, [:component, :messages]) ++
        Transformer.get_entities(dsl, [:component, :family])

    Enum.each(entities, &entity!(&1, dsl))

    for option <- [:modal, :member_of],
        Transformer.get_option(dsl, [:component], option) != nil do
      error!(
        dsl,
        [:component, option],
        Transformer.get_opt_anno(dsl, [:component], option),
        "An app component may not be #{option_text(option)}."
      )
    end

    {:ok, dsl}
  end

  defp option_text(:modal), do: "a modal dialog (`modal`)"
  defp option_text(:member_of), do: "a member of a family (`member_of`)"

  defp entity!(entity, dsl) do
    case what(entity) do
      nil ->
        :ok

      {name, what} ->
        error!(
          dsl,
          [:component, name],
          Spark.Dsl.Entity.anno(entity),
          "An app component may not have #{what}."
        )
    end
  end

  defp what(%D.Helper{}), do: {:helper, "helpers (`helper`)"}
  defp what(%D.Controller{}), do: {:controller, "a controller (`controller`)"}
  defp what(%D.Message{}), do: {:messages, "`messages`"}
  defp what(%D.Roving{}), do: {:roving, "roving focus (`roving`)"}
  defp what(%D.Member{}), do: {:family, "a family (`family`)"}
  defp what(%D.Provide{}), do: {:family, "a family (`family`)"}
  defp what(%D.FromParent{}), do: {:from_parent, "a family's values (`from_parent`)"}
  defp what(_entity), do: nil

  defp error!(dsl, path, location, why) do
    Error.raise!(
      module: Transformer.get_persisted(dsl, :module),
      path: path,
      location: location,
      why: why,
      fix: @fix
    )
  end
end
