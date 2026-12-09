defmodule Pyro.Test.Extension do
  @moduledoc false
  # A template extension for the tests of `Pyro.Template.Extension`, and
  # the exemplar `Pyro.Exemplars.WithExtension`:
  #
  #   * `:t-greet={name}` on a nested component fills its `text` prop with
  #     `"Hello, " <> name` (a node rewritten by `check`);
  #   * `:t-as="count"` declares the template-wide binding `count`, an
  #     integer signal in Solid (setup, an import and an accessor);
  #   * `:t-keymap="..."` on an element is a custom syntax
  #     (`Pyro.Test.Extension.KeymapSyntax`), lowered in Solid to a table
  #     and the element's `aria-keyshortcuts`;
  #   * `:t-loud` is a flag that binds `level` for the element's subtree.
  #
  # Only `:t-greet` lowers to LiveView.
  use Pyro.Template.Extension

  @impl true
  def prefix, do: "t"

  alias Pyro.Template.{Component, Element}

  @impl true
  def directives do
    [
      greet: [on: [:component], doc: "Fills `text` with a greeting."],
      as: [
        syntax: Pyro.Test.Extension.NameSyntax,
        on: [:element, :component, :slot_entry],
        doc: "Declares a counter for the whole template."
      ],
      keymap: [syntax: Pyro.Test.Extension.KeymapSyntax, on: [:element], doc: "Keys and actions."],
      loud: [syntax: :flag, on: [:element], doc: "Binds `level` inside the element."]
    ]
  end

  @impl true
  def prepare(directives, _env) do
    names = for {%Directive{name: :as} = d, _node} <- directives, do: d

    errors =
      names
      |> Enum.group_by(& &1.value)
      |> Enum.flat_map(fn {name, [_ | again]} ->
        for d <- again,
            do: %{line: d.line, column: d.column, message: "`#{name}` is declared twice."}
      end)

    if errors == [],
      do: {:ok, Map.new(names, &{&1.value, :integer})},
      else: {:error, errors}
  end

  @impl true
  def check(%Directive{name: :greet, value: %Expr{} = e}, %Component{} = node, env) do
    with :ok <- unset(node, "text", e),
         {:ok, _typed} <- string(e, env, "`:t-greet` takes a string") do
      meta = [line: e.line, column: e.column]
      value = %{e | quoted: {:<>, meta, ["Hello, ", e.quoted]}, typed: nil}
      attr = %Attr{name: "text", value: value, line: e.line, column: e.column}
      {:ok, %{node | attrs: node.attrs ++ [attr]}}
    else
      {:error, error} -> {:error, [error]}
    end
  end

  def check(%Directive{name: :keymap, value: keymap} = d, %Element{} = node, env) do
    {entries, errors} = Enum.map_reduce(keymap.entries, [], &check_entry(&1, &2, env))

    if errors == [],
      do: {:ok, Extension.put(node, %{d | value: %{keymap | entries: entries}})},
      else: {:error, Enum.reverse(errors)}
  end

  def check(%Directive{name: :loud}, node, _env) do
    attr = %Attr{
      name: "data-loud",
      value: {:string, "true"},
      line: node.line,
      column: node.column
    }

    {:ok, %{node | attrs: node.attrs ++ [attr]}, %{level: :integer}}
  end

  def check(_directive, node, _env), do: {:ok, node}

  defp unset(node, name, e) do
    if Enum.any?(node.attrs, &(&1.name == name)),
      do: {:error, error(e, "`:t-greet` fills `#{name}`; remove `#{name}=...`.")},
      else: :ok
  end

  # The action has any type; each hole of the help is a string.
  defp check_entry(entry, errors, env) do
    {action, errors} =
      case Types.type_expr(entry.action, env) do
        {:ok, action} -> {action, errors}
        {:error, error} -> {entry.action, [error | errors]}
      end

    {help, errors} =
      Enum.map_reduce(entry.help, errors, fn
        {:expr, e}, errors ->
          case string(e, env, "`{#{e.source}}` in a keymap's help is not a string") do
            {:ok, e} -> {{:expr, e}, errors}
            {:error, error} -> {{:expr, e}, [error | errors]}
          end

        text, errors ->
          {text, errors}
      end)

    {%{entry | action: action, help: help}, errors}
  end

  defp string(e, env, message) do
    with {:ok, %Expr{typed: typed} = e} <- Types.type_expr(e, env) do
      case Types.type_of(typed) do
        :string -> {:ok, e}
        type -> {:error, error(e, "#{message}: it is #{Types.show(type)}.")}
      end
    end
  end

  defp error(e, message), do: %{line: e.line, column: e.column, message: message}

  @impl true
  def bound(
        :solid,
        %Directive{name: :as, value: name}
      ),
      do: %{name => Pyro.IR.Names.camel(name)}

  def bound(_target, _directive), do: %{}

  @impl true
  def lower(_target, %Directive{name: :greet}, node, _ctx), do: %{node: node}

  def lower(:solid, %Directive{name: :as, value: name}, _node, _ctx) do
    js = Pyro.IR.Names.camel(name)
    setter = "set" <> Pyro.IR.Names.pascal(name)

    %{
      setup: ["const [#{js}, #{setter}] = pyroCreateSignal(0);", "void #{setter};"],
      imports: [~s(import { createSignal } from "solid-js";)]
    }
  end

  def lower(:solid, %Directive{name: :keymap, value: keymap} = d, node, ctx) do
    rows =
      for entry <- keymap.entries,
          do:
            "  { keys: #{Jason.encode!(entry.keys)}, run: () => #{ctx.ts.(entry.action)}, help: #{help_ts(entry.help, ctx)} },"

    keys = Enum.map_join(keymap.entries, " ", & &1.keys)

    attr = %Attr{
      name: "aria-keyshortcuts",
      value: {:string, keys},
      line: d.line,
      column: d.column
    }

    %{
      setup: ["const keymap#{d.line} = ["] ++ rows ++ ["];", "void keymap#{d.line};"],
      node: %{node | attrs: node.attrs ++ [attr]}
    }
  end

  def lower(:solid, %Directive{name: :loud}, node, _ctx), do: %{node: node}

  def lower(_target, _directive, _node, _ctx), do: :unsupported

  defp help_ts([], _ctx), do: ~s("")

  defp help_ts(parts, ctx) do
    Enum.map_join(parts, " + ", fn
      {:text, text} -> Jason.encode!(text)
      {:expr, e} -> ctx.ts.(e)
    end)
  end
