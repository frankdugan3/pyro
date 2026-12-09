defmodule PyroManiac.KanBan.RerankOnLaneChangeTest do
  # An update that changes the lane of cards puts them at the end of the new
  # lane (`PyroManiac.KanBan.RerankOnLaneChange`): one card, and the cards of
  # a bulk update, each with its own rank, against the unique index of the
  # lane and the rank; and the cards of a bulk create
  # (`PyroManiac.KanBan.AssignRank`). The table is created in the sandbox
  # transaction.
  use ExUnit.Case, async: false

  alias Brewery.Repo

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      allow_unregistered? true
    end
  end

  defmodule Card do
    @moduledoc false
    use Ash.Resource,
      domain: PyroManiac.KanBan.RerankOnLaneChangeTest.Domain,
      data_layer: AshPostgres.DataLayer,
      extensions: [PyroManiac.KanBan]

    postgres do
      table "pyro_rerank_cards"
      repo(Brewery.Repo)
      migrate?(false)
    end

    attributes do
      uuid_primary_key :id
      attribute :title, :string, public?: true

      attribute :status, :atom,
        constraints: [one_of: [:todo, :doing, :done]],
        allow_nil?: false,
        public?: true
    end

    actions do
      defaults [:read, create: [:title, :status]]

      update :update do
        primary? true
        accept [:status]
        require_atomic? false
      end

      update :set_status do
        accept [:status]
      end

      update :finish do
        accept []
        change set_attribute(:status, :done)
      end
    end

    kan_ban do
      lane :status
      priority :rank
      move_action :move_card
      read_action :kanban_read
    end
  end

  setup do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)

    Repo.query!("""
    CREATE TEMP TABLE pyro_rerank_cards (
      id uuid PRIMARY KEY,
      title text,
      status text NOT NULL,
      rank text COLLATE "C",
      CONSTRAINT pyro_rerank_cards_kanban_rank_index UNIQUE (status, rank)
    )
    """)

    :ok
  end

  defp card!(title, status) do
    Card
    |> Ash.Changeset.for_create(:create, %{title: title, status: status})
    |> Ash.create!()
  end

  defp lane(status) do
    Card
    |> Ash.Query.filter_input(%{status: %{eq: status}})
    |> Ash.Query.sort(rank: :asc)
    |> Ash.read!()
    |> Enum.map(& &1.title)
  end

  test "an update to another lane puts the card last" do
    card!("done 1", :done)
    card = card!("todo", :todo)

    card |> Ash.Changeset.for_update(:update, %{status: :done}) |> Ash.update!()

    assert lane(:done) == ["done 1", "todo"]
  end

  test "an update that requires atomic puts the card last, by its input or by a change" do
    card!("done 1", :done)
    first = card!("todo 1", :todo)
    second = card!("todo 2", :todo)

    Ash.update!(first, %{status: :done}, action: :set_status)
    second |> Ash.Changeset.for_update(:finish, %{}) |> Ash.update!()

    assert lane(:done) == ["done 1", "todo 1", "todo 2"]
  end

  test "a bulk update of an action that requires atomic streams, each card last" do
    card!("done 1", :done)
    for n <- 1..3, do: card!("todo #{n}", :todo)

    assert %Ash.BulkResult{status: :success, error_count: 0} =
             Card
             |> Ash.Query.filter_input(%{status: %{eq: :todo}})
             |> Ash.Query.sort(rank: :asc)
             |> Ash.bulk_update(:set_status, %{status: :done},
               strategy: [:atomic, :stream],
               return_errors?: true
             )

    assert lane(:done) == ["done 1", "todo 1", "todo 2", "todo 3"]
  end

  test "a bulk update gives each card of a lane its own rank after the last, across batches" do
    card!("done 1", :done)
    card!("done 2", :done)
    for n <- 1..5, do: card!("todo #{n}", :todo)

    assert %Ash.BulkResult{status: :success, error_count: 0} =
             Card
             |> Ash.Query.filter_input(%{status: %{eq: :todo}})
             |> Ash.Query.sort(rank: :asc)
             |> Ash.bulk_update(:update, %{status: :done},
               strategy: [:stream],
               batch_size: 2,
               return_errors?: true
             )

    assert lane(:todo) == []
    assert lane(:done) == ["done 1", "done 2" | for(n <- 1..5, do: "todo #{n}")]
  end

  test "a bulk create" do
    card!("done 1", :done)

    assert %Ash.BulkResult{status: :success} =
             Ash.bulk_create(
               [%{title: "new 1", status: :done}, %{title: "new 2", status: :done}],
               Card,
               :create,
               return_errors?: true
             )

    assert lane(:done) == ["done 1", "new 1", "new 2"]
  end

  test "a bulk update into an empty lane" do
    for n <- 1..3, do: card!("todo #{n}", :todo)

    assert %Ash.BulkResult{status: :success} =
             Ash.bulk_update(Card, :update, %{status: :doing},
               strategy: [:stream],
               return_errors?: true
             )

    assert Enum.sort(lane(:doing)) == ["todo 1", "todo 2", "todo 3"]
  end
end
