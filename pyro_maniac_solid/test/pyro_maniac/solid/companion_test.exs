defmodule PyroManiac.Solid.CompanionTest do
  use ExUnit.Case, async: true

  alias Ash.Error.Changes.Required
  alias PyroManiac.Solid.Companion
  alias PyroManiac.Solid.Test.{Batch, Keg, Recipe, Staff}

  @app :pyro_maniac_solid
  @scope %{actor: nil, tenant: nil, context: %{}}
  @batch "PyroManiac.Solid.Test.Batch"

  setup do
    recipe = Ash.create!(Recipe, %{name: "Hazy Daze", style: :ipa}, authorize?: false)
    stout = Ash.create!(Recipe, %{name: "Night Shift", style: :stout}, authorize?: false)
    ana = Ash.Seed.seed!(Staff, %{name: "Ana Brewer"})

    batch =
      Ash.create!(
        Batch,
        %{batch_number: "B-1", status: :complete, recipe_id: recipe.id, brewer_id: ana.id},
        authorize?: false
      )

    %{recipe: recipe, stout: stout, batch: batch, ana: ana}
  end

  describe "the resource" do
    test "only a resource of the application with PyroManiac.Resource" do
      assert {:ok, Batch} = Companion.resource(@app, %{"resource" => @batch})

      assert {:error, 404, _} =
               Companion.resource(@app, %{"resource" => "PyroManiac.Solid.Test.BatchesPage"})

      assert {:error, 404, _} = Companion.resource(@app, %{"resource" => "Elixir.Nope"})
      assert {:error, 400, _} = Companion.resource(@app, %{})
    end

    test "only an exposed action" do
      assert {:ok, %{name: :update}} = Companion.exposed_action(Batch, "update")
      assert {:error, 404, _} = Companion.exposed_action(Recipe, "nope")
    end
  end

  describe "can/3" do
    test "the actions of a resource, without a record and on a record", %{batch: batch} do
      missing = Ash.UUID.generate()

      checks = [
        %{"action" => "create"},
        %{"action" => "update", "id" => batch.id},
        %{"action" => "destroy", "id" => missing},
        %{"action" => "nope"}
      ]

      assert {:ok, can} = Companion.can(@app, %{"resource" => @batch, "checks" => checks}, @scope)

      assert can["create"] == true
      assert can["update:#{batch.id}"] == true
      assert can["destroy:#{missing}"] == false
      assert can["nope"] == false
    end

    test "only the transitions of the state of the record (a state machine)" do
      keg = Ash.create!(Keg, %{code: "K-1"})

      checks = [%{"action" => "fill", "id" => keg.id}, %{"action" => "drain", "id" => keg.id}]

      assert {:ok, can} =
               Companion.can(
                 @app,
                 %{"resource" => "PyroManiac.Solid.Test.Keg", "checks" => checks},
                 @scope
               )

      assert can["fill:#{keg.id}"] == true
      assert can["drain:#{keg.id}"] == false
    end

    test "checks must be a list" do
      assert {:error, 400, _} =
               Companion.can(@app, %{"resource" => @batch, "checks" => "x"}, @scope)
    end
  end

  describe "chips/3" do
    test "the chips of the filter of an exposed read", %{recipe: recipe} do
      filter = %{"status" => %{"eq" => "complete"}, "recipe_id" => %{"eq" => recipe.id}}

      assert {:ok, %{"chips" => chips}} =
               Companion.chips(
                 @app,
                 %{"resource" => @batch, "action" => "read", "filter" => filter},
                 @scope
               )

      assert %{"label" => "Status", "operator" => "eq", "value" => "complete"} =
               Enum.find(chips, &(&1["path"] == ["status"]))

      assert %{"valueLabel" => "Hazy Daze"} = Enum.find(chips, &(&1["path"] == ["recipe_id"]))
      refute Enum.any?(chips, &Map.has_key?(&1, "linkTo"))
    end

    test "drops what the surface does not expose" do
      params = %{
        "resource" => "PyroManiac.Solid.Test.Recipe",
        "action" => "read",
        "filter" => %{"secret" => %{"eq" => "x"}}
      }

      assert {:ok, %{"chips" => []}} = Companion.chips(@app, params, @scope)
    end

    test "only a read" do
      assert {:error, 400, "not a read action"} =
               Companion.chips(@app, %{"resource" => @batch, "action" => "update"}, @scope)
    end
  end

  describe "error_message/1" do
    import ExUnit.CaptureLog

    test "an invalid input: the message, without the bread crumbs of Ash" do
      error = Required.exception(field: :priority, type: :attribute)

      error =
        Ash.Error.set_path(error, [])
        |> Ash.Error.to_error_class(bread_crumbs: ["Error returned from: X.create"])

      message = Companion.error_message(error)
      assert message =~ "priority is required"
      refute message =~ "Bread Crumbs"
    end

    test "an unknown error is logged, and the client gets no detail" do
      log =
        capture_log(fn ->
          assert Companion.error_message(
                   RuntimeError.exception("ERROR 42883 uuid = text at lib/x.ex:12")
                 ) ==
                   "The action failed."
        end)

      assert log =~ "42883"
    end
  end

  test "nav/3 gives the visible items and commands" do
    assert {:ok, %{"items" => items, "commands" => commands}} =
             Companion.nav(@app, %{"navigation" => "PyroManiac.Solid.Test.Navigation"}, @scope)

    assert items == ["home", "batches", "recipes", "docs"]
    assert commands == ["new_batch"]
  end

  # A `module` item or command is a route of the server: the client opens it
  # with a full navigation, not with the app's router.
  test "nav/3 marks the module items and commands as routes of the server" do
    assert {:ok, %{"tree" => tree, "palette" => palette}} =
             Companion.nav(
               @app,
               %{"navigation" => "PyroManiac.Solid.Test.GuardedNavigation"},
               %{@scope | actor: %{admin?: true}}
             )

    assert Enum.map(tree, &{&1["name"], &1["server"]}) == [{"widgets", false}, {"live", true}]
    assert [%{"name" => "live_dashboard", "server" => true}] = palette["commands"]
  end

  # The route of a page checks what the navigation checks: the page's
  # `authorize_with`, and the `authorizer` of an item that opens it.
  test "page/3 says whether the actor may open the page of a route" do
    admin = %{@scope | actor: %{admin?: true}}

    assert {:ok, %{"allowed" => false}} = Companion.page(@app, %{"route" => "/widgets"}, @scope)
    assert {:ok, %{"allowed" => true}} = Companion.page(@app, %{"route" => "/widgets"}, admin)
    assert {:ok, %{"allowed" => true}} = Companion.page(@app, %{"route" => "/recipes"}, @scope)
    assert {:ok, %{"allowed" => true}} = Companion.page(@app, %{"route" => "/nowhere"}, @scope)
    assert {:error, 400, _} = Companion.page(@app, %{}, @scope)
  end

  test "nav/3 gives an item's count badge: its resource, label, decoration, and whether a zero shows" do
    assert {:ok, %{"tree" => tree}} =
             Companion.nav(@app, %{"navigation" => "PyroManiac.Solid.Test.Navigation"}, @scope)

    entries = Enum.flat_map(tree, &[&1 | Map.get(&1, "items") || []])
    batches = Enum.find(entries, &(&1["name"] == "batches"))

    assert batches["count"] == %{
             "resource" => "PyroManiac.Solid.Test.Batch",
             "label" => "complete",
             "decoration" => "warning",
             "showZero" => false
           }
  end

  test "nav_counts/3 counts the records of the count badges", ctx do
    nav = %{"navigation" => "PyroManiac.Solid.Test.Navigation"}

    assert {:ok, %{"counts" => %{"batches" => 1}}} = Companion.nav_counts(@app, nav, @scope)

    Ash.create!(Batch, %{batch_number: "B-2", status: :planned, recipe_id: ctx.recipe.id},
      authorize?: false
    )

    assert {:ok, %{"counts" => %{"batches" => 1}}} = Companion.nav_counts(@app, nav, @scope)

    assert {:error, 404, _} =
             Companion.nav_counts(@app, %{"navigation" => "Elixir.Nope"}, @scope)
  end

  test "lanes/3 gives the static lanes of a board" do
    assert {:ok, %{"lanes" => lanes}} = Companion.lanes(@app, %{"resource" => @batch}, @scope)

    assert Enum.map(lanes, & &1["value"]) == ["planned", "brewing", "complete"]

    assert {:error, 400, "not a board"} =
             Companion.lanes(@app, %{"resource" => "PyroManiac.Solid.Test.Recipe"}, @scope)
  end

  test "options/3 searches the records of a filter on a foreign key", %{ana: ana} do
    params = %{"resource" => @batch, "field" => "brewer_id", "text" => "ana"}

    assert {:ok, [%{"label" => "Ana Brewer", "value" => value}]} =
             Companion.options(@app, params, @scope)

    assert value == ana.id

    assert {:ok, [%{"label" => "Ana Brewer"}]} =
             Companion.options(@app, Map.put(params, "values", [ana.id]), @scope)
  end

  test "presets/3 needs a storage of filter presets" do
    assert {:error, 400, "not a storage of filter presets"} =
             Companion.presets(@app, %{"resource" => @batch, "ids" => []}, @scope)
  end

  describe "preview/3" do
    def preview(text, _scope), do: "<p>" <> text <> "</p>"

    test "calls the preview function with the text" do
      assert {:ok, %{"html" => "<p>hi</p>"}} =
               Companion.preview({__MODULE__, :preview}, %{"text" => "hi"}, @scope)

      assert {:ok, %{"html" => nil}} = Companion.preview(nil, %{"text" => "hi"}, @scope)
      assert {:error, 400, _} = Companion.preview(nil, %{}, @scope)
    end
  end