end

defmodule Pyro.Test.Extension.NameSyntax do
  @moduledoc false
  # `:t-as="count"`: one snake_case name.
  use Pyro.Template.Syntax

  @impl true
  def parse([{:text, text, pos}], ctx) do
    name = String.trim(text)

    if Regex.match?(~r/^[a-z][a-z0-9_]*$/, name) do
      {:ok, String.to_atom(name)}
    else
      lead = byte_size(text) - byte_size(String.trim_leading(text))

      {:error, "`#{name}` is not a name: use snake_case.",
       Syntax.position(ctx, pos.offset + lead)}
    end
  end

  def parse(_parts, ctx), do: {:error, "`:t-as` takes one name.", Syntax.position(ctx, 0)}

  @impl true
  def format(name, _opts), do: [Atom.to_string(name)]

  @impl true
  def highlight(text) do
    case Regex.run(~r/[a-z][a-z0-9_]*/, text, return: :index) do
      [{at, len}] -> [{at, at + len, "variable"}]
      nil -> []
    end
  end
end

defmodule Pyro.Test.Extension.KeymapSyntax do
  @moduledoc false
  # `:t-keymap="..."`: one binding per line, `Keys -> action  # help`. The
  # action is a Pyro expression in place; the help is text with `{...}`
  # holes.
  use Pyro.Template.Syntax

  @impl true
  def parse(parts, ctx) do
    case outside_help(parts, ctx) do
      nil -> entries(parts, ctx)
      pos -> {:error, "A `{...}` goes in the help, after `#`.", Map.take(pos, [:line, :column])}
    end
  end

  # The position of the first hole that is not in a help.
  defp outside_help(parts, ctx) do
    Enum.find_value(parts, fn
      {:expr, _, pos} -> if not in_help?(ctx.text, pos.offset), do: pos
      _ -> nil
    end)
  end

  defp in_help?(text, offset) do
    line_start =
      case :binary.matches(binary_part(text, 0, offset), "\n") do
        [] -> 0
        matches -> matches |> List.last() |> elem(0) |> Kernel.+(1)
      end

    String.contains?(binary_part(text, line_start, offset - line_start), "#")
  end

  defp entries(parts, ctx) do
    text = ctx.text

    lines =
      Regex.scan(~r/[^\n]+/, text, return: :index)
      |> Enum.map(fn [{at, len}] -> {at, at + len} end)
      |> Enum.reject(fn {a, b} -> String.trim(binary_part(text, a, b - a)) == "" end)

    Enum.reduce_while(lines, {:ok, []}, fn {a, b}, {:ok, acc} ->
      case entry(text, a, b, parts, ctx) do
        {:ok, entry} -> {:cont, {:ok, [entry | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, %{entries: Enum.reverse(entries)}}
      error -> error
    end
  end

  defp entry(text, a, b, parts, ctx) do
    line = binary_part(text, a, b - a)

    case :binary.match(line, "->") do
      :nomatch ->
        lead = byte_size(line) - byte_size(String.trim_leading(line))
        {:error, "A keymap line is `Keys -> action  # help`.", Syntax.position(ctx, a + lead)}

      {arrow, 2} ->
        keys = line |> binary_part(0, arrow) |> String.trim()
        from = a + arrow + 2
        stop = Syntax.expr_end(text, from, [?#, ?\n])
        stop = min(stop, b)

        with {:ok, action} <- Syntax.expr(ctx, from, binary_part(text, from, stop - from)) do
          help = if stop < b, do: help(parts, stop + 1, b), else: []
          {:ok, %{keys: keys, action: action, help: help}}
        end
    end
  end

  # The help's parts between two offsets, the text trimmed.
  defp help(parts, from, to) do
    parts
    |> Enum.flat_map(fn
      {:text, t, pos} ->
        a = max(from, pos.offset)
        b = min(to, pos.offset + byte_size(t))
        if a < b, do: [{:text, binary_part(t, a - pos.offset, b - a)}], else: []

      {:expr, e, pos} ->
        if pos.offset >= from and pos.offset < to, do: [{:expr, e}], else: []
    end)
    |> trim()
  end

  defp trim(parts) do
    parts
    |> trim_edge(&String.trim_leading/1)
    |> Enum.reverse()
    |> trim_edge(&String.trim_trailing/1)
    |> Enum.reverse()
  end

  defp trim_edge([{:text, t} | rest], fun) do
    case fun.(t) do
      "" -> rest
      t -> [{:text, t} | rest]
    end
  end

  defp trim_edge(parts, _fun), do: parts

  @impl true
  def format(%{entries: entries}, opts) do
    entries = Enum.map(entries, &Map.put(&1, :run, Syntax.format_expr(&1.action, opts)))
    keys = entries |> Enum.map(&String.length(&1.keys)) |> Enum.max(fn -> 0 end)
    actions = entries |> Enum.map(&String.length(&1.run)) |> Enum.max(fn -> 0 end)

    Enum.map(entries, fn e ->
      head = String.pad_trailing(e.keys, keys) <> " -> "

      case e.help do
        [] ->
          head <> e.run

        help ->
          text =
            Enum.map_join(help, fn
              {:text, t} -> t
              {:expr, e} -> Syntax.hole(e, opts)
            end)

          head <> String.pad_trailing(e.run, actions) <> "  # " <> text
      end
    end)
  end

  @impl true
  def highlight(text) do
    Regex.scan(~r/[^\n]+/, text, return: :index)
    |> Enum.flat_map(fn [{a, len}] -> line_tokens(binary_part(text, a, len), a) end)
  end

  defp line_tokens(line, at) do
    case :binary.match(line, "->") do
      :nomatch ->
        []

      {arrow, 2} ->
        keys =
          Regex.scan(~r/[A-Za-z0-9]+|\+/, binary_part(line, 0, arrow), return: :index)
          |> Enum.map(fn [{a, len}] ->
            scope = if binary_part(line, a, len) == "+", do: "operator", else: "constant"
            {at + a, at + a + len, scope}
          end)

        stop = Syntax.expr_end(line, arrow + 2, [?#])
        action = binary_part(line, arrow + 2, stop - arrow - 2)
        lead = byte_size(action) - byte_size(String.trim_leading(action))
        size = byte_size(String.trim(action))

        keys ++
          [{at + arrow, at + arrow + 2, "operator"}] ++
          if(size > 0,
            do: [{at + arrow + 2 + lead, at + arrow + 2 + lead + size, :elixir}],
            else: []
          ) ++
          if(stop < byte_size(line), do: [{at + stop, at + byte_size(line), "comment"}], else: [])
    end
  end
end
