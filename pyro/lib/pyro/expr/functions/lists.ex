# The list functions of Expr. A list is an Elixir list and a TypeScript
# array; each function gives a new one.

defmodule Pyro.Expr.Functions.ListSwap do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :list_swap,
    args: [list: {:list, {:var, :t}}, i: :integer, j: :integer],
    returns: {:list, {:var, :t}},
    doc:
      "The list with the items at `i` and `j` (from 0) swapped; the list as it is when one is not in it."

  examples [
    {[["a", "b", "c"], 0, 2], ["c", "b", "a"]},
    {[["a", "b"], 1, 0], ["b", "a"]},
    {[["a"], 0, 1], ["a"]},
    {[["a", "b"], -1, 0], ["a", "b"]}
  ]

  def elixir(list, i, j) do
    n = length(list)

    if i < 0 or j < 0 or i >= n or j >= n do
      list
    else
      a = Enum.at(list, i)
      b = Enum.at(list, j)
      list |> List.replace_at(i, b) |> List.replace_at(j, a)
    end
  end

  def typescript,
    do: ~S"""
    <T,>(list: readonly T[], i: number, j: number): T[] => {
      if (i < 0 || j < 0 || i >= list.length || j >= list.length) return [...list];
      return list.map((item, k) => (k === i ? (list[j] as T) : k === j ? (list[i] as T) : item));
    }
    """
end

defmodule Pyro.Expr.Functions.ListInsert do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :list_insert,
    args: [list: {:list, {:var, :t}}, i: :integer, item: {:var, :t}],
    returns: {:list, {:var, :t}},
    doc:
      "The list with `item` at `i` (from 0): at the start when `i` is below 0, at the end when it is past the last."

  examples [
    {[["a", "c"], 1, "b"], ["a", "b", "c"]},
    {[["a"], 5, "b"], ["a", "b"]},
    {[["a"], -2, "b"], ["b", "a"]},
    {[[], 0, "a"], ["a"]}
  ]

  def elixir(list, i, item), do: List.insert_at(list, max(0, min(i, length(list))), item)

  def typescript,
    do: ~S"""
    <T,>(list: readonly T[], i: number, item: T): T[] => {
      const at = Math.max(0, Math.min(i, list.length));
      return [...list.slice(0, at), item, ...list.slice(at)];
    }
    """
end

defmodule Pyro.Expr.Functions.ListAt do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :list_at,
    args: [list: {:list, {:var, :t}}, i: :integer],
    returns: {:optional, {:var, :t}},
    doc: "The item at `i` (from 0), or nil when the list has none there (`i` below 0 too)."

  examples [{[["a", "b"], 1], "b"}, {[["a", "b"], 2], nil}, {[["a", "b"], -1], nil}]

  def elixir(_list, i) when i < 0, do: nil
  def elixir(list, i), do: Enum.at(list, i)

  def typescript,
    do: ~S"""
    <T,>(list: readonly T[], i: number): T | undefined => (i < 0 ? undefined : list[i])
    """
end

defmodule Pyro.Expr.Functions.ListLast do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :list_last,
    args: [list: {:list, {:var, :t}}],
    returns: {:optional, {:var, :t}},
    doc: "The last item, or nil for an empty list."

  examples [{[["a", "b"]], "b"}, {[[]], nil}]

  def elixir(list), do: List.last(list)

  def typescript,
    do: ~S"""
    <T,>(list: readonly T[]): T | undefined => (list.length === 0 ? undefined : list[list.length - 1])
    """
end

defmodule Pyro.Expr.Functions.ListIndex do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :list_index,
    args: [list: {:list, {:var, :t, :string}}, item: {:var, :t}],
    returns: :integer,
    doc:
      "The index of the first `item` in the list of strings (from 0), or -1 when it is not in it."

  examples [{[["a", "b", "c"], "b"], 1}, {[["a"], "a"], 0}, {[["a"], "z"], -1}]

  def elixir(list, item), do: Enum.find_index(list, &(&1 == item)) || -1

  def typescript, do: ~S|(list: readonly string[], item: string): number => list.indexOf(item)|
end

defmodule Pyro.Expr.Functions.ListBefore do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :list_before,
    args: [list: {:list, {:var, :t, :string}}, item: {:var, :t}],
    returns: {:optional, {:var, :t}},
    doc:
      "The item before the first `item` in the list of strings, or nil when `item` is the first or not in it."

  examples [{[["a", "b", "c"], "b"], "a"}, {[["a", "b"], "a"], nil}, {[["a"], "z"], nil}]

  def elixir(list, item) do
    case Enum.find_index(list, &(&1 == item)) do
      i when is_integer(i) and i > 0 -> Enum.at(list, i - 1)
      _ -> nil
    end
  end

  def typescript,
    do: ~S"""
    <T extends string>(list: readonly T[], item: T): T | undefined => {
      const i = list.indexOf(item);
      return i > 0 ? list[i - 1] : undefined;
    }
    """
