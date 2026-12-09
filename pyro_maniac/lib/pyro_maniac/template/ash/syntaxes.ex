defmodule PyroManiac.Template.Ash.ReadSyntax do
  @moduledoc """
  The syntax of `:pm-read` (`PyroManiac.Template.Ash.Query`):

      :pm-read="batches <- Batch.read where stage != :dumped sort -batch_number page {pager}"
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.Query

  @impl true
  def parse(parts, ctx), do: Query.parse(parts, ctx, :read)

  @impl true
  def format(query, opts), do: Query.format(query, opts)

  @impl true
  def highlight(text), do: Query.highlight(text)
end

defmodule PyroManiac.Template.Ash.GetSyntax do
  @moduledoc """
  The syntax of `:pm-get` (`PyroManiac.Template.Ash.Query`), a source and an
  optional `where`:

      :pm-get="batch <- Batch.read where id == {id}"
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.Query

  @impl true
  def parse(parts, ctx), do: Query.parse(parts, ctx, :get)

  @impl true
  def format(query, opts), do: Query.format(query, opts)

  @impl true
  def highlight(text), do: Query.highlight(text)
end

defmodule PyroManiac.Template.Ash.To do
  @moduledoc """
  A link's target (`:pm-to`): the target component with its route params, and
  after `with` the values of the target's components, by their `:pm-bind`
  names, in the `where` syntax of a read:

      :pm-to="BatchPage(id: {b.id})"
      :pm-to="QualityTestsPage with f.batch_id == {b.id}"

  `target` is the alias as written (`["BatchPage"]`), `module` the alias
  expanded by the template module's `alias`es, `params` the route params
  (`[{name, value}]`, values as in `PyroManiac.Template.Ash.Query`), `with`
  nil or a condition. `check` fills `resolved`.

  A path is a route of the server, not of the app (`:pm-to="/sign-out"`):
  `server` is the path, and the link loads it in full, past the app's
  router.
  """
  defstruct [:target, :module, :at, :with, :resolved, :server, params: []]
end

defmodule PyroManiac.Template.Ash.ToSyntax do
  @moduledoc "The syntax of `:pm-to` (`PyroManiac.Template.Ash.To`)."
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.{Query, To}

  @impl true
  # A route of the server: a path, with no holes (`:pm-to="/sign-out"`).
  def parse([{:text, text, _pos}] = parts, ctx) when is_binary(text) do
    case String.trim(text) do
      "/" <> _ = path -> server_path(path, ctx)
      _ -> parse_target(parts, ctx)
    end
  end

  def parse(parts, ctx), do: parse_target(parts, ctx)

  defp server_path(path, ctx) do
    if Regex.match?(~r{^/[A-Za-z0-9_\-./~]*$}, path),
      do: {:ok, %To{server: path, at: Syntax.position(ctx, 0)}},
      else:
        {:error,
         "A route of the server is a path without spaces or values: `:pm-to=\"/sign-out\"`.",
         Syntax.position(ctx, 0)}
  end

  defp parse_target(parts, ctx) do
    state = Query.state(parts, ctx)

    case state.tokens do
      [{:alias, _, start, _} | _] = tokens ->
        {target, rest} = segments(tokens, [])
        {params, rest} = params(rest, state)

        {with, rest} =
          case rest do
            [{:name, "with", _, _} | rest] -> Query.condition(rest, state)
            rest -> {nil, rest}
          end

        case rest do
          [] ->
            {:ok,
             %To{
               target: target,
               module: Syntax.module(ctx, target),
               at: Query.pos(state, start),
               params: params,
               with: with
             }}

          [t | _] ->
            Query.fail("A link is `Page(param: {value}) with f.field == {value}`.", t)
        end

      [t | _] ->
        Query.fail("A link names its target component: `BatchPage(id: {b.id})`.", t)

      [] ->
        Query.fail("A link names its target component: `BatchPage(id: {b.id})`.", 0)
    end
  catch
    {:syntax, message, offset} -> {:error, message, Syntax.position(ctx, offset)}
  end

  defp segments([{:alias, a, _, _}, {:punct, ".", _, _}, {:alias, _, _, _} = next | rest], acc),
    do: segments([next | rest], [a | acc])

  defp segments([{:alias, a, _, _} | rest], acc), do: {Enum.reverse([a | acc]), rest}

  defp params([{:punct, "(", _, _}, {:punct, ")", _, _} | rest], _state), do: {[], rest}

  defp params([{:punct, "(", start, _} | rest], state), do: params(rest, state, [], start)
  defp params(rest, _state), do: {[], rest}

  defp params([{:key, key, _, _} | rest], state, acc, start) do
    {value, rest} = Query.value(rest, state)
    acc = [{String.to_atom(key), value} | acc]

    case rest do
      [{:punct, ",", _, _} | rest] -> params(rest, state, acc, start)
      [{:punct, ")", _, _} | rest] -> {Enum.reverse(acc), rest}
      _ -> Query.fail("This `(` has no matching `)`.", start)
    end
  end

  defp params([t | _], _state, _acc, _start),
    do: Query.fail("A route param is named: `id: {b.id}`.", t)

  defp params([], _state, _acc, start), do: Query.fail("This `(` has no matching `)`.", start)

  @impl true
  def format(%To{server: path}, _opts) when is_binary(path), do: [path]

  def format(%To{} = to, opts) do
    params =
      case to.params do
        [] ->
          ""

        ps ->
          "(" <>
            Enum.map_join(ps, ", ", fn {k, v} -> "#{k}: #{Query.format_value(v, opts)}" end) <>
            ")"
      end

    with = if to.with, do: " with " <> Query.format_condition(to.with, opts, 0), else: ""
    [Enum.join(to.target, ".") <> params <> with]
  end

  @impl true
  def highlight(text), do: Query.highlight(text)
