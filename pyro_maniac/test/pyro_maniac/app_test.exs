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
    assert batches =~ ~s(fields: ["id", "batchNumber", "stage", { recipe: ["id", "name"] }],)
    assert batches =~ ~s(<AppStage batch={b} />)
    assert batches =~ ~s(\\"route\\":\\"/batches/:id\\")

    # The page reads its record by the route's param, and links back to the
    # list (the two pages link to each other).
    batch = files[dir <> "app-batch.tsx"]
    assert batch =~ "filter: () => allOf([{ id: { eq: props.id } }]),"

    # The page's first `:get` titles a layer that shows it: the record's label.
    assert batch =~ ~S|labels: {"$":"batchNumber"},|
    assert batch =~ ~r/titleLayer\(\(\) => getL\d+C\d+\.record\?\.label\);/
    assert batch =~ ~s(\\"route\\":\\"/batches\\")

    assert files[dir <> "routes.tsx"] =~
             ~s|  { path: "/batches", title: "Batches", component: () => <AppBatches /> },|

    assert files[dir <> "routes.tsx"] =~
             ~s|  { path: "/batches/:id", component: (props) => <AppBatch id={props.params.id ?? ""} /> },|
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
  end
end
