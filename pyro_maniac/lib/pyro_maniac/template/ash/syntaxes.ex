defmodule PyroManiac.Template.Ash.ReadSyntax do
  @moduledoc """
  The syntax of `:read` (`PyroManiac.Template.Ash.Query`):

      :read="batches <- Batch.read where stage != :dumped sort -batch_number page {pager}"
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
  The syntax of `:get` (`PyroManiac.Template.Ash.Query`), a source and an
  optional `where`:

      :get="batch <- Batch.read where id == {id}"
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
  A link's target (`:to`): the target component with its route params, and
  after `with` the values of the target's components, by their `:as`
  names, in the `where` syntax of a read:

      :to="BatchPage(id: {b.id})"
      :to="QualityTestsPage with f.batch_id == {b.id}"

  `target` is the alias as written (`["BatchPage"]`), `module` the alias
  expanded by the template module's `alias`es, `params` the route params
  (`[{name, value}]`, values as in `PyroManiac.Template.Ash.Query`), `with`
  nil or a condition. `check` fills `resolved`.

  A path is a route of the server, not of the app (`:to="/sign-out"`):
  `server` is the path, and the link loads it in full, past the app's
  router.
  """
  defstruct [:target, :module, :at, :with, :resolved, :server, params: []]
end

defmodule PyroManiac.Template.Ash.ToSyntax do
  @moduledoc "The syntax of `:to` (`PyroManiac.Template.Ash.To`)."
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.{Query, To}

  @impl true
  # A route of the server: a path, with no holes (`:to="/sign-out"`).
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
        {:error, "A route of the server is a path without spaces or values: `:to=\"/sign-out\"`.",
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
  @moduledoc "The syntax of `:open`: `page`, `modal` or `drawer`."
  use Pyro.Template.Syntax

  @values ~w(page modal drawer)

  @impl true
  def parse([{:text, text, pos}], ctx) do
    value = String.trim(text)

    if value in @values do
      {:ok, String.to_atom(value)}
    else
      lead = byte_size(text) - byte_size(String.trim_leading(text))

      {:error, "`:open` is `page`, `modal` or `drawer`, not `#{value}`.",
       Syntax.position(ctx, pos.offset + lead)}
    end
  end

  def parse(_parts, ctx),
    do: {:error, "`:open` is `page`, `modal` or `drawer`.", Syntax.position(ctx, 0)}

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

defmodule PyroManiac.Template.Ash.AsSyntax do
  @moduledoc """
  The syntax of `:as`: the name that binds a component's list values in
  the whole template, `:as="f"`.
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
           "`:as` is a name in lower case, such as `:as=\"f\"`#{if value != "", do: ", not `#{value}`", else: ""}."}
    end)
  end

  @impl true
  def format(name, _opts), do: [Atom.to_string(name)]

  @impl true
  def highlight(text), do: WordSyntax.highlight(text, "variable")
end

defmodule PyroManiac.Template.Ash.ChoiceSyntax do
  @moduledoc false
  # `:show` and `:presets`: one word of a list.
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
               "`:#{@directive}` is #{Enum.map_join(@values, ", ", &"`#{&1}`")}#{if value != "", do: ", not `#{value}`", else: ""}."}
        end)
      end

      @impl true
      def format(value, _opts), do: [Atom.to_string(value)]

      @impl true
      def highlight(text), do: WordSyntax.highlight(text, "keyword")
    end
  end
end

defmodule PyroManiac.Template.Ash.ShowSyntax do
  @moduledoc "The syntax of `:show`: `always`, `default` or `optional`."
  use PyroManiac.Template.Ash.ChoiceSyntax, directive: :show, values: ~w(always default optional)
end

defmodule PyroManiac.Template.Ash.PresetsSyntax do
  @moduledoc """
  The syntax of `:presets`: `client` (the value is `:client`), or `server`
  and the preset resource (`server MyApp.FilterPreset`, an alias of the
  template's module; the value is `{:server, module}`).
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.WordSyntax

  @usage "`:presets` is `client`, or `server` and the preset resource: `:presets=\"server MyApp.FilterPreset\"`"

  @impl true
  def parse(parts, ctx) do
    WordSyntax.parse(parts, ctx, fn value ->
      case String.split(value) do
        ["client"] -> {:ok, :client}
        ["server", module] -> server(module, ctx)
        _ -> {:error, "#{@usage}#{if value != "", do: ", not `#{value}`", else: ""}."}
      end
    end)
  end

  defp server(module, ctx) do
    if Regex.match?(~r/^[A-Z][A-Za-z0-9_]*(\.[A-Z][A-Za-z0-9_]*)*$/, module),
      do: {:ok, {:server, Pyro.Template.Syntax.module(ctx, String.split(module, "."))}},
      else: {:error, "#{@usage}, not `#{module}`."}
  end

  @impl true
  def format(:client, _opts), do: ["client"]
  def format({:server, module}, _opts), do: ["server " <> inspect(module)]

  @impl true
  def highlight(text) do
    case Regex.run(~r/^(\s*)([a-z]+)(\s+)?([A-Za-z0-9_.]+)?/, text, return: :index) do
      [_, _, {at, len}, _, {mat, mlen}] -> [{at, at + len, "keyword"}, {mat, mat + mlen, "type"}]
      [_, _, {at, len} | _] -> [{at, at + len, "keyword"}]
      nil -> []
    end
  end
end

defmodule PyroManiac.Template.Ash.FormSyntax do
  @moduledoc """
  The syntax of `:form`: an action call, with the name of the form's
  values before `<-` (`form` without one), as `:read` and `:get` bind
  their names:

      :form="update(b)"
      :form="f <- update(b)"

  The value is `%{name: name, call: %Pyro.Template.Expr{}, named?:
  boolean}`; the call is a Pyro expression, typed by the check.
  """
  use Pyro.Template.Syntax

  @name ~r/^(\s*)([a-z_][A-Za-z0-9_]*)\s*<-\s*/

  @impl true
  def parse([{:text, text, _pos}], ctx) do
    {name, named?, offset} =
      case Regex.run(@name, text) do
        [all, _lead, name] -> {String.to_atom(name), true, byte_size(all)}
        nil -> {:form, false, 0}
      end

    source = binary_part(text, offset, byte_size(text) - offset)

    if String.trim(source) == "" do
      {:error, "`:form` names an action: `:form=\"update(b)\"` or `:form=\"f <- update(b)\"`.",
       Syntax.position(ctx, offset)}
    else
      case Syntax.expr(ctx, offset, source) do
        {:ok, e} -> {:ok, %{name: name, call: expand(e, ctx), named?: named?}}
        {:error, message, at} -> {:error, message, at}
      end
    end
  end

  def parse(_parts, ctx),
    do:
      {:error,
       "`:form` is an action call without braces inside: `:form=\"f <- update(b)\"`, `:form=\"create(Batch)\"`.",
       Syntax.position(ctx, 0)}

  defp expand(%Pyro.Template.Expr{quoted: quoted} = e, ctx) do
    quoted =
      Macro.prewalk(quoted, fn
        {:__aliases__, _, segments} -> Syntax.module(ctx, segments)
        other -> other
      end)

    %{e | quoted: quoted}
  end

  @impl true
  def format(%{name: name, call: e, named?: named?}, opts) do
    call = Syntax.format_expr(e, opts)
    [if(named?, do: "#{name} <- #{call}", else: call)]
  end

  @impl true
  def highlight(text) do
    tokens =
      case Regex.run(@name, text, return: :index) do
        [{0, all}, _lead, {at, len}] ->
          {gap, _} = :binary.match(binary_part(text, at + len, all - at - len), "<-")
          arrow = at + len + gap

          [
            {at, at + len, "variable"},
            {arrow, arrow + 2, "operator"},
            {all, byte_size(text), :elixir}
          ]

        nil ->
          [{0, byte_size(text), :elixir}]
      end

    Enum.filter(tokens, fn {from, to, _} -> to > from end)
  end
end

defmodule PyroManiac.Template.Ash.WhereSyntax do
  @moduledoc """
  The syntax of a search's `:where` (`<:search>` of a FilterBar): a
  condition in the `where` syntax of a read
  (`PyroManiac.Template.Ash.Query`), where `{input}` is the text that the
  user types:

      :where="contains(batch_number, {input})"
      :where="late? == true"
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.Query

  @impl true
  def parse(parts, ctx) do
    state = Query.state(parts, ctx)
    {condition, rest} = Query.condition(state.tokens, state)

    case rest do
      [] -> {:ok, condition}
      [t | _] -> Query.fail("A search's `:where` is one condition, joined by `and` and `or`.", t)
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
  The syntax of `:aggregate` (`PyroManiac.Template.Ash.Query.parse_aggregate/2`):
  a measure, `of`, and a read's source and `where`:

      :aggregate="n <- count of Batch.late"
      :aggregate="v <- sum volume_l of Batch.this_month where {f}"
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
  The syntax of `:call` (`PyroManiac.Template.Ash.Query.parse_call/2`): a
  name and a generic action of a resource, with its arguments:

      :call="stats <- Batch.stats"
      :call="stats <- Batch.stats(days: {d})"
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

defmodule PyroManiac.Template.Ash.PreviousSyntax do
  @moduledoc """
  The syntax of `:previous` (`PyroManiac.Template.Ash.Query.parse_source/3`):
  a read of the same resource as the `:aggregate` beside it, alone:

      :previous="Batch.last_month"
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.Query

  @impl true
  def parse(parts, ctx), do: Query.parse_source(parts, ctx, :previous)

  @impl true
  def format(query, opts), do: Query.format_previous(query, opts)

  @impl true
  def highlight(text), do: Query.highlight(text)
end
