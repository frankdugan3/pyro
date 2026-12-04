defmodule Pyro.Formatter do
  @moduledoc """
  The `mix format` plugin for all Pyro formatting.

  Add it to `plugins` in `.formatter.exs`:

      [plugins: [Pyro.Formatter], inputs: ["{lib,test}/**/*.{ex,exs}"]]

  This module holds no formatting rules. It collects the sigils and file
  extensions of the kinds in `kinds/0`. It then sends each input to the
  matching kind. Each kind implements `Pyro.Formatter.Kind`.
  """

  @behaviour Mix.Tasks.Format

  @kinds [Pyro.Formatter.CSS, Pyro.Formatter.Template, Pyro.Formatter.Dsl]

  @doc """
  Returns the registered kind modules.
  """
  def kinds, do: @kinds

  @impl Mix.Tasks.Format
  def features(_opts) do
    Enum.reduce(@kinds, [sigils: [], extensions: []], fn kind, acc ->
      features = kind.features()

      acc
      |> Keyword.update!(:sigils, &Enum.uniq(&1 ++ Keyword.get(features, :sigils, [])))
      |> Keyword.update!(:extensions, &Enum.uniq(&1 ++ Keyword.get(features, :extensions, [])))
    end)
  end

  @impl Mix.Tasks.Format
  def format(contents, opts) do
    case kind_for(opts) do
      nil -> contents
      kind -> kind.format(contents, opts)
    end
  end

  defp kind_for(opts) do
    sigil = opts[:sigil]
    extension = opts[:extension]

    Enum.find(@kinds, fn kind ->
      features = kind.features()

      (sigil != nil and sigil in Keyword.get(features, :sigils, [])) or
        (extension != nil and extension in Keyword.get(features, :extensions, []))
    end)
  end
end
