defprotocol PyroManiac.Presenter do
  @moduledoc """
  Protocol for presenting values in PyroManiac views.

  Converts Elixir values into human-readable display strings for data tables,
  cards, wizard review steps, and other display contexts.

  ## Formats and messages

  With a scope, dates, times and numbers go through the `Format` module
  that the Pyro library of the app generates into its LiveView target
  (`<Lib>.Live.Format`), the same as its components:

      config :pyro_maniac, format: MyLib.Live.Format

  The locale is the page's (`<Lib>.Live.Locale` puts it in the process);
  an instant shows in the time zone of the scope
  (`PyroManiac.Scope.pyro_scope/1`). Without the module, or without a
  scope, a value has a plain ISO form.

  "Yes", "No" and the names of enum values are messages of
  `PyroManiac.Gettext` (domain `pyro_maniac`).

  A value that is already localized (a field with `localized true`) goes
  through `PyroManiac.Presenter.Helpers.localized/2` instead: a string as
  given, a date-time in its own offset (`zone: :keep`).
  """

  @fallback_to_any true

  @doc """
  Convert a value to a human-readable display string.
  """

  def present(value)

  @doc """
  Convert a value to a human-readable display string, in the locale and the
  time zone of the scope (`PyroManiac.Scope.pyro_scope/1`).
  """

  def present(value, scope)
end

defimpl PyroManiac.Presenter, for: Atom do
  def present(nil), do: ""
  def present(true), do: PyroManiac.Gettext.t("Yes")
  def present(false), do: PyroManiac.Gettext.t("No")

  def present(value) do
    value
    |> PyroManiac.TypeInfer.fallback_label()
    |> PyroManiac.Gettext.t()
  end

  def present(value, _scope) when value in [nil, true, false], do: present(value)

  def present(value, scope) do
    case scope do
      %{atom_label: labeler} when is_function(labeler, 1) -> labeler.(value)
      _ -> present(value)
    end
  end
end

defimpl PyroManiac.Presenter, for: Decimal do
  alias PyroManiac.Presenter.Helpers

  def present(dec), do: Decimal.to_string(dec)

  def present(dec, scope) do
    digits = dec |> Decimal.normalize() |> Map.fetch!(:exp) |> Kernel.-() |> max(0) |> min(20)

    Helpers.format(
      scope,
      :number,
      [Decimal.to_float(dec), [min_fraction: digits, max_fraction: digits]],
      fn -> present(dec) end
    )
  end
end

defimpl PyroManiac.Presenter, for: Integer do
  alias PyroManiac.Presenter.Helpers

  def present(n), do: Integer.to_string(n)
  def present(n, scope), do: Helpers.format(scope, :number, [n, []], fn -> present(n) end)
end

defimpl PyroManiac.Presenter, for: Float do
  alias PyroManiac.Presenter.Helpers

  def present(n), do: Float.to_string(n)
  def present(n, scope), do: Helpers.format(scope, :number, [n, []], fn -> present(n) end)
end

defimpl PyroManiac.Presenter, for: Date do
  alias PyroManiac.Presenter.Helpers

  def present(date), do: Calendar.strftime(date, "%Y-%m-%d")

  def present(date, scope),
    do: Helpers.format(scope, :date, [date, [style: :medium]], fn -> present(date) end)
end

defimpl PyroManiac.Presenter, for: DateTime do
  alias PyroManiac.Presenter.Helpers

  def present(dt), do: Calendar.strftime(dt, "%Y-%m-%d %H:%M")

  def present(dt, scope) do
    tz = if scope, do: PyroManiac.Scope.pyro_scope(scope).time_zone, else: "Etc/UTC"

    Helpers.format(scope, :datetime, [dt, [zone: tz]], fn ->
      case DateTime.shift_zone(dt, tz) do
        {:ok, local} -> Calendar.strftime(local, "%Y-%m-%d %H:%M %Z")
        {:error, _} -> Calendar.strftime(dt, "%Y-%m-%d %H:%M %Z")
      end
    end)
  end
end

defimpl PyroManiac.Presenter, for: NaiveDateTime do
  alias PyroManiac.Presenter.Helpers

  def present(dt), do: Calendar.strftime(dt, "%Y-%m-%d %H:%M")

  def present(dt, scope),
    do: Helpers.format(scope, :datetime, [dt, []], fn -> present(dt) end)
end

defimpl PyroManiac.Presenter, for: List do
  def present(list) do
    Enum.map_join(list, ", ", &PyroManiac.Presenter.present/1)
  end

  def present(list, scope) do
    Enum.map_join(list, ", ", &PyroManiac.Presenter.present(&1, scope))
  end
end

defimpl PyroManiac.Presenter, for: Ash.CiString do
  def present(%{string: string}), do: string || ""
  def present(value, _scope), do: present(value)
end

defimpl PyroManiac.Presenter, for: Ash.NotLoaded do
  def present(_), do: ""
  def present(_, _scope), do: ""
end

defimpl PyroManiac.Presenter, for: Map do
  @display_keys [:name, :label, :title, :code]

  def present(map) do
    case find_display_value(map) do
      {:ok, value} -> to_string(value)
      :error -> fallback(map)
    end
  end

  def present(map, _scope), do: present(map)

  defp find_display_value(map) do
    Enum.find_value(@display_keys, :error, fn key ->
      with {:ok, value} <- Map.fetch(map, key),
           false <- match?(%Ash.NotLoaded{}, value) do
        {:ok, value}
      else
        _ -> nil
      end
    end)
  end

  defp fallback(%{id: id}), do: to_string(id)
  defp fallback(map), do: inspect(map)
end

defimpl PyroManiac.Presenter, for: Any do
  def present(value) do
    case String.Chars.impl_for(value) do
      nil -> inspect(value)
      _ -> to_string(value)
    end
  end

  def present(value, _scope), do: present(value)
end

defmodule PyroManiac.Presenter.Helpers do
  @moduledoc """
  Helper functions used alongside the Presenter protocol.
  """

  @doc """
  Formats with the Format module of the Pyro library
  (`PyroManiac.Scope.format_module/0`): `apply(module, function, args)`.
  Without a scope or a module, or when it gives no text, the fallback.
  """
  def format(nil, _function, _args, fallback), do: fallback.()

  def format(_scope, function, args, fallback) do
    case PyroManiac.Scope.format_module() do
      nil ->
        fallback.()

      module ->
        case apply(module, function, args) do
          text when is_binary(text) and text != "" -> text
          _ -> fallback.()
        end
    end
  end

  @doc """
  The text of a value that is already localized (`localized true`): a
  date-time in its own offset, not the zone of the scope (`zone: :keep`),
  a date in the locale, anything else as given (a string, an Ash
  calculation that gives "vor 3 Tagen").

      iex> PyroManiac.Presenter.Helpers.localized("vor 3 Tagen", nil)
      "vor 3 Tagen"

      iex> PyroManiac.Presenter.Helpers.localized(~U[2026-11-28 15:00:00Z], nil)
      "2026-11-28 15:00"
  """
  def localized(nil, _scope), do: ""
  def localized(value, _scope) when is_binary(value), do: value

  def localized(%DateTime{} = dt, scope),
    do:
      format(scope, :datetime, [dt, [zone: :keep]], fn ->
        Calendar.strftime(dt, "%Y-%m-%d %H:%M")
      end)

  def localized(%NaiveDateTime{} = dt, scope), do: PyroManiac.Presenter.present(dt, scope)
  def localized(%Date{} = date, scope), do: PyroManiac.Presenter.present(date, scope)
  def localized(value, _scope), do: PyroManiac.Presenter.present(value)
end
