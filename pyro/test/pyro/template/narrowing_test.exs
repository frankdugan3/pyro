defmodule Pyro.Template.NarrowingTest do
  # Enums narrowed by `==`, `!=`, `in` and `not in`, and the `:decimal`
  # type: their types, their errors, and their Elixir and TypeScript.
  # `Pyro.Exemplars.WithNarrowing` renders them in both targets.
  use ExUnit.Case, async: true

  alias Pyro.Template.{Expr, Lower, Types}

  @tone {:enum, [:neutral, :info, :danger]}

  @props [
    tone: @tone,
    mark: {:optional, @tone},
    batch: {:map, [stage_tone: @tone, note: {:optional, :string}]},
    amount: :decimal,
    limit: {:optional, :decimal},
    ratio: :float,
    count: :integer
  ]

  defp typed(source, props \\ @props) do
    e = %Expr{quoted: Code.string_to_quoted!(source), source: source, line: 1, column: 1}

    case Types.expr(e, Types.standalone_env(props: props)) do
      {:ok, typed} -> typed
      {:error, message, _meta} -> {:error, message}
    end
  end

  defp type(source), do: source |> typed() |> Types.type_of()

  describe "enum narrowing" do
    test "`==` narrows both branches of an `if`" do
      assert {:if, {:optional, {:enum, [:info, :danger]}}, _, {:lit, nil, nil}, no} =
               typed("if batch.stage_tone == :neutral, do: nil, else: batch.stage_tone")

      assert Types.type_of(no) == {:enum, [:info, :danger]}

      assert type("if tone == :neutral, do: tone, else: :info") == {:enum, [:neutral, :info]}
      assert type("if tone != :neutral, do: tone, else: :info") == {:enum, [:info, :danger]}
      assert type("if :neutral == tone, do: :info, else: tone") == {:enum, [:info, :danger]}
    end

    test "`in` and `not in` narrow, and an `in` sets an optional enum" do
      assert type("if tone in [:info, :danger], do: tone, else: :info") ==
               {:enum, [:info, :danger]}

      assert type("if tone not in [:neutral], do: tone, else: :info") == {:enum, [:info, :danger]}

      # `mark in [...]` proves it set; `mark != :neutral` does not.
      assert type("if mark in [:info], do: mark, else: :info") == {:enum, [:info]}

      assert type("if mark != :neutral, do: mark, else: nil") ==
               {:optional, {:enum, [:info, :danger]}}

      assert type("if mark != nil and mark != :neutral, do: mark, else: :info") ==
               {:enum, [:info, :danger]}
    end

    test "`or` keeps the values of both sides, and `and` of an `else` the rest" do
      assert type("if tone == :info or tone == :danger, do: tone, else: :info") ==
               {:enum, [:info, :danger]}

      assert type("if tone == :info or tone == :danger, do: :info, else: tone") ==
               {:enum, [:info, :neutral]}
    end

    test "a narrowed enum fits a narrower helper argument" do
      env =
        @props
        |> then(&Types.standalone_env(props: &1))
        |> Map.put(:helpers, %{label: {[{:enum, [:info, :danger]}], :string}})

      check = fn source ->
        e = %Expr{quoted: Code.string_to_quoted!(source), source: source, line: 1, column: 1}
        Types.expr(e, env)
      end

      assert {:ok, _} = check.("if tone == :neutral, do: \"\", else: label(tone)")
      assert {:error, message, _} = check.("if tone == :info, do: \"\", else: label(tone)")
      assert message =~ "the helper takes one of :info, :danger"
    end

    test "Elixir reads the value; TypeScript asserts its narrowed type" do
      t = typed("if batch.stage_tone == :neutral, do: nil, else: batch.stage_tone")

      assert Lower.elixir(t) ==
               ~s(if @batch.stage_tone == "neutral", do: nil, else: @batch.stage_tone)

      assert Lower.ts(t) ==
               ~s|p.batch.stageTone === "neutral" ? undefined : (p.batch.stageTone as "info" \| "danger")|

      # LiveView's hook gets plain JavaScript.
      assert Lower.js_source(t) ==
               ~s|p.batch.stageTone === "neutral" ? undefined : p.batch.stageTone|

      t = typed("if mark in [:info, :danger], do: mark, else: :info")
      assert Lower.elixir(t) == ~s(if @mark in ["info", "danger"], do: @mark, else: "info")

      assert Lower.ts(t) ==
               ~s|p.mark === "info" \|\| p.mark === "danger" ? (p.mark as "info" \| "danger") : "info"|

      t = typed("tone not in [:neutral]")
      assert Lower.elixir(t) == ~s(@tone not in ["neutral"])
      assert Lower.elixir_condition(t) == ~s(@tone not in ["neutral"])
      assert Lower.ts(t) == ~s|!(p.tone === "neutral")|
    end

    test "`in` takes a non-empty list of literals of the value's type" do
      assert {:error, message} = typed("tone in []")
      assert message =~ "`in` takes a list of literals"

      assert {:error, message} = typed("tone in [batch.stage_tone]")
      assert message =~ "`in` takes a list of literals of the value's type"

      assert {:error, message} = typed("tone in [1]")
      assert message =~ "`in` takes a list of literals of the value's type"

      assert {:error, message} = typed("batch in [1]")
      assert message =~ "`in` tests an enum, a string or an integer"

      assert Lower.elixir(typed("count in [1, 2]")) == "@count in [1, 2]"
      assert Lower.ts(typed("count in [1, 2]")) == "p.count === 1 || p.count === 2"
    end
  end

  describe "decimals" do
    test "compare by value with a decimal or an integer" do
      assert Lower.elixir(typed("amount == 0")) == "Decimal.equal?(@amount, 0)"
      assert Lower.elixir(typed("amount != 0")) == "not Decimal.equal?(@amount, 0)"
      assert Lower.elixir(typed("amount < 10")) == "Decimal.lt?(@amount, 10)"
      assert Lower.elixir(typed("amount >= 10")) == "not Decimal.lt?(@amount, 10)"

      assert Lower.elixir_condition(typed("limit != nil and amount > limit")) ==
               "@limit && Decimal.gt?(@amount, @limit)"

      assert Lower.ts(typed("amount == 0")) == "Number(p.amount) === 0"

      assert Lower.ts(typed("limit != nil and amount > limit")) ==
               "p.limit !== undefined && Number(p.amount) > Number(p.limit)"

      # A comparison with nil stays one.
      assert Lower.elixir(typed("limit == nil")) == "@limit == nil"
      assert Lower.ts(typed("limit == nil")) == "p.limit === undefined"
    end

    test "format as numbers, amounts and measures" do
      assert Lower.elixir(typed("format(amount, :currency, currency: \"EUR\")")) ==
               ~s|Format.currency(@amount, currency: "EUR")|

      assert Lower.ts(typed("format(amount, :number)")) == "format.number(p.amount)"
    end

    test "their errors" do
      assert {:error, message} = typed("amount > ratio")
      assert message =~ "compares a decimal with a decimal or an integer"

      assert {:error, message} = typed("amount > limit")
      assert message =~ "Test it with `!= nil` first."

      assert {:error, message} = typed("amount + 1")
      assert message =~ "takes numbers that are never nil"

      assert {:error, message} = typed("amount == \"1\"")
      assert message =~ "compares a decimal"

      assert {:error, message} = typed("format(limit, :number)")
      assert message =~ "Test it with `!= nil` first."
    end
  end

  describe "a helper's `if`" do
    test "narrows its `else` by its condition" do
      env =
        Types.standalone_env(props: [])
        |> Map.put(:params, %{range: {:map, [start: {:optional, :integer}, stop: :integer]}})
        |> Map.put(:helpers, %{})

      body =
        Code.string_to_quoted!(
          "if range.start == nil, do: range.stop, else: range.stop - range.start"
        )

      assert {:ok, typed} = Types.helper(body, env)
      assert elem(typed, 1) == :integer
    end
  end
end
