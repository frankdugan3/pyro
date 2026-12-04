defmodule Pyro.Studio.Agent.ClaudeLog do
  @moduledoc """
  Reads the context size and cost of a Claude Code conversation from its
  session log, `<config dir>/projects/<project key>/<session id>.jsonl`.

  The Claude adapter reports a turn's usage summed over all of the turn's
  model calls, which overstates the context of a turn with many tool calls.
  The log has the usage of each call: the context is the input of the last
  one (its fresh, cached and cache-written input tokens, and its output),
  or, right after a compaction, the size that the compaction left.
  """

  alias Arbor.ACP.Adapters.ClaudeSDK.SessionStore

  # The tail of the log that is searched; one call's line is a few KB.
  @tail 1_000_000

  @doc "The path of a session's log, or `nil` without a config directory."
  def path(nil, _cwd, _session_id), do: nil
  def path(_config_dir, nil, _session_id), do: nil

  def path(config_dir, cwd, session_id),
    do: Path.join([config_dir, "projects", SessionStore.project_key(cwd), session_id <> ".jsonl"])

  @doc """
  `%{used: tokens | nil, cost: usd | nil}` from the end of the log, or `nil`
  when it cannot be read.
  """
  def read(path) when is_binary(path) do
    with {:ok, lines} <- tail(path) do
      entries = lines |> Enum.reverse() |> Enum.flat_map(&decode/1)
      %{used: Enum.find_value(entries, &context/1), cost: Enum.find_value(entries, &cost/1)}
    else
      _ -> nil
    end
  end

  def read(_path), do: nil

  defp tail(path) do
    with {:ok, %File.Stat{size: size}} <- File.stat(path),
         {:ok, io} <- File.open(path, [:read, :binary]) do
      try do
        from = max(size - @tail, 0)

        case :file.pread(io, from, size - from) do
          {:ok, data} ->
            lines = String.split(data, "\n", trim: true)
            {:ok, if(from > 0, do: Enum.drop(lines, 1), else: lines)}

          other ->
            {:error, other}
        end
      after
        File.close(io)
      end
    end
  end

  defp decode(line) do
    case Jason.decode(line) do
      {:ok, %{} = entry} -> [entry]
      _ -> []
    end
  end

  defp context(%{"type" => "assistant", "message" => %{"usage" => %{} = usage}} = entry) do
    if entry["isSidechain"] == true do
      nil
    else
      ~w(input_tokens cache_read_input_tokens cache_creation_input_tokens output_tokens)
      |> Enum.map(&(usage[&1] || 0))
      |> Enum.filter(&is_integer/1)
      |> Enum.sum()
    end
  end

  defp context(%{"subtype" => "compact_boundary", "compactMetadata" => %{"postTokens" => n}})
       when is_integer(n),
       do: n

  defp context(_entry), do: nil

  defp cost(%{"type" => "cost-state", "totalCostUSD" => cost}) when is_number(cost), do: cost
  defp cost(_entry), do: nil
end