end

defmodule Pyro.Expr.Functions.ListAfter do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :list_after,
    args: [list: {:list, {:var, :t, :string}}, item: {:var, :t}],
    returns: {:optional, {:var, :t}},
    doc:
      "The item after the first `item` in the list of strings, or nil when `item` is the last or not in it."

  examples [{[["a", "b", "c"], "b"], "c"}, {[["a", "b"], "b"], nil}, {[["a"], "z"], nil}]

  def elixir(list, item) do
    case Enum.find_index(list, &(&1 == item)) do
      nil -> nil
      i -> Enum.at(list, i + 1)
    end
  end

  def typescript,
    do: ~S"""
    <T extends string>(list: readonly T[], item: T): T | undefined => {
      const i = list.indexOf(item);
      return i < 0 ? undefined : list[i + 1];
    }
    """
end

defmodule Pyro.Expr.Functions.Join do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :join,
    args: [list: {:list, :string}, separator: :string],
    returns: :string,
    doc: "The strings of the list, with `separator` between them."

  examples [{[["a", "b"], ", "], "a, b"}, {[["a"], "-"], "a"}, {[[], "-"], ""}]

  def elixir(list, separator), do: Enum.join(list, separator)

  def typescript,
    do: ~S|(list: readonly string[], separator: string): string => list.join(separator)|
end

defmodule Pyro.Expr.Functions.PackLanes do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :pack_lanes,
    args: [items: {:list, {:var, :t, {:map, [offset: :integer, span: :integer]}}}],
    returns: {:list, {:map, [item: {:var, :t}, lane: :integer]}},
    doc:
      "Each item with its lane: in order, the first lane (from 0) where no item before it overlaps it. An item takes `span` units from `offset`."

  examples [
    {[[%{offset: 0, span: 4}, %{offset: 1, span: 4}, %{offset: 4, span: 1}]],
     [
       %{item: %{offset: 0, span: 4}, lane: 0},
       %{item: %{offset: 1, span: 4}, lane: 1},
       %{item: %{offset: 4, span: 1}, lane: 0}
     ]},
    {[[]], []}
  ]

  def elixir(items) do
    items
    |> Enum.reduce([], fn item, placed ->
      [%{item: item, lane: lane(placed, item, 0)} | placed]
    end)
    |> Enum.reverse()
  end

  defp lane(placed, item, n) do
    taken? =
      Enum.any?(placed, fn p ->
        p.lane == n and p.item.offset < item.offset + item.span and
          item.offset < p.item.offset + p.item.span
      end)

    if taken?, do: lane(placed, item, n + 1), else: n
  end

  def typescript,
    do: ~S"""
    <T extends { offset: number; span: number }>(items: readonly T[]): { item: T; lane: number }[] => {
      const placed: { item: T; lane: number }[] = [];
      for (const item of items) {
        let lane = 0;
        while (placed.some((p) => p.lane === lane && p.item.offset < item.offset + item.span && item.offset < p.item.offset + p.item.span)) lane += 1;
        placed.push({ item, lane });
      }
      return placed;
    }
    """
end

defmodule Pyro.Expr.Functions.ListOrder do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :list_order,
    args: [items: {:list, {:var, :t, {:map, [id: :string]}}}, order: {:list, :string}],
    returns: {:list, {:var, :t}},
    doc:
      "The items with the ids in `order` in that order, in the places that those items take; the others keep their places, so an item that `order` does not know stays where it is."

  examples [
    {[[%{id: "a"}, %{id: "b"}, %{id: "c"}], ["c", "a"]], [%{id: "c"}, %{id: "b"}, %{id: "a"}]},
    {[[%{id: "a"}, %{id: "b"}, %{id: "c"}], ["b", "x", "a", "b"]],
     [%{id: "b"}, %{id: "a"}, %{id: "c"}]},
    {[[%{id: "a"}, %{id: "b"}], []], [%{id: "a"}, %{id: "b"}]},
    {[[], ["a"]], []}
  ]

  def elixir(items, order) do
    ids = Enum.uniq(order)
    listed = for id <- ids, item = Enum.find(items, &(&1.id == id)), item != nil, do: item

    {ordered, _} =
      Enum.map_reduce(items, listed, fn item, rest ->
        if item.id in ids, do: {hd(rest), tl(rest)}, else: {item, rest}
      end)

    ordered
  end

  def typescript,
    do: ~S"""
    <T extends { id: string }>(items: readonly T[], order: readonly string[]): T[] => {
      const ids = [...new Set(order)];
      const listed = ids.flatMap((id) => items.filter((item) => item.id === id).slice(0, 1));
      let k = 0;
      return items.map((item) => (ids.includes(item.id) ? (listed[k++] as T) : item));
    }
    """
end
