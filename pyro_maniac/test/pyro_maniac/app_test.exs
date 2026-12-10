defmodule PyroManiac.AppTest do
  # An app of pyro_maniac (`PyroManiac.App`) and its pages, with the
  # fixture app of `test/support/template/app.ex`: its components, its
  # pages' routes and authorization, and their Solid files.
  use ExUnit.Case, async: true

  alias PyroManiac.Fixtures.{AppBatch, AppBatches, AppStage, UI}

  @components [AppBatches, AppBatch, AppStage]

  test "the app adds the Ash extension" do
    assert PyroManiac.Template.Ash in Pyro.App.config(UI).template_extensions
  end

  test "a page exports its route and the read that authorizes it" do
    assert AppBatches.route() == "/batches"
    assert AppBatch.route() == "/batches/:id"
    assert AppBatches.authorize_with() == {PyroManiac.Fixtures.Brew.Batch, :read}
    refute function_exported?(AppBatch, :authorize_with, 0)
    refute function_exported?(AppStage, :route, 0)

    assert PyroManiac.Navigation.Page.route(AppBatches) == "/batches"

    assert PyroManiac.Navigation.Page.authorize_with(AppBatches) ==
             {PyroManiac.Fixtures.Brew.Batch, :read}

    assert Pyro.Component.Info.title(AppBatches) == "Batches"
    assert Pyro.Component.Info.route_params(AppBatch) == [:id]
  end

  test "a route param is a string prop, which `param/1` reads" do
    assert %{type: :string, required: true} =
             Enum.find(Pyro.Component.Info.ir(AppBatch).props, &(&1.name == :id))
  end

  test "a resource prop is, for its callers, what the component reads of it" do
    batch = Enum.find(Pyro.Component.Info.ir(AppStage).props, &(&1.name == :batch))
    assert batch.declared == PyroManiac.Fixtures.Brew.Batch

    assert batch.type ==
             {:map,
              [
                stage: {:enum, [:planned, :brewing, :fermenting, :complete, :dumped]},
                recipe: {:map, [name: :string]}
              ]}
  end

  test "the Solid files: each component, and the routes of the pages" do
    files = Map.new(Pyro.App.files(UI, @components))
    dir = "tmp/fixture_app/solid/"

    # The read of the list loads what the app component of each row reads.
    batches = files[dir <> "app-batches.tsx"]

    assert batches =~
             ~s(fields: ["id", "batchNumber", { recipe: ["id", "name"] }, "stage", "version"],)

    assert batches =~ ~s(<AppStage batch={b} />)
    assert batches =~ ~s(\\"route\\":\\"/batches/:id\\")

    # The page reads its record by the route's param, and links back to the
    # list (the two pages link to each other).
    batch = files[dir <> "app-batch.tsx"]
    assert batch =~ "filter: () => pyroAllOf([{ id: { eq: pyroProps.id } }]),"

    # The page's first `:pm-get` titles a layer that shows it: the record's label.
    assert batch =~ ~S|labels: {"$":"batchNumber"},|
    assert batch =~ ~r/pyroTitleLayer\(\(\) => getL\d+C\d+\.record\?\.label\);/
    assert batch =~ ~s(\\"route\\":\\"/batches\\")

    assert files[dir <> "routes.tsx"] =~
             ~s|  { path: "/batches", title: "Batches", component: () => <AppBatches /> },|

    assert files[dir <> "routes.tsx"] =~
             ~s|  { path: "/batches/:id", component: (props) => <AppBatch id={props.params.id ?? ""} /> },|
  end

  test "routes.tsx passes a route param with an underscore to the page's camel-case prop" do
    files = Map.new(Pyro.App.files(UI, [PyroManiac.Fixtures.AppRecipeBatch]))

    assert files["tmp/fixture_app/solid/routes.tsx"] =~
             ~s|<AppRecipeBatch recipeId={props.params.recipe_id ?? ""} batchId={props.params.batch_id ?? ""} />|

    assert files["tmp/fixture_app/solid/app-recipe-batch.tsx"] =~ "pyroProps.batchId"
  end

  test "a :pm-column column shows a date-time as a date and an attachment's files as badges" do
    files = Map.new(Pyro.App.files(UI, [PyroManiac.Fixtures.AppTests]))
    tests = files["tmp/fixture_app/solid/app-tests.tsx"]

    assert tests =~
             ~s(fields: ["id", "kind", "testedAt", { reports: ["id", "url", { blob: ["id", "filename", "byteSize", "contentType"] }] }])

    assert tests =~ ~s(import { Time, AttachmentBadge } from "@fixtures-display/solid";)
    # `<Show>` narrows the date-time in its callback (`string`, not `string | undefined`).
    assert tests =~ ~s(<Show when={pyroRow.testedAt}>)
    assert tests =~ ~s|{(testedAt) => (|
    assert tests =~ ~s(<Time value={testedAt\(\)} display="date" />)
    assert tests =~ ~s(<For each={pyroRow.reports} keyed={\(pyroFile\) => pyroFile.id}>)
    assert tests =~ ~s(name={pyroFile\(\).blob.filename})
    assert tests =~ ~s(size={pyroFile\(\).blob.byteSize})
    assert tests =~ ~s(contentType={pyroFile\(\).blob.contentType})
    assert tests =~ ~s(url={pyroFile\(\).url})

    assert tests =~ ~S|pyroPresenter.present(pyroRow.kind, { type: "string" })|
  end

  describe "errors" do
    test "`authorize_with` needs a route" do
      e =
        assert_raise Spark.Error.DslError, fn ->
          defmodule NoRoute do
            use PyroManiac.Fixtures.UI, :component

            component :no_route do
              authorize_with(PyroManiac.Fixtures.Brew.Batch)
              template ~PYRO"<p>x</p>"
            end
          end
        end

      assert e.message =~ "`authorize_with` authorizes a page, but the component has no `route`."
    end

    test "`param/1` names a param of the route" do
      e =
        assert_raise Spark.Error.DslError, fn ->
          defmodule BadParam do
            use PyroManiac.Fixtures.UI, :component

            component :bad_param do
              route "/x/:id"
              template ~PYRO"<p>{param(:slug)}</p>"
            end
          end
        end

      assert e.message =~ "`param(:slug)` names no param of the route, which has `:id`."
    end

    test "a route starts with `/`" do
      e =
        assert_raise Spark.Error.DslError, fn ->
          defmodule BadRoute do
            use PyroManiac.Fixtures.UI, :component

            component :bad_route do
              route "x"
              template ~PYRO"<p>x</p>"
            end
          end
        end

      assert e.message =~ ~s(the route "x" does not start with `/`.)
    end

    test "an app component may not have helpers, messages, roving focus or modal" do
      e =
        assert_raise Spark.Error.DslError, fn ->
          defmodule WithHelper do
            use PyroManiac.Fixtures.UI, :component

            component :with_helper do
              helper :twice do
                arg :n, :integer
                returns :integer
                examples [{[1], 2}]

                body do
                  n * 2
                end
              end

              template ~PYRO"<p>{twice(1)}</p>"
            end
          end
        end

      assert e.message =~ "An app component may not have helpers (`helper`)."
      assert e.message =~ "make it a component of a library (`Pyro.Library`)"

      e =
        assert_raise Spark.Error.DslError, fn ->
          defmodule WithMessages do
            use PyroManiac.Fixtures.UI, :component

            component :with_messages do
              messages do
                message :hi, "Hi"
              end

              template ~PYRO"<p>{msg(:hi)}</p>"
            end
          end
        end

      assert e.message =~ "An app component may not have `messages`."

      e =
        assert_raise Spark.Error.DslError, fn ->
          defmodule WithRoving do
            use PyroManiac.Fixtures.UI, :component

            component :with_roving do
              roving :tools do
                items :tool
              end

              template ~PYRO|<div><button :part="tool">x</button></div>|
            end
          end
        end

      assert e.message =~ "An app component may not have roving focus (`roving`)."

      e =
        assert_raise Spark.Error.DslError, fn ->
          defmodule WithModal do
            use PyroManiac.Fixtures.UI, :component

            component :with_modal do
              modal on: :root
              prop :open, :boolean, default: false
              template ~PYRO"<dialog>x</dialog>"
            end
          end
        end

      assert e.message =~ "An app component may not be a modal dialog (`modal`)."
    end
  end
end
