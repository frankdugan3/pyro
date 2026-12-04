defmodule Pyro.Studio.Watcher do
  @moduledoc """
  Watches the library's `lib` directory and asks the generator to run.
  Bursts of file events are debounced, so one save gives one run.
  """

  use GenServer

  alias Pyro.Studio.Generator

  require Logger

  @debounce 150
  @extensions ~w(.ex .exs .heex .css .js .ts .md .json)

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @impl true
  def init(opts) do
    dir = Keyword.get_lazy(opts, :dir, &Pyro.Studio.library_lib_path/0)

    state = %{
      dir: dir,
      debounce: Keyword.get(opts, :debounce, @debounce),
      on_change: Keyword.get(opts, :on_change, fn -> Generator.request() end),
      timer: nil,
      watcher: nil,
      warned?: false
    }

    {:ok, state, {:continue, :watch}}
  end

  @impl true
  def handle_continue(:watch, state) do
    if File.dir?(state.dir) do
      case FileSystem.start_link(dirs: [state.dir]) do
        {:ok, pid} ->
          FileSystem.subscribe(pid)
          # The directory appeared after start: generate once now.
          if state.warned?, do: state.on_change.()
          {:noreply, %{state | watcher: pid}}

        other ->
          Logger.warning("Pyro Studio cannot watch #{state.dir}: #{inspect(other)}")
          {:noreply, state}
      end
    else
      if not state.warned?,
        do: Logger.warning("Pyro Studio: #{state.dir} does not exist yet, waiting for it")

      Process.send_after(self(), :retry, 5_000)
      {:noreply, %{state | warned?: true}}
    end
  end

  @impl true
  def handle_info(:retry, state), do: {:noreply, state, {:continue, :watch}}

  def handle_info({:file_event, _pid, {path, _events}}, state) do
    if relevant?(path), do: {:noreply, schedule(state)}, else: {:noreply, state}
  end

  def handle_info({:file_event, _pid, :stop}, state), do: {:noreply, state}

  def handle_info(:fire, state) do
    state.on_change.()
    {:noreply, %{state | timer: nil}}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp schedule(state) do
    if state.timer, do: Process.cancel_timer(state.timer)
    %{state | timer: Process.send_after(self(), :fire, state.debounce)}
  end

  @doc "Whether a changed path should trigger a run. Editor temp files are ignored."
  def relevant?(path) do
    base = Path.basename(path)

    Path.extname(path) in @extensions and not String.starts_with?(base, ".#") and
      not String.ends_with?(base, "~")
  end
end
