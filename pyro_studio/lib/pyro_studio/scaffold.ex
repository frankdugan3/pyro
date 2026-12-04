defmodule Pyro.Studio.Scaffold do
  @moduledoc """
  Creates a component in the library with `mix pyro.gen.component`.

  Studio runs the task in the library project, in its own OS process, like
  the generator. The task writes the component module and adds it to the
  library. `create/1` then runs the generator, so the new component appears
  in Studio.

  Configure `config :pyro_studio, :scaffold_command` to replace the command,
  for example in tests: `{executable, leading_args}`.
  """

  @timeout 180_000
  @module ~r/^[A-Z][A-Za-z0-9]*(\.[A-Z][A-Za-z0-9]*)*$/
  @name ~r/^[a-z][a-z0-9]*(_[a-z0-9]+)*$/

  @doc """
  Creates a component. `params` has string keys:

    * `"module"` - required, such as `"Pyro.Components.Card"`
    * `"name"`, `"description"`, `"guide"` - optional
    * `"from"` - a component module to copy

  Returns `{:ok, %{module: ..., name: ..., file: ..., output: ...}}` or
  `{:error, message}`.
  """
  def create(params) when is_map(params) do
    with {:ok, args, info} <- args(params),
         {:ok, output} <- run(args, command()) do
      {:ok, Map.put(info, :output, output)}
    end
  end

  @doc """
  Removes a component with `mix pyro.remove.component`. Returns `:ok` or
  `{:error, message}`, for example when another component nests it.
  """
  def remove(module) when is_binary(module) do
    if Regex.match?(@module, module) do
      case run(["--yes", module], remove_command()) do
        {:ok, _output} -> :ok
        {:error, message} -> {:error, message}
      end
    else
      {:error, "#{inspect(module)} is not a module name."}
    end
  end

  defp remove_command do
    case Application.get_env(:pyro_studio, :remove_command) do
      {exe, args} -> {exe, args}
      nil -> {System.find_executable("mix"), ["pyro.remove.component"]}
    end
  end

  @doc "Validates the form params and builds the task arguments."
  def args(params) do
    # Form fields arrive as strings; MCP arguments can be nil.
    module = String.trim(params["module"] || "")
    name = String.trim(params["name"] || "")
    from = String.trim(params["from"] || "")

    with :ok <- validate(module, name, from) do
      name = default_name(name, module)

      args =
        [module, "--yes", "--name", name] ++
          option("--description", params["description"]) ++
          option("--guide", params["guide"]) ++
          option("--from", from)

      file = Path.join("lib", Macro.underscore(module) <> ".ex")
      {:ok, args, %{module: module, name: name, file: file}}
    end
  end

  defp validate(module, name, from) do
    cond do
      not Regex.match?(@module, module) ->
        {:error, "Enter a module name, such as Pyro.Components.Card."}

      name != "" and not Regex.match?(@name, name) ->
        {:error, "The name must be snake_case, such as card or date_picker."}

      from != "" and not Regex.match?(@module, from) ->
        {:error, "Pick a component to copy from the list."}

      true ->
        :ok
    end
  end

  defp default_name("", module),
    do: module |> String.split(".") |> List.last() |> Macro.underscore()

  defp default_name(name, _module), do: name

  defp option(_flag, nil), do: []

  defp option(flag, value) do
    case String.trim(value) do
      "" -> []
      value -> [flag, value]
    end
  end

  defp command do
    case Application.get_env(:pyro_studio, :scaffold_command) do
      {exe, args} -> {exe, args}
      nil -> {System.find_executable("mix"), ["pyro.gen.component"]}
    end
  end

  defp run(args, {exe, lead}) do
    if is_nil(exe) do
      {:error, "mix is not on the PATH of the Studio server."}
    else
      port =
        Port.open({:spawn_executable, exe}, [
          :binary,
          :exit_status,
          :stderr_to_stdout,
          :hide,
          args: lead ++ args,
          cd: Pyro.Studio.library_path(),
          env: [{~c"MIX_ENV", ~c"dev"}]
        ])

      collect(port, [], System.monotonic_time(:millisecond) + @timeout)
    end
  end

  defp collect(port, acc, deadline) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {^port, {:data, data}} ->
        collect(port, [acc | data], deadline)

      {^port, {:exit_status, status}} ->
        output = acc |> IO.iodata_to_binary() |> strip_ansi()

        cond do
          status != 0 -> {:error, failure(output)}
          String.contains?(output, "Issues:") -> {:error, failure(output)}
          true -> {:ok, output}
        end
    after
      remaining ->
        if match?({:os_pid, _}, Port.info(port, :os_pid)), do: Port.close(port)
        {:error, "The mix task did not finish in #{div(@timeout, 1000)} seconds."}
    end
  end

  # Igniter lists problems under "Issues:". Show those, else the last lines.
  defp failure(output) do
    case String.split(output, "Issues:", parts: 2) do
      [_, issues] ->
        issues
        |> String.split("\n")
        |> Enum.map(&String.trim/1)
        |> Enum.filter(&String.starts_with?(&1, "*"))
        |> Enum.join("\n")

      [_] ->
        output |> String.split("\n") |> Enum.take(-20) |> Enum.join("\n") |> String.trim()
    end
  end

  defp strip_ansi(text), do: String.replace(text, ~r/\e\[[0-9;]*m/, "")
end
