defmodule Pyro.Studio.Generator do
  @moduledoc """
  Runs `mix pyro.gen --diagnostics json` in the library's own OS process.
  It keeps the latest result and broadcasts each new result on PubSub.
  Only one run is active at a time. Requests during a run start one more run after it.
  """

  use GenServer

  @topic "pyro_studio:generator"
  @default_timeout 180_000

  @doc "The PubSub topic. Messages are `{:generated, result, affected}`."
  def topic, do: @topic

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "Runs the generator and waits for the result."
  def run(server \\ __MODULE__, timeout \\ @default_timeout + 5_000) do
    GenServer.call(server, :run, timeout)
  end

  @doc "Asks for a run without waiting."
  def request(server \\ __MODULE__), do: GenServer.cast(server, :request)

  @doc "The latest result, or `nil` before the first run."
  def latest(server \\ __MODULE__) do
    GenServer.call(server, :latest)
  catch
    :exit, _ -> nil
  end

  @doc "Subscribes the caller to generator results."
  def subscribe, do: Phoenix.PubSub.subscribe(Pyro.Studio.PubSub, @topic)

  @doc """
  The command to run, as `{executable, args}`.
  Configure `config :pyro_studio, :generator_command` to override it, for example in tests.
  """
  def command do
    case Application.get_env(:pyro_studio, :generator_command) do
      {exe, args} -> {exe, args}
      nil -> {System.find_executable("mix"), ["pyro.gen", "--diagnostics", "json"]}
    end
  end

  # Server

  @impl true
  def init(opts) do
    state = %{
      latest: nil,
      task: nil,
      waiting: [],
      queued: [],
      rerun?: false,
      run_on_start?: Keyword.get(opts, :run_on_start, false)
    }

    if state.run_on_start?, do: {:ok, state, {:continue, :start}}, else: {:ok, state}
  end

  @impl true
  def handle_continue(:start, state), do: {:noreply, start_run(state)}

  @impl true
  def handle_call(:latest, _from, state), do: {:reply, state.latest, state}

  def handle_call(:run, from, %{task: nil} = state) do
    {:noreply, start_run(%{state | waiting: [from]})}
  end

  def handle_call(:run, from, state) do
    {:noreply, %{state | queued: [from | state.queued], rerun?: true}}
  end

  @impl true
  def handle_cast(:request, %{task: nil} = state), do: {:noreply, start_run(state)}
  def handle_cast(:request, state), do: {:noreply, %{state | rerun?: true}}

  @impl true
  def handle_info({ref, result}, %{task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, finish(state, result)}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task: %Task{ref: ref}} = state) do
    result = failure("generator task crashed: #{inspect(reason)}", "")
    {:noreply, finish(state, result)}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp start_run(state) do
    task = Task.Supervisor.async_nolink(Pyro.Studio.TaskSupervisor, fn -> execute() end)
    %{state | task: task}
  end

  defp finish(state, result) do
    previous = state.latest
    result = merge_component_status(previous, result)
    Enum.each(state.waiting, &GenServer.reply(&1, result))
    affected = affected(previous, result)
    Phoenix.PubSub.broadcast(Pyro.Studio.PubSub, @topic, {:generated, result, affected})

    state = %{state | latest: result, task: nil, waiting: []}

    if state.rerun? do
      start_run(%{state | waiting: state.queued, queued: [], rerun?: false})
    else
      state
    end
  end

  # A failed run that reports no components keeps the last known component list,
  # so the sidebar does not go blank while the library is broken.
  defp merge_component_status(%{"components" => [_ | _] = old}, %{"components" => []} = result) do
    %{result | "components" => old}
  end

  defp merge_component_status(_previous, result), do: result

  @doc """
  Runs the command once in the calling process and returns the parsed result.
  The result is the decoded JSON map plus `"output"`, `"exit_status"` and `"ran_at"`.
  """
  def execute(opts \\ []) do
    library = Keyword.get(opts, :library_path, Pyro.Studio.library_path())
    {exe, args} = Keyword.get(opts, :command, command())
    timeout = Keyword.get(opts, :timeout, @default_timeout)

    cond do
      not File.dir?(library) ->
        failure("library not found at #{library}", "")

      is_nil(exe) ->
        failure("mix executable not found in PATH", "")

      true ->
        case run_port(exe, args, library, timeout) do
          {:ok, output, status} ->
            output |> parse_output() |> annotate(output, status)

          {:error, :timeout, output} ->
            failure("generator timed out after #{timeout}ms", output)
        end
    end
  end

  defp run_port(exe, args, cd, timeout) do
    port =
      Port.open({:spawn_executable, exe}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        :hide,
        args: args,
        cd: cd,
        env: [{~c"MIX_ENV", ~c"dev"}]
      ])

    collect(port, [], System.monotonic_time(:millisecond) + timeout)
  end

  defp collect(port, acc, deadline) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {^port, {:data, data}} ->
        collect(port, [acc | data], deadline)

      {^port, {:exit_status, status}} ->
        {:ok, IO.iodata_to_binary(acc), status}
    after
      remaining ->
        kill(port)
        {:error, :timeout, IO.iodata_to_binary(acc)}
    end
  end

  defp kill(port) do
    case Port.info(port, :os_pid) do
      {:os_pid, pid} -> System.cmd("kill", ["-9", to_string(pid)], stderr_to_stdout: true)
      _ -> :ok
    end

    Port.close(port)
  catch
    _, _ -> :ok
  end

  @doc """
  Parses generator output. The last line that decodes to a JSON object with a
  `"status"` key is the result. Output without such a line is a failure.
  """
  def parse_output(output) when is_binary(output) do
    output
    |> String.split(~r/\r?\n/)
    |> Enum.reverse()
    |> Enum.find_value(fn line ->
      line = String.trim(line)

      with "{" <> _ <- line,
           {:ok, %{"status" => _} = map} <- Jason.decode(line) do
        normalize(map)
      else
        _ -> nil
      end
    end)
    |> case do
      nil -> failure("generator did not print a JSON result", output)
      result -> result
    end
  end

  defp normalize(map) do
    map
    |> Map.put_new("written", [])
    |> Map.put_new("unchanged", [])
    |> Map.put_new("removed", [])
    |> Map.put_new("components", [])
    |> Map.update("diagnostics", [], fn ds -> Enum.map(ds || [], &normalize_diagnostic/1) end)
  end

  defp normalize_diagnostic(d) do
    d = Map.merge(%{"severity" => "error", "suggestions" => [], "path" => []}, d)
    Map.put_new_lazy(d, "message", fn -> d["why"] || "" end)
  end

  defp annotate(result, output, status) do
    result
    |> Map.put("output", output)
    |> Map.put("exit_status", status)
    |> Map.put("ran_at", DateTime.utc_now() |> DateTime.to_iso8601())
  end

  @doc "Builds a failed result with one diagnostic that carries the raw output."
  def failure(why, output) do
    tail = output |> String.split("\n") |> Enum.take(-40) |> Enum.join("\n") |> String.trim()
    message = if tail == "", do: why, else: why <> "\n\n" <> tail

    %{
      "status" => "error",
      "written" => [],
      "unchanged" => [],
      "removed" => [],
      "components" => [],
      "diagnostics" => [
        %{
          "severity" => "error",
          "code" => "generator_failed",
          "module" => nil,
          "file" => nil,
          "line" => nil,
          "column" => nil,
          "path" => [],
          "why" => why,
          "fix" => nil,
          "suggestions" => [],
          "message" => message
        }
      ],
      "output" => output,
      "exit_status" => nil,
      "ran_at" => DateTime.utc_now() |> DateTime.to_iso8601()
    }
  end

  @shared ~w(css/tokens.css css/components.css css/icons.css solid/src/index.ts)

  # The directories with one file per component, named after it.
  @per_component ~w(live/lib/ live/test/ solid/src/ docs/ exdoc/)

  @doc """
  Returns which component tags a result affects, or `:all`.

  Paths are relative to the dist root. Written and removed files both count.
  A file of one component (`live/lib/.../link_button.ex`,
  `live/test/link_button_test.exs`, `solid/src/link-button.tsx`,
  `solid/src/link-button.helpers.ts`,
  `docs/link_button.md`, `exdoc/link_button.md`) affects that component,
  found by name among the components of the result. The shared files
  (`css/tokens.css`, `css/components.css`, `css/icons.css`,
  `solid/src/index.ts`) affect every component. Changes to `stories.json`
  are found by comparing the catalog, see `Pyro.Studio.Web.StudioLive`.
  """
  def affected(_previous, %{} = result) do
    paths = List.wrap(result["written"]) ++ List.wrap(result["removed"])

    names =
      for %{"module" => module, "tag" => tag} when is_binary(module) and is_binary(tag) <-
            List.wrap(result["components"]),
          into: %{},
          do: {module |> String.split(".") |> List.last() |> Macro.underscore(), tag}

    Enum.reduce_while(paths, MapSet.new(), fn path, acc ->
      case affected_tag(path, names) do
        :all -> {:halt, :all}
        nil -> {:cont, acc}
        tag -> {:cont, MapSet.put(acc, tag)}
      end
    end)
  end

  def affected(_previous, _result), do: MapSet.new()

  defp affected_tag(path, _names) when path in @shared, do: :all

  defp affected_tag(path, names) do
    if String.starts_with?(path, @per_component) do
      name =
        path
        |> Path.basename()
        |> Path.rootname()
        |> String.replace_suffix("_test", "")
        |> String.replace_suffix(".helpers", "")
        |> String.replace("-", "_")

      Map.get(names, name)
    end
  end

  @doc "Diagnostics of a result that belong to a component (by module or file)."
  def diagnostics_for(nil, _component), do: []

  def diagnostics_for(result, component) do
    module = component["module"]
    source = component["source"]

    Enum.filter(result["diagnostics"] || [], fn d ->
      (module && d["module"] == module) || (source && d["file"] == source)
    end)
  end

  @doc ~s(Compile status of a component in a result: `"ok"`, `"error"` or `"unknown"`.)
  def status_for(nil, _component), do: "unknown"

  def status_for(result, component) do
    found =
      Enum.find(result["components"] || [], fn c ->
        (c["tag"] && c["tag"] == component["tag"]) ||
          (c["module"] && c["module"] == component["module"])
      end)

    cond do
      found -> found["status"] || "unknown"
      Enum.any?(diagnostics_for(result, component), &(&1["severity"] == "error")) -> "error"
      true -> "unknown"
    end
  end
end
