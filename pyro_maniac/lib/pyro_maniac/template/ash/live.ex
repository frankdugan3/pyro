defmodule PyroManiac.Template.Ash.Realtime do
  @moduledoc """
  The value of `:pm-realtime`: `reload` (any change of the read's resource
  reads it again), `notify` (any change keeps the rows and tells the user,
  who reads again), or what each kind of change does to the read's rows,
  `[create: :prepend | :append | :reload | :notify, update: :replace |
  :reload | :notify, destroy: :remove | :reload | :notify]` (a kind that is
  not listed changes nothing).
  """
  defstruct reload: false, notify: false, on: []
end

defmodule PyroManiac.Template.Ash.RealtimeSyntax do
  @moduledoc """
  The syntax of `:pm-realtime`: `reload`, `notify`, or the kinds of change
  with what each does, separated by commas: `create prepend, update replace,
  destroy remove` (`create append`; `reload` or `notify` for any kind:
  `create notify, destroy remove`).
  """
  use Pyro.Template.Syntax

  alias PyroManiac.Template.Ash.Realtime

  @modes %{
    "create" => ~w(prepend append reload notify),
    "update" => ~w(replace reload notify),
    "destroy" => ~w(remove reload notify)
  }

  @impl true
  def parse([{:text, text, pos}], ctx) do
    case String.trim(text) do
      "reload" -> {:ok, %Realtime{reload: true}}
      "notify" -> {:ok, %Realtime{notify: true}}
      _ -> parts(text, ctx, pos)
    end
  end

  def parse(_parts, ctx), do: {:error, message(), Syntax.position(ctx, 0)}

  defp parts(text, ctx, pos) do
    text
    |> String.split(",")
    |> Enum.reduce_while({:ok, [], 0}, &part(&1, &2, ctx, pos))
    |> done(ctx, pos)
  end

  defp part(part, {:ok, acc, offset}, ctx, pos) do
    lead = byte_size(part) - byte_size(String.trim_leading(part))

    case pair(String.split(String.trim(part)), acc) do
      {:ok, pair} ->
        {:cont, {:ok, acc ++ [pair], offset + byte_size(part) + 1}}

      {:error, message} ->
        {:halt, {:error, message, Syntax.position(ctx, pos.offset + offset + lead)}}
    end
  end

  defp pair([kind, mode], acc) when is_map_key(@modes, kind) do
    cond do
      mode not in @modes[kind] ->
        {:error,
         "`#{kind}` is #{either(Enum.map(@modes[kind], &"`#{kind} #{&1}`"))}, not `#{kind} #{mode}`."}

      Keyword.has_key?(acc, String.to_atom(kind)) ->
        {:error, "`#{kind}` is given twice."}

      true ->
        {:ok, {String.to_atom(kind), String.to_atom(mode)}}
    end
  end

  defp pair(_words, _acc), do: {:error, message()}

  defp either(words), do: Enum.join(Enum.drop(words, -1), ", ") <> " or " <> List.last(words)

  defp done({:ok, [], _}, ctx, pos), do: {:error, message(), Syntax.position(ctx, pos.offset)}
  defp done({:ok, on, _}, _ctx, _pos), do: {:ok, %Realtime{on: on}}
  defp done(error, _ctx, _pos), do: error

  defp message,
    do:
      "`:pm-realtime` is `reload`, `notify`, or kinds of change with what each does: `create prepend, update replace, destroy remove`."

  @impl true
  def format(%Realtime{reload: true}, _opts), do: ["reload"]
  def format(%Realtime{notify: true}, _opts), do: ["notify"]

  def format(%Realtime{on: on}, _opts),
    do: [Enum.map_join(on, ", ", fn {kind, mode} -> "#{kind} #{mode}" end)]

  @impl true
  def highlight(text) do
    ~r/[a-z]+/
    |> Regex.scan(text, return: :index)
    |> Enum.map(fn [{at, len}] ->
      word = binary_part(text, at, len)
      scope = if Map.has_key?(@modes, word), do: "keyword", else: "constant"
      {at, at + len, scope}
    end)
  end
end

