defmodule Pyro.Locale.Plural do
  @moduledoc """
  The CLDR cardinal plural rules of a locale, as data, and their code for
  an integer count: an Elixir `cond` and a TypeScript expression, which
  give the same category (`"one"`, `"few"`, ..., `"other"`).

  `rules/1` returns `[[category, rule], ...]` in TR35 order (`zero`, `one`,
  `two`, `few`, `many`), without `other`, which takes what is left. A rule
  is one of:

    * `["and", a, b]`, `["or", a, b]`, `["not", a]`
    * `["eq", operand, value]` - the operand equals the integer
    * `["in", operand, low, high]` - the operand is an integer from `low`
      to `high` (CLDR's `n = 2..4` and `within`)

  An operand is a CLDR operand (`"n"`, `"i"`, `"v"`, `"w"`, `"f"`, `"t"`,
  `"e"`) or `["mod", operand, divisor]`. A count is an integer, so `n` and
  `i` are the count, and the other operands are 0.
  """

  alias Localize.Number.PluralRule.Cardinal

  @order ~w(zero one two few many)a

  @doc "The rules of a CLDR locale id (see the module documentation)."
  def rules(locale_id) do
    {:ok, _} = Application.ensure_all_started(:localize)
    rules = Cardinal.plural_rules_for(locale_id)

    for category <- @order,
        definition = Keyword.get(rules, category),
        rule = definition && definition[:rule],
        rule != nil do
      [Atom.to_string(category), convert(rule)]
    end
  end

  @doc "The categories of a locale's rules, then `\"other\"`."
  def categories(rules), do: Enum.map(rules, &hd/1) ++ ["other"]

  @doc ~S"""
  The Elixir clauses of `category(n)` for the rules, as a `cond` body:
  `"n == 1 -> \"one\""` lines, then `true -> "other"`.
  """
  def elixir(rules) do
    Enum.map(fold(rules), fn [category, rule] -> "#{ex(rule)} -> #{inspect(category)}" end) ++
      [~s(true -> "other")]
  end

  @doc "The TypeScript expression of the category of `n`."
  def ts(rules) do
    Enum.reduce(Enum.reverse(fold(rules)), ~s("other"), fn [category, rule], acc ->
      "#{js(rule)} ? #{Jason.encode!(category)} : #{acc}"
    end)
  end

  # A count's fraction operands (`v`, `f`, `t`, `w`, `e`) are 0, so a rule
  # on them is a constant; a category whose rule is always false goes.
  defp fold(rules) do
    for [category, rule] <- rules,
        folded = simplify(rule),
        folded != false,
        do: [category, folded]
  end

  defp simplify(["and", a, b]) do
    case {simplify(a), simplify(b)} do
      {false, _} -> false
      {_, false} -> false
      {true, x} -> x
      {x, true} -> x
      {x, y} -> ["and", x, y]
    end
  end

  defp simplify(["or", a, b]) do
    case {simplify(a), simplify(b)} do
      {true, _} -> true
      {_, true} -> true
      {false, x} -> x
      {x, false} -> x
      {x, y} -> ["or", x, y]
    end
  end

  defp simplify(["not", a]) do
    case simplify(a) do
      bool when is_boolean(bool) -> not bool
      x -> ["not", x]
    end
  end

  defp simplify(["eq", op, v] = rule), do: if(constant?(op), do: v == 0, else: rule)
  defp simplify(["in", op, l, h] = rule), do: if(constant?(op), do: 0 in l..h, else: rule)

  defp constant?(["mod", op, _]), do: constant?(op)
  defp constant?(op), do: op not in ["n", "i"]

  defp ex(true), do: "true"
  defp ex(["and", a, b]), do: "(#{ex(a)} and #{ex(b)})"
  defp ex(["or", a, b]), do: "(#{ex(a)} or #{ex(b)})"
  defp ex(["not", a]), do: "not #{ex(a)}"
  defp ex(["eq", op, v]), do: "#{ex_op(op)} == #{v}"
  defp ex(["in", op, low, high]), do: "#{ex_op(op)} in #{low}..#{high}"

  defp ex_op(["mod", op, d]), do: "rem(#{ex_op(op)}, #{d})"
  defp ex_op(op) when op in ["n", "i"], do: "n"
  defp ex_op(_), do: "0"

  defp js(true), do: "true"
  defp js(["and", a, b]), do: "(#{js(a)} && #{js(b)})"
  defp js(["or", a, b]), do: "(#{js(a)} || #{js(b)})"
  defp js(["not", a]), do: "!(#{js(a)})"
  defp js(["eq", op, v]), do: "#{js_op(op)} === #{v}"
  defp js(["in", op, low, high]), do: "(#{js_op(op)} >= #{low} && #{js_op(op)} <= #{high})"

  defp js_op(["mod", op, d]), do: "#{js_op(op)} % #{d}"
  defp js_op(op) when op in ["n", "i"], do: "n"
  defp js_op(_), do: "0"

  defp convert({:and, _, [a, b]}), do: ["and", convert(a), convert(b)]
  defp convert({:or, _, [a, b]}), do: ["or", convert(a), convert(b)]
  defp convert({:!, _, [a]}), do: ["not", convert(a)]
  defp convert({:not, _, [a]}), do: ["not", convert(a)]
  defp convert({:!=, m, args}), do: ["not", convert({:==, m, args})]

  defp convert({:==, _, [operand, {:.., _, [low, high]}]}),
    do: ["in", operand(operand), low, high]

  defp convert({:==, _, [operand, value]}) when is_integer(value),
    do: ["eq", operand(operand), value]

  defp convert({:within, _, [operand, {:.., _, [low, high]}]}),
    do: ["in", operand(operand), low, high]

  defp convert({:in, _, [operand, {:.., _, [low, high]}]}),
    do: ["in", operand(operand), low, high]

  defp convert(other), do: raise(ArgumentError, "unknown plural rule form #{inspect(other)}")

  defp operand({:mod, _, [operand, divisor]}) when is_integer(divisor),
    do: ["mod", operand(operand), divisor]

  defp operand({name, _, context}) when is_atom(name) and is_atom(context),
    do: Atom.to_string(name)

  defp operand(other), do: raise(ArgumentError, "unknown plural operand #{inspect(other)}")
end
