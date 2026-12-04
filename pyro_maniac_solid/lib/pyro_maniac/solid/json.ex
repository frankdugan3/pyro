defmodule PyroManiac.Solid.Json do
  @moduledoc """
  Turns the values of the server into plain JSON data for the client.

  - A struct is a map of its fields, without the Spark metadata. The keys
    are in camel case, without the `?` of a boolean and without the
    underscores of a private field: `primary?` is `"primary"`,
    `__read_only?__` is `"readOnly"`, `default_sort` is `"defaultSort"`.
  - A module is its name (`"Brewery.Batch"`); another atom is its string.
  - A tuple is a list. A function is `nil`.

  The output encodes with `Jason`.
  """

  @drop [:__struct__, :__spark_metadata__, :__identifier__]

  @doc """
  The JSON data of a term.

      iex> PyroManiac.Solid.Json.encode(%{brew_date: ~D[2026-01-02], style: :ipa})
      %{"brewDate" => "2026-01-02", "style" => "ipa"}
  """

  def encode(nil), do: nil
  def encode(value) when is_boolean(value), do: value
  def encode(value) when is_atom(value), do: atom(value)
  def encode(value) when is_number(value), do: value
  def encode(value) when is_function(value), do: nil

  def encode(value) when is_binary(value) do
    if String.valid?(value), do: value, else: Base.encode64(value)
  end

  def encode(%Decimal{} = value), do: Decimal.to_string(value, :normal)
  def encode(%Date{} = value), do: Date.to_iso8601(value)
  def encode(%Time{} = value), do: Time.to_iso8601(value)
  def encode(%DateTime{} = value), do: DateTime.to_iso8601(value)
  def encode(%NaiveDateTime{} = value), do: NaiveDateTime.to_iso8601(value)
  def encode(%MapSet{} = value), do: value |> MapSet.to_list() |> encode()
  def encode(%Regex{} = value), do: Regex.source(value)
  def encode(value) when is_tuple(value), do: value |> Tuple.to_list() |> encode()
  def encode(value) when is_list(value), do: Enum.map(value, &encode/1)
  def encode(value) when is_map(value), do: map(value)
  def encode(value), do: inspect(value)

  defp map(value) do
    value
    |> Map.drop(@drop)
    |> Enum.reject(fn {_key, item} -> is_function(item) end)
    |> Map.new(fn {key, item} -> {key(key), encode(item)} end)
  end

  @doc """
  The JSON key of a field name.

      iex> PyroManiac.Solid.Json.key(:primary?)
      "primary"

      iex> PyroManiac.Solid.Json.key(:"__read_only?__")
      "readOnly"

      iex> PyroManiac.Solid.Json.key(:default_sort)
      "defaultSort"
  """

  def key(name) when is_atom(name), do: name |> Atom.to_string() |> key()

  def key(name) when is_binary(name) do
    name
    |> String.trim("_")
    |> String.replace("?", "")
    |> camelize()
  end

  @doc """
  A snake case name in camel case.

      iex> PyroManiac.Solid.Json.camelize("brew_date")
      "brewDate"
  """

  def camelize(name) do
    case String.split(name, "_", trim: true) do
      [] -> name
      [first | rest] -> first <> Enum.map_join(rest, &String.capitalize/1)
    end
  end

  @doc """
  A module is its name without `Elixir.`; another atom is its string.

      iex> PyroManiac.Solid.Json.atom(Brewery.Batch)
      "Brewery.Batch"
  """

  def atom(value) do
    case Atom.to_string(value) do
      "Elixir." <> name -> name
      name -> name
    end
  end
end