defmodule PyroManiac.Template.Ash.Live do
  @moduledoc """
  The checks of `:pm-realtime`, `:pm-presence` and `:pm-navigation`
  (`PyroManiac.Template.Ash`).

    * `:pm-realtime` sits beside a `:pm-read`: the read follows the changes of
      its resource (`PyroManiac.Template.Ash.Realtime`); or beside a
      `:pm-get`: the record follows its own changes (`update replace, destroy
      remove`, `reload` or `notify`; a create is not the record's).
    * `:pm-presence={record}` fills a component's `collection` with the other
      users who are on the record (`id`, `name`, `initials`), and its
      `label` when the template gives none ("Viewing: Ana, Ben"); the
      component renders only while someone else is there. On the record of
      a `:pm-get`, the user is on the record too; on a row (a `:let`), the
      template only shows who is.
    * `:pm-presence={:page}` fills it the same way with the other users on
      the page: whoever has the component open (a page, any of its tabs,
      with a layer over it or not). The user is on the page while it is
      open.
    * `:pm-navigation={MyAppWeb.Navigation}` fills the `nav` slot of a shell
      (AppShell) with the items of a `PyroManiac.Navigation` that the actor
      may open, and its command palette.
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr, Extension, Types}
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.{Realtime, Schema}

  @user {:map, [id: :string, name: :string, initials: :string]}

  @doc "The type of the presence of a record: the other users, and a label that names them."
  def presence_state, do: {:map, [users: {:list, @user}, label: :string]}

  @doc "Checks `:pm-realtime`: it belongs to a node with a `:pm-read`, or a `:pm-get` (no `create`)."
  def check_realtime(%Directive{value: %Realtime{} = r} = d, node, _env) do
    cond do
      Enum.any?(node.ext, &(&1.name == :read)) ->
        {:ok, node}

      Enum.any?(node.ext, &(&1.name == :get)) and Keyword.has_key?(r.on, :create) ->
        {:error,
         [
           err(
             d,
             "A `:pm-get` follows its own record, which a create is not: `:pm-realtime=\"update replace, destroy remove\"` (or `reload`)."
           )
         ]}

      Enum.any?(node.ext, &(&1.name == :get)) ->
        {:ok, node}

      true ->
        {:error,
         [
           err(
             d,
             "`:pm-realtime` says how a read follows the changes of its resource; put it beside a `:pm-read` (`<DataTable :pm-read=\"batches <- Batch.read\" :pm-realtime=\"update replace\">`) or a `:pm-get` (`:pm-realtime=\"update replace, destroy remove\"`)."
           )
         ]}
    end
  end

  def check_realtime(_d, node, _env), do: {:ok, node}

  @doc "Checks `:pm-presence`: a record of a resource, or `:page`, on a component with a `collection`."
  def check_presence(%Directive{value: %Expr{quoted: :page} = e} = d, %Component{} = node, env) do
    with {:ok, prop, label?} <- presence_props(d, node, env) do
      hidden = Ash.hidden(d)

      attrs =
        [hidden_attr(prop, hidden, :users, d)] ++
          if(label?, do: [hidden_attr("label", hidden, :label, d)], else: [])

      d = %{d | value: %{e | typed: {:presence_page}}}

      {:ok, Extension.put(%{node | attrs: node.attrs ++ attrs}, d), %{hidden => presence_state()}}
    end
  end

  def check_presence(%Directive{value: %Expr{} = e} = d, %Component{} = node, env) do
    with {:ok, %Expr{typed: typed} = te} <- type(e, env),
         {:ok, resource} <- record_resource(d, typed),
         {:ok, prop, label?} <- presence_props(d, node, env) do
      hidden = Ash.hidden(d)

      attrs =
        [hidden_attr(prop, hidden, :users, d)] ++
          if(label?, do: [hidden_attr("label", hidden, :label, d)], else: [])

      d = %{d | value: %{te | typed: {:presence, resource, typed}}}

      {:ok, Extension.put(%{node | attrs: node.attrs ++ attrs}, d), %{hidden => presence_state()}}
    end
  end

  def check_presence(%Directive{} = d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-presence` takes a record, or `:page`, on a component: `<AvatarStack :pm-presence={batch} />`, `<AvatarStack :pm-presence={:page} />`."
         )
       ]}

  @doc "Checks `:pm-navigation`: a `PyroManiac.Navigation` module, on a component with a `nav` slot."
  def check_navigation(%Directive{value: %Expr{quoted: module}} = d, %Component{} = node, env)
      when is_atom(module) and module not in [nil, true, false] do
    name = short(node.module)
    ir = env[:component] && env.component.(node.module)

    cond do
      not navigation?(module) ->
        {:error,
         [
           err(
             d,
             "`#{inspect(module)}` is not a navigation: a module with `use PyroManiac.Navigation`."
           )
         ]}

      ir && not Enum.any?(ir.slots, &(&1.name == :nav)) ->
        {:error,
         [
           err(
             d,
             "`:pm-navigation` fills the `nav` slot of a shell (an AppShell); #{name} has no `nav` slot."
           )
         ]}

      Enum.any?(node.slots, &(&1.name == :nav)) ->
        {:error, [err(d, "`:pm-navigation` fills `<:nav>`; remove the `<:nav>` entry.")]}

      true ->
        {:ok, node}
    end
  end

  def check_navigation(%Directive{} = d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-navigation` names a navigation module, on a shell: `<AppShell :pm-navigation={MyAppWeb.Navigation}>`."
         )
       ]}

  @doc "Checks `:pm-palette-toggle`: a navigation with a command palette, on a component with a `click` event."
  def check_palette(%Directive{value: %Expr{quoted: module}} = d, %Component{} = node, env)
      when is_atom(module) and module not in [nil, true, false] do
    name = short(node.module)
    ir = env[:component] && env.component.(node.module)

    cond do
      not navigation?(module) ->
        {:error,
         [
           err(
             d,
             "`#{inspect(module)}` is not a navigation: a module with `use PyroManiac.Navigation`."
           )
         ]}

      not palette?(module) ->
        {:error,
         [
           err(
             d,
             "`#{inspect(module)}` has no command palette (`command_palette enabled?: false`), so `:pm-palette-toggle` has nothing to open."
           )
         ]}

      ir && not Enum.any?(ir.events, &(&1.name == :click)) ->
        {:error,
         [
           err(
             d,
             "`:pm-palette-toggle` opens the palette on a click; #{name} has no `click` event. Use an IconButton or a Button."
           )
         ]}

      true ->
        {:ok, node}
    end
  end

  def check_palette(%Directive{} = d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-palette-toggle` names a navigation module, on a button: `<IconButton icon=\"command\" label=\"Command palette\" tip :pm-palette-toggle={MyAppWeb.Navigation} />`."
         )
       ]}

  defp palette?(module) do
    case Code.ensure_compiled(module) do
      {:module, _} -> PyroManiac.Navigation.Info.command_palette(module).enabled?
      {:error, :unavailable} -> true
      _ -> false
    end
  rescue
    _ -> false
  end

  defp navigation?(module) do
    case Code.ensure_compiled(module) do
      {:module, _} -> Spark.Dsl.is?(module, PyroManiac.Navigation)
      # Compiling at the same time (a deadlock): it is checked by its own compile.
      {:error, :unavailable} -> true
      _ -> false
    end
  rescue
    _ -> false
  end

  defp type(e, env) do
    case Types.type_expr(e, env) do
      {:ok, te} -> {:ok, te}
      {:error, error} -> {:error, [error]}
    end
  end

  defp record_resource(d, typed) do
    case Schema.resource_of(Types.type_of(typed)) do
      nil ->
        {:error,
         [
           err(
             d,
             "`:pm-presence` takes a record of a resource: the record of a `:pm-get` (`:pm-presence={batch}`) or a row of a `:pm-read` (`:let={b}`, `:pm-presence={b}`); or `:page` for the users on the page (`:pm-presence={:page}`)."
           )
         ]}

      resource ->
        {:ok, resource}
    end
  end

  # The collection that takes the users, and whether `label` is filled too.
  defp presence_props(d, node, env) do
    ir = env[:component] && env.component.(node.module)
    name = short(node.module)

    cond do
      ir == nil ->
        {:error, [err(d, "#{name} is not a component that `:pm-presence` knows.")]}

      reorder_presence?(ir) ->
        {:error,
         [
           err(
             d,
             "#{name} shows the moves of other users (`presence` in its `reorder`), which `:pm-presence` fills with a board's read; that comes with the boards."
           )
         ]}

      ir.collections == [] ->
        {:error,
         [
           err(
             d,
             "#{name} declares no `collection`, which `:pm-presence` fills with the users on the record. Use a component that declares one (an AvatarStack)."
           )
         ]}

      true ->
        prop = Atom.to_string(hd(ir.collections).name)

        if Enum.any?(node.attrs, &(&1.name == prop)) do
          {:error, [err(d, "`:pm-presence` fills `#{prop}` of #{name}; remove `#{prop}=...`.")]}
        else
          label? =
            Enum.any?(ir.props, &(&1.name == :label and &1.type == :string)) and
              not Enum.any?(node.attrs, &(&1.name == "label"))

          {:ok, prop, label?}
        end
    end
  end

  defp reorder_presence?(%{reorder: %{reorders: reorders}}),
    do: Enum.any?(reorders, &(&1[:presence] != nil))

  defp reorder_presence?(_ir), do: false

  # `prop={hidden.key}`, at the directive's place.
  defp hidden_attr(prop, hidden, key, d) do
    meta = [line: d.line, column: d.column]
    quoted = {{:., meta, [{hidden, meta, nil}, key]}, [no_parens: true] ++ meta, []}

    %Attr{
      name: prop,
      value: %Expr{quoted: quoted, source: "#{hidden}.#{key}", line: d.line, column: d.column},
      line: d.line,
      column: d.column
    }
  end

  defp short(module), do: inspect(module) |> String.split(".") |> List.last()

  defp err(%{line: line, column: column}, message),
    do: %{line: line, column: column, message: message}
end
