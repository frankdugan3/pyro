defmodule Pyro.Keys.Binding do
  @moduledoc """
  One line of a `:keys` keymap: `keys [when condition] -> action  # help`.
  `keys` are `Pyro.Keys` alternatives (`F2 | Enter`), a key that fires
  only on the element itself marked `self: true` (`Enter.self`); `text`
  the keys as text (canonical, without `.self`), `when` an expression or
  nil, `action` the expression that runs (an `emit(...)`, an action or a
  `controller(...)`), `help` the text after `#`, or nil. `pass` is true
  when the action ends with `|> pass()`: the key runs it and goes on, its
  default not prevented (`Pyro.Keys.Extension` sets it).
  """
  defstruct [:keys, :text, :when, :action, :help, :line, :column, pass: false]
end

defmodule Pyro.Keys.KeymapSyntax do
  @moduledoc """
  The syntax of `:keys`, the widget keys of an element (`Pyro.Keys.Extension`):
  a keymap, one binding per line.

      <button :part="day-button" :keys="
        PageDown       -> emit(:date_change, date: date_add_months(day.date, 1))   # Next month
        Shift+PageDown -> emit(:date_change, date: date_add_months(day.date, 12))  # Next year
      ">

  A line is `keys -> action`, with `|` between alternative keys, an
  optional `when condition` before `->`, and the help after `#`. The
  condition and the action are Pyro expressions, parsed in place. A line
  that starts with `#` is a comment.

  A key with `.self` (`Enter.self`) fires only when it is pressed on the
  element itself, not on an element inside it. An action that ends with
  `|> pass()` runs and lets the key go on (its default is not prevented),
  to the element's other handlers, such as `active_descendant`'s, and to
  the browser:

      <ul :part="list" :keys="
        Shift+ArrowDown -> controller(:select_next) |> pass()
        F2.self         -> emit(:edit)
      ">
  """
  use Pyro.Template.Syntax

  alias Pyro.Keys.Binding

  @impl true
  def parse(_parts, ctx) do
    text = ctx.text

    text
    |> lines()
    |> Enum.reject(fn {a, b} ->
      line = String.trim(binary_part(text, a, b - a))
      line == "" or String.starts_with?(line, "#")
    end)
    |> Enum.reduce_while({:ok, []}, fn {a, b}, {:ok, acc} ->
      case binding(text, a, b, ctx) do
        {:ok, binding} -> {:cont, {:ok, [binding | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, []} -> {:error, "`:keys` has no binding: write `Key -> action`.", at(ctx, 0)}
      {:ok, bindings} -> {:ok, %{bindings: Enum.reverse(bindings)}}
      error -> error
    end
  end

  # The byte ranges of the lines of the text.
  defp lines(text) do
    Regex.scan(~r/[^\n]+/, text, return: :index)
    |> Enum.map(fn [{at, len}] -> {at, at + len} end)
  end

  defp binding(text, a, b, ctx) do
    line = binary_part(text, a, b - a)
    lead = byte_size(line) - byte_size(String.trim_leading(line))

    case arrow(text, a, b) do
      nil ->
        {:error, "A line of `:keys` is `Keys -> action  # help`.", at(ctx, a + lead)}

      arrow ->
        head = binary_part(text, a, arrow - a)

        {keys_text, cond_at} =
          case :binary.match(head, " when ") do
            {w, _} -> {binary_part(head, 0, w), a + w + 6}
            :nomatch -> {head, nil}
          end

        with {:ok, keys} <- keys(keys_text, ctx, a + lead),
             {:ok, condition} <- condition(text, cond_at, arrow, ctx),
             {:ok, action, stop} <- action(text, arrow + 2, b, ctx),
             {:ok, help} <- help(text, stop, b, ctx) do
          pos = at(ctx, a + lead)

          {:ok,
           %Binding{
             keys: keys,
             text: Pyro.Keys.text(keys),
             when: condition,
             action: action,
             help: help,
             line: pos.line,
             column: pos.column
           }}
        end
    end
  end

  # The keys of a line; `Enter.self` marks its key `self: true`, a key
  # that fires only when it is pressed on the element itself.
  defp keys(text, ctx, offset) do
    alternatives = text |> String.split("|") |> Enum.map(&String.trim/1)
    selves = Enum.map(alternatives, &self_key?/1)

    plain =
      alternatives
      |> Enum.zip(selves)
      |> Enum.map_join(" | ", fn
        {alt, true} -> binary_part(alt, 0, byte_size(alt) - 5)
        {alt, false} -> alt
      end)

    case Pyro.Keys.parse(plain) do
      {:ok, keys} ->
        if Enum.any?(keys, &match?([_, _ | _], &1)),
          do:
            {:error,
             "`#{String.trim(text)}` is a sequence: a widget key is one key; a sequence is a command (`:shortcut`).",
             at(ctx, offset)},
          else:
            {:ok,
             keys
             |> Enum.zip(selves)
             |> Enum.map(fn
               {[combo], true} -> [Map.put(combo, :self, true)]
               {seq, false} -> seq
             end)}

      {:error, message} ->
        {:error, message, at(ctx, offset)}
    end
  end

  # `Enter.self`, or `..self` for the `.` key.
  defp self_key?(alt), do: String.ends_with?(alt, ".self") and byte_size(alt) > 5

  @doc """
  The keys of a binding as written: `Pyro.Keys.text/1`, with `.self` after
  a key that fires only on the element itself.
  """
  def keys_text(keys),
    do: Enum.map_join(keys, " | ", fn seq -> Enum.map_join(seq, " ", &combo_text/1) end)

  defp combo_text(%{self: true} = c), do: Pyro.Keys.combo_text(c) <> ".self"
  defp combo_text(c), do: Pyro.Keys.combo_text(c)

  defp condition(_text, nil, _arrow, _ctx), do: {:ok, nil}

  defp condition(text, from, arrow, ctx), do: in_place(text, from, arrow, ctx)

  defp action(text, from, b, ctx) do
    stop = min(Syntax.expr_end(text, from, [?#, ?\n]), b)

    with {:ok, e} <- in_place(text, from, stop, ctx), do: {:ok, e, stop}
  end

  defp help(_text, stop, b, _ctx) when stop >= b, do: {:ok, nil}

  defp help(text, stop, b, ctx) do
    help = text |> binary_part(stop + 1, b - stop - 1) |> String.trim()

    cond do
      help == "" ->
        {:ok, nil}

      String.contains?(help, "{") ->
        {:error, "The help of a key is text, without `{...}`.", at(ctx, stop)}

      true ->
        {:ok, help}
    end
  end

  # An expression between two offsets, parsed where it is.
  defp in_place(text, from, to, ctx) do
    source = binary_part(text, from, to - from)
    lead = byte_size(source) - byte_size(String.trim_leading(source))
    trimmed = String.trim(source)

    if trimmed == "",
      do: {:error, "An expression is missing here.", at(ctx, from)},
      else: Syntax.expr(ctx, from + lead, trimmed)
  end

  # The offset of the `->` of a line: the first one outside brackets and
  # strings (a condition or an action may hold `fn x -> ... end`).
  defp arrow(text, a, b), do: arrow(text, a, b, 0)

  defp arrow(_text, i, b, _depth) when i + 1 >= b, do: nil

  defp arrow(text, i, b, depth) do
    case binary_part(text, i, 2) do
      "->" when depth == 0 ->
        i

      <<c, _>> when c in [?(, ?[, ?{] ->
        arrow(text, i + 1, b, depth + 1)

      <<c, _>> when c in [?), ?], ?}] ->
        arrow(text, i + 1, b, max(depth - 1, 0))

      <<?", _>> ->
        arrow(text, skip_string(text, i + 1, b), b, depth)

      _ ->
        arrow(text, i + 1, b, depth)
    end
  end

  defp skip_string(_text, i, b) when i >= b, do: b

  defp skip_string(text, i, b) do
    case binary_part(text, i, 1) do
      "\\" -> skip_string(text, i + 2, b)
      "\"" -> i + 1
      _ -> skip_string(text, i + 1, b)
    end
  end

  defp at(ctx, offset), do: Syntax.position(ctx, offset)

  @impl true
  def format(%{bindings: bindings}, opts) do
    # A binding is one line, however long.
    opts = Keyword.put(opts, :line_length, 100_000)

    rows =
      Enum.map(bindings, fn b ->
        keys = keys_text(b.keys)
        head = if b.when, do: keys <> " when " <> Syntax.format_expr(b.when, opts), else: keys
        {head, Syntax.format_expr(b.action, opts), b.help}
      end)

    heads = rows |> Enum.map(&String.length(elem(&1, 0))) |> Enum.max(fn -> 0 end)

    actions =
      rows
      |> Enum.filter(&elem(&1, 2))
      |> Enum.map(&String.length(elem(&1, 1)))
      |> Enum.max(fn -> 0 end)

    Enum.map(rows, fn
      {head, action, nil} ->
        String.pad_trailing(head, heads) <> " -> " <> action

      {head, action, help} ->
        String.pad_trailing(head, heads) <>
          " -> " <> String.pad_trailing(action, actions) <> "  # " <> help
    end)
  end

  @impl true
  def highlight(text) do
    text
    |> lines()
    |> Enum.flat_map(fn {a, b} -> line_tokens(binary_part(text, a, b - a), a) end)
  end

  defp line_tokens(line, at) do
    trimmed = String.trim_leading(line)

    cond do
      String.starts_with?(trimmed, "#") ->
        lead = byte_size(line) - byte_size(trimmed)
        [{at + lead, at + byte_size(line), "comment"}]

      arrow = arrow(line, 0, byte_size(line)) ->
        head = binary_part(line, 0, arrow)

        {keys_end, cond_tokens} =
          case :binary.match(head, " when ") do
            {w, _} ->
              {w,
               [{at + w + 1, at + w + 5, "keyword"}] ++
                 expr_token(line, w + 6, arrow, at)}

            :nomatch ->
              {arrow, []}
          end

        stop = Syntax.expr_end(line, arrow + 2, [?#])

        key_tokens(binary_part(line, 0, keys_end), at) ++
          cond_tokens ++
          [{at + arrow, at + arrow + 2, "operator"}] ++
          expr_token(line, arrow + 2, stop, at) ++
          if(stop < byte_size(line), do: [{at + stop, at + byte_size(line), "comment"}], else: [])

      true ->
        key_tokens(line, at)
    end
  end

  defp expr_token(line, from, to, at) do
    source = binary_part(line, from, to - from)
    lead = byte_size(source) - byte_size(String.trim_leading(source))
    size = byte_size(String.trim(source))
    if size > 0, do: [{at + from + lead, at + from + lead + size, :elixir}], else: []
  end

  @doc false
  # The tokens of keys: each key a constant, `+` and `|` operators.
  def key_tokens(text, at) do
    Regex.scan(~r/[^\s+|]+|\+|\|/, text, return: :index)
    |> Enum.map(fn [{a, len}] ->
      scope = if binary_part(text, a, len) in ["+", "|"], do: "operator", else: "constant"
      {at + a, at + a + len, scope}
    end)
  end
end
