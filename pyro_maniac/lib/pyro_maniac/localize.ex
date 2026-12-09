defmodule PyroManiac.Localize do
  @moduledoc """
  The optional integration of `ash_localize`: the meaning of a field's
  type, the plain value of a unit, and Ash errors in the user's language.

  `ash_localize` gives Ash types a meaning, stored as plain values: a
  `:percentage` (a decimal, a fraction of 1), a unit such as `:volume`
  (a number in the type's `base_unit`, loaded as a `%Localize.Unit{}`), a
  `:territory`, a `:currency_code`, a `:locale`, a `:timezone` (codes, as
  strings), a `:rating` (`out_of`). PyroManiac formats and edits such a
  field by its meaning (`meaning/2`): a `:pm-column` column and `pm_text(...)`
  show a percentage as a percent, a unit with its unit, a code by its
  localized name; a form's input of a unit shows the unit, a code is a
  Select of the localized names.

  The package is optional: PyroManiac compiles nothing against it. The
  types are found by their modules (and a unit type by its `base_unit`
  constraint, as `AshLocalize.UnitType` defines it), and the functions of
  the package run only when it is loaded. Without it, values format by
  their Elixir type.
  """
  @moduledoc group: "PyroManiac"

  # The package is optional: its functions are called only when it is loaded.
  @compile {:no_warn_undefined, AshLocalize}

  @codes %{
    AshLocalize.Types.Territory => :territory,
    AshLocalize.Types.CurrencyCode => :currency_code,
    AshLocalize.Types.Locale => :locale,
    AshLocalize.Types.Timezone => :timezone
  }

  @doc """
  Whether `ash_localize` is loaded.
  """
  def available?, do: Code.ensure_loaded?(AshLocalize)

  @doc """
  The meaning of an Ash type with its constraints, or `nil` for a type
  without one: `{:unit, base_unit}` (`"liter"`), `:percent`, `:territory`,
  `:currency_code`, `:locale`, `:timezone` or `{:rating, out_of}`. A new
  type has its subtype's meaning.

      iex> PyroManiac.Localize.meaning(:decimal)
      nil
  """
  def meaning(type, constraints \\ [])
  def meaning({:array, _}, _constraints), do: nil

  def meaning(type, constraints) do
    type = Ash.Type.get_type(type)

    cond do
      not is_atom(type) or not Code.ensure_loaded?(type) ->
        nil

      Ash.Type.NewType.new_type?(type) ->
        meaning(
          Ash.Type.NewType.subtype_of(type),
          Ash.Type.NewType.constraints(type, constraints)
        )

      true ->
        meaning_of(type, constraints || [])
    end
  end

  defp meaning_of(AshLocalize.Types.Percentage, _constraints), do: :percent
  defp meaning_of(AshLocalize.Types.Rating, c), do: {:rating, c[:out_of]}
  defp meaning_of(type, _constraints) when is_map_key(@codes, type), do: Map.fetch!(@codes, type)

  defp meaning_of(type, constraints) do
    case unit_constraints(type) do
      nil -> nil
      spec -> {:unit, constraints[:base_unit] || get_in(spec, [:base_unit, :default])}
    end
  end

  # A unit type (`AshLocalize.Types.Unit`, or one of `AshLocalize.UnitType`)
  # has the constraints `base_unit` and `storage`.
  defp unit_constraints(type) do
    with true <- function_exported?(type, :constraints, 0),
         spec when is_list(spec) <- type.constraints(),
         true <- Keyword.has_key?(spec, :base_unit) and Keyword.has_key?(spec, :storage) do
      spec
    else
      _ -> nil
    end
  end

  @doc """
  The template type (`Pyro.Template.Types`) of a type of `ash_localize`
  (a module of `AshLocalize.Types`, or a unit type), by the type's
  storage: a unit and a percentage are `:decimal`, a code `:string`, a
  count `:integer`. `nil` for other types.
  """
  def template_type(type, constraints \\ []) do
    if localized_type?(type) do
      case Ash.Type.storage_type(type, constraints || []) do
        :integer -> :integer
        :float -> :float
        :decimal -> :decimal
        :string -> :string
        _ -> nil
      end
    end
  end

  defp localized_type?(type) when is_atom(type) do
    Code.ensure_loaded?(type) and
      (String.starts_with?(Atom.to_string(type), "Elixir.AshLocalize.Types.") or
         unit_constraints(type) != nil)
  end

  defp localized_type?(_type), do: false

  @doc """
  The filter kind (`PyroManiac.Template.Ash.Schema.kind/1`) of a type of
  `ash_localize`: `:number` or `:string`, or `nil`.
  """
  def kind(type, constraints \\ []) do
    case template_type(type, constraints) do
      t when t in [:integer, :float, :decimal] -> :number
      :string -> :string
      _ -> nil
    end
  end

  @doc """
  The options of the client's presenter for a meaning (`format.ts` of
  `pyro-maniac-solid`), with string keys: `%{"type" => "unit", "unit" =>
  "liter"}`, `%{"type" => "percent"}`, `%{"type" => "territory"}`,
  `%{"type" => "rating", "outOf" => 5}`. `nil` without a meaning.

      iex> PyroManiac.Localize.present_options({:unit, "liter"})
      %{"type" => "unit", "unit" => "liter"}
  """
  def present_options(nil), do: nil
  def present_options({:unit, unit}), do: %{"type" => "unit", "unit" => unit}
  def present_options(:percent), do: %{"type" => "percent"}
  def present_options({:rating, out_of}), do: %{"type" => "rating", "outOf" => out_of}
  def present_options(code) when is_atom(code), do: %{"type" => Atom.to_string(code)}

  @doc """
  The value of a unit (a `%Localize.Unit{}`, as a unit type loads it): its
  number in the base unit. Other values are returned as they are.

      iex> PyroManiac.Localize.plain(Decimal.new("1.5"))
      Decimal.new("1.5")
  """
  def plain(%{__struct__: Localize.Unit, value: value}), do: value
  def plain(value), do: value

  @doc """
  The message of an Ash error in `locale` (`AshLocalize.translate_error/2`):
  `{message, vars}`, a message, or an error with `message` and `vars`.
  Without `ash_localize` (or when the error cannot be translated), the
  message with its variables put in.

      iex> PyroManiac.Localize.translate_error({"must be at most %{max}", max: 5}, nil)
      "must be at most 5"
  """
  def translate_error(error, locale) do
    if available?() and locale do
      try do
        AshLocalize.translate_error(error, locale: locale)
      rescue
        _ -> interpolate(error)
      end
    else
      interpolate(error)
    end
  end

  defp interpolate({message, vars}) when is_binary(message) do
    Enum.reduce(vars || [], message, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", text(value))
    end)
  end

  defp interpolate(%{message: message} = error) when is_binary(message),
    do: interpolate({message, Map.get(error, :vars) || []})

  defp interpolate(message) when is_binary(message), do: message
  defp interpolate(error), do: inspect(error)

  defp text(value) when is_list(value), do: Enum.map_join(value, ", ", &text/1)
  defp text(value) when is_binary(value), do: value
  defp text(value), do: to_string(plain(value))
end
