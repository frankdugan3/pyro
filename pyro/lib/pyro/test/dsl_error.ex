defmodule Pyro.Test.DslError do
  @moduledoc """
  Test helpers for DSL errors. They ship in `pyro`, so other libraries can
  use them.

      use Pyro.Test.DslError

      @tag dsl_error: :unknown_prop
      test "an unknown prop in bind" do
        assert_dsl_error \"\"\"
        [MyComponent]
        component -> template -> div -> bind defined in <FILE:LINE>:
          bind :idd uses the unknown prop :idd.
        ...
        \"\"\" do
          defmodule MyComponent do
            ...
          end
        end
      end

  The rendered message includes the source snippet. File paths with line
  numbers become `<FILE:LINE>`, and snippet line numbers become `<LINE>`,
  so tests survive edits that move code. Pass a `Regex` for a loose match.
  Spark's output on standard error is captured and discarded.

  ## The tag is the expected code

  A raised error carries its code (`Pyro.Dsl.Error.code/1`). With

      setup {Pyro.Test.DslError, :expect_tagged_code}

  a test tagged `@tag dsl_error: :code` asserts that every DSL error it
  gets from `assert_dsl_error/2`, or passes to `assert_tagged_code/1`, has
  that code, so the message text can change without breaking the test.
  """

  alias Pyro.Dsl.Error

  @expected_code {__MODULE__, :expected_code}

  defmacro __using__(_opts) do
    quote do
      import Pyro.Test.DslError
      Code.put_compiler_option(:debug_info, true)
    end
  end

  @doc "Compiles `block` and asserts that it raises a DSL error that matches `expected`."
  defmacro assert_dsl_error(expected, do: block) do
    file = __CALLER__.file
    block = expand_builder(block, __CALLER__)

    quote do
      message = Pyro.Test.DslError.compile_error(unquote(Macro.escape(block)), unquote(file))
      Pyro.Test.DslError.__match__(message, unquote(expected))
    end
  end

  @doc """
  A `setup` callback that makes the test's `@tag dsl_error: :code` the code
  that `assert_tagged_code/1` and `assert_dsl_error/2` expect.
  """
  def expect_tagged_code(context) do
    Process.put(@expected_code, context[:dsl_error])
    :ok
  end

  @doc """
  Asserts that a raised DSL error has the code of the test's
  `@tag dsl_error:` (see `expect_tagged_code/1`), and returns the error.
  Without a tag it only returns the error.
  """
  def assert_tagged_code(%{__struct__: Spark.Error.DslError} = error) do
    case Process.get(@expected_code) do
      nil ->
        error

      code ->
        ExUnit.Assertions.assert(
          Error.code(error) == code,
          "Expected a #{inspect(code)} error, got #{inspect(Error.code(error))}:\n\n" <>
            Exception.message(error)
        )

        error
    end
  end

  @doc """
  Asserts that a list of check errors, in the keyword form that
  `Pyro.Library.Info.check/1` returns, has one with `code` whose rendered
  message matches `expected`. The location rule of `assert_dsl_error/2`
  applies too.
  """
  def assert_check_error(errors, code, expected) do
    case Enum.find(errors, &(&1[:code] == code)) do
      nil ->
        ExUnit.Assertions.flunk(
          "Expected a #{inspect(code)} error, got: #{inspect(Enum.map(errors, & &1[:code]))}"
        )

      opts ->
        error = Error.build(opts)

        if problem = location_problem(error),
          do: ExUnit.Assertions.flunk(problem <> "\n\n" <> Error.with_snippet(error))

        __match__(normalize(Error.with_snippet(error)), expected)
    end
  end

  @doc """
  The codes of `registry` that no test in `test_files` tags with
  `@tag dsl_error: :code`, and the tagged codes that the registry does not
  define. Returns `{uncovered, unknown}`; a coverage test asserts both are empty.

      test "every error code has a test" do
        files = Path.wildcard("test/**/*_test.exs")
        assert Pyro.Test.DslError.uncovered_codes(MyLib.Dsl.Errors, files) == {[], []}
      end
  """
  def uncovered_codes(registry, test_files) do
    tagged =
      test_files
      |> Enum.flat_map(&Regex.scan(~r/@tag dsl_error: :([a-z_0-9]+)/, File.read!(&1)))
      |> MapSet.new(fn [_, code] -> code end)

    codes = registry.codes() |> Map.keys() |> MapSet.new(&Atom.to_string/1)

    {codes |> MapSet.difference(tagged) |> Enum.sort() |> Enum.map(&String.to_atom/1),
     tagged |> MapSet.difference(codes) |> Enum.sort()}
  end

  @doc "Compiles `block` and asserts that it emits a warning that matches `expected`."
  defmacro assert_dsl_warning(expected, do: block) do
    file = __CALLER__.file

    quote do
      output =
        ExUnit.CaptureIO.capture_io(:stderr, fn ->
          Code.compile_quoted(unquote(Macro.escape(block)), unquote(file))
        end)

      Pyro.Test.DslError.__match__(Pyro.Test.DslError.normalize(output), unquote(expected))
    end
  end

  # A builder macro, such as a test-local `styled(...)`, expands here, so the
  # compiled code needs no imports.
  defp expand_builder({name, _, args} = block, env)
       when is_atom(name) and name != :defmodule and is_list(args),
       do: Macro.expand_once(block, env)

  defp expand_builder(block, _env), do: block

  @doc false
  def compile_error(block, file) do
    parent = self()

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      result =
        try do
          Code.compile_quoted(block, file)
          :no_error
        rescue
          error in Spark.Error.DslError ->
            {:error, error, location_problem(error)}

          error ->
            {:other, Exception.format(:error, error, __STACKTRACE__)}
        end

      send(parent, {:pyro_compile_result, result})
    end)

    receive do
      {:pyro_compile_result, :no_error} ->
        ExUnit.Assertions.flunk("Expected a DSL error, but the code compiled.")

      {:pyro_compile_result, {:other, text}} ->
        ExUnit.Assertions.flunk("Expected a Spark.Error.DslError, but got:\n" <> text)

      {:pyro_compile_result, {:error, error, nil}} ->
        error |> assert_tagged_code() |> Error.with_snippet() |> normalize()

      {:pyro_compile_result, {:error, error, problem}} ->
        ExUnit.Assertions.flunk(problem <> "\n\n" <> Error.with_snippet(error))
    end
  end

  # Every DSL error must point at the source that caused it, so editors show
  # it in the right place. The highlighted line must name the last element of
  # the error path, such as `prop :items` for `component -> prop -> items`.
  @doc false
  # `error` is a `Spark.Error.DslError`.
  def location_problem(%{location: anno}) when is_nil(anno),
    do: "The DSL error has no location."

  def location_problem(%{location: location, path: path}) do
    case location_text(location) do
      :no_file ->
        nil

      text ->
        name = path |> List.last() |> to_string()

        if text != nil and String.contains?(text, name),
          do: nil,
          else:
            "The DSL error points at #{inspect(text)}, which does not name #{inspect(name)}, " <>
              "the last element of its path #{inspect(path)}."
    end
  end

  @doc false
  def location_text(nil), do: nil

  def location_text(anno) do
    with file when is_binary(file) <- :erl_anno.file(anno) |> then(&(&1 && to_string(&1))),
         line when is_integer(line) <- :erl_anno.line(anno),
         {:ok, source} <- File.read(file) do
      source |> String.split("\n") |> Enum.at(line - 1) |> String.trim()
    else
      _ -> :no_file
    end
  end

  @doc false
  def __match__(message, %Regex{} = expected) do
    ExUnit.Assertions.assert(message =~ expected, "message did not match:\n\n" <> message)
  end

  def __match__(message, expected) when is_binary(expected) do
    ExUnit.Assertions.assert(String.trim(message) == String.trim(expected), """
    message did not match.

    Expected:
    #{expected}

    Got:
    #{message}
    """)
  end

  @doc "Normalizes file paths, line numbers and snippet padding."
  def normalize(message) do
    message
    |> String.replace(~r/[^\s:]+\.exs?:\d+(:\d+)?:?/, "<FILE:LINE>:")
    |> String.replace("<FILE:LINE>::", "<FILE:LINE>:")
    |> String.replace(~r/<FILE:LINE>:( \(file\))/, "<FILE:LINE>:\\1")
    |> String.replace(~r/ +defined in /, " defined in ")
    |> String.replace(~r/^\s*\d+ │/m, "<LINE> │")
    |> String.replace(~r/^\s+([│└])/m, "\\1")
  end
end
