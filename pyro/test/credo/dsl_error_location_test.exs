Code.require_file("../../credo/dsl_error_location.ex", __DIR__)

defmodule Pyro.Credo.DslErrorLocationTest do
  use Credo.Test.Case

  alias Pyro.Credo.DslErrorLocation

  setup_all do
    Application.ensure_all_started(:credo)
    :ok
  end

  defp issues(source, filename \\ "lib/pyro/example.ex") do
    source |> to_source_file(filename) |> run_check(DslErrorLocation)
  end

  test "helper locations pass" do
    """
    defmodule Example do
      def run(entity, dsl, node) do
        Error.raise!(code: :unknown_prop, why: "x.", location: Error.property_location(entity, :name))
        Error.raise!(code: :unknown_prop, why: "x.", location: node.location || Error.section_location(dsl, [:component]))
        Pyro.Dsl.Error.build(code: :unknown_prop, why: "x.", location: step_location(dsl))
        %{location: Error.entity_location(entity)}
      end
    end
    """
    |> issues()
    |> refute_issues()
  end

  test "a raw Spark annotation read is reported" do
    """
    defmodule Example do
      def run(entity), do: Error.raise!(code: :unknown_prop, why: "x.", location: Spark.Dsl.Entity.anno(entity))
    end
    """
    |> issues()
    |> assert_issues(fn issues -> assert length(issues) == 2 end)
  end

  test "a missing or nil location is reported" do
    """
    defmodule Example do
      alias Pyro.Dsl.Error

      def run do
        Error.raise!(code: :unknown_prop, why: "x.")
        Error.raise!(code: :unknown_prop, why: "x.", location: nil)
      end
    end
    """
    |> issues()
    |> assert_issues(fn issues -> assert length(issues) == 2 end)
  end

  test "raising a DslError directly is reported" do
    """
    defmodule Example do
      def run, do: raise(Spark.Error.DslError, message: "x")
    end
    """
    |> issues()
    |> assert_issue()
  end

  test "struct defaults are not locations" do
    """
    defmodule Example do
      alias Pyro.Dsl.Error
      defstruct location: nil
    end
    """
    |> issues()
    |> refute_issues()
  end

  test "files that do not touch DSL errors are out of scope" do
    """
    defmodule Example do
      def render(assigns), do: [location: location(assigns)]
    end
    """
    |> issues()
    |> refute_issues()
  end

  test "Pyro.Dsl.Error itself may read annotations" do
    """
    defmodule Pyro.Dsl.Error do
      def entity_location(entity), do: Spark.Dsl.Entity.anno(entity)
    end
    """
    |> issues("lib/pyro/dsl/error.ex")
    |> refute_issues()
  end
end