end

defmodule PyroManiac.Solid.CompanionBulkTest do
  # A bulk action runs over the RPC of AshTypescript (`PyroManiac.Bulk.Rpc`);
  # the companion has no bulk endpoint.
  use ExUnit.Case, async: true

  import Plug.Test

  alias PyroManiac.Solid.Test.{Batch, Recipe}

  @app :pyro_maniac_solid

  setup do
    recipe = Ash.create!(Recipe, %{name: "Hazy Daze", style: :ipa}, authorize?: false)

    batches =
      for number <- ["B-1", "B-2", "B-3"] do
        Ash.create!(Batch, %{batch_number: number, recipe_id: recipe.id}, authorize?: false)
      end

    %{batches: batches}
  end

  # A call of a generated function, in the names of the client.
  defp rpc(action, arguments) do
    fields =
      if String.ends_with?(action, "_confirm"),
        do: ["total", %{"messages" => ["message", "count"]}],
        else: ["total", "ok", "rolledBack", %{"errors" => ["id", "message"]}]

    AshTypescript.Rpc.run_action(@app, conn(:post, "/rpc/run"), %{
      "action" => action,
      "input" => arguments,
      "fields" => fields
    })
  end

  test "the run changes the selected records in one call", %{batches: [one, two, three]} do
    assert %{
             "success" => true,
             "data" => %{"total" => 2, "ok" => 2, "errors" => [], "rolledBack" => false}
           } =
             rpc("bulk_update_batches", %{
               "selection" => %{"ids" => [one.id, two.id]},
               "input" => %{"status" => "brewing"}
             })

    assert Ash.get!(Batch, one.id, authorize?: false).status == :brewing
    assert Ash.get!(Batch, three.id, authorize?: false).status == :planned
  end

  test "the run changes every record that the filter matches" do
    selection = %{"filter" => %{"batch_number" => %{"in" => ["B-1", "B-3"]}}}

    assert %{"success" => true, "data" => %{"total" => 2, "ok" => 2}} =
             rpc("bulk_update_batches", %{
               "selection" => selection,
               "input" => %{"status" => "complete"}
             })

    assert Batch
           |> Ash.read!(authorize?: false)
           |> Enum.map(&{&1.batch_number, &1.status})
           |> Enum.sort() ==
             [{"B-1", :complete}, {"B-2", :planned}, {"B-3", :complete}]
  end

  test "the confirm call without a confirm gives no message", %{batches: batches} do
    assert %{"success" => true, "data" => %{"total" => 3, "messages" => []}} =
             rpc("bulk_update_batches_confirm", %{
               "selection" => %{"ids" => Enum.map(batches, & &1.id)}
             })
  end

  test "a read action that is not exposed fails" do
    assert %{"success" => false} =
             rpc("bulk_update_batches", %{
               "readAction" => "nope",
               "selection" => %{"ids" => []}
             })
  end

  test "the companion has no bulk endpoint" do
    refute function_exported?(PyroManiac.Solid.Companion, :bulk, 3)
    refute function_exported?(PyroManiac.Solid.Companion, :bulk_confirm, 3)
  end
end
