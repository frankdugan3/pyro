defmodule Pyro.CSS.Functions do
  @moduledoc """
  CSS `@function` definitions and their expansion.

  With `css_functions: :expand`, each call is inlined: the arguments replace
  `var(--param)` references in the result, defaults fill in missing
  arguments, and each `media` result is hoisted into an `@media` block on the
  calling rule. Calls inside a result expand recursively. With
  `css_functions: :native`, the definitions are emitted as real `@function`
  rules instead.

  Built-in functions that need arithmetic, such as `--fluid()`, are expanded
  in Elixir.
  """

  alias Pyro.Design.Value
  alias Pyro.IR.Design.{Function, Param}
  alias Pyro.IR.Names

  @doc "The built-in functions. They are part of every design."
  def builtins do
    [
      %Function{
        name: :fluid,
        builtin: true,
        returns: :length,
        description: "A length that grows from `min` to `max` with the viewport width.",
        guide:
          "Use it for padding and type that follow the viewport. Both lengths need the same unit.",
        params: [%Param{name: :min, type: :length}, %Param{name: :max, type: :length}],
        result:
          "clamp(var(--min), calc(var(--min) + (var(--max) - var(--min)) * ((100vw - 20rem) / 60rem)), var(--max))",
        media: [{"(width >= 80rem)", "var(--max)"}]
      }
    ]
  end

  @doc """
  Expands one call. Returns `{:ok, value, media}` where `media` is a list of
  `{query, value}`, or `{:error, why}`.
  """
  def expand(%Function{name: :fluid, builtin: true}, [min, max]) do
    with {:ok, {a, unit}} <- dimension(min),
         {:ok, {b, ^unit}} <- dimension(max) do
      {:ok, Value.fluid({a, String.to_atom(unit)}, {b, String.to_atom(unit)}),
       [{"(width >= 80rem)", max}]}
    else
      _ ->
        {:error,
         "`--fluid()` needs two lengths with the same unit, such as `--fluid(0.5rem, 0.75rem)`."}
    end
  end

  def expand(%Function{params: params} = function, args) do
    cond do
      length(args) > length(params) ->
        {:error,
         "`--#{kebab(function.name)}()` takes at most #{length(params)} arguments, but it got #{length(args)}."}

      Enum.any?(Enum.drop(params, length(args)), &is_nil(&1.default)) ->
        missing =
          params
          |> Enum.drop(length(args))
          |> Enum.filter(&is_nil(&1.default))
          |> Enum.map(& &1.name)

        {:error,
         "`--#{kebab(function.name)}()` needs the arguments #{Enum.map_join(missing, ", ", &"`#{kebab(&1)}`")}."}

      true ->
        bindings =
          params
          |> Enum.with_index()
          |> Map.new(fn {p, i} -> {kebab(p.name), Enum.at(args, i) || p.default} end)

        {:ok, substitute(function.result, bindings),
         Enum.map(function.media, fn {query, result} -> {query, substitute(result, bindings)} end)}
    end
  end

  defp substitute(text, bindings) do
    Regex.replace(~r/var\(\s*--([a-zA-Z0-9_-]+)\s*\)/, text, fn whole, name ->
      Map.get(bindings, name, whole)
    end)
  end

  defp dimension(text) do
    case Regex.run(~r/^\s*(-?\d*\.?\d+)([a-z]+)\s*$/, text) do
      [_, n, unit] -> {:ok, {parse_number(n), unit}}
      _ -> :error
    end
  end

  defp parse_number(n) do
    case Float.parse(if(String.starts_with?(n, "."), do: "0" <> n, else: n)) do
      {f, _} -> f
    end
  end

  @doc "Prints the native `@function` rule of a function."
  def definition(%Function{} = function, prefix) do
    params =
      Enum.map_join(function.params, ", ", fn p ->
        "--#{kebab(p.name)} #{syntax(p.type)}" <> if(p.default, do: ": #{p.default}", else: "")
      end)

    media =
      Enum.map_join(function.media, "", fn {query, result} ->
        "\n  @media #{query} {\n    result: #{result};\n  }"
      end)

    """
    /* #{prefix}: #{function.description} */
    @function --#{kebab(function.name)}(#{params}) returns #{syntax(function.returns)} {
      result: #{function.result};#{media}
    }
    """
  end

  defp syntax(:length), do: "<length>"
  defp syntax(:color), do: "<color>"
  defp syntax(:number), do: "<number>"
  defp syntax(:percentage), do: "<percentage>"
  defp syntax(:time), do: "<time>"
  defp syntax(:any), do: "*"

  defp kebab(name), do: Names.kebab(name)
end
