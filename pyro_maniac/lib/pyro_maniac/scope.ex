defmodule PyroManiac.Scope do
  @moduledoc """
  The Pyro scope of a user: `%{locale: "de-AT", time_zone: "Europe/Berlin"}`.

  The components of a Pyro library show their strings in the locale of the
  scope and their times in its time zone. The renderers pass it on: the
  LiveView components take it as the `scope` attr, and a Solid app gives
  it to the Pyro library's `LocaleProvider` as `locale` and `timeZone`.

  `pyro_scope/1` builds it from the scope of the user, the map that the
  actions run with. It reads `:locale` and `:time_zone` (also `:tz`), on the
  scope itself or on its `:actor`, and falls back to the defaults:

      config :pyro_maniac, default_locale: "en", default_time_zone: "Etc/UTC"
  """

  @doc """
  The Pyro scope of a user's scope (see the module documentation).

      iex> PyroManiac.Scope.pyro_scope(%{actor: %{locale: "de"}, tz: "Europe/Berlin"})
      %{locale: "de", time_zone: "Europe/Berlin"}

      iex> PyroManiac.Scope.pyro_scope(nil)
      %{locale: "en", time_zone: "Etc/UTC"}
  """
  def pyro_scope(scope) do
    %{
      locale: value(scope, [:locale]) || Application.get_env(:pyro_maniac, :default_locale, "en"),
      time_zone:
        value(scope, [:time_zone, :tz]) ||
          Application.get_env(:pyro_maniac, :default_time_zone, "Etc/UTC")
    }
  end

  defp value(%{} = scope, keys) do
    Enum.find_value(keys, &text(Map.get(scope, &1))) ||
      case Map.get(scope, :actor) do
        %{} = actor -> Enum.find_value(keys, &text(Map.get(actor, &1)))
        _ -> nil
      end
  end

  defp value(_scope, _keys), do: nil

  defp text(value) when is_binary(value) and value != "", do: value

  defp text(value) when is_atom(value) and value not in [nil, true, false],
    do: Atom.to_string(value)

  defp text(_value), do: nil

  @doc """
  The `Format` module that the Pyro library of the app generates into its
  LiveView target (`<Lib>.Live.Format`, with `date/2`, `datetime/2` and
  `number/2`): `config :pyro_maniac, format: MyLib.Live.Format`. `nil`
  when the app names none (a Solid app formats in the browser).
  """
  def format_module, do: Application.get_env(:pyro_maniac, :format)
end
