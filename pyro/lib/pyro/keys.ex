defmodule Pyro.Keys do
  @moduledoc """
  Keys, as Pyro's `:keys` and `:shortcut` directives write them
  (`Pyro.Keys.Extension`).

  A key is a name of `KeyboardEvent.key` (`PageDown`, `Enter`, `a`, `/`),
  after its modifiers, joined by `+`: `Shift+PageDown`, `Mod+K`. The
  modifiers are `Shift`, `Alt`, `Ctrl`, `Meta` and `Mod` (Cmd on macOS,
  Ctrl elsewhere). `InlineStart`, `InlineEnd`, `BlockStart` and `BlockEnd`
  are the arrows that follow the writing direction (Left is `InlineEnd`
  right to left). `Space` is the space bar, and `Plus` the `+` key.

  A space between keys is a sequence (`G B`: G, then B), and `|` separates
  alternatives (`Mod+K | /`).

      iex> {:ok, keys} = Pyro.Keys.parse("Mod+K | G  b")
      iex> Pyro.Keys.text(keys)
      "Mod+K | G B"
      iex> Pyro.Keys.aria(keys)
      "Control+K"
  """

  @typedoc "A key with its modifiers: `%{key: \"PageDown\", mods: [:shift]}`."
  @type combo :: %{key: String.t(), mods: [atom()]}

  @typedoc "Alternatives, each a sequence of keys."
  @type t :: [[combo()]]

  # The modifiers, in the order that the text writes them.
  @mods [mod: "Mod", ctrl: "Ctrl", meta: "Meta", alt: "Alt", shift: "Shift"]
  @mod_names Map.new(@mods, fn {atom, name} -> {String.downcase(name), atom} end)

  @named ~w(Enter Escape Tab Backspace Delete Insert Home End PageUp PageDown
            ArrowUp ArrowDown ArrowLeft ArrowRight InlineStart InlineEnd BlockStart BlockEnd
            Space Plus ContextMenu
            F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12)

  @logical %{
    "BlockStart" => "ArrowUp",
    "BlockEnd" => "ArrowDown"
  }

  @doc "The names of the keys that are not one character."
  def named, do: @named

  @doc """
  Parses keys: alternatives (`|`) of sequences (spaces) of keys with
  their modifiers. Returns `{:ok, keys}` or `{:error, message}`.
  """
  def parse(text) when is_binary(text) do
    alternatives = text |> String.split("|") |> Enum.map(&String.trim/1)

    cond do
      String.trim(text) == "" ->
        {:error, "Keys are missing: write a key, such as `N` or `Mod+K`."}

      "" in alternatives ->
        {:error,
         "`#{String.trim(text)}` has an empty alternative: write a key on each side of `|`."}

      true ->
        all(alternatives, &sequence/1)
    end
  end

  defp sequence(alt), do: alt |> String.split(~r/\s+/, trim: true) |> all(&combo/1)

  # `fun` of each item, `{:ok, results}`, or the first error.
  defp all(items, fun) do
    items
    |> Enum.reduce_while({:ok, []}, fn item, {:ok, acc} ->
      case fun.(item) do
        {:ok, value} -> {:cont, {:ok, [value | acc]}}
        error -> {:halt, error}
      end
    end)
    |> then(fn
      {:ok, values} -> {:ok, Enum.reverse(values)}
      error -> error
    end)
  end

  @doc "Parses one key with its modifiers (`Shift+PageDown`)."
  def combo(word) when is_binary(word) do
    # `+` alone, or a trailing `++`, is the plus key.
    {mod_words, key} =
      case String.split(word, "+") do
        [single] -> {[], single}
        parts -> {Enum.drop(parts, -1), List.last(parts)}
      end

    with {:ok, mods} <- mods(mod_words, word),
         {:ok, key} <- key(key, word) do
      {:ok, %{key: key, mods: Enum.sort_by(Enum.uniq(mods), &order/1)}}
    end
  end

  defp mods(words, word) do
    Enum.reduce_while(words, {:ok, []}, fn w, {:ok, acc} ->
      case Map.fetch(@mod_names, String.downcase(w)) do
        {:ok, m} ->
          {:cont, {:ok, [m | acc]}}

        :error when w == "" ->
          {:halt, {:error, "`#{word}` has an empty key: write `Plus` for the + key."}}

        :error ->
          {:halt,
           {:error,
            "`#{w}` in `#{word}` is not a modifier. The modifiers are Shift, Alt, Ctrl, Meta and Mod."}}
      end
    end)
  end

  defp key("", word), do: {:error, "`#{word}` has no key after its modifiers."}

  defp key(key, word) do
    cond do
      String.length(key) == 1 ->
        {:ok, if(key =~ ~r/^[a-z]$/, do: String.upcase(key), else: key)}

      named = Enum.find(@named, &(String.downcase(&1) == String.downcase(key))) ->
        {:ok, named}

      Map.has_key?(@mod_names, String.downcase(key)) ->
        {:error, "`#{word}` ends with a modifier: put a key after it, such as `#{key}+K`."}

      true ->
        {:error, "`#{key}` is not a key name#{suggest(key)}. #{names_hint()}"}
    end
  end

  defp suggest(key) do
    best = Enum.max_by(@named, &String.jaro_distance(String.downcase(&1), String.downcase(key)))

    if String.jaro_distance(String.downcase(best), String.downcase(key)) > 0.75,
      do: " (did you mean `#{best}`?)",
      else: ""
  end

  defp names_hint,
    do:
      "A key is one character (`N`, `/`) or a name of `KeyboardEvent.key`, such as `Enter`, `Escape`, `PageDown`, `ArrowUp`, `F2`, or `InlineStart` for the arrow that follows the writing direction."

  defp order(m), do: Enum.find_index(@mods, fn {atom, _} -> atom == m end)

  @doc "The keys as text, the canonical form (`Mod+K | G B`)."
  def text(keys) when is_list(keys),
    do: Enum.map_join(keys, " | ", fn seq -> Enum.map_join(seq, " ", &combo_text/1) end)

  @doc "One key as text (`Shift+PageDown`)."
  def combo_text(%{key: key, mods: mods}),
    do: Enum.map_join(mods, "", &(Keyword.fetch!(@mods, &1) <> "+")) <> key

  @doc """
  The `aria-keyshortcuts` value of keys: the alternatives that are one key
  (a sequence has no ARIA form), `Mod` as `Control`; nil when none is.
  """
  def aria(keys) do
    case for([%{} = c] <- keys, do: aria_combo(c)) do
      [] -> nil
      list -> Enum.join(list, " ")
    end
  end

  defp aria_combo(%{key: key, mods: mods}) do
    names = %{mod: "Control", ctrl: "Control", meta: "Meta", alt: "Alt", shift: "Shift"}

    key =
      case key do
        "Space" -> "Space"
        "Plus" -> "+"
        "InlineStart" -> "ArrowLeft"
        "InlineEnd" -> "ArrowRight"
        other -> Map.get(@logical, other, other)
      end

    ((mods |> Enum.map(&Map.fetch!(names, &1)) |> Enum.uniq()) ++ [key])
    |> Enum.join("+")
  end

  @doc """
  True when two keys can be one press: `InlineStart` is Left or Right,
  `Mod` is Ctrl or Meta, a letter either case.

      iex> {:ok, a} = Pyro.Keys.combo("Mod+K")
      iex> {:ok, b} = Pyro.Keys.combo("Ctrl+K")
      iex> Pyro.Keys.overlap?(a, b)
      true
  """
  def overlap?(a, b), do: not MapSet.disjoint?(presses(a), presses(b))

  # The concrete presses of a key: `{key, mods}`.
  defp presses(%{key: key, mods: mods}) do
    keys =
      case key do
        k when k in ["InlineStart", "InlineEnd"] -> ["ArrowLeft", "ArrowRight"]
        k -> [Map.get(@logical, k, k)]
      end

    mod_sets =
      if :mod in mods,
        do: [[:ctrl | mods -- [:mod]], [:meta | mods -- [:mod]]],
        else: [mods]

    MapSet.new(for k <- keys, m <- mod_sets, do: {k, Enum.sort(Enum.uniq(m))})
  end

  @doc """
  True when a key is one printable character without Ctrl, Meta, Alt or
  Mod: it would type text, so it never fires in a text input (and WCAG
  2.1.4 asks that the user can turn it off or change it).
  """
  def printable?(%{key: key, mods: mods}),
    do: (String.length(key) == 1 or key in ["Space", "Plus"]) and mods -- [:shift] == []

  @doc """
  The TypeScript condition that a `KeyboardEvent` named `event` (by
  default `e`) is one key (`%{key:, mods:}`). A letter matches either
  case; a character other than a letter ignores Shift unless the key names
  it (`?` is Shift+/ on many layouts). `InlineStart` and `InlineEnd` read
  the direction of `element`, a TypeScript or JavaScript expression (by
  default `e.currentTarget`).
  """
  def ts_match(combo, element \\ nil, event \\ "e")

  def ts_match(%{key: key, mods: mods}, element, ev) do
    element = element || "#{ev}.currentTarget as Element"
    Enum.join([key_test(key, element, ev) | mod_tests(key, mods, ev)], " && ")
  end

  defp key_test("Space", _, ev), do: ~s(#{ev}.key === " ")
  defp key_test("Plus", _, ev), do: ~s(#{ev}.key === "+")
  defp key_test("InlineStart", el, ev), do: direction_test(el, ev, "ArrowRight", "ArrowLeft")
  defp key_test("InlineEnd", el, ev), do: direction_test(el, ev, "ArrowLeft", "ArrowRight")

  defp key_test(<<c::utf8>> = one, _, ev) when c in ?A..?Z,
    do: ~s|#{ev}.key.toLowerCase() === #{Jason.encode!(String.downcase(one))}|

  defp key_test(other, _, ev),
    do: ~s(#{ev}.key === #{Jason.encode!(Map.get(@logical, other, other))})

  defp direction_test(el, ev, rtl, ltr),
    do:
      ~s|#{ev}.key === (globalThis.getComputedStyle(#{el}).direction === "rtl" ? "#{rtl}" : "#{ltr}")|

  defp mod_tests(key, mods, ev) do
    platform =
      if :mod in mods,
        do: [
          "(/Mac|iP(hone|ad|od)/.test(globalThis.navigator.platform) ? #{ev}.metaKey && !#{ev}.ctrlKey : #{ev}.ctrlKey && !#{ev}.metaKey)"
        ],
        else: [flag("ctrlKey", :ctrl in mods, ev), flag("metaKey", :meta in mods, ev)]

    platform ++ [flag("altKey", :alt in mods, ev)] ++ shift_test(key, mods, ev)
  end

  defp flag(name, true, ev), do: "#{ev}." <> name
  defp flag(name, false, ev), do: "!#{ev}." <> name

  # A character other than a letter ignores Shift unless the key names it.
  defp shift_test(key, mods, ev) do
    if String.length(key) == 1 and not (key =~ ~r/^[A-Z]$/) and :shift not in mods,
      do: [],
      else: [flag("shiftKey", :shift in mods, ev)]
  end
end