end

defmodule PyroManiac.Template.Ash.OpenSyntax do
  @moduledoc "The syntax of `:pm-open-in`: `page`, `modal` or `drawer`."
  use Pyro.Template.Syntax

  @values ~w(page modal drawer)

  @impl true
  def parse([{:text, text, pos}], ctx) do
    value = String.trim(text)

    if value in @values do
      {:ok, String.to_atom(value)}
    else
      lead = byte_size(text) - byte_size(String.trim_leading(text))

      {:error, "`:pm-open-in` is `page`, `modal` or `drawer`, not `#{value}`.",
       Syntax.position(ctx, pos.offset + lead)}
    end
  end

  def parse(_parts, ctx),
    do: {:error, "`:pm-open-in` is `page`, `modal` or `drawer`.", Syntax.position(ctx, 0)}

  @impl true
  def format(value, _opts), do: [Atom.to_string(value)]

  @impl true
  def highlight(text) do
    case Regex.run(~r/[a-z]+/, text, return: :index) do
      [{at, len}] -> [{at, at + len, "keyword"}]
      nil -> []
    end
  end
end

defmodule PyroManiac.Template.Ash.WordSyntax do
  @moduledoc false
  # A value of one word from a fixed list, or a name.

  alias Pyro.Template.Syntax

  @doc false
  def parse([{:text, text, pos}], ctx, check) do
    value = String.trim(text)
    lead = byte_size(text) - byte_size(String.trim_leading(text))

    case check.(value) do
      {:ok, v} -> {:ok, v}
      {:error, message} -> {:error, message, Syntax.position(ctx, pos.offset + lead)}
    end
  end

  def parse(_parts, ctx, check) do
    {:error, message} = check.("")
    {:error, message, Syntax.position(ctx, 0)}
  end

  @doc false
  def highlight(text, scope) do
    case Regex.run(~r/[A-Za-z_][A-Za-z0-9_]*/, text, return: :index) do
      [{at, len}] -> [{at, at + len, scope}]
      nil -> []
    end
  end
end

