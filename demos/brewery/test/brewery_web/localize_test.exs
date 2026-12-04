defmodule BreweryWeb.LocalizeTest do
  @moduledoc """
  ash_localize in Brewery (plans/pyro.md, 3.1): a batch's volume is a unit
  (liters) and its ABV a percentage; the RPC sends a unit as its number,
  runs with the page's locale in the Ash context, and gives the errors in
  that locale.
  """
  use BreweryWeb.ConnCase, async: true

  alias Brewery.Factory
  alias Brewery.Production.Batch
  alias PyroManiac.Template.Ash.Actions

  setup do
    admin = Factory.user(:admin)
    %{admin: admin, batch: Factory.batch(admin, %{volume: 1200})}
  end

  # A request of the Solid client: the actor, and the locale header through the plug.
  defp rpc_conn(admin, locale) do
    Phoenix.ConnTest.build_conn()
    |> Plug.Conn.put_req_header("x-pyro-locale", locale)
    |> Ash.PlugHelpers.set_actor(admin)
    |> PyroManiac.Solid.Locale.call([])
  end

  test "the types of the batch have their meaning" do
    volume = Ash.Resource.Info.attribute(Batch, :volume)
    abv = Ash.Resource.Info.calculation(Batch, :actual_abv)

    assert PyroManiac.Localize.meaning(volume.type, volume.constraints) == {:unit, "liter"}
    assert PyroManiac.Localize.meaning(abv.type, abv.constraints) == :percent
    assert PyroManiac.Types.type(volume.type, volume.constraints) == :decimal
    assert PyroManiac.Template.Ash.Schema.kind(volume) == :number

    spec =
      Enum.find(
        Actions.fields(Batch, Ash.Resource.Info.action(Batch, :update)),
        &(&1["name"] == "volume")
      )

    assert %{"kind" => "decimal", "unit" => "liter"} = spec
  end

  test "the locale goes into the Ash context", %{admin: admin} do
    conn = rpc_conn(admin, "de")
    assert Ash.PlugHelpers.get_context(conn) == %{locale: "de"}
    assert PyroManiac.Solid.Locale.locale(rpc_conn(admin, "<script>")) == nil
  end

  test "a unit goes to the client as its number, a percentage as a decimal",
       %{admin: admin, batch: batch} do
    Ash.update!(batch, %{actual_og: Decimal.new("1.050"), actual_fg: Decimal.new("1.010")},
      actor: admin
    )

    result =
      PyroManiac.Solid.Rpc.run_action(:brewery, rpc_conn(admin, "de"), %{
        "action" => "list_batches",
        "fields" => ["id", "volume", "actualAbv"],
        "filter" => %{"id" => %{"eq" => batch.id}}
      })

    assert %{"success" => true, "data" => data} = result
    [row] = if is_map(data), do: data["results"], else: data
    assert Decimal.equal?(Decimal.new(row["volume"]), 1200)
    assert Decimal.equal?(Decimal.new(row["actualAbv"]), Decimal.new("0.0525"))
    # The client gets JSON.
    assert Jason.encode!(result)
  end

  test "a filter on a unit takes its number as the client has it: a decimal string",
       %{admin: admin, batch: batch} do
    Factory.batch(admin, %{volume: 500})

    ids = fn filter ->
      result =
        PyroManiac.Solid.Rpc.run_action(:brewery, rpc_conn(admin, "en"), %{
          "action" => "list_batches",
          "fields" => ["id"],
          "filter" => filter
        })

      assert %{"success" => true, "data" => data} = result
      rows = if is_map(data), do: data["results"], else: data
      Enum.map(rows, & &1["id"])
    end

    assert ids.(%{"volume" => %{"greaterThan" => "1000"}}) == [batch.id]
    assert ids.(%{"volume" => %{"greaterThan" => 1000}}) == [batch.id]
    assert ids.(%{"and" => [%{"volume" => %{"in" => ["1200", "7"]}}]}) == [batch.id]
  end

  test "the errors of an action are in the page's locale", %{admin: admin, batch: batch} do
    params = %{
      "action" => "update_batch",
      "identity" => batch.id,
      "input" => %{"batchNumber" => "B-123456789012"},
      "fields" => ["id"]
    }

    assert %{"success" => false, "errors" => [error | _]} =
             PyroManiac.Solid.Rpc.run_action(:brewery, rpc_conn(admin, "de"), params)

    assert error["message"] == "darf höchstens 10 Zeichen lang sein"

    assert %{"success" => false, "errors" => [english | _]} =
             PyroManiac.Solid.Rpc.run_action(:brewery, rpc_conn(admin, "en"), params)

    assert english["message"] == "length must be less than or equal to 10"

    # Validation runs the changeset directly: its errors translate too.
    validate = Map.delete(params, "fields")

    assert %{"success" => false, "errors" => [checked | _]} =
             PyroManiac.Solid.Rpc.validate_action(:brewery, rpc_conn(admin, "de"), validate)

    assert checked["message"] == "darf höchstens 10 Zeichen lang sein"
    assert checked["fields"] == ["batchNumber"]

    assert %{"success" => true} =
             PyroManiac.Solid.Rpc.validate_action(
               :brewery,
               rpc_conn(admin, "de"),
               %{validate | "input" => %{"batchNumber" => "B-1"}}
             )
  end
end
