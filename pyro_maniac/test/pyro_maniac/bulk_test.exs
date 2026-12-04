defmodule PyroManiac.BulkTest do
  @moduledoc false
  # A bulk action runs in one call (`PyroManiac.Bulk`): on ids or on the
  # filter of the list, with the counts and the errors of the records; its
  # `confirm` expression is evaluated on every selected record.
  use ExUnit.Case, async: false

  require Ash.Expr

  alias PyroManiac.Bulk

  doctest PyroManiac.Bulk
  doctest PyroManiac.Bulk.Rpc
  doctest PyroManiac.Resource.Info, only: [bulk_rpc_actions: 1]

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      allow_unregistered? true
    end
  end

  defmodule Keg do
    @moduledoc false
    use Ash.Resource,
      domain: PyroManiac.BulkTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [PyroManiac.Resource]

    pyro_maniac do
      default_label :name
      expose :read
      expose [:update, :retire, :destroy], bulk?: true
    end

    ets do
      private? true
    end

    attributes do
      uuid_primary_key :id
      attribute :name, :string, public?: true, allow_nil?: false
      attribute :status, :atom, public?: true, constraints: [one_of: [:full, :empty, :retired]]
      attribute :note, :string, public?: true
    end

    actions do
      defaults [:read, :destroy, create: [:name, :status], update: [:note]]

      update :retire do
        require_atomic? false
        accept []
        validate attribute_does_not_equal(:name, "locked")
        change set_attribute(:status, :retired)
      end
    end
  end

  defp create!(name, status) do
    Keg
    |> Ash.Changeset.for_create(:create, %{name: name, status: status})
    |> Ash.create!()
  end

  defp retire_confirm, do: Ash.Expr.expr(if status == :full, do: "Retire a full keg?", else: nil)

  setup do
    Keg |> Ash.read!() |> Enum.each(&Ash.destroy!/1)
    :ok
  end

  test "the confirm expression is evaluated on every selected record" do
    kegs = [create!("a", :full), create!("b", :full), create!("c", :empty)]
    ids = Enum.map(kegs, & &1.id)

    assert {:ok, %{total: 3, messages: [%{message: "Retire a full keg?", count: 2}]}} =
             Bulk.confirm(Keg, :retire, %{ids: ids}, confirm: retire_confirm())

    assert {:ok, %{total: 1, messages: []}} =
             Bulk.confirm(Keg, :retire, %{ids: [List.last(ids)]}, confirm: retire_confirm())

    assert {:ok, %{total: 3, messages: [%{message: "Delete the kegs?", count: 3}]}} =
             Bulk.confirm(Keg, :destroy, %{ids: ids}, confirm: "Delete the kegs?")
  end

  test "a run on ids gives the counts and the errors of the records" do
    [a, locked, c] = [create!("a", :full), create!("locked", :full), create!("c", :empty)]

    assert {:ok, %{total: 3, ok: 2, errors: [%{id: id, error: _}]}} =
             Bulk.run(Keg, :retire, %{ids: [a.id, locked.id, c.id]})

    assert id == locked.id
    assert Ash.get!(Keg, a.id).status == :retired
    assert Ash.get!(Keg, locked.id).status == :full
  end

  test "a run on the filter of the list changes every matching record" do
    create!("a", :full)
    create!("b", :full)
    create!("c", :empty)

    params = %{"f" => ~s({"status":{"eq":"full"}})}

    assert {:ok, %{total: 2, messages: [%{count: 2}]}} =
             Bulk.confirm(Keg, :retire, %{params: params}, confirm: retire_confirm())

    assert {:ok, %{total: 2, ok: 2, errors: []}} =
             Bulk.run(Keg, :retire, %{params: params})

    assert Keg |> Ash.read!() |> Enum.map(& &1.status) |> Enum.sort() ==
             [:empty, :retired, :retired]
  end

  test "the inputs are the public inputs of the action, and a destroy runs too" do
    kegs = [create!("a", :full), create!("b", :empty)]
    ids = Enum.map(kegs, & &1.id)

    assert {:ok, %{ok: 2}} =
             Bulk.run(Keg, :update, %{ids: ids},
               inputs: %{"note" => "Cleaned", "name" => "renamed"}
             )

    assert Keg |> Ash.read!() |> Enum.map(&{&1.name, &1.note}) |> Enum.sort() ==
             [{"a", "Cleaned"}, {"b", "Cleaned"}]

    assert {:ok, %{total: 2, ok: 2, errors: []}} =
             Bulk.run(Keg, :destroy, %{ids: ids})

    assert Ash.read!(Keg) == []
  end

  test "a selection is ids or params" do
    assert {:error, _} = Bulk.run(Keg, :retire, %{})
  end

  describe "Ash's bulk options" do
    test "the defaults run each record alone" do
      opts = Bulk.bulk_opts(actor: :someone)

      assert opts[:actor] == :someone
      assert opts[:strategy] == [:stream]
      assert opts[:transaction] == :batch
      refute opts[:stop_on_error?]
      refute opts[:rollback_on_error?]
      refute Keyword.has_key?(opts, :batch_size)
      refute Bulk.rolls_back_all?(Keg)
    end

    test "a run without a rollback reports no rollback" do
      [a, locked] = [create!("a", :full), create!("locked", :full)]

      assert {:ok, %{ok: 1, rolled_back?: false}} =
               Bulk.run(Keg, :retire, %{ids: [a.id, locked.id]})
    end

    # The suppliers of Brewery (Postgres, with transactions), with an update
    # that fails on a locked code.
    defmodule LockableSupplier do
      @moduledoc false
      use Ash.Resource,
        domain: PyroManiac.BulkTest.Domain,
        data_layer: AshPostgres.DataLayer,
        extensions: [PyroManiac.Resource]

      postgres do
        table "brewery_suppliers"
        repo(Brewery.Repo)
        migrate?(false)
      end

      pyro_maniac do
        default_label :name
        expose :read
        expose [:touch, :stamp], bulk?: true
      end

      attributes do
        uuid_primary_key :id
        attribute :name, :string, public?: true, allow_nil?: false
        attribute :code, :string, public?: true, allow_nil?: false
        attribute :notes, :string, public?: true
      end

      actions do
        defaults [:read]

        update :touch do
          require_atomic? false
          accept [:notes]
          validate attribute_does_not_equal(:code, "LOCKED")
        end

        # A function change has no `atomic/3`.
        update :stamp do
          require_atomic? false
          accept []
          change fn changeset, _context -> changeset end
        end
      end
    end

    @touch_opts [
      strategy: [:stream],
      transaction: :all,
      rollback_on_error?: true,
      stop_on_error?: false,
      batch_size: 50
    ]

    test "the options of the bulk action go to Ash" do
      opts = Bulk.bulk_opts(@touch_opts)

      assert opts[:strategy] == [:stream]
      assert opts[:transaction] == :all
      assert opts[:rollback_on_error?]
      refute opts[:stop_on_error?]
      assert opts[:batch_size] == 50
      assert Bulk.rolls_back_all?(LockableSupplier, @touch_opts)
    end

    test "a rolled-back run changed nothing" do
      pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Brewery.Repo, shared: true)
      on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)

      suppliers =
        for code <- ["A", "LOCKED", "C"] do
          Brewery.Supplier
          |> Ash.Changeset.for_create(:create, %{name: "Supplier #{code}", code: code})
          |> Ash.create!(authorize?: false)
        end

      ids = Enum.map(suppliers, & &1.id)

      assert {:ok, %{total: 3, ok: 0, rolled_back?: true, errors: [_ | _]}} =
               Bulk.run(
                 LockableSupplier,
                 :touch,
                 %{ids: ids},
                 @touch_opts ++ [inputs: %{"notes" => "Touched"}]
               )

      assert LockableSupplier |> Ash.read!() |> Enum.map(& &1.notes) == [nil, nil, nil]
    end
  end

  # A verifier: its error is a compile warning.
  test "`bulk?` is only for update and destroy actions" do
    output =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        defmodule BulkRead do
          use Ash.Resource,
            domain: PyroManiac.BulkTest.Domain,
            data_layer: Ash.DataLayer.Ets,
            extensions: [PyroManiac.Resource]

          pyro_maniac do
            default_label :name
            expose :read, bulk?: true
          end

          attributes do
            uuid_primary_key :id
            attribute :name, :string, public?: true
          end

          actions do
            defaults [:read]
          end
        end
      end)

    assert output =~
             "action :read is a :read action, but `bulk?` is only for update and destroy actions"
  end

  describe "over RPC (PyroManiac.Bulk.Rpc)" do
    defmodule TypedKeg do
      @moduledoc false
      use Ash.Resource,
        domain: PyroManiac.BulkTest.Domain,
        data_layer: Ash.DataLayer.Ets,
        authorizers: [Ash.Policy.Authorizer],
        extensions: [PyroManiac.Resource, AshTypescript.Resource]

      typescript do
        type_name("BulkTestTypedKeg")
        field_names(rate_2: "rate2")
      end

      pyro_maniac do
        default_label :name
        expose :read
        expose [:update, :retire], bulk?: true
      end

      ets do
        private? true
      end

      policies do
        policy action_type([:read, :create, :update]) do
          authorize_if actor_present()
        end
      end

      attributes do
        uuid_primary_key :id
        attribute :name, :string, public?: true, allow_nil?: false
        attribute :status, :atom, public?: true, constraints: [one_of: [:full, :empty, :retired]]
        attribute :note, :string, public?: true
        attribute :rate_2, :integer, public?: true
        attribute :full?, :boolean, public?: true
      end

      actions do
        defaults [:read, create: [:name, :status], update: [:note, :status, :rate_2, :full?]]

        update :retire do
          require_atomic? false
          accept []
          validate attribute_does_not_equal(:name, "locked")
          change set_attribute(:status, :retired)
        end
      end
    end

    @actor %{id: "brewer"}

    defp typed!(name, status) do
      TypedKeg
      |> Ash.Changeset.for_create(:create, %{name: name, status: status}, actor: @actor)
      |> Ash.create!()
    end

    defp rpc(action, arguments, actor \\ @actor) do
      TypedKeg
      |> Ash.ActionInput.for_action(action, arguments, actor: actor)
      |> Ash.run_action()
    end

    setup do
      TypedKeg |> Ash.read!(actor: @actor) |> Enum.each(&Ash.destroy!(&1, authorize?: false))
      :ok
    end

    test "each action exposed with `bulk? true` has a run and a confirm action" do
      for name <- [:update, :retire] do
        {run, confirm} = PyroManiac.Resource.Info.bulk_rpc_actions(name)
        assert %{type: :action, returns: Ash.Type.Map} = Ash.Resource.Info.action(TypedKeg, run)
        assert %{type: :action} = Ash.Resource.Info.action(TypedKeg, confirm)
      end

      refute Ash.Resource.Info.action(TypedKeg, :pyro_maniac_bulk_read)
      # The input is typed by the inputs of the action; an action without inputs has none.
      update = Ash.Resource.Info.action(TypedKeg, :pyro_maniac_bulk_update)
      input = Enum.find(update.arguments, &(&1.name == :input))
      assert Keyword.keys(input.constraints[:fields]) == [:note, :status, :rate_2, :full?]
      retire = Ash.Resource.Info.action(TypedKeg, :pyro_maniac_bulk_retire)
      refute Enum.find(retire.arguments, &(&1.name == :input))
    end

    # Regression: the `input` map had the names of the resource fields, but
    # not their client names (`typescript field_names`), so AshTypescript
    # refused a field such as `rate_2` or `full?` in the RPC of the action.
    test "the input has the client names of the fields of the resource" do
      update = Ash.Resource.Info.action(TypedKeg, :pyro_maniac_bulk_update)
      %{type: type, constraints: constraints} = Enum.find(update.arguments, &(&1.name == :input))

      assert Ash.Type.NewType.new_type?(type)
      names = Map.new(type.typescript_field_names())
      assert names == %{rate_2: "rate2", full?: "isFull"}

      for {field, _config} <- constraints[:fields] do
        refute AshTypescript.NameValidation.invalid_name?(Map.get(names, field, field))
      end
    end

    test "the run gives the counts and the errors of the records" do
      [a, locked, c] = [typed!("a", :full), typed!("locked", :full), typed!("c", :empty)]

      assert {:ok, %{total: 3, ok: 2, rolled_back: false, errors: [%{id: id, message: message}]}} =
               rpc(:pyro_maniac_bulk_retire, %{selection: %{ids: [a.id, locked.id, c.id]}})

      assert id == locked.id
      assert message =~ "must not equal"
      assert Ash.get!(TypedKeg, a.id, actor: @actor).status == :retired
    end

    test "the confirm call counts the matching records" do
      typed!("a", :full)
      typed!("b", :full)
      typed!("c", :empty)

      assert {:ok, %{total: 3, messages: []}} =
               rpc(:pyro_maniac_bulk_retire_confirm, %{selection: %{}})

      assert {:ok, %{total: 1, messages: []}} =
               rpc(:pyro_maniac_bulk_retire_confirm, %{
                 selection: %{filter: %{"status" => %{"eq" => "empty"}}}
               })
    end

    test "the input goes to the action" do
      kegs = [typed!("a", :full), typed!("b", :empty)]

      assert {:ok, %{ok: 2}} =
               rpc(:pyro_maniac_bulk_update, %{
                 selection: %{ids: Enum.map(kegs, & &1.id)},
                 input: %{note: "Cleaned"}
               })

      assert TypedKeg
             |> Ash.read!(actor: @actor)
             |> Enum.map(&{&1.note, &1.status})
             |> Enum.sort() ==
               [{"Cleaned", :empty}, {"Cleaned", :full}]
    end

    test "the reads and the changes run with the actor and the policies" do
      keg = typed!("a", :full)

      assert {:ok, %{total: 0, ok: 0}} =
               rpc(:pyro_maniac_bulk_retire, %{selection: %{ids: [keg.id]}}, nil)

      assert Ash.get!(TypedKeg, keg.id, actor: @actor).status == :full
    end

    test "a read action that is not an exposed read is refused" do
      assert {:error, %Ash.Error.Invalid{}} =
               rpc(:pyro_maniac_bulk_retire, %{read_action: "nope", selection: %{ids: []}})

      assert {:error, %Ash.Error.Invalid{}} =
               rpc(:pyro_maniac_bulk_retire, %{read_action: "retire", selection: %{ids: []}})

      assert {:ok, %{total: 0}} =
               rpc(:pyro_maniac_bulk_retire, %{read_action: "read", selection: %{ids: []}})
    end
  end
end