defmodule PyroManiac.Template.Ash.BindSyntax do
  @moduledoc """
  The syntax of `:pm-bind`: the name that binds a component's values in
  the whole template, `:pm-bind="f"`.
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.WordSyntax

  @impl true
  def parse(parts, ctx) do
    WordSyntax.parse(parts, ctx, fn value ->
      if Regex.match?(~r/^[a-z][a-z0-9_]*$/, value),
        do: {:ok, String.to_atom(value)},
        else:
          {:error,
           "`:pm-bind` is a name in lower case, such as `:pm-bind=\"f\"`#{if value != "", do: ", not `#{value}`", else: ""}."}
    end)
  end

  @impl true
  def format(name, _opts), do: [Atom.to_string(name)]

  @impl true
  def highlight(text), do: WordSyntax.highlight(text, "variable")
end

defmodule PyroManiac.Template.Ash.ChoiceSyntax do
  @moduledoc false
  # `:pm-visibility` and `:pm-draft`: one word of a list.
  @doc "The values as text: `` `a`, `b` or `c` ``."
  def choices(values) do
    {init, [last]} = values |> Enum.map(&"`#{&1}`") |> Enum.split(-1)
    if init == [], do: last, else: Enum.join(init, ", ") <> " or " <> last
  end

  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      use Pyro.Template.Syntax

      alias PyroManiac.Template.Ash.WordSyntax

      @values Keyword.fetch!(opts, :values)
      @directive Keyword.fetch!(opts, :directive)

      @impl true
      def parse(parts, ctx) do
        WordSyntax.parse(parts, ctx, fn value ->
          if value in @values,
            do: {:ok, String.to_atom(value)},
            else:
              {:error,
               "`:pm-#{@directive}` is #{PyroManiac.Template.Ash.ChoiceSyntax.choices(@values)}#{if value != "", do: ", not `#{value}`", else: ""}."}
        end)
      end

      @impl true
      def format(value, _opts), do: [Atom.to_string(value)]

      @impl true
      def highlight(text), do: WordSyntax.highlight(text, "keyword")
    end
  end
end

defmodule PyroManiac.Template.Ash.VisibilitySyntax do
  @moduledoc "The syntax of `:pm-visibility`: `always`, `default` or `optional`."
  use PyroManiac.Template.Ash.ChoiceSyntax,
    directive: :visibility,
    values: ~w(always default optional)
end

defmodule PyroManiac.Template.Ash.DraftSyntax do
  @moduledoc "The syntax of `:pm-draft`: `recover`, `guard` or `discard`."
  use PyroManiac.Template.Ash.ChoiceSyntax, directive: :draft, values: ~w(recover guard discard)
end

defmodule PyroManiac.Template.Ash.DurationSyntax do
  @moduledoc """
  The syntax of `:pm-edit-idle`: a whole number and a unit, `s`, `m` or
  `h` (`90s`, `30m`, `1h`). The value is the duration in milliseconds.
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.WordSyntax

  @units %{"s" => 1_000, "m" => 60_000, "h" => 3_600_000}

  @impl true
  def parse(parts, ctx) do
    WordSyntax.parse(parts, ctx, fn value ->
      case Regex.run(~r/^([1-9][0-9]*)(s|m|h)$/, value) do
        [_, n, unit] ->
          {:ok, String.to_integer(n) * @units[unit]}

        nil ->
          {:error,
           "`:pm-edit-idle` is a duration: a whole number and `s`, `m` or `h` (`30m`)#{if value != "", do: ", not `#{value}`", else: ""}."}
      end
    end)
  end

  @impl true
  def format(ms, _opts) do
    {unit, size} =
      Enum.find([{"h", 3_600_000}, {"m", 60_000}], {"s", 1_000}, fn {_, size} ->
        rem(ms, size) == 0
      end)

    ["#{div(ms, size)}#{unit}"]
  end

  @impl true
  def highlight(text) do
    case Regex.run(~r/[0-9]+[smh]?/, text, return: :index) do
      [{at, len}] -> [{at, at + len, "number"}]
      nil -> []
    end
  end
end

defmodule PyroManiac.Template.Ash.WhereSyntax do
  @moduledoc """
  The syntax of a search's `:pm-where` (`<:search>` of a FilterBar): a
  condition in the `where` syntax of a read
  (`PyroManiac.Template.Ash.Query`), where `{input}` is the text that the
  user types:

      :pm-where="contains(batch_number, {input})"
      :pm-where="late? == true"
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.Query

  @impl true
  def parse(parts, ctx) do
    state = Query.state(parts, ctx)
    {condition, rest} = Query.condition(state.tokens, state)

    case rest do
      [] ->
        {:ok, condition}

      [t | _] ->
        Query.fail("A search's `:pm-where` is one condition, joined by `and` and `or`.", t)
    end
  catch
    {:syntax, message, offset} -> {:error, message, Syntax.position(ctx, offset)}
  end

  @impl true
  def format(condition, opts), do: [Query.format_condition(condition, opts, 0)]

  @impl true
  def highlight(text), do: Query.highlight(text)
end

defmodule PyroManiac.Template.Ash.AggregateSyntax do
  @moduledoc """
  The syntax of `:pm-aggregate` (`PyroManiac.Template.Ash.Query.parse_aggregate/2`):
  a measure, `of`, and a read's source and `where`:

      :pm-aggregate="n <- count of Batch.late"
      :pm-aggregate="v <- sum volume_l of Batch.this_month where {f}"
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.Query

  @impl true
  def parse(parts, ctx), do: Query.parse_aggregate(parts, ctx)

  @impl true
  def format(query, opts), do: Query.format_aggregate(query, opts)

  @impl true
  def highlight(text), do: Query.highlight(text)
end

defmodule PyroManiac.Template.Ash.CallSyntax do
  @moduledoc """
  The syntax of `:pm-call` (`PyroManiac.Template.Ash.Query.parse_call/2`): a
  name and a generic action of a resource, with its arguments:

      :pm-call="stats <- Batch.stats"
      :pm-call="stats <- Batch.stats(days: {d})"
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.Query

  @impl true
  def parse(parts, ctx), do: Query.parse_call(parts, ctx)

  @impl true
  def format(query, opts), do: Query.format(query, opts)

  @impl true
  def highlight(text), do: Query.highlight(text)
end
