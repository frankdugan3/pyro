defmodule PyroManiac.Page do
  @moduledoc """
  What pyro_maniac adds to an app component (`use MyAppWeb.UI,
  :component`, `PyroManiac.App`): `authorize_with`, the read that decides
  whether the actor may open a page, and `form_fragment`
  (`PyroManiac.FormFragment`), the inputs of the forms of a resource.

  A page is a component with a `route` (Pyro's, `Pyro.Component.Dsl`):

      defmodule MyAppWeb.BatchesPage do
        use MyAppWeb.UI, :component
        alias MyApp.Production.Batch

        component :batches_page do
          route "/batches"
          title "Batches"
          authorize_with Batch, :read

          template ~PYRO\"\"\"
          ...
          \"\"\"
        end
      end

  The module exports `route/0` (Pyro), and `authorize_with/0` (`{Batch,
  :read}`) when it names a read, so the navigation's `page` items open it
  and check it (`PyroManiac.Navigation.Page`).

  An app component composes library components: a `helper`, a
  `controller`, `messages`, `roving` focus, `modal`, and a family
  (`family`, `from_parent`, `member_of`) are a compile error whose fix is a
  component of a library (`Pyro.Library`), which the conformance tests
  check.
  """

  defmodule AuthorizeWith do
    @moduledoc false
    defstruct [:resource, :action, :__identifier__, :__spark_metadata__]
  end

  @authorize_with %Spark.Dsl.Entity{
    name: :authorize_with,
    describe: """
    The read that decides whether the actor may open the page: a read
    action of a resource, checked with `Ash.can?/3` (`maybe_is: true,
    run_queries?: false`) by the navigation. A page needs a `route`.
    """,
    examples: ["authorize_with Batch, :read", "authorize_with Batch"],
    target: AuthorizeWith,
    args: [:resource, {:optional, :action}],
    schema: [
      resource: [type: :atom, required: true, doc: "The resource."],
      action: [type: :atom, doc: "A read action of the resource; its primary read when not set."]
    ]
  }

  use Spark.Dsl.Extension,
    dsl_patches: [
      %Spark.Dsl.Patch.AddEntity{section_path: [:component], entity: @authorize_with},
      %Spark.Dsl.Patch.AddEntity{
        section_path: [:component],
        entity: PyroManiac.FormFragment.entity()
      }
    ],
    transformers: [
      PyroManiac.Page.LibraryOnly,
      PyroManiac.Page.Transformer,
      PyroManiac.FormFragment.Transformer
    ]

  @doc "The read that authorizes a page, `{resource, action}`, or nil."
  def authorize_with(module) do
    if function_exported?(module, :authorize_with, 0), do: module.authorize_with()
  end
end
