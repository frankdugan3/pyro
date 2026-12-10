defmodule Pyro.Template.Types do
  @moduledoc """
  Checks the expressions of a template and gives each one a type.

  Expr reads like Elixir, as Ash's `expr` does. Every expression has a
  type, checked at compile time, and there is no truthiness: a condition
  is a boolean. The result is a `Pyro.Template.Typed` tree in each
  `Pyro.Template.Expr`, which the emitters lower to plain Elixir and plain
  TypeScript, with no helper functions.

  ## Types

  `:boolean`, `:string`, `:integer`, `:float`, `:decimal`, `:icon` and
  `:id` (strings with a meaning), `{:enum, values}`, `{:list, type}`, `{:map, fields}`,
  and `{:optional, type}` for a value that can be missing (`nil` in
  LiveView, `undefined` in Solid). `:nil` is the type of `nil`, and `[]`
  is a list of any type (`{:list, nil}`): `field.options || []`.

  `:decimal` is an exact number, such as an Ash `Decimal`: a `Decimal` in
  LiveView (or its string), its string in Solid (as AshTypescript sends
  it). It formats with `format/3` (`:number`, `:currency`, `:unit`) and
  compares with `==`, `!=`, `<`, `>`, `<=` and `>=` to a decimal or an
  integer, by value (`Decimal.equal?/2` and `Decimal.compare/2`; `Number(...)`
  in TypeScript). It has no arithmetic.

  ## Narrowing

  Inside `:if={icon != nil}`, `icon` is not optional. Conditions with
  `and` and `or` narrow too: inside `:if={icon != nil or slotted?(:leading)}`
  the fallback of `<:slot name="leading">` knows that `icon` is set,
  because the fallback renders only when the slot is empty.

  The optional fields of a map narrow too: inside `:if={record.note != nil}`
  (or the `:else` of `record.note == nil`), `record.note` is not optional.
  A field narrows through fields (`record.batch.note`) of a prop, a loop
  variable or a fragment's arg.

  An enum narrows by its values: in `if tone == :neutral, do: nil, else:
  tone`, the `else` reads `tone` as the enum without `:neutral`, so it
  fits a prop whose enum has no `:neutral`. `!=`, `in [...]` and `not in
  [...]` narrow as `==` does, and a helper's `cond` narrows each clause by
  the conditions before it. TypeScript reads a narrowed enum with a type
  assertion (`p.tone as "info" | "danger"`), as it does not narrow in a
  `<Show>`'s children.

  ## Events of nested components

  `:on-<event>` on a nested component fires one of this component's
  events. `detail(:key)` reads a field of the child's detail, typed by the
  child's event: `:on-select={emit(:row_menu, row: r.id, item:
  detail(:id))}`. A field that reads `detail(...)` reads nothing else but
  literals, because LiveView computes it in the browser (the hook), which
  has only the child's detail; the other fields come from the render.

  An `if` or a `cond` on the child's detail picks the event:

      :on-select={cond do
        detail(:id) == "move-before" -> emit(:move, id: lane.id, target: prev, position: :before)
        detail(:id) == "move-after" -> emit(:move, id: lane.id, target: next, position: :after)
        true -> emit(:lane_menu, lane: lane.id, item: detail(:id))
      end}

  Each branch is an `emit`, typed against its own event and narrowed by
  its condition, or `nil` for no event, in the last branch only (`if`
  without `else`, or `true -> nil`). A `cond` ends with `true ->`. The
  conditions read only `detail(...)` and literals, as the fields above:
  LiveView's hook tests them, and the binding dispatches the render's
  values of every branch.

  ## New ids

  `uid()` is a new unique id, for the record that an add creates:
  `:on-click={emit(:add, id: uid(), after: row.id)}`, or a step of an
  action. The browser makes it when the event fires
  (`globalThis.crypto.randomUUID()`): Solid in its handler, LiveView in its hook,
  which sends that event, so the element has a `:part`.

  ## Functions that are not in Expr

  A function whose Elixir and plain-JS forms would give different results
  is not in Expr, and its error names the fix: `String.length/1`,
  `String.slice/3` and `String.first/1` (graphemes against UTF-16 units), `Enum.sort_by/2` (byte
  order against UTF-16 order), `round/1` (half away from zero against half
  up) and `Float.to_string/1` (`2.0` against `2`). `String.to_integer/1`
  reads only `target_value()` in an event's detail, which both targets
  parse in the browser: on another string, Elixir raises where JS gives
  `NaN`.

  ## Functions

  A call `name(args)` that is not a form of Expr nor a helper calls a
  function (`Pyro.Expr.Function`): a built-in (`Pyro.Expr.Functions`,
  such as `date_add/2` or `initials/1`) or one that the component's
  library, app or template extensions list (`env.functions`, the
  built-ins when it has none). Its arguments are checked against the
  function's types, with its type variables bound by the call (`{:var,
  :t}`), and the call has the function's result type:
  `{:fun, type, {name, module}, args}`.

  ## Helpers

  The body of a `helper` (`helper/2`) is one expression of Expr over the
  helper's arguments: it may call the component's helpers (the private
  ones too, and the helper itself) and the functions in scope. What Expr
  does not have (a date's math, a search through a list, a fold) is a
  function, written once for each target and tested on both against
  shared examples; a `case`, a `cond`, a block of `name = value` lines,
  `Enum.reduce/3`, `Bitwise`, a remote call of `String`, `Date` or `List`
  and a stepped range are errors that say which function or form to use.
  """

  alias Pyro.Template
  alias Pyro.Template.{Attr, Component, Element, Expr, Extension, FragmentCall, If, Slot, Text}

  # The global attributes that a nested component with a native root takes
  # besides its props: LiveView's `:global` and Solid's `ComponentProps`
  # both pass them to the root.
  @native_globals ~w(autofocus title tabindex hidden lang dir inert)

  # The Solid output names its own locals with a `pyro` prefix (`pyroProps`,
  # `pyroId`, `pyroEvent`) and imports the runtime's functions under one
  # (`allOf as pyroAllOf`), so a variable does not take one: neither `pyro`
  # nor a name that starts with `pyro_` (`pyroX` in TypeScript). It reads
  # the browser's globals through `globalThis` (`globalThis.crypto`), which
  # a variable does not take either (`global_this`). A variable is a name
  # in JavaScript too, so it is none of the reserved words of JavaScript
  # (`Pyro.IR.Names.js_reserved/0`: `class`, `new`, `default`, ...).

  @excluded %{
    {String, :length} =>
      "String.length/1 counts graphemes in Elixir and UTF-16 units in JS. Give the component a value that the caller computes.",
    {String, :slice} =>
      "String.slice/3 counts graphemes in Elixir and UTF-16 units in JS. Give the component a value that the caller computes.",
    {String, :first} =>
      "String.first/1 gives a grapheme in Elixir and a UTF-16 unit in JS. Use `initials/1`, or give the component a value that the caller computes.",
    {Enum, :sort_by} =>
      "Enum.sort_by/2 orders text by bytes in Elixir and by UTF-16 units in JS. Sort the list in the caller.",
    {Enum, :sort} =>
      "Enum.sort/1 orders text by bytes in Elixir and by UTF-16 units in JS. Sort the list in the caller.",
    {Kernel, :round} =>
      "round/1 rounds half away from zero in Elixir and half up in JS. Use `trunc(x + 0.5)` on a number that is known to be positive.",
    {Float, :to_string} =>
      "Float.to_string/1 prints 2.0 as \"2.0\" in Elixir and \"2\" in JS. Use `format(x, :number)`.",
    {String, :split} =>
      "String.split/1 splits on Unicode whitespace in Elixir, but `\\s` in JS also matches the no-break space. Give the component a list that the caller computes."
  }

  @list_functions %{filter: 2, map: 2, any?: 2, all?: 2, count: 1, find: 2, empty?: 1}

  # The forms that helpers had before Expr kept to one expression, with
  # the function or the form that does their work.
  @not_in_expr %{
    {String, :upcase} => "`upcase/1`",
    {String, :downcase} => "`downcase/1`",
    {String, :starts_with?} => "`starts_with?/2`",
    {String, :ends_with?} => "`ends_with?/2`",
    {String, :contains?} => "`contains?/2`",
    {String, :graphemes} => "`grapheme_count/1` or `initials/1`",
    {String, :to_charlist} => "`hash_hue/1`",
    {List, :last} => "`list_last/1`",
    {Enum, :fetch!} => "`list_at/2`",
    {Enum, :at} => "`list_at/2`",
    {Enum, :join} => "`join/2`",
    {Enum, :reduce} => "a function (`Pyro.Expr.Function`), such as `pack_lanes/1`",
    {Date, :add} => "`date_add/2`",
    {Date, :diff} => "`date_diff/2`",
    {Date, :day_of_week} => "`weekday/1`",
    {Date, :beginning_of_month} => "`month_start/1`",
    {Date, :end_of_month} => "`month_end/1`",
    {Date, :from_iso8601!} => "the ISO day itself (a day is a string) and the date functions",
    {Date, :to_iso8601} => "the ISO day itself (a day is a string) and the date functions",
    {Date, :before?} => "`date_diff(a, b) < 0`",
    {Date, :after?} => "`date_diff(a, b) > 0`",
    {Kernel, :length} => "`Enum.count/1`",
    {Kernel, :hd} => "`List.first/1` (optional) or `list_at/2`"
  }

  @doc """
  Types every expression of `nodes`. `env` has `:props` (name to type),
  `:slots`, `:fragments` (name to nodes), `:icons` (the design's icon
  names) and `:component` (a function from a module to its IR, or nil).
  Returns `{nodes, errors}`; each error is `%{line:, column:, message:}`.

  `standalone: true` checks a template outside a component (an app's
  inline template, `standalone_env/1`): it has no root class and no
  caller, so its elements take a `class` of their own (a literal or a
  string).

  The directives of template extensions (`Pyro.Template.Extension`) are
  checked by their extensions: first `prepare` of each extension of the
  template (those on its nodes and those of `env.extensions`), whose
  template-wide bindings every expression reads as props, then `check` at
  each node with a directive (`env.nodes` is the template as written). An
  error reported twice (two checks that find one fault) is reported once.
  """
  def check(nodes, env) do
    nodes = Extension.claim(nodes, extensions(nodes, env))
    {env, errors} = prepare(nodes, env)
    {nodes, errors} = check_nodes(nodes, Map.put(env, :nodes, nodes), [], Enum.reverse(errors))
    {nodes, errors |> Enum.reverse() |> Enum.uniq()}
  end

  @doc """
  Types an expression for a template extension (`Pyro.Template.Extension`):
  `env` is the one that its `check` gets, with the facts of the node's
  conditions. Returns `{:ok, %Expr{typed: typed}}` or `{:error, %{line:,
  column:, message:}}`.
  """
  def type_expr(%Expr{} = e, env) do
    case expr(e, env, Map.get(env, :facts, [])) do
      {:ok, typed} -> {:ok, %{e | typed: typed}}
      {:error, message, meta} -> {:error, err_meta(meta, e, message)}
    end
  end

  # Extensions ----------------------------------------------------------------------

  # The extensions of a template: those of `env` and those on its nodes.
  defp extensions(nodes, env) do
    occurrences = Extension.occurrences(nodes)
    Enum.uniq(Map.get(env, :extensions, []) ++ Enum.map(occurrences, &elem(&1, 0).extension))
  end

  # `prepare` of each extension: its template-wide bindings are props.
  defp prepare(nodes, env) do
    occurrences = Extension.occurrences(nodes)

    Enum.reduce(extensions(nodes, env), {env, []}, fn ext, {env, errors} ->
      directives = for {%{extension: ^ext}, _} = pair <- occurrences, do: pair

      result =
        if Extension.compiled?(ext) and function_exported?(ext, :prepare, 2),
          do: ext.prepare(directives, Map.put(env, :nodes, nodes)),
          else: {:ok, %{}}

      case result do
        {:ok, bindings} ->
          at =
            case directives do
              [{first, _} | _] -> first
              [] -> %{line: 1, column: 1}
            end

          clashes = Enum.flat_map(bindings, &binding_errors(&1, ext, at, env))
          {%{env | props: Map.merge(env.props, Map.new(bindings))}, errors ++ clashes}

        {:error, more} ->
          {env, errors ++ more}
      end
    end)
  end

  # A template-wide binding takes no prop's name, and no name of the Solid code.
  defp binding_errors({name, _type}, ext, at, env) do
    cond do
      Map.has_key?(env.props, name) ->
        [
          err(
            at,
            "#{inspect(ext)} binds `#{name}` in the whole template, but it is a prop of the component. Give one of them another name."
          )
        ]

      reserved_local?(name) ->
        [err(at, "#{inspect(ext)} binds `#{name}`: " <> reserved_local(name))]

      true ->
        []
    end
  end

  # `check` of each directive on a node, before Pyro checks the node.
  defp check_ext(n, env, facts, errors, parent \\ nil)

  defp check_ext(%{ext: []} = n, env, _facts, errors, _parent), do: {n, env, errors}

  defp check_ext(%{ext: ext} = n, env, facts, errors, parent) do
    # A check gets the node as the checks before it left it.
    check_env = env |> Map.put(:facts, facts) |> Map.put(:parent, parent)

    Enum.reduce(ext, {n, env, errors}, fn %{name: name, extension: mod}, {n, env, errors} ->
      directive = Enum.find(Map.get(n, :ext, []), &(&1.name == name))

      result =
        if (directive && Extension.compiled?(mod)) and
             function_exported?(mod, :check, 3),
           do: mod.check(directive, n, check_env),
           else: {:ok, n}

      case result do
        {:ok, n} -> {n, env, errors}
        {:ok, n, bindings} -> {n, bind(env, bindings), errors}
        {:error, more} -> {n, env, Enum.reverse(more) ++ errors}
        {:error, more, n} -> {n, env, Enum.reverse(more) ++ errors}
        {:error, more, n, bindings} -> {n, bind(env, bindings), Enum.reverse(more) ++ errors}
      end
    end)
  end

  defp bind(env, bindings) when bindings == %{}, do: env

  defp bind(env, bindings),
    do: Map.update(env, :params, Map.new(bindings), &Map.merge(&1, Map.new(bindings)))

  # Nodes -------------------------------------------------------------------------

  @doc """
  The environment of `check/2` for a template outside a component, such as
  an app's inline template (`standalone: true`). Options:

    * `:props` - its assigns, `%{name => type}` or `[{name, type}]`;
    * `:events` - the events that it fires with `emit/1,2`: names, or
      `{name, detail}` with the detail's `[{key, type}]`;
    * `:slots` - the slots that it renders: names, or `%Pyro.IR.Slot{}`
      (with `arg` or `entry`);
    * `:fragments` - `%{name => %Pyro.IR.Fragment{}}`, with the untyped
      nodes and the `args` (type each one's nodes with this env and
      `Map.put(env, :args, Map.new(fragment.args))`);
    * `:component` - a function from a module to its `%Pyro.IR.Component{}`
      or nil, such as `Pyro.Manifest.resolver/1`;
    * `:icons` - the icon names of the design;
    * `:msgctxt` - the Gettext context of its messages; `:design` - a
      `%Pyro.IR.Design{}`, for the concepts and the preferences;
    * `:extensions` - template extensions (`Pyro.Template.Extension`)
      whose `prepare` runs even when the template has none of their
      directives;
    * `:route_params` - the params of a page's route, which `param(:id)`
      reads (each is also a prop in `:props`).

      iex> env = Pyro.Template.Types.standalone_env(props: [title: :string], events: [:open])
      iex> {env.standalone, env.props, env.events}
      {true, %{title: :string}, [:open]}
  """
  def standalone_env(opts) do
    events = Enum.map(Keyword.get(opts, :events, []), &standalone_event/1)
    slots = Enum.map(Keyword.get(opts, :slots, []), &standalone_slot/1)
    fragments = Keyword.get(opts, :fragments, %{})
    design = Keyword.get(opts, :design)

    %{
      standalone: true,
      props:
        Map.merge(
          Map.new(Keyword.get(opts, :props, [])),
          for(
            %Pyro.IR.Slot{entry: e} = s <- slots,
            e != nil,
            into: %{},
            do: {s.name, {:list, {:map, e}}}
          )
        ),
      slots: Enum.map(slots, & &1.name),
      entry_slots:
        for(%Pyro.IR.Slot{entry: e} = s <- slots, e != nil, into: %{}, do: {s.name, e}),
      slot_args: for(%Pyro.IR.Slot{arg: a} = s <- slots, a != nil, into: %{}, do: {s.name, a}),
      fragments: Map.new(fragments, fn {name, f} -> {name, f.nodes} end),
      fragment_args: Map.new(fragments, fn {name, f} -> {name, f.args} end),
      icons: Keyword.get(opts, :icons, []),
      events: Enum.map(events, &elem(&1, 0)),
      event_details: Map.new(events),
      native_events: [],
      helpers: %{},
      states: %{},
      actions: [],
      messages: %{},
      msgctxt: Keyword.get(opts, :msgctxt, "app"),
      controller: nil,
      concepts: if(design, do: design.concepts, else: []),
      member?: false,
      preferences: design && Pyro.IR.Design.preferences(design),
      component: Keyword.get(opts, :component),
      extensions: Keyword.get(opts, :extensions, []),
      route_params: Keyword.get(opts, :route_params, [])
    }
  end

  defp standalone_event({name, detail}) when is_atom(name) and is_list(detail), do: {name, detail}
  defp standalone_event(name) when is_atom(name), do: {name, []}

  defp standalone_slot(%Pyro.IR.Slot{} = s), do: s
  defp standalone_slot(name) when is_atom(name), do: %Pyro.IR.Slot{name: name}

  @doc """
  The field paths that typed `nodes` read of `binding`: a prop
  (`{:var, :batch}`), a `:let` or loop variable (`{:param, :b}`), a
  fragment's arg (`{:arg, :node}`), or a name (a prop or a variable). A
  path is a list of field names (`[:recipe, :name]` for
  `{b.recipe.name}`), sorted. The walk follows the value into `:for`s,
  `Enum` functions, fragments, nested components (their own reads of the
  prop it is passed to, `Pyro.Component.Info.reads/2`) and the `:let` of a
  nested component's slots that get the items of a collection it is passed
  (`Pyro.Template.Reads` has the rules). Options: `:component`, a function
  from a module to its `%Pyro.IR.Component{}` (a manifest's
  `Pyro.Manifest.resolver/1`; compiled components by default),
  `:fragments`, `%{name => %Pyro.IR.Fragment{}}`, `:sorted` (`true`;
  `false` keeps the paths in the order of the template), and `:presence`
  (`false`; `true` gives a comparison with `nil` as `{:present, path}`, a
  read of whether the field is there rather than of the whole value).

  A template extension reads the caller's typed tree with it: the fields
  that `<DataTable rows={batches}><:col :let={b}>{b.recipe.name}</:col>`
  reads of `batches` are `[[:id], [:label], [:recipe, :name], ...]`.
  """
  def reads(nodes, binding, opts \\ []), do: Pyro.Template.Reads.reads(nodes, binding, opts)

  @doc "Types one expression under `facts`. Returns `{:ok, typed}` or `{:error, message, meta}`."
  def expr(%Expr{quoted: quoted} = e, env, facts \\ []) do
    {:ok, t(quoted, env, facts)}
  catch
    {:type_error, message, meta} -> {:error, message, meta || [line: e.line, column: e.column]}
  end

  @doc "A literal value as a typed node (a state's default)."
  def literal(value), do: t(value, %{props: %{}}, [])

  @doc "The type of a typed node."
  def type_of(typed), do: elem(typed, 1)

  @doc "True when a typed expression reads `target_value()`, the bound element's value."
  def reads_target?({:target_value, _, _}), do: true
  def reads_target?(t) when is_tuple(t), do: t |> Tuple.to_list() |> Enum.any?(&reads_target?/1)
  def reads_target?(l) when is_list(l), do: Enum.any?(l, &reads_target?/1)
  def reads_target?(_), do: false

  @doc """
  True when the browser computes a detail: it reads `target_value()` or
  makes an id with `uid()`. LiveView's hook computes such a detail.
  """
  def browser_detail?({:target_value, _, _}), do: true
  def browser_detail?({:uid, _, _}), do: true

  def browser_detail?(t) when is_tuple(t),
    do: t |> Tuple.to_list() |> Enum.any?(&browser_detail?/1)

  def browser_detail?(l) when is_list(l), do: Enum.any?(l, &browser_detail?/1)
  def browser_detail?(_), do: false

  @doc "The parts whose value a typed expression reads (`value_of/1`, `checked_of/1`)."
  def part_reads({:part_value, _, part}), do: [part]
  def part_reads({:part_value, _, part, key}), do: [part | part_reads(key)]
  def part_reads(t) when is_tuple(t), do: t |> Tuple.to_list() |> Enum.flat_map(&part_reads/1)
  def part_reads(l) when is_list(l), do: Enum.flat_map(l, &part_reads/1)
  def part_reads(_), do: []

  @doc """
  What a form control shows that its caller owns, `{:checked | :value,
  typed}`, or nil: an `<input>`, `<select>` or `<textarea>` whose
  `checked={...}` or `value={...}` is an expression, such as a prop or
  `option.value == value`. After a change that the caller handles, the
  control shows it again, so a change the caller did not take is undone
  (`plans/dsl.md` 8.7.2).
  """
  def controlled(%Element{tag: tag, attrs: attrs}) when tag in ~w(input select textarea) do
    read = fn name ->
      Enum.find_value(attrs, fn
        %Attr{name: ^name, value: %Expr{typed: typed}} -> typed
        _ -> nil
      end)
    end

    cond do
      typed = read.("checked") -> {:checked, typed}
      typed = read.("value") -> {:value, typed}
      true -> nil
    end
  end

  def controlled(_), do: nil

  @doc "The base type of a type: `{:optional, t}` gives `t`."
  def base({:optional, t}), do: t
  def base(t), do: t

  @doc "True when a value of type `from` can go where `to` is expected."
  def assignable?(same, same), do: true
  def assignable?(nil, {:optional, _}), do: true
  def assignable?({:optional, a}, {:optional, b}), do: assignable?(a, b)
  def assignable?(a, {:optional, b}), do: assignable?(a, b)
  def assignable?({:enum, a}, {:enum, b}), do: Enum.all?(a, &(&1 in b))
  def assignable?({:enum, _}, :string), do: true
  def assignable?(t, :string) when t in [:icon, :id], do: true
  def assignable?(:integer, :float), do: true
  # `[]`, the empty list, fits any list.
  def assignable?({:list, nil}, {:list, _}), do: true
  def assignable?({:list, a}, {:list, b}), do: assignable?(a, b)

  # A map fits when it has each field of the expected map (an optional one
  # may be missing); fields that the expected map does not name are kept,
  # and not read. Both targets read fields by name.
  def assignable?({:map, a}, {:map, b}) when is_list(a) and is_list(b) do
    Enum.all?(b, fn {key, tb} ->
      case Keyword.fetch(a, key) do
        {:ok, ta} -> assignable?(ta, tb)
        :error -> match?({:optional, _}, tb)
      end
    end)
  end

  def assignable?(_, _), do: false

  @doc "A readable name of a type, for errors."
  def show({:optional, t}), do: "#{show(t)} or nil"
  def show({:enum, values}), do: "one of " <> Enum.map_join(values, ", ", &inspect/1)
  def show({:list, nil}), do: "an empty list"
  def show({:list, t}), do: "a list of #{show(t)}"
  def show({:map, _}), do: "a map"
  def show(nil), do: "nil"
  def show(t), do: Atom.to_string(t)

  defp check_nodes(nodes, env, facts, errors) do
    Enum.map_reduce(nodes, errors, fn node, errors -> check_node(node, env, facts, errors) end)
  end

  # `:for={i <- a..b}`: integer bounds, and the variable an integer inside.
  # `:for={x <- list}`: a list that is never nil, and the variable an item.
  defp check_node(%Pyro.Template.For{expr: %Expr{} = e} = n, env, facts, errors) do
    with {:<-, _, [{var, _, ctx}, {:.., meta, [from, to]}]} when is_atom(var) and is_atom(ctx) <-
           e.quoted,
         {:ok, tf} <- expr(%{e | quoted: from}, env, facts),
         {:ok, tt} <- expr(%{e | quoted: to}, env, facts) do
      bounds_errors =
        for {t, which} <- [{tf, "start"}, {tt, "end"}], type_of(t) != :integer do
          err(
            e,
            "The #{which} of the range is #{show(type_of(t))}, not an integer that is never nil."
          )
        end

      _ = meta
      env = Map.update(env, :params, %{var => :integer}, &Map.put(&1, var, :integer))
      errors = local_errors(var, e) ++ Enum.reverse(bounds_errors) ++ errors

      errors =
        if n.key,
          do: [
            err(
              n.key,
              "`:key` keys a `:for` over a list; a range's items are its integers, so it needs none."
            )
            | errors
          ],
          else: errors

      {body, errors} = check_node(n.body, env, facts, errors)
      {%{n | var: var, from: tf, to: tt, body: body}, errors}
    else
      {:error, message, meta} ->
        {n, [err_meta(meta, e, message) | errors]}

      {:<-, _,
       [
         {{var, _, ctx}, {index, _, ictx}},
         {{:., _, [{:__aliases__, _, [:Enum]}, :with_index]}, _, [list]}
       ]}
      when is_atom(var) and is_atom(ctx) and is_atom(index) and is_atom(ictx) ->
        for_list(%{n | index: index}, var, %{e | quoted: list}, env, facts, errors)

      {:<-, _, [{var, _, ctx}, list]} when is_atom(var) and is_atom(ctx) ->
        for_list(n, var, %{e | quoted: list}, env, facts, errors)

      _ ->
        {n,
         [
           err(
             e,
             "`:for` takes a range or a list: `:for={i <- 0..(count - 1)}`, `:for={size <- sizes}`."
           )
           | errors
         ]}
    end
  end

  defp check_node(%If{} = n, env, facts, errors) do
    {condition, errors} = condition(n.condition, env, facts, errors)
    yes = facts(condition) ++ facts
    no = negate(condition) ++ facts
    {then, errors} = check_node(n.then, env, yes, errors)
    {else_, errors} = if n.else, do: check_node(n.else, env, no, errors), else: {nil, errors}
    {%{n | condition: condition, then: then, else: else_}, errors}
  end

  defp check_node(%Element{} = n, env, facts, errors) do
    {n, env, errors} = check_ext(n, env, facts, errors)
    {n, errors} = dynamic_tag(n, env, facts, errors)
    {attrs, errors} = attrs(n.attrs, n, env, facts, errors)
    {on, errors} = handlers(n.on, env, facts, errors)

    # LiveView's hook finds the element of a `target_value()` or a `uid()`
    # by its part.
    errors =
      if n.part == nil and Enum.any?(on, fn {_, e} -> browser_detail?(e.typed) end),
        do: [
          err(
            n,
            "An element whose event detail reads `target_value()` or `uid()` needs a `:part`, which LiveView's hook finds it by."
          )
          | errors
        ],
        else: errors

    # A native date or time control shows its value in the browser's
    # locale, so a format there would be undone.
    errors =
      if n.tag == "input" and native_date_input?(attrs) and
           Enum.any?(attrs, &match?(%Attr{value: %Expr{typed: t}} when t != nil, &1)) and
           Enum.any?(attrs, fn
             %Attr{value: %Expr{typed: t}} -> Pyro.Template.Lower.find(t, :format) != nil
             _ -> false
           end),
         do: [
           err(
             n,
             "`format/3` is for displays: a `date`, `time` or `datetime-local` input always shows its value in the browser's locale. Give it the ISO value."
           )
           | errors
         ],
         else: errors

    {children, errors} = check_nodes(n.children, env, facts, errors)
    {%{n | attrs: attrs, on: on, children: children}, errors}
  end

  defp check_node(%Component{} = n, env, facts, errors) do
    written = n
    {n, env, errors} = check_ext(n, env, facts, errors)
    {attrs, errors} = component_attrs(n, env, facts, errors)
    {on, errors} = component_handlers(n, env, facts, errors)
    n = %{n | on: on}
    {children, errors} = check_nodes(n.children, env, facts, errors)
    ir = env[:component] && env.component.(n.module)
    # The caller's records narrow the slots that get an item (`open_map`).
    item = ir && passed_item(ir, attrs)

    {slots, errors} =
      Enum.map_reduce(n.slots, errors, fn s, errors ->
        {condition, facts, errors} =
          case s.condition do
            nil ->
              {nil, facts, errors}

            c ->
              {c, errors} = condition(c, env, facts, errors)
              {c, facts(c) ++ facts, errors}
          end

        {s, env, errors} = check_ext(s, env, facts, errors, written)
        {entry_attrs, errors} = entry_attrs(n, ir, s, env, facts, errors)
        {let, env, errors} = slot_let(n, s, env, errors, item)
        {children, errors} = check_nodes(s.children, env, facts, errors)

        {%{s | condition: condition, attrs: entry_attrs, let: let, children: children}, errors}
      end)

    {%{n | attrs: attrs, children: children, slots: slots}, errors}
  end

  defp check_node(%Slot{} = n, env, facts, errors) do
    errors =
      if n.name in env.slots or is_nil(n.name),
        do: errors,
        else: [
          err(
            n,
            "`<:slot name=\"#{n.name}\">` renders the slot #{inspect(n.name)}, which the component does not declare. Add `slot #{inspect(n.name)}`."
          )
          | errors
        ]

    # LiveView passes the default slot whenever the call has a body, even one
    # with only named slots, so it cannot tell an empty default slot; Solid
    # can. A fallback would render differently, so it is not in the DSL.
    errors =
      if n.name == :inner_block and significant?(n.children),
        do: [
          err(
            n,
            "the default slot cannot have a fallback: LiveView passes it whenever the call has a body, even one with only named slots. Render the fallback with `:if` and `:else` on a prop, such as `<span :if={label != nil}>{label}</span><span :else><:slot /></span>`."
          )
          | errors
        ],
        else: errors

    {arg, errors} = slot_arg(n, env, facts, errors)
    {entry, errors} = slot_entry(n, env, facts, errors)
    {children, errors} = check_nodes(n.children, env, [{:not_slotted, n.name} | facts], errors)
    {%{n | arg: arg, entry: entry, children: children}, errors}
  end

  defp check_node(%FragmentCall{} = n, env, facts, errors) do
    if Map.has_key?(env.fragments, n.name),
      do: fragment_args(n, env, facts, errors),
      else:
        {n,
         [
           err(
             n,
             "`<.#{n.name} />` names no fragment. The fragments are: #{names(Map.keys(env.fragments))}."
           )
           | errors
         ]}
  end

  defp check_node(%Expr{} = e, env, facts, errors) do
    case expr(e, env, facts) do
      {:ok, {:format, _, kind, [value], opts} = typed} ->
        if kind in Pyro.Format.time_kinds() and type_of(value) == :string,
          do: {time_element(e, typed, value, kind, opts), errors},
          else: {%{e | typed: typed}, errors}

      {:ok, typed} ->
        case base(type_of(typed)) do
          t when t in [:string, :icon, :id, :integer] or elem(t, 0) == :enum ->
            {%{e | typed: typed}, errors}

          t ->
            {e,
             [
               err(e, "`{#{e.source}}` is #{show(t)}; text takes a string or an integer.")
               | errors
             ]}
        end

      {:error, message, meta} ->
        {e, [err_meta(meta, e, message) | errors]}
    end
  end

  defp check_node(%Text{} = t, _env, _facts, errors), do: {t, errors}
  defp check_node(%Pyro.Template.Comment{} = c, _env, _facts, errors), do: {c, errors}

  # A call passes each of the fragment's args, typed as a nested
  # component's props are.
  defp fragment_args(%FragmentCall{} = n, env, facts, errors) do
    args = Map.get(env[:fragment_args] || %{}, n.name, [])
    given = Enum.map(n.attrs, & &1.name)
    fake = %{module: "<.#{n.name}>"}

    missing =
      for {name, _} <- args, Atom.to_string(name) not in given do
        err(
          n,
          "`<.#{n.name} />` needs `#{name}={...}`: the fragment's args are #{names(Keyword.keys(args))}."
        )
      end

    {attrs, errors} =
      Enum.map_reduce(n.attrs, Enum.reverse(missing) ++ errors, fn %Attr{} = a, errors ->
        case Enum.find(args, fn {k, _} -> Atom.to_string(k) == a.name end) do
          {name, type} ->
            component_attr(
              a,
              %Pyro.IR.Prop{name: name, type: type, required: true},
              fake,
              env,
              facts,
              errors
            )

          nil ->
            {a,
             [
               err(
                 a,
                 "`<.#{n.name} />` has no arg `#{a.name}`. Its args are: #{names(Keyword.keys(args))}."
               )
               | errors
             ]}
        end
      end)

    {%{n | attrs: attrs}, errors}
  end

  # Conditions --------------------------------------------------------------------

  defp condition(%Expr{} = e, env, facts, errors) do
    case expr(e, env, facts) do
      {:ok, typed} ->
        case type_of(typed) do
          :boolean ->
            {%{e | typed: typed}, errors}

          t ->
            {%{e | typed: {:lit, :boolean, false}},
             [
               err(
                 e,
                 "`:if={#{e.source}}` is #{show(t)}, not a boolean. #{truthiness_fix(e.source, t)}"
               )
               | errors
             ]}
        end

      {:error, message, meta} ->
        {%{e | typed: {:lit, :boolean, false}}, [err_meta(meta, e, message) | errors]}
    end
  end

  defp significant?(nodes) do
    Enum.any?(nodes, fn
      %Text{text: t} -> String.trim(t) != ""
      %Pyro.Template.Comment{} -> false
      _ -> true
    end)
  end

  defp truthiness_fix(source, {:optional, _}),
    do: "Write `#{source} != nil`."

  defp truthiness_fix(_source, _), do: "Conditions have no truthiness."

  # The facts that hold when a typed condition is true.
  defp facts(%Expr{typed: typed}), do: facts(typed)
  defp facts({:op, :boolean, :and, [a, b]}), do: facts(a) ++ facts(b)
  defp facts({:op, :boolean, :or, [a, b]}), do: [{:any, facts(a), facts(b)}]
  defp facts({:op, :boolean, :neq, [{:var, _, name}, {:lit, nil, nil}]}), do: [{:present, name}]

  defp facts({:op, :boolean, :neq, [{:param, {:optional, _}, name}, {:lit, nil, nil}]}),
    do: [{:present, name}]

  defp facts({:op, :boolean, :neq, [{:arg, {:optional, _}, name}, {:lit, nil, nil}]}),
    do: [{:present, name}]

  defp facts({:op, :boolean, :neq, [{:lit, nil, nil}, {:var, _, name}]}), do: [{:present, name}]

  defp facts({:op, :boolean, :neq, [{:detail, {:optional, _}, key}, {:lit, nil, nil}]}),
    do: [{:present, {:detail, key}}]

  defp facts({:op, :boolean, :neq, [{:field, {:optional, _}, s, key}, {:lit, nil, nil}]}),
    do: present_field(s, key)

  defp facts({:op, :boolean, :neq, [{:lit, nil, nil}, {:field, {:optional, _}, s, key}]}),
    do: present_field(s, key)

  defp facts({:slotted, :boolean, name}), do: [{:slotted, name}]

  defp facts({:op, :boolean, :neq, [{:variant, _, key, arg}, {:lit, nil, nil}]}),
    do: [{:present_variant, key, arg}]

  defp facts({:op, :boolean, :not, [{:slotted, :boolean, name}]}), do: [{:not_slotted, name}]
  defp facts({:op, :boolean, :not, [a]}), do: enum_facts(a, false)
  defp facts(typed), do: enum_facts(typed, true)

  # The facts that hold when it is false.
  defp negate(%Expr{typed: typed}), do: negate(typed)
  defp negate({:op, :boolean, :or, [a, b]}), do: negate(a) ++ negate(b)
  defp negate({:op, :boolean, :eq, [{:var, _, name}, {:lit, nil, nil}]}), do: [{:present, name}]

  # The `else` of `if x == nil` on a helper's argument or a fragment's arg.
  defp negate({:op, :boolean, :eq, [{kind, {:optional, _}, name}, {:lit, nil, nil}]})
       when kind in [:param, :arg],
       do: [{:present, name}]

  defp negate({:op, :boolean, :eq, [{:detail, {:optional, _}, key}, {:lit, nil, nil}]}),
    do: [{:present, {:detail, key}}]

  defp negate({:op, :boolean, :eq, [{:field, {:optional, _}, s, key}, {:lit, nil, nil}]}),
    do: present_field(s, key)

  defp negate({:slotted, :boolean, name}), do: [{:not_slotted, name}]
  defp negate({:op, :boolean, :not, [a]}), do: facts(a)
  defp negate(typed), do: enum_facts(typed, false)

  # `tone == :neutral`, `tone != :neutral`, `tone in [:info, :danger]` on
  # an enum that a condition can narrow (a prop, an arg, a loop variable,
  # their fields, a detail): `{:enum_in, key, values}` when the value is one
  # of the values, `{:enum_out, key, values}` when it is none of them.
  # `holds?` is whether the condition is true.
  defp enum_facts({:op, :boolean, op, [a, b]}, holds?) when op in [:eq, :neq, :in] do
    case enum_test(op, a, b) do
      {key, values} ->
        if holds? == (op != :neq),
          do: [{:enum_in, key, values}],
          else: [{:enum_out, key, values}]

      nil ->
        []
    end
  end

  defp enum_facts(_typed, _holds?), do: []

  defp enum_test(:in, a, {:list_lit, _, items}), do: enum_key_values(a, items)

  defp enum_test(_eq, a, b) do
    enum_key_values(a, [b]) || enum_key_values(b, [a])
  end

  defp enum_key_values(ref, lits) do
    values = for {:lit, {:enum, _}, v} <- lits, do: v
    key = narrow_key(ref)

    if key != nil and values != [] and length(values) == length(lits) and
         match?({:enum, _}, base(type_of(ref))),
       do: {key, values}
  end

  # The key under which the facts narrow a value (as `present?/2` reads
  # them), or nil for a value that no condition narrows.
  defp narrow_key({kind, _, name}) when kind in [:var, :param, :arg] and is_atom(name),
    do: name

  defp narrow_key({:field, _, subject, key}), do: field_path(subject, key)
  defp narrow_key({:detail, _, key}) when is_atom(key), do: {:detail, key}

  # A function of one narrowable value (`action_of(form)`): the conditions on
  # its result narrow it, as they narrow a field.
  defp narrow_key({:fun, _, {name, _module}, [arg | _]}) do
    case narrow_key(arg) do
      nil -> nil
      key -> {:fun, name, key}
    end
  end

  defp narrow_key(_), do: nil

  # An enum that the facts narrow: inside `:if={tone != :neutral}` (or
  # the `else` of `tone == :neutral`), `tone` is the enum without
  # `:neutral`; inside `tone in [:info, :danger]`, one of those two, and set.
  # The value is `{:narrow, type, typed}` around its read: Elixir reads it
  # as it is, TypeScript asserts the narrowed type (`p.tone as "info" |
  # "danger"`), which it does not always infer (in a `<Show>`'s children).
  defp narrow(typed, facts) do
    with key when key != nil <- narrow_key(typed),
         {:enum, values} <- base(type_of(typed)),
         {left, set?} when left != [] <- enum_values(key, {values, false}, facts),
         type = enum_type(left, set? or not match?({:optional, _}, type_of(typed))),
         true <- type != type_of(typed) do
      {:narrow, type, typed}
    else
      _ -> typed
    end
  end

  defp enum_type(values, true), do: {:enum, values}
  defp enum_type(values, false), do: {:optional, {:enum, values}}

  @doc """
  The values of an enum read that the conditions around a node leave
  (`env.facts` of an extension's `check/3`): inside `:if={tone ==
  :info}`, `[:info]` of `[:info, :danger]`. `read` is the typed read
  (`{:field, type, {:var, type, :p}, :tone}`, or a function of one, such
  as `{:fun, type, {:action_of, module}, [{:param, type, :form}]}`), or
  the reference of a prop's or a variable's field: `{:field, {:var, :p},
  :tone}` (a prop), `{:field, {:param, :p}, :tone}` (a variable).
  """
  def enum_left(facts, read, values) when is_list(facts) do
    key =
      case read do
        {:field, {kind, name}, field} when kind in [:var, :param, :arg] ->
          {:field, {kind, name}, field}

        typed ->
          narrow_key(typed)
      end

    if key == nil, do: values, else: elem(enum_values(key, {values, false}, facts), 0)
  end

  # The values that the facts leave to `key`, and whether they prove it set.
  defp enum_values(key, acc, facts) do
    Enum.reduce(facts, acc, fn
      {:enum_in, ^key, vs}, {values, _set?} ->
        {Enum.filter(values, &(&1 in vs)), true}

      {:enum_out, ^key, vs}, {values, set?} ->
        {values -- vs, set?}

      {:any, a, b}, {values, set?} = acc ->
        {va, sa} = enum_values(key, acc, a)
        {vb, sb} = enum_values(key, acc, b)
        {Enum.filter(values, &(&1 in va or &1 in vb)), set? or (sa and sb)}

      _, acc ->
        acc
    end)
  end

  # A comparison reads the value itself, not its narrowed form.
  defp unnarrow({:narrow, _, typed}), do: typed
  defp unnarrow(typed), do: typed

  defp present_field(subject, key) do
    case field_path(subject, key) do
      nil -> []
      path -> [{:present, path}]
    end
  end

  # The path of a field read (`record.batch.note`) that a condition can
  # narrow: a field of a prop, a loop variable or an arg, through fields.
  defp field_path(subject, key) do
    case subject_path(subject) do
      nil -> nil
      path -> {:field, path, key}
    end
  end

  defp subject_path({kind, _, name}) when kind in [:var, :param, :arg] and is_atom(name),
    do: {kind, name}

  defp subject_path({:field, _, subject, key}), do: field_path(subject, key)
  defp subject_path(_), do: nil

  defp present?(name, facts) do
    Enum.any?(facts, fn
      {:present, ^name} ->
        true

      {:any, a, b} ->
        rest = Enum.reject(facts, &match?({:any, ^a, ^b}, &1))
        branch?(name, a ++ rest) and branch?(name, b ++ rest)

      _ ->
        false
    end)
  end

  # A branch of an `or` proves `name` present, or cannot hold.
  defp branch?(name, facts), do: present?(name, facts) or contradiction?(facts)

  defp contradiction?(facts) do
    Enum.any?(facts, fn
      {:slotted, s} -> {:not_slotted, s} in facts
      _ -> false
    end)
  end

  # Attributes ----------------------------------------------------------------------

  defp attrs(attrs, %Element{} = el, env, facts, errors) do
    Enum.map_reduce(attrs, errors, fn %Attr{} = a, errors ->
      cond do
        not Pyro.Template.Attributes.valid_name?(a.name) ->
          {a, [err(a, "`#{a.name}` is not a valid attribute name.") | errors]}

        # A part's own id comes from `id_of/1`; the root's is the caller's.
        a.name == "id" and match?(%Expr{quoted: {:id_of, _, [_]}}, a.value) ->
          attr_value(a, :string, el, env, facts, errors)

        # A family member's id comes from its parent, such as a Tab's
        # `base <> "-" <> value`, which `aria-labelledby` of the panel names.
        a.name == "id" and Map.get(env, :member?) and match?(%Expr{}, a.value) ->
          attr_value(a, :string, el, env, facts, errors)

        # A part's id from an id that the caller gives, such as Field's
        # `for <> "-description"`, which its control names.
        a.name == "id" and el.part != nil and match?(%Expr{}, a.value) ->
          attr_value(a, :string, el, env, facts, errors)

        # A template outside a component (`standalone: true`) has no root
        # class and no caller: it styles its elements with its own classes.
        a.name == "class" and Map.get(env, :standalone, false) ->
          attr_value(a, :string, el, env, facts, errors)

        a.name in ~w(class id) ->
          {a,
           [
             err(
               a,
               "`#{a.name}` is set by Pyro (#{reserved(a.name)}), so a template does not write it."
             )
             | errors
           ]}

        String.starts_with?(a.name, "on") and String.length(a.name) > 2 ->
          {a,
           [
             err(
               a,
               "Write events as `:on-#{String.slice(a.name, 2..-1//1)}={...}`, not `#{a.name}`."
             )
             | errors
           ]}

        # A DOM property (`indeterminate`): LiveView's hook sets it on the
        # part, from the rendered `data-indeterminate`.
        Pyro.Template.Attributes.kind(a.name) == :property and
            (el.tag != "input" or el.part == nil or not match?(%Expr{}, a.value)) ->
          {a,
           [
             err(
               a,
               "`#{a.name}` is a property of an `<input>` with a `:part` (LiveView's hook sets it on the part), bound to a boolean: `<input :part=\"select_all\" type=\"checkbox\" #{a.name}={mixed} />`."
             )
             | errors
           ]}

        true ->
          attr_value(a, Pyro.Template.Attributes.kind(a.name), el, env, facts, errors)
      end
    end)
  end

  defp for_list(n, var, e, env, facts, errors) do
    case expr(e, env, facts) do
      {:ok, typed} ->
        case type_of(typed) do
          {:list, item} ->
            params = if n.index, do: %{var => item, n.index => :integer}, else: %{var => item}
            env = Map.update(env, :params, params, &Map.merge(&1, params))

            errors =
              if n.index,
                do: local_errors(n.index, e) ++ local_errors(var, e) ++ errors,
                else: local_errors(var, e) ++ errors

            {key, errors} = for_key(n.key, env, facts, errors)
            {body, errors} = check_node(n.body, env, facts, errors)
            {%{n | var: var, list: typed, key: key, body: body}, errors}

          other ->
            {n,
             [
               err(
                 e,
                 "`:for={#{var} <- #{Macro.to_string(e.quoted)}}` goes over a list or a range, but this is #{show(other)}."
               )
               | errors
             ]}
        end

      {:error, message, meta} ->
        {n, [err_meta(meta, e, message) | errors]}
    end
  end

  # `<:slot name="col" entry={c}>`: a slot with entries renders one of
  # them, which the template reads from the list (`:for={c <- col}`).
  defp slot_entry(%Slot{name: name, entry: nil} = n, env, _facts, errors) do
    if Map.has_key?(env[:entry_slots] || %{}, name),
      do:
        {nil,
         [
           err(
             n,
             "The slot #{inspect(name)} has entries: render one with `<:slot name=\"#{name}\" entry={entry}>`, inside `:for={entry <- #{name}}`."
           )
           | errors
         ]},
      else: {nil, errors}
  end

  defp slot_entry(%Slot{name: name, entry: %Expr{} = e}, env, facts, errors) do
    case {Map.get(env[:entry_slots] || %{}, name), expr(e, env, facts)} do
      {nil, _} ->
        {nil,
         [
           err(
             e,
             "The slot #{inspect(name)} has no entries: declare it with `slot #{inspect(name)}, entry: [...]`."
           )
           | errors
         ]}

      {fields, {:ok, typed}} ->
        if assignable?(type_of(typed), {:map, fields}),
          do: {%{e | typed: typed}, errors},
          else:
            {e,
             [
               err(
                 e,
                 "`entry={#{e.source}}` is #{show(type_of(typed))}, but an entry of the slot #{inspect(name)} is #{show({:map, fields})}."
               )
               | errors
             ]}

      {_, {:error, message, meta}} ->
        {e, [err_meta(meta, e, message) | errors]}
    end
  end

  # `<:slot name="item" arg={item}>`: a slot declared with `arg:` gets a
  # value of that type; any other slot gets none.
  defp slot_arg(%Slot{name: name, arg: nil} = n, env, _facts, errors) do
    case Map.get(env[:slot_args] || %{}, name) do
      nil ->
        {nil, errors}

      type ->
        {nil,
         [
           err(
             n,
             "The slot #{inspect(name)} gets a value (#{show(type)}): `<:slot name=\"#{name}\" arg={...}>`."
           )
           | errors
         ]}
    end
  end

  defp slot_arg(%Slot{name: name, arg: %Expr{} = e}, env, facts, errors) do
    case {Map.get(env[:slot_args] || %{}, name), expr(e, env, facts)} do
      {nil, _} ->
        {nil,
         [
           err(
             e,
             "The slot #{inspect(name)} gets no value: declare it with `slot #{inspect(name)}, arg: type`."
           )
           | errors
         ]}

      {type, {:ok, typed}} ->
        if assignable?(type_of(typed), type),
          do: {%{e | typed: typed}, errors},
          else:
            {e,
             [
               err(
                 e,
                 "`arg={#{e.source}}` is #{show(type_of(typed))}, but the slot #{inspect(name)} gets #{show(type)}."
               )
               | errors
             ]}

      {_, {:error, message, meta}} ->
        {e, [err_meta(meta, e, message) | errors]}
    end
  end

  # `<:item :let={item}>`: the variable has the type of the nested
  # component's slot argument, with the caller's records in place of the
  # component's open map (`passed_item/2`).
  defp slot_let(_n, %{let: nil}, env, errors, _item), do: {nil, env, errors}

  defp slot_let(%Component{} = n, %{let: %Expr{} = e} = s, env, errors, item) do
    ir = env[:component] && env.component.(n.module)
    slot = ir && Enum.find(ir.slots, &(&1.name == s.name))

    case {e.quoted, slot} do
      {{var, _, ctx}, %{arg: type}} when is_atom(var) and is_atom(ctx) and type != nil ->
        type = if item, do: substitute(type, ir.open_map, item), else: type
        env = Map.update(env, :params, %{var => type}, &Map.put(&1, var, type))
        {var, env, local_errors(var, e) ++ errors}

      {{var, _, ctx}, _} when is_atom(var) and is_atom(ctx) ->
        {nil, env,
         [
           err(
             e,
             "`<:#{s.name} :let={#{var}}>`: the slot #{inspect(s.name)} of #{inspect(n.module)} gets no value."
           )
           | errors
         ]}

      _ ->
        {nil, env, [err(e, "`:let` takes a variable: `:let={item}`.") | errors]}
    end
  end

  @doc """
  The type of the caller's records that a nested component gets, from its
  typed attributes: a component with an open map (`Pyro.IR.Component`'s
  `open_map`, the item of an open `collection` or of an open map prop) is
  generic over it, so where the caller passes `rows={batches}` with
  `batches` a list of richer maps, its slots that get an item (`:let`) get
  the caller's map. Nil when no attribute fills the open map.
  """
  def passed_item(%{open_map: nil}, _attrs), do: nil

  def passed_item(%{open_map: open} = ir, attrs) do
    props = Map.new(ir.props, &{Atom.to_string(&1.name), &1})

    Enum.find_value(attrs, fn
      %Attr{name: name, value: %Expr{typed: typed}} when typed != nil ->
        case Map.fetch(props, name) do
          {:ok, prop} -> infer_item(prop.type, type_of(typed), open)
          :error -> nil
        end

      _ ->
        nil
    end)
  end

  def passed_item(_ir, _attrs), do: nil

  defp infer_item(open, {:map, _} = passed, open), do: passed
  defp infer_item({:list, d}, {:list, p}, open), do: infer_item(d, p, open)
  defp infer_item({:optional, d}, p, open), do: infer_item(d, base(p), open)

  defp infer_item({:map, declared}, {:map, passed}, open) when is_list(passed) do
    Enum.find_value(declared, fn {k, t} ->
      case Keyword.fetch(passed, k) do
        {:ok, p} -> infer_item(t, p, open)
        :error -> nil
      end
    end)
  end

  defp infer_item(_declared, _passed, _open), do: nil

  @doc "`type` with each occurrence of the map `open` replaced by `item`."
  def substitute(open, open, item), do: item
  def substitute({:list, t}, open, item), do: {:list, substitute(t, open, item)}
  def substitute({:optional, t}, open, item), do: {:optional, substitute(t, open, item)}

  def substitute({:map, fields}, open, item) when is_list(fields),
    do: {:map, Enum.map(fields, fn {k, t} -> {k, substitute(t, open, item)} end)}

  def substitute(t, _open, _item), do: t

  # `<:col id="name" label="Name">`: an entry of a slot with entries takes
  # the slot's `entry:` fields as attributes, typed as a nested component's
  # props are; every field that is not optional is required. A slot
  # without entries takes none.
  defp entry_attrs(_n, nil, s, _env, _facts, errors), do: {s.attrs, errors}

  defp entry_attrs(%Component{} = n, ir, s, env, facts, errors) do
    case Enum.find(ir.slots, &(&1.name == s.name)) do
      %Pyro.IR.Slot{entry: fields} when is_list(fields) ->
        errors = Enum.reverse(missing_entry_fields(n, s, fields)) ++ errors
        Enum.map_reduce(s.attrs, errors, &entry_attr(&1, &2, n, ir, s, fields, env, facts))

      _ when s.attrs == [] ->
        {[], errors}

      slot ->
        {s.attrs, no_entry_attrs(n, s, slot) ++ errors}
    end
  end

  defp missing_entry_fields(n, s, fields) do
    given = Enum.map(s.attrs, & &1.name)

    for {name, type} <- fields,
        not match?({:optional, _}, type),
        Atom.to_string(name) not in given do
      err(
        s,
        "`<:#{s.name}>` of #{inspect(n.module)} needs `#{name}=...`: an entry of the slot #{inspect(s.name)} has #{entry_fields(fields)}."
      )
    end
  end

  # One attribute of an entry, typed as the prop of its field.
  defp entry_attr(%Attr{} = a, errors, n, ir, s, fields, env, facts) do
    case Enum.find(fields, fn {k, _} -> Atom.to_string(k) == a.name end) do
      {name, {:optional, type}} ->
        component_attr(a, %Pyro.IR.Prop{name: name, type: type}, ir, env, facts, errors)

      {name, type} ->
        prop = %Pyro.IR.Prop{name: name, type: type, required: true}
        component_attr(a, prop, ir, env, facts, errors)

      nil ->
        keys = Keyword.keys(fields)

        message =
          "an entry of the slot #{inspect(s.name)} of #{inspect(n.module)} has no field `#{a.name}`.#{did_you_mean(a.name, keys)} Its fields are: #{names(keys)}."

        {a, [err(a, message) | errors]}
    end
  end

  defp no_entry_attrs(n, s, slot) do
    why =
      if slot,
        do: "the slot #{inspect(s.name)} of #{inspect(n.module)} has no entries",
        else: "#{inspect(n.module)} has no slot #{inspect(s.name)}"

    for a <- Enum.reverse(s.attrs) do
      err(
        a,
        "`<:#{s.name} #{a.name}=...>`: #{why}, so its entries take no attributes. Declare it with `slot #{inspect(s.name)}, entry: [#{a.name}: type]`."
      )
    end
  end

  defp entry_fields(fields) do
    Enum.map_join(fields, ", ", fn
      {k, {:optional, _}} -> "`#{k}` (optional)"
      {k, _} -> "`#{k}`"
    end)
  end

  # `:key={item.id}`: a string, an id or an integer that is never nil.
  defp for_key(nil, _env, _facts, errors), do: {nil, errors}

  defp for_key(%Expr{} = e, env, facts, errors) do
    case expr(e, env, facts) do
      {:ok, typed} ->
        if type_of(typed) in [:string, :id, :integer],
          do: {%{e | typed: typed}, errors},
          else:
            {e,
             [
               err(
                 e,
                 "`:key={#{e.source}}` is #{show(type_of(typed))}; a key is a string, an id or an integer that is never nil."
               )
               | errors
             ]}

      {:error, message, meta} ->
        {e, [err_meta(meta, e, message) | errors]}
    end
  end

  # `:tag={heading(level)}`: a string, on an element with a part (Solid
  # names the dynamic element after it).
  defp dynamic_tag(%Element{dynamic_tag: nil} = n, _env, _facts, errors), do: {n, errors}

  defp dynamic_tag(%Element{dynamic_tag: %Expr{} = e} = n, env, facts, errors) do
    case expr(e, env, facts) do
      {:ok, typed} ->
        cond do
          base(type_of(typed)) != :string ->
            {n,
             [
               err(e, "`:tag={#{e.source}}` is #{show(type_of(typed))}, but a tag is a string.")
               | errors
             ]}

          n.part == nil ->
            {n, [err(e, "An element with `:tag` needs a `:part`, which names it.") | errors]}

          true ->
            {%{n | dynamic_tag: %{e | typed: typed}}, errors}
        end

      {:error, message, meta} ->
        {n, [err_meta(meta, e, message) | errors]}
    end
  end

  defp reserved("class"), do: "the root class and the caller's `class`"
  defp reserved("id"), do: "the caller's `id`"

  defp attr_value(%Attr{value: true} = a, _kind, _el, _env, _facts, errors), do: {a, errors}

  defp attr_value(%Attr{value: {:string, _}} = a, _kind, _el, _env, _facts, errors),
    do: {a, errors}

  defp attr_value(%Attr{value: %Expr{} = e} = a, kind, _el, env, facts, errors) do
    case expr(e, env, facts) do
      {:ok, typed} ->
        t = type_of(typed)

        if attr_accepts?(kind, t) do
          {%{a | value: %{e | typed: typed}}, errors}
        else
          {a,
           [
             err(
               e,
               "`#{a.name}={#{e.source}}` is #{show(t)}, but `#{a.name}` takes #{kind_text(kind)}."
             )
             | errors
           ]}
        end

      {:error, message, meta} ->
        {a, [err_meta(meta, e, message) | errors]}
    end
  end

  defp attr_accepts?(kind, t) when kind in [:boolean, :property], do: t == :boolean
  defp attr_accepts?(:aria_bool, t), do: base(t) in [:boolean, :string]
  defp attr_accepts?(:aria_true, t), do: base(t) in [:boolean, :string]
  defp attr_accepts?(:number, t), do: base(t) in [:integer]

  defp attr_accepts?(_kind, t),
    do: base(t) in [:string, :icon, :id, :integer] or enum?(base(t))

  defp enum?({:enum, _}), do: true
  defp enum?(_), do: false

  defp kind_text(kind) when kind in [:boolean, :property], do: "a boolean"
  defp kind_text(:aria_bool), do: "a boolean (written as \"true\" or \"false\")"
  defp kind_text(:aria_true), do: "a boolean (written as \"true\", or absent)"
  defp kind_text(:number), do: "an integer"
  defp kind_text(_), do: "a string"

  # `emit(...) |> debounce(200)`, `|> throttle(100)`, `|> then_focus(:part,
  # key)`: the emit, typed as alone, and its modifiers.
  defp handlers(on, env, facts, errors) do
    Enum.map_reduce(on, errors, fn {event, %Expr{} = e}, errors ->
      case modifiers(e.quoted, env, facts) do
        {:ok, _quoted, []} ->
          handler(event, e, env, facts, errors)

        {:ok, quoted, modifiers} ->
          case handler(event, %{e | quoted: quoted}, env, facts, errors) do
            {{^event, %Expr{typed: {:emit, _, _}} = typed}, ^errors} ->
              {{event, %{typed | quoted: e.quoted, modifiers: modifiers}}, errors}

            {{^event, _}, ^errors} ->
              {{event, e},
               [err(e, "`debounce`, `throttle` and `then_focus` follow an `emit(...)`.") | errors]}

            other ->
              other
          end

        {:error, message} ->
          {{event, e}, [err(e, message) | errors]}
      end
    end)
  end

  defp modifiers({:|>, _, [lhs, rhs]}, env, facts) do
    with {:ok, quoted, before} <- modifiers(lhs, env, facts),
         {:ok, modifier} <- modifier(rhs, env, facts) do
      {:ok, quoted, before ++ [modifier]}
    end
  end

  defp modifiers(quoted, _env, _facts), do: {:ok, quoted, []}

  defp modifier({kind, _, [ms]}, _env, _facts) when kind in [:debounce, :throttle] do
    if is_integer(ms) and ms > 0,
      do: {:ok, {kind, ms}},
      else: {:error, "`#{kind}/1` takes a number of milliseconds, such as `#{kind}(200)`."}
  end

  defp modifier({:then_focus, _, [part]}, _env, _facts) when is_atom(part),
    do: {:ok, {:then_focus, part, nil}}

  defp modifier({:then_focus, meta, [part, key]}, env, facts) when is_atom(part) do
    typed = t(key, env, facts)

    if base(type_of(typed)) in [:string, :integer, :id],
      do: {:ok, {:then_focus, part, typed}},
      else:
        fail(
          "`then_focus/2` takes a string or an integer key, but this is #{show(type_of(typed))}.",
          meta
        )
  catch
    {:type_error, message, _meta} -> {:error, message}
  end

  defp modifier(_other, _env, _facts),
    do:
      {:error,
       "An emit takes `|> debounce(ms)`, `|> throttle(ms)` or `|> then_focus(:part, key)`."}

  defp handler(event, %Expr{} = e, env, facts, errors) do
    # A popover's `toggle` has its new state, `detail(:open)`.
    env =
      if event == "toggle",
        do: Map.merge(env, %{toggle_detail: true, child_event: "the event `toggle`"}),
        else: env

    case e.quoted do
      # Escape is a widget key (`Pyro.Keys.Extension`).
      _quoted when event == "escape" ->
        {{event, e},
         [
           err(
             e,
             "`:on-escape` is gone: Escape is a key of `:keys`, such as `:keys=\"Escape -> #{e.source}\"`."
           )
           | errors
         ]}

      # `:on-keydown={controller(:keydown)}`: a function of the controller.
      {:controller, _, [fun]} when is_atom(fun) ->
        exports = Map.get(env, :controller) || []

        if fun in exports,
          do: {{event, %{e | typed: {:controller, nil, fun}}}, errors},
          else:
            {{event, e},
             [
               err(
                 e,
                 "`controller(#{inspect(fun)})` names no exported function of the controller. Its functions are: #{names(exports)}."
               )
               | errors
             ]}

      # `:on-click={toggle()}`: an action of the component.
      {action, _, []} when is_atom(action) ->
        wants = Map.get(Map.get(env, :action_args, %{}), action, [])

        cond do
          action in Map.get(env, :actions, []) and wants != [] ->
            {{event, e},
             [
               err(
                 e,
                 "`#{action}()` takes #{Enum.map_join(wants, ", ", &"`#{elem(&1, 0)}`")}: write `#{action}(#{Enum.map_join(wants, ", ", &elem(&1, 0))})`."
               )
               | errors
             ]}

          action in Map.get(env, :actions, []) ->
            {{event, %{e | typed: {:action, nil, action}}}, errors}

          true ->
            {{event, e},
             [
               err(
                 e,
                 renamed_call(env, action) ||
                   "`#{action}()` names no action. Add `action #{inspect(action)} do ... end`."
               )
               | errors
             ]}
        end

      # `:on-click={manage(preset.id)}`: an action that takes values.
      {action, meta, [_ | _] = given} when is_atom(action) and action not in [:emit, :controller] ->
        case action_call(action, given, meta, env, facts) do
          {:ok, typed} -> {{event, %{e | typed: {:action, typed, action}}}, errors}
          {:error, message} -> {{event, e}, [err(e, message) | errors]}
        end

      # `emit(:page, page: n)`: the detail, typed against the event's.
      {:emit, meta, [name, [{_, _} | _] = given]} when is_atom(name) ->
        case emit_detail(name, given, meta, env, facts) do
          {:ok, typed} -> {{event, %{e | typed: {:emit, typed, name}}}, errors}
          {:error, message} -> {{event, e}, [err(e, message) | errors]}
        end

      {:emit, _, [name]} when is_atom(name) ->
        detail = Map.get(Map.get(env, :event_details, %{}), name, [])

        cond do
          not Enum.any?(env.events, &(&1 == name)) ->
            {{event, e},
             [
               err(
                 e,
                 "`emit(#{inspect(name)})` names no declared event. Add `event #{inspect(name)}`."
               )
               | errors
             ]}

          detail != [] ->
            keys = Enum.map_join(detail, ", ", fn {k, _} -> "#{k}: ..." end)

            {{event, e},
             [
               err(
                 e,
                 "event #{inspect(name)} has a detail: write `emit(#{inspect(name)}, #{keys})`."
               )
               | errors
             ]}

          true ->
            {{event, %{e | typed: {:emit, nil, name}}}, errors}
        end

      _ ->
        _ = facts
        {{event, e}, [err(e, "An event binding is `:on-#{event}={emit(:name)}`.") | errors]}
    end
  end

  # The error of a handler or a function that an extension renamed
  # (`c:Pyro.Template.Extension.renamed/0`), or nil.
  defp renamed_call(env, name),
    do: Pyro.Template.Extension.renamed(Map.get(env, :extensions, []), Atom.to_string(name))

  # The values of a call of an action, typed against its `arg`s.
  defp action_call(action, given, meta, env, facts) do
    wants = Map.get(Map.get(env, :action_args, %{}), action)

    cond do
      action not in Map.get(env, :actions, []) ->
        {:error,
         renamed_call(env, action) ||
           "`#{action}(...)` names no action. Add `action #{inspect(action)} do ... end`."}

      length(wants) != length(given) ->
        {:error,
         "`#{action}` takes #{length(wants)} value(s) (#{Enum.map_join(wants, ", ", &"`#{elem(&1, 0)}`")}), but the call gives #{length(given)}."}

      true ->
        typed =
          for {ast, {arg, type}} <- Enum.zip(given, wants) do
            tv = t(ast, Map.put(env, :handler, true), facts)

            unless assignable?(type_of(tv), type),
              do:
                fail(
                  "The value `#{arg}` of `#{action}` is #{show(type)}, but this is #{show(type_of(tv))}.",
                  meta
                )

            tv
          end

        {:ok, typed}
    end
  catch
    {:type_error, message, _meta} -> {:error, message}
  end

  defp emit_detail(name, given, meta, env, facts) do
    declared = Map.get(Map.get(env, :event_details, %{}), name)

    cond do
      declared == nil ->
        {:error,
         "`emit(#{inspect(name)}, ...)` names no declared event. Add `event #{inspect(name)}`."}

      Enum.sort(Keyword.keys(given)) != Enum.sort(Keyword.keys(declared)) ->
        {:error,
         "`emit(#{inspect(name)}, ...)` gives #{inspect(Keyword.keys(given))}, but the event's detail is #{inspect(Keyword.keys(declared))}."}

      true ->
        typed =
          for {key, ast} <- given do
            tv = t(ast, Map.put(env, :handler, true), facts)
            type = Keyword.fetch!(declared, key)

            unless assignable?(type_of(tv), type),
              do:
                fail(
                  "The detail `#{key}` of #{inspect(name)} is #{show(type)}, but this is #{show(type_of(tv))}.",
                  meta
                )

            {key, tv}
          end

        {:ok, typed}
    end
  catch
    {:type_error, message, _meta} -> {:error, message}
  end

  # `<Button :on-click={emit(:reveal)}>`: an event of the nested component
  # is fired as one of this component's own events, `{:emit, native?,
  # name}`. With a detail of literals and props (`emit(:dismiss, reason:
  # :cancel)`), `{:emit, native?, name, detail}`; the child's own detail is
  # not read. A function of the controller reads it:
  # `:on-change={controller(:picked, node.id)}`, `{:controller, args, fun}`.
  defp component_handlers(%Component{on: []}, _env, _facts, errors), do: {[], errors}

  # The widget keys of the component (`:keys`), bound on its root element,
  # are typed as an element's handlers.
  defp component_handlers(%Component{} = n, env, facts, errors) do
    {keyed, on} =
      Enum.split_with(n.on, fn {_, %Expr{modifiers: mods}} ->
        Enum.any?(mods, &match?({:keys, _, _}, &1))
      end)

    {on, errors} = nested_handlers(%{n | on: on}, env, facts, errors)
    {keyed, errors} = handlers(keyed, env, facts, errors)
    {on ++ keyed, errors}
  end

  defp nested_handlers(%Component{on: []}, _env, _facts, errors), do: {[], errors}

  defp nested_handlers(%Component{} = n, env, facts, errors) do
    ir = env.component && env.component.(n.module)
    child_events = if ir, do: Map.new(ir.events, &{Atom.to_string(&1.name), &1}), else: %{}

    Enum.map_reduce(n.on, errors, fn {event, %Expr{} = e}, errors ->
      key = String.replace(event, "-", "_")

      cond do
        ir && not Map.has_key?(child_events, key) ->
          {{event, e},
           [
             err(
               e,
               "#{inspect(n.module)} has no event `#{key}`. Its events are: #{names(Map.keys(child_events))}."
             )
             | errors
           ]}

        match?({:emit, _, [name]} when is_atom(name), e.quoted) and
            elem(e.quoted, 2) |> hd() |> then(&(&1 in env.events)) ->
          name = e.quoted |> elem(2) |> hd()
          child = Map.get(child_events, key)
          {{event, %{e | typed: {:emit, child && child.native, name}}}, errors}

        match?({:emit, _, [name, [{_, _} | _]]} when is_atom(name), e.quoted) ->
          {:emit, meta, [name, given]} = e.quoted
          child = Map.get(child_events, key)
          relay? = child != nil and child.detail != [] and not child.native
          child_env = child_env(env, n, key, child)

          result =
            cond do
              relay? and String.to_atom(key) in pushed_events(ir) ->
                {:error,
                 "#{inspect(n.module)}'s event `#{key}` sends a detail made in the LiveView render (`JS.push`), so `emit(#{inspect(name)}, ...)` cannot give one: LiveView cannot add to it."}

              true ->
                with {:ok, typed} <- emit_detail(name, given, meta, child_env, facts),
                     :ok <- relay_values(typed) do
                  {:ok, typed}
                end
            end

          case result do
            # A child's event with a detail, fired with this one's: Solid's
            # callback gets the child's detail; LiveView's hook builds it.
            {:ok, typed} when relay? ->
              {{event, %{e | typed: {:relay, name, typed}}}, errors}

            {:ok, typed} ->
              {{event, %{e | typed: {:emit, child && child.native, name, typed}}}, errors}

            {:error, message} ->
              {{event, e}, [err(e, message) | errors]}
          end

        # `if` or `cond` on the child's detail: each branch fires an event
        # of its own, or none.
        match?({kind, _, [_ | _]} when kind in [:if, :cond], e.quoted) ->
          child = Map.get(child_events, key)
          form = "`#{elem(e.quoted, 0)}`"

          result =
            cond do
              child == nil or child.detail == [] or child.native ->
                {:error,
                 "The #{form} that picks the event tests the detail of the child's event, but #{inspect(n.module)}'s event `#{key}` has none. Bind it with one `emit(...)`."}

              String.to_atom(key) in pushed_events(ir) ->
                {:error,
                 "#{inspect(n.module)}'s event `#{key}` sends a detail made in the LiveView render (`JS.push`), so the #{form} cannot pick the event by it."}

              true ->
                relay_branches(e.quoted, child_env(env, n, key, child), facts)
            end

          case result do
            {:ok, clauses} -> {{event, %{e | typed: {:relay_cond, clauses}}}, errors}
            {:error, message} -> {{event, e}, [err(e, message) | errors]}
          end

        # `:on-change={set_value(node.id, detail(:value))}`: an action of
        # this component, called with values of the render and of the
        # child's detail: `{:relay_action, action, [{arg, typed}]}`. LiveView's
        # hook computes the values that read `detail(...)`, so they read
        # nothing else of the render.
        nested_action?(e.quoted, env) ->
          {action, meta, given} = e.quoted
          child = Map.get(child_events, key)
          names = for {arg, _} <- Map.get(Map.get(env, :action_args, %{}), action, []), do: arg

          result =
            with {:ok, typed} <-
                   action_call(action, given, meta, child_env(env, n, key, child), facts),
                 named = Enum.zip(names, typed),
                 :ok <- nested_action_pushed(named, n, key, ir),
                 :ok <- relay_values(named),
                 do: {:ok, named}

          case result do
            {:ok, named} -> {{event, %{e | typed: {:relay_action, action, named}}}, errors}
            {:error, message} -> {{event, e}, [err(e, message) | errors]}
          end

        match?({:emit, _, [name]} when is_atom(name), e.quoted) ->
          name = e.quoted |> elem(2) |> hd()

          {{event, e},
           [
             err(
               e,
               "`emit(#{inspect(name)})` names no declared event. Add `event #{inspect(name)}`."
             )
             | errors
           ]}

        # `:on-change={controller(:picked, node.id)}`: a function of this
        # component's controller gets the child's detail, then the values.
        match?({:controller, _, [fun | _]} when is_atom(fun), e.quoted) ->
          {:controller, _, [fun | args]} = e.quoted
          exports = Map.get(env, :controller) || []

          typed_args =
            Enum.map(args, fn arg ->
              case expr(%{e | quoted: arg}, env, facts) do
                {:ok, typed} -> typed
                {:error, message, _meta} -> {:error, message}
              end
            end)

          pushed? = ir != nil and String.to_atom(key) in pushed_events(ir)

          cond do
            fun not in exports ->
              {{event, e},
               [
                 err(
                   e,
                   "`controller(#{inspect(fun)})` names no exported function of the controller. Its functions are: #{names(exports)}."
                 )
                 | errors
               ]}

            pushed? ->
              {{event, e},
               [
                 err(
                   e,
                   "#{inspect(n.module)}'s event `#{key}` sends a detail made in the LiveView render (`JS.push`), which a controller cannot read. Bind it with `emit(...)`."
                 )
                 | errors
               ]}

            error = Enum.find(typed_args, &match?({:error, _}, &1)) ->
              {{event, e}, [err(e, elem(error, 1)) | errors]}

            true ->
              {{event, %{e | typed: {:controller, typed_args, fun}}}, errors}
          end

        true ->
          {{event, e},
           [
             err(
               e,
               "An event of a nested component is `:on-#{event}={emit(:name)}`, an `if` or `cond` on `detail(...)` whose branches are emits, an action (`:on-#{event}={pick(detail(:id))}`), or `:on-#{event}={controller(:function)}`."
             )
             | errors
           ]}
      end
    end)
  end

  defp nested_action?({action, _, args}, env) when is_atom(action) and is_list(args),
    do: action not in [:emit, :controller, :if, :cond] and action in Map.get(env, :actions, [])

  defp nested_action?(_quoted, _env), do: false

  defp nested_action_pushed(named, n, key, ir) do
    if ir && Enum.any?(named, fn {_, v} -> reads_detail?(v) end) &&
         String.to_atom(key) in pushed_events(ir),
       do:
         {:error,
          "#{inspect(n.module)}'s event `#{key}` sends a detail made in the LiveView render (`JS.push`), which an action cannot read."},
       else: :ok
  end

  # The child's own detail, for `detail(:key)`; a native event's (a DOM
  # event) is not read.
  defp child_env(env, n, key, child) do
    Map.merge(env, %{
      child_detail: if(child && !child.native, do: child.detail, else: nil),
      child_event: "#{inspect(n.module)}'s event `#{key}`"
    })
  end

  # `if detail(:id) == "archive", do: emit(:archive, ...), else: emit(...)`,
  # or a `cond`: the branches in order, `{condition, {:relay, name,
  # detail}}`, with no condition on the last one for an `else` or `true ->`.
  # The conditions read only the child's detail and literals, because
  # LiveView tests them in the browser; a trailing `nil` fires no event.
  # Each branch is typed against its own event, and narrowed by its
  # condition and the negations of the ones before it.
  @no_event_last "Only the last branch fires no event (`else: nil` or `true -> nil`). Test the opposite first: `if not (...), do: emit(...)`."

  defp relay_branches(quoted, env, facts) do
    env = Map.put(env, :handler, true)
    branches = branches(quoted)
    last = length(branches) - 1

    {clauses, _} =
      branches
      |> Enum.with_index()
      |> Enum.map_reduce(facts, fn {{c, body, meta}, i}, facts ->
        tc = if c == true and i == last, do: nil, else: branch_condition(c, env, facts, meta)
        here = if tc, do: facts(tc) ++ facts, else: facts
        rest = if tc, do: negate(tc) ++ facts, else: facts

        cond do
          body != nil -> {{tc, branch_emit(body, env, here, meta)}, rest}
          i == last -> {nil, rest}
          true -> fail(@no_event_last, meta)
        end
      end)

    case Enum.reject(clauses, &is_nil/1) do
      [] -> fail(@no_event_last, nil)
      clauses -> {:ok, clauses}
    end
  catch
    {:type_error, message, _meta} -> {:error, message}
  end

  defp branches({:if, meta, [c, [{:do, yes} | _] = kw]}) do
    case Keyword.keys(kw) -- [:do, :else] do
      [] -> [{c, yes, meta}, {true, Keyword.get(kw, :else), meta}]
      _ -> fail("An `if` that picks the event has `do:` and `else:` only.", meta)
    end
  end

  defp branches({:cond, meta, [[do: [_ | _] = clauses]]}) do
    branches = for {:->, m, [[c], body]} <- clauses, do: {c, body, m}

    case List.last(branches) do
      {true, _, _} when length(branches) == length(clauses) ->
        branches

      _ ->
        fail(
          "A `cond` that picks the event has one condition per clause and ends with `true ->`: `true -> nil` fires no event.",
          meta
        )
    end
  end

  defp branches({kind, meta, _}),
    do:
      fail(
        "This `#{kind}` cannot pick the event: write `if c, do: emit(...), else: emit(...)` or `cond do c -> emit(...); true -> emit(...) end`.",
        meta
      )

  defp branch_condition(c, env, facts, meta) do
    tc = t(c, env, facts)
    expect!(tc, :boolean, "the condition that picks the event", meta)

    unless detail_only?(tc, []),
      do:
        fail(
          "The condition that picks the event reads a prop, a loop variable, a message or an id, but LiveView tests it in the browser, which has only the child's detail. Test `detail(...)` against literals, and give the render's values to the emits.",
          meta
        )

    tc
  end

  defp branch_emit({:emit, meta, [name]}, env, facts, _meta) when is_atom(name) do
    case Map.get(Map.get(env, :event_details, %{}), name) do
      [_ | _] = detail ->
        keys = Enum.map_join(detail, ", ", fn {k, _} -> "#{k}: ..." end)

        fail(
          "event #{inspect(name)} has a detail: write `emit(#{inspect(name)}, #{keys})`.",
          meta
        )

      _ ->
        branch_emit({:emit, meta, [name, []]}, env, facts, meta)
    end
  end

  defp branch_emit({:emit, meta, [name, given]}, env, facts, _meta)
       when is_atom(name) and is_list(given) do
    with true <- Keyword.keyword?(given),
         {:ok, typed} <- emit_detail(name, given, meta, env, facts),
         :ok <- relay_values(typed) do
      {:relay, name, typed}
    else
      false -> fail("`emit/2` takes the event's detail as a keyword list.", meta)
      {:error, message} -> fail(message, meta)
    end
  end

  defp branch_emit(_body, _env, _facts, meta),
    do: fail("A branch that picks the event is `emit(...)`, or `nil` for none.", meta)

  # A value of the detail that reads `detail(...)` is computed in the
  # browser (in LiveView's hook), where only the child's detail is: it reads
  # nothing else of the render but literals.
  defp relay_values(typed) do
    case Enum.find(typed, fn {_, v} -> reads_detail?(v) and not detail_only?(v, []) end) do
      nil ->
        :ok

      {key, _} ->
        {:error,
         "The detail `#{key}` reads `detail(...)` and also a prop, a loop variable, a message or an id, but LiveView computes it in the browser, which has only the child's detail. Give those values keys of their own."}
    end
  end

  @doc "True when a typed expression reads a nested component's event detail (`detail/1`)."
  def reads_detail?({:detail, _, _}), do: true
  def reads_detail?(t) when is_tuple(t), do: t |> Tuple.to_list() |> Enum.any?(&reads_detail?/1)
  def reads_detail?(l) when is_list(l), do: Enum.any?(l, &reads_detail?/1)
  def reads_detail?(_), do: false

  @browser_forms [:lit, :list_lit, :map_lit, :detail, :op, :if, :field, :list_fun, :call] ++
                   [:list_concat, :param]

  # `bound`: the parameters of the functions around it (`Enum.map(...,
  # fn o -> o.value end)`); a loop's variable is a parameter too, but not
  # bound here.
  defp detail_only?({_key, v}, bound), do: detail_only?(v, bound)
  defp detail_only?({tag, _, _}, _bound) when tag in [:detail, :lit], do: true
  defp detail_only?({:param, _, name}, bound), do: name in bound

  defp detail_only?({:list_fun, _, _, l, param, body}, bound),
    do: detail_only?(l, bound) and detail_only?(body, [param | bound])

  defp detail_only?(t, bound) when is_tuple(t) and elem(t, 0) in @browser_forms,
    do: t |> Tuple.to_list() |> tl() |> tl() |> Enum.all?(&detail_only?(&1, bound))

  defp detail_only?(t, _bound) when is_tuple(t), do: false
  defp detail_only?(l, bound) when is_list(l), do: Enum.all?(l, &detail_only?(&1, bound))
  defp detail_only?(_, _bound), do: true

  @doc """
  The events that a component's LiveView template pushes with a detail
  made in the render (`JS.push(@on_page, value: %{page: n})`), not from
  its hook: a parent cannot add to their detail.
  """
  def pushed_events(%{pushed_events: list}) when is_list(list), do: list

  def pushed_events(ir) do
    nodes = ir.template ++ Enum.flat_map(Map.values(ir.fragments), & &1.nodes)

    Pyro.Template.reduce(nodes, [], fn
      %{on: on}, acc when is_list(on) ->
        acc ++
          for {_, %Expr{typed: typed, modifiers: mods}} <- on,
              # The hook sends the events of the widget keys (`:keys`).
              not Enum.any?(mods, &match?({:keys, _, _}, &1)),
              name = pushed_name(typed),
              do: name

      _, acc ->
        acc
    end)
  end

  defp pushed_name({:emit, [_ | _] = detail, name}),
    do: if(browser_detail?(detail), do: nil, else: name)

  defp pushed_name({:emit, _native?, name, [_ | _]}), do: name
  defp pushed_name(_), do: nil

  defp component_attrs(%Component{} = n, env, facts, errors) do
    case env.component && env.component.(n.module) do
      nil ->
        {n.attrs, [err(n, "`#{inspect(n.module)}` is not a Pyro component.") | errors]}

      ir ->
        props = Map.new(ir.props, &{Atom.to_string(&1.name), &1})

        Enum.map_reduce(n.attrs, errors, fn %Attr{} = a, errors ->
          case Map.fetch(props, a.name) do
            {:ok, prop} ->
              component_attr(a, prop, ir, env, facts, errors)

            # A nested component's id from `id_of/1`, such as for one whose
            # controller needs an id (`<Combobox id={id_of(:input)} />`), or
            # one that starts with it, for a component in a `:for`
            # (`id={id_of(:value) <> "-" <> node.id}`).
            :error when a.name == "id" ->
              if nested_id?(a.value),
                do: attr_value(a, :string, nil, env, facts, errors),
                else:
                  {a,
                   [
                     err(
                       a,
                       "A nested component's `id` is `id_of(:name)`, or `id_of(:name) <> ...` in a `:for`."
                     )
                     | errors
                   ]}

            :error ->
              # A native root takes ARIA, data and the global attributes
              # that both targets pass through (`:global`, `ComponentProps`).
              if ir.native_root and
                   (String.starts_with?(a.name, ["aria-", "data-"]) or a.name in @native_globals),
                 do:
                   attr_value(a, Pyro.Template.Attributes.kind(a.name), nil, env, facts, errors),
                 else:
                   {a,
                    [
                      err(
                        a,
                        "#{inspect(n.module)} has no prop `#{a.name}`. Its props are: #{names(Map.keys(props))}."
                      )
                      | errors
                    ]}
          end
        end)
    end
  end

  defp nested_id?(%Expr{quoted: quoted}), do: nested_id?(quoted)
  defp nested_id?({:id_of, _, [part]}) when is_atom(part), do: true
  defp nested_id?({:<>, _, [left, _]}), do: nested_id?(left)
  defp nested_id?(_), do: false

  defp component_attr(%Attr{value: {:string, s}} = a, prop, ir, env, _facts, errors) do
    expected = prop_type(prop)

    ok =
      case base(expected) do
        :string -> true
        :id -> true
        :icon -> s in env.icons
        {:enum, values} -> s in Enum.map(values, &Atom.to_string/1)
        _ -> false
      end

    if ok,
      do: {a, errors},
      else:
        {a,
         [
           err(
             a,
             ~s(`#{a.name}="#{s}"` does not fit #{inspect(ir.module)}'s `#{a.name}`, which is #{show(expected)}.)
           )
           | errors
         ]}
  end

  defp component_attr(%Attr{value: true} = a, prop, ir, _env, _facts, errors) do
    if base(prop.type) == :boolean,
      do: {a, errors},
      else:
        {a,
         [
           err(
             a,
             "`#{a.name}` alone means true, but #{inspect(ir.module)}'s `#{a.name}` is #{show(prop.type)}."
           )
           | errors
         ]}
  end

  defp component_attr(%Attr{value: %Expr{} = e} = a, prop, ir, env, facts, errors) do
    # An attribute that an extension's `check` added already typed, with no
    # quoted form (`%Expr{typed: typed}`), keeps its type.
    typed =
      if e.quoted == nil and e.typed != nil,
        do: {:ok, e.typed},
        else: expr(e, env, facts)

    case typed do
      {:ok, typed} ->
        from = type_of(typed)
        to = prop_type(prop)

        if assignable?(from, to) or icon_enum?(from, to, env) do
          {%{a | value: %{e | typed: typed}}, errors}
        else
          {a,
           [
             err(
               e,
               "`#{a.name}={#{e.source}}` is #{show(from)}, but #{inspect(ir.module)}'s `#{a.name}` takes #{show(to)}.#{narrow_hint(from)}#{field_hint(from, to)}"
             )
             | errors
           ]}
        end

      {:error, message, meta} ->
        {a, [err_meta(meta, e, message) | errors]}
    end
  end

  # An enum whose values are all icons of the design is an icon, such as a
  # helper's `{:enum, [:image, :table, :file]}`.
  defp icon_enum?({:enum, values}, to, env) when to in [:icon, {:optional, :icon}],
    do: Enum.all?(values, &(Atom.to_string(&1) in Map.get(env, :icons, [])))

  defp icon_enum?(_, _, _), do: false

  defp narrow_hint({:optional, _}),
    do: " Render it under an `:if` that tests the value against nil."

  defp narrow_hint(_), do: ""

  # The first field of an expected map that the given map lacks or that
  # does not fit, so "a list of a map" against "a list of a map" says which.
  defp field_hint({:optional, from}, to), do: field_hint(from, to)
  defp field_hint(from, {:optional, to}), do: field_hint(from, to)
  defp field_hint({:list, from}, {:list, to}), do: field_hint(from, to)

  defp field_hint({:map, a}, {:map, b}) when is_list(a) and is_list(b) do
    Enum.find_value(b, "", fn {key, tb} -> field_misfit(key, Keyword.fetch(a, key), tb) end)
  end

  defp field_hint(_from, _to), do: ""

  defp field_misfit(key, {:ok, ta}, tb) do
    if not assignable?(ta, tb),
      do: " Its field `#{key}` is #{show(ta)}, but `#{key}` takes #{show(tb)}."
  end

  defp field_misfit(key, :error, tb) do
    if not match?({:optional, _}, tb), do: " It has no field `#{key}`, which takes #{show(tb)}."
  end

  @doc "The type that a prop takes from a caller."
  def prop_type(%Pyro.IR.Prop{} = p) do
    if Pyro.IR.Prop.optional?(p), do: {:optional, p.type}, else: p.type
  end

  # Expressions -------------------------------------------------------------------

  defp t(nil, _env, _facts), do: {:lit, nil, nil}
  defp t(b, _env, _facts) when is_boolean(b), do: {:lit, :boolean, b}
  defp t(s, _env, _facts) when is_binary(s), do: {:lit, :string, s}
  defp t(i, _env, _facts) when is_integer(i), do: {:lit, :integer, i}
  defp t(f, _env, _facts) when is_float(f), do: {:lit, :float, f}
  defp t(a, _env, _facts) when is_atom(a), do: {:lit, {:enum, [a]}, a}

  # `[]`, a list of any type: `field.options || []`.
  defp t([], _env, _facts), do: {:lit, {:list, nil}, []}

  # `[a, b]`: a list of items of one type.
  defp t([_ | _] = items, env, facts) do
    typed = Enum.map(items, &t(&1, env, facts))
    [first | rest] = Enum.map(typed, &type_of/1)

    unless Enum.all?(rest, &(&1 == first)),
      do:
        fail(
          "The items of a list have one type, but these are #{Enum.map_join([first | rest], ", ", &show/1)}.",
          nil
        )

    {:list_lit, {:list, first}, typed}
  end

  # A map with atom keys, `%{row: row, column: c.id}`: a slot's argument
  # with several values. Its type is the map of its fields' types.
  defp t({:%{}, meta, pairs}, env, facts) do
    unless Keyword.keyword?(pairs) and pairs != [],
      do: fail("A map in Expr has atom keys: `%{row: row, column: c.id}`.", meta)

    typed = for {k, v} <- pairs, do: {k, t(v, env, facts)}
    {:map_lit, {:map, for({k, v} <- typed, do: {k, type_of(v)})}, typed}
  end

  # A negative number literal: `-1` is `-(1)` in the quoted form.
  defp t({:-, _, [n]}, env, facts) when is_number(n), do: t(-n, env, facts)

  defp t({:<<>>, meta, _}, _env, _facts),
    do: fail("String interpolation is not in Expr. Join strings with `<>`.", meta)

  defp t({:__block__, _, [one]}, env, facts), do: t(one, env, facts)

  # The statements that Expr does not have: an expression is one value.
  defp t({form, meta, _} = ast, _env, _facts) when form in [:__block__, :case, :cond, :|>, :=],
    do: fail(statement_error(form, ast), meta)

  defp t({name, _meta, ctx} = var, env, facts) when is_atom(name) and is_atom(ctx),
    do: narrow(variable(var, env, facts), facts)

  defp t({op, meta, [a, b]}, env, facts) when op in [:and, :&&] do
    ta = t(a, env, facts)
    expect!(ta, :boolean, "the left side of `and`", meta)
    tb = t(b, env, facts(ta) ++ facts)

    case type_of(tb) do
      :boolean -> {:op, :boolean, :and, [ta, tb]}
      {:optional, inner} -> {:op, {:optional, inner}, :and, [ta, tb]}
      other -> {:op, {:optional, other}, :and, [ta, tb]}
    end
  end

  defp t({op, meta, [a, b]}, env, facts) when op in [:or] do
    ta = t(a, env, facts)
    tb = t(b, env, negate(ta) ++ facts)
    expect!(ta, :boolean, "the left side of `or`", meta)
    expect!(tb, :boolean, "the right side of `or`", meta)
    {:op, :boolean, :or, [ta, tb]}
  end

  defp t({:||, meta, [a, b]}, env, facts) do
    ta = t(a, env, facts)

    # The right side is read when the left is missing.
    absent =
      case unnarrow(ta) do
        {:var, {:optional, _}, name} -> [{:absent, name}]
        _ -> []
      end

    tb = t(b, env, absent ++ facts)

    case type_of(ta) do
      {:optional, :boolean} ->
        fail(
          "`||` on a boolean is not in Expr: `false || x` is x in Elixir but false with `??` in JS. Write an `if`.",
          meta
        )

      {:optional, inner} ->
        unless assignable?(type_of(tb), {:optional, inner}) or assignable?(inner, type_of(tb)) do
          fail(
            "The two sides of `||` have different types: #{show(inner)} and #{show(type_of(tb))}.",
            meta
          )
        end

        result = if match?({:optional, _}, type_of(tb)), do: {:optional, inner}, else: inner
        {:op, result, :default, [ta, tb]}

      other ->
        fail(
          "The left side of `||` is #{show(other)}, which is never nil. `||` gives a value for a missing one.",
          meta
        )
    end
  end

  defp t({:not, meta, [a]}, env, facts) do
    ta = t(a, env, facts)
    expect!(ta, :boolean, "`not`", meta)
    {:op, :boolean, :not, [ta]}
  end

  defp t({:!, meta, [_]}, _env, _facts),
    do: fail("`!` has truthiness. Write `not`, on a boolean.", meta)

  defp t({op, meta, [a, b]}, env, facts) when op in [:==, :!=] do
    ta = unnarrow(t(a, env, facts))
    tb = unnarrow(t(b, env, facts))
    name = if op == :==, do: :eq, else: :neq

    cond do
      type_of(tb) == nil and match?({:optional, _}, type_of(ta)) ->
        {:op, :boolean, name, [ta, tb]}

      type_of(ta) == nil and match?({:optional, _}, type_of(tb)) ->
        {:op, :boolean, name, [tb, ta]}

      nil in [type_of(ta), type_of(tb)] ->
        fail(
          "This compares a value that is never nil with nil, so it is always #{op == :!=}.",
          meta
        )

      # Decimals compare by value (`Decimal.equal?/2`, `Number(...)` in
      # TypeScript): `1.0` equals `1.00`.
      :decimal in [base(type_of(ta)), base(type_of(tb))] ->
        decimal_operands!(ta, tb, "`#{op}`", meta)
        {:op, :boolean, name, [ta, tb]}

      comparable?(type_of(ta), type_of(tb)) ->
        {:op, :boolean, name, [ta, tb]}

      true ->
        fail(
          "`#{op}` compares #{show(type_of(ta))} with #{show(type_of(tb))}. Compare values of one type.",
          meta
        )
    end
  end

  # `x in [:a, :b]` (and `x not in [...]`): whether a value is one of the
  # literals of a list. It narrows an enum as `==` does.
  defp t({:in, meta, [a, b]}, env, facts) do
    ta = unnarrow(t(a, env, facts))

    unless is_list(b) and b != [],
      do: fail("`in` takes a list of literals: `tone in [:info, :danger]`.", meta)

    items = Enum.map(b, &t(&1, env, facts))
    subject = base(type_of(ta))

    unless subject in [:string, :id, :icon, :integer] or match?({:enum, _}, subject),
      do:
        fail(
          "`in` tests an enum, a string or an integer, but this is #{show(type_of(ta))}.",
          meta
        )

    for item <- items do
      unless match?({:lit, type, _} when type != nil, item) and
               comparable?(subject, type_of(item)),
             do:
               fail(
                 "`in` takes a list of literals of the value's type (#{show(subject)}), but one is `#{Macro.to_string(Enum.at(b, Enum.find_index(items, &(&1 == item))))}`.",
                 meta
               )
    end

    type = items |> Enum.map(&type_of/1) |> Enum.reduce(&join!(&2, &1, meta))
    {:op, :boolean, :in, [ta, {:list_lit, {:list, type}, items}]}
  end

  defp t({op, meta, [a, b]}, env, facts) when op in [:<, :>, :<=, :>=] do
    ta = t(a, env, facts)
    tb = t(b, env, facts)

    cond do
      :decimal in [base(type_of(ta)), base(type_of(tb))] ->
        decimal_operands!(ta, tb, "`#{op}`", meta)

      base(type_of(ta)) in [:integer, :float] and base(type_of(tb)) in [:integer, :float] and
        not match?({:optional, _}, type_of(ta)) and not match?({:optional, _}, type_of(tb)) ->
        :ok

      true ->
        fail("`#{op}` compares numbers only (text order differs between Elixir and JS).", meta)
    end

    {:op, :boolean, op, [ta, tb]}
  end

  defp t({op, meta, [a, b]}, env, facts) when op in [:+, :-, :*, :/] do
    ta = t(a, env, facts)
    tb = t(b, env, facts)

    unless type_of(ta) in [:integer, :float] and type_of(tb) in [:integer, :float],
      do: fail("`#{op}` takes numbers that are never nil.", meta)

    type =
      cond do
        op == :/ -> :float
        :float in [type_of(ta), type_of(tb)] -> :float
        true -> :integer
      end

    {:op, type, op, [ta, tb]}
  end

  # `a ++ b`: two lists of one type.
  defp t({:++, meta, [a, b]}, env, facts) do
    ta = t(a, env, facts)
    tb = t(b, env, facts)

    type =
      case {type_of(ta), type_of(tb)} do
        {{:list, nil}, {:list, _} = t} ->
          t

        {{:list, _} = t, {:list, nil}} ->
          t

        {{:list, x} = t, {:list, y}} when x == y ->
          t

        # An item literal that fits the list's items, such as `items ++
        # [%{key: k, direction: :asc}]`, or ids and strings.
        {{:list, x} = t, {:list, y}} ->
          cond do
            assignable?(y, x) ->
              t

            assignable?(x, y) ->
              {:list, y}

            true ->
              fail(
                "`++` takes two lists of one type, but these are #{show(t)} and #{show({:list, y})}.",
                meta
              )
          end

        {x, y} ->
          fail("`++` takes two lists of one type, but these are #{show(x)} and #{show(y)}.", meta)
      end

    {:list_concat, type, ta, tb}
  end

  # A range is a value only in `:for={i <- a..b}`.
  defp t({range, meta, _}, _env, _facts) when range in [:.., :..//],
    do:
      fail(
        "A range is not a value of Expr; it is only in `:for={i <- 0..(n - 1)}`. For days, use `date_range(first, last)`; for other lists, a function (`Pyro.Expr.Function`).",
        meta
      )

  defp t({:<>, meta, [a, b]}, env, facts) do
    ta = t(a, env, facts)
    tb = t(b, env, facts)

    for x <- [ta, tb],
        not (base(type_of(x)) in [:string, :icon, :id] and
               not match?({:optional, _}, type_of(x))),
        do:
          fail(
            "`<>` joins strings that are never nil, but one side is #{show(type_of(x))}.",
            meta
          )

    {:op, :string, :concat, [ta, tb]}
  end

  defp t({:if, meta, [c, branches]}, env, facts) when is_list(branches) do
    tc = t(c, env, facts)
    expect!(tc, :boolean, "the condition of `if`", meta)
    yes = t(Keyword.get(branches, :do), env, facts(tc) ++ facts)

    case Keyword.fetch(branches, :else) do
      {:ok, else_ast} ->
        no = t(else_ast, env, negate(tc) ++ facts)
        {:if, join!(type_of(yes), type_of(no), meta), tc, yes, no}

      :error ->
        type = type_of(yes)
        result = if match?({:optional, _}, type), do: type, else: {:optional, type}
        {:if, result, tc, yes, {:lit, nil, nil}}
    end
  end

  defp t({:slotted?, meta, [name]}, env, _facts) when is_atom(name) do
    unless name in env.slots,
      do:
        fail("`slotted?(#{inspect(name)})` names no slot.#{did_you_mean(name, env.slots)}", meta)

    {:slotted, :boolean, name}
  end

  defp t({{:., _, [subject, key]}, meta, []} = ast, env, facts) when is_atom(key) do
    _ = ast
    ts = t(subject, env, facts)

    case type_of(ts) do
      {:map, fields} ->
        case Keyword.fetch(fields, key) do
          # Inside `:if={record.note != nil}`, `record.note` is not optional.
          {:ok, {:optional, inner} = type} ->
            path = field_path(ts, key)

            if path != nil and present?(path, facts),
              do: narrow({:field, inner, ts, key}, facts),
              else: narrow({:field, type, ts, key}, facts)

          {:ok, type} ->
            narrow({:field, type, ts, key}, facts)

          # A field that an extension types by the conditions around it
          # (`Pyro.Template.Extension.field_type/4`).
          :error ->
            case Pyro.Template.Extension.field_type(
                   Map.get(env, :extensions) || [],
                   ts,
                   key,
                   facts
                 ) do
              {:ok, type} ->
                narrow({:field, type, ts, key}, facts)

              {:error, message} ->
                fail(message, meta)

              nil ->
                fail(
                  "The map has no field `#{key}`. Its fields are: #{names(Keyword.keys(fields))}.",
                  meta
                )
            end
        end

      other ->
        fail("`.#{key}` reads a field of a map, but this is #{show(other)}.", meta)
    end
  end

  defp t({{:., _, [{:__aliases__, _, [:Enum]}, fun]}, meta, args}, env, facts)
       when is_map_key(@list_functions, fun) do
    arity = Map.fetch!(@list_functions, fun)

    if length(args) != arity,
      do: fail("Enum.#{fun} takes #{arity} arguments here.", meta)

    [list | rest] = args
    tl = t(list, env, facts)

    item =
      case type_of(tl) do
        {:list, item} -> item
        other -> fail("Enum.#{fun} takes a list, but this is #{show(other)}.", meta)
      end

    case {fun, rest} do
      {:count, []} ->
        {:list_fun, :integer, :count, tl, nil, nil}

      {:empty?, []} ->
        {:list_fun, :boolean, :empty?, tl, nil, nil}

      {fun, [f]} ->
        {param, body} = lambda!(f, meta)

        body_t =
          t(body, Map.update(env, :params, %{param => item}, &Map.put(&1, param, item)), facts)

        type =
          case fun do
            :filter ->
              expect!(body_t, :boolean, "the function of Enum.filter", meta) && {:list, item}

            :any? ->
              expect!(body_t, :boolean, "the function of Enum.any?", meta) && :boolean

            :all? ->
              expect!(body_t, :boolean, "the function of Enum.all?", meta) && :boolean

            :find ->
              expect!(body_t, :boolean, "the function of Enum.find", meta) && {:optional, item}

            :map ->
              {:list, type_of(body_t)}
          end

        {:list_fun, type, fun, tl, param, body_t}
    end
  end

  # `target_value()`: the value of the element that an `:on-*` is bound to,
  # in an event detail (`emit(:page_size, size: ...)`).
  defp t({:target_value, meta, []}, env, _facts) do
    if Map.get(env, :handler),
      do: {:target_value, :string, nil},
      else:
        fail(
          "`target_value()` is the value of the bound element, so it is read only in the detail of an `:on-*` event: `:on-change={emit(:size, size: target_value())}`.",
          meta
        )
  end

  # `format(value, kind, options)`: a value in the locale and the zone of
  # the page (`Pyro.Format`), with the kind and the options checked here.
  defp t({:format, meta, [value, kind | rest]}, env, facts)
       when is_atom(kind) and length(rest) <= 1,
       do: format!(value, kind, List.first(rest) || [], env, facts, meta)

  defp t({:format, meta, _args}, _env, _facts),
    do:
      fail(
        "`format/3` takes a value, a kind and options: `format(at, :datetime, date: :medium)`. The kinds are: #{names(Pyro.Format.kinds())}.",
        meta
      )

  defp t({fun, meta, _args}, _env, _facts)
       when fun in [:format_bytes, :format_date, :format_time, :format_range] do
    fix =
      case fun do
        :format_bytes -> "`format(size, :bytes)`"
        :format_date -> "`format(day, :date, month: :long, year: :numeric)` or `style: :medium`"
        :format_time -> "`format(minutes, :time)`"
        :format_range -> "`format({from, to}, :date_range)`"
      end

    fail("`#{fun}` is gone: use #{fix}.", meta)
  end

  # `local_day(at, zone)`, `local_minutes(at, zone)`: an ISO date or
  # date-time in a time zone (an IANA name); a nil zone is the page's.
  defp t({fun, meta, [at, zone]}, env, facts) when fun in [:local_day, :local_minutes] do
    tz = t(zone, env, facts)

    unless base(type_of(tz)) == :string,
      do: fail("#{fun}/2 takes a time zone, a string, but this is #{show(type_of(tz))}.", meta)

    {fun, if(fun == :local_day, do: :string, else: :integer),
     date_arg(at, :string, "#{fun}/2", env, facts, meta), tz}
  end

  # `local_zone()`: the time zone of the page.
  defp t({:local_zone, _meta, []}, _env, _facts), do: {:local_zone, :string, nil}

  # `value_of(:name_input)`, `checked_of(:share_input)`: the value of an
  # `<input>` part, or whether it is checked, read by a step of an action.
  # With a key, the element of a part in a loop that has `data-key={key}`:
  # `value_of(:rename_input, id)`.
  defp t({fun, meta, [part, key]}, env, facts) when fun in [:value_of, :checked_of] do
    {:part_value, type, ^part} = t({fun, meta, [part]}, env, facts)
    typed = t(key, env, facts)

    unless base(type_of(typed)) in [:string, :integer, :id],
      do:
        fail(
          "The key of `#{fun}/2` is a string or an integer, not #{show(type_of(typed))}.",
          meta
        )

    {:part_value, type, part, typed}
  end

  defp t({fun, meta, [part]}, env, _facts) when fun in [:value_of, :checked_of] do
    cond do
      !Map.get(env, :action) ->
        fail(
          "`#{fun}/1` reads an input when an action runs, so it is read only in the steps of an `action`.",
          meta
        )

      not is_atom(part) ->
        fail(
          "`#{fun}/1` takes the name of an `<input>` part, such as `#{fun}(:name_input)`.",
          meta
        )

      true ->
        {:part_value, if(fun == :value_of, do: :string, else: :boolean), part}
    end
  end

  # `uid()`: a new unique id, made in the browser when the event fires or
  # the action runs (`crypto.randomUUID()`), for a record that an add
  # creates. LiveView's hook computes the detail, as for `target_value()`.
  defp t({:uid, meta, []}, env, _facts) do
    if Map.get(env, :handler) || Map.get(env, :action),
      do: {:uid, :string, nil},
      else:
        fail(
          "`uid()` makes a new id when an event fires, so it is read only in the detail of an `:on-*` event or in an action: `:on-click={emit(:add, id: uid())}`.",
          meta
        )
  end

  # `target_checked()`: whether the bound checkbox or radio is checked.
  defp t({:target_checked, meta, []}, env, _facts) do
    if Map.get(env, :handler),
      do: {:target_value, :boolean, :checked},
      else:
        fail(
          "`target_checked()` is the checked state of the bound element, so it is read only in the detail of an `:on-*` event: `:on-change={emit(:change, value: target_checked())}`.",
          meta
        )
  end

  # `detail(:id)`: a field of a nested component's event detail, read where
  # the parent fires the event as its own:
  # `:on-select={emit(:row_menu, row: r.id, item: detail(:id))}`. Typed by
  # the child's event; an optional field narrows as a prop does.
  # `detail(:open)` in an element's `:on-toggle`: the new state of its
  # popover (or `<details>`), read from the element where the event fires.
  defp t({:detail, meta, [key]}, env, facts) when is_atom(key) do
    case Map.get(env, :child_detail) do
      nil when key == :open and is_map_key(env, :toggle_detail) ->
        {:target_value, :boolean, :open}

      nil when is_map_key(env, :toggle_detail) ->
        fail("`toggle`'s detail is `detail(:open)`, the new state of the popover.", meta)

      nil ->
        fail(
          "`detail(#{inspect(key)})` reads the detail of a nested component's event, so it is read only where the parent fires it: `:on-select={emit(:row_menu, item: detail(:id))}`.",
          meta
        )

      [] ->
        fail(
          "`detail(#{inspect(key)})` reads the event's detail, but #{env.child_event} has none.",
          meta
        )

      fields ->
        case Keyword.fetch(fields, key) do
          {:ok, {:optional, inner} = type} ->
            if present?({:detail, key}, facts),
              do: narrow({:detail, inner, key}, facts),
              else: narrow({:detail, type, key}, facts)

          {:ok, type} ->
            narrow({:detail, type, key}, facts)

          :error ->
            fail(
              "#{env.child_event} has no detail `#{key}`. Its detail is: #{names(Keyword.keys(fields))}.",
              meta
            )
        end
    end
  end

  defp t({:detail, meta, _args}, _env, _facts),
    do: fail("`detail/1` takes the name of a field of the detail, such as `detail(:id)`.", meta)

  # `List.first(list)`: the first item, nil for an empty list.
  defp t({{:., _, [{:__aliases__, _, [:List]}, :first]}, meta, [x]}, env, facts) do
    tx = t(x, env, facts)

    case type_of(tx) do
      {:list, item} when item != nil ->
        {:call, if(match?({:optional, _}, item), do: item, else: {:optional, item}), :list_first,
         [tx], []}

      other ->
        fail("List.first/1 takes a list, but this is #{show(other)}.", meta)
    end
  end

  # The integer that the bound element's value spells, in an event's
  # detail: `String.to_integer(target_value())`. Both targets parse it in
  # the browser (Solid's handler, LiveView's hook), so they agree. On other
  # strings Elixir raises where `Number.parseInt` gives `NaN` or a prefix,
  # so the form reads only `target_value()`.
  defp t({{:., _, [{:__aliases__, _, [:String]}, :to_integer]}, meta, [x]}, env, facts) do
    tx = t(x, env, facts)

    unless type_of(tx) == :string,
      do:
        fail(
          "String.to_integer/1 takes a string that is never nil, but this is #{show(type_of(tx))}.",
          meta
        )

    unless reads_target?(tx),
      do:
        fail(
          "String.to_integer/1 reads only `target_value()`, in an event's detail: `emit(:size, size: String.to_integer(target_value()))`. On another string Elixir raises where JS gives `NaN`, so the targets would differ. Give the component an integer prop instead.",
          meta
        )

    {:call, :integer, :string_to_integer, [tx], []}
  end

  # An integer as text: the digits, the same in both targets.
  defp t({{:., _, [{:__aliases__, _, [:Integer]}, :to_string]}, meta, [x]}, env, facts) do
    tx = t(x, env, facts)

    unless type_of(tx) == :integer,
      do:
        fail(
          "Integer.to_string/1 takes an integer that is never nil, but this is #{show(type_of(tx))}.",
          meta
        )

    {:call, :string, :integer_to_string, [tx], []}
  end

  # `String.trim/1` in an action, which runs in the browser only, such as
  # on the text of an input: `String.trim(value_of(:name_input))`.
  defp t({{:., _, [{:__aliases__, _, [:String]}, :trim]}, meta, [x]}, env, facts) do
    unless Map.get(env, :action),
      do:
        fail(
          "String.trim/1 is read only in the steps of an `action`, which run in the browser.",
          meta
        )

    tx = t(x, env, facts)

    unless type_of(tx) == :string,
      do: fail("String.trim/1 takes a string, but this is #{show(type_of(tx))}.", meta)

    {:call, :string, :trim, [tx], []}
  end

  defp t({{:., _, [{:__aliases__, _, mod}, fun]}, meta, args}, env, facts) do
    module = Module.concat(mod)

    cond do
      Map.has_key?(@excluded, {module, fun}) ->
        fail(Map.fetch!(@excluded, {module, fun}), meta)

      Map.has_key?(@not_in_expr, {module, fun}) ->
        fail(
          "`#{inspect(module)}.#{fun}/#{length(List.wrap(args))}` is not in Expr. Use #{Map.fetch!(@not_in_expr, {module, fun})}.",
          meta
        )

      true ->
        helper_of(module, fun, args, meta, env, facts)
    end
  end

  # True when the caller handles the event: a feature that exists only when
  # someone handles it (a dismiss button) is gated by it, not by a flag.
  defp t({:handled?, meta, [name]}, env, _facts) when is_atom(name) do
    cond do
      name in Map.get(env, :native_events, []) ->
        fail(
          "`handled?(#{inspect(name)})` tests a native event, which the caller binds on the root itself. Test a named event.",
          meta
        )

      name in Map.get(env, :events, []) ->
        {:handled, :boolean, name}

      true ->
        fail(
          "`handled?(#{inspect(name)})` names no event.#{did_you_mean(name, Map.get(env, :events, []))} Add `event #{inspect(name)}`.",
          meta
        )
    end
  end

  defp t({:handled?, meta, _args}, _env, _facts),
    do: fail("`handled?/1` takes the name of an event, such as `handled?(:dismiss)`.", meta)

  # Integer arithmetic of the templates (a helper's body has it too).
  defp t({fun, meta, args}, env, facts)
       when fun in [:rem, :div, :min, :max, :abs] and is_list(args) do
    case Map.fetch(Map.get(env, :helpers, %{}), fun) do
      {:ok, {params, returns}} -> helper_call(fun, params, returns, args, meta, env, facts)
      :error -> kernel(fun, Enum.map(args, &t(&1, env, facts)), meta)
    end
  end

  # The icon (`variant_icon/2`) or the hidden prefix (`variant_prefix/2`)
  # of a variant of a concept, such as `variant_icon(:status, variant)`.
  defp t({fun, meta, [concept, arg]}, env, facts)
       when fun in [:variant_icon, :variant_prefix] and is_atom(concept) do
    c =
      Enum.find(Map.get(env, :concepts, []), &(&1.name == concept)) ||
        fail("`#{fun}(#{inspect(concept)}, ...)` names no concept of the design.", meta)

    names = Enum.map(c.variants, & &1.name)
    ta = t(arg, env, facts)

    case base(type_of(ta)) do
      {:enum, values} ->
        unless Enum.all?(values, &(&1 in names)),
          do:
            fail(
              "`#{fun}` takes a variant of #{inspect(concept)} (#{inspect(names)}), but this can be #{inspect(values -- names)}.",
              meta
            )

      other ->
        fail("`#{fun}` takes a variant of #{inspect(concept)}, but this is #{show(other)}.", meta)
    end

    # Under `:if={variant_icon(...) != nil}`, the icon is there.
    type =
      cond do
        fun == :variant_prefix -> :string
        present_variant?({fun, concept}, ta, facts) -> :icon
        true -> {:optional, :icon}
      end

    {:variant, type, {fun, concept}, ta}
  end

  # A param of a page's route (`route "/batches/:id"`, `param(:id)`): the
  # string prop of the param.
  defp t({:param, meta, [name]}, env, facts) when is_atom(name) and is_list(meta) do
    params = Map.get(env, :route_params, [])

    if name in params do
      t({name, meta, nil}, env, facts)
    else
      fail(
        case params do
          [] ->
            "`param(#{inspect(name)})` reads a param of the route, but the component has no `route` with params."

          _ ->
            "`param(#{inspect(name)})` names no param of the route, which has #{Enum.map_join(params, ", ", &"`:#{&1}`")}."
        end,
        meta
      )
    end
  end

  defp t({:param, meta, _args}, _env, _facts) when is_list(meta),
    do: fail("`param/1` takes the name of a param of the route, such as `param(:id)`.", meta)

  # The id of a part (`aria-controls={id_of(:content)}`): the root's id and
  # the part's name.
  defp t({:id_of, _meta, [part]}, _env, _facts) when is_atom(part), do: {:id_of, :id, part}

  defp t({:id_of, meta, _args}, _env, _facts),
    do: fail("`id_of/1` takes the name of a part, such as `id_of(:content)`.", meta)

  # A string of the component's UI (`message`): its text in the locale.
  defp t({:msg, meta, [key]}, env, facts) when is_atom(key),
    do: t({:msg, meta, [key, []]}, env, facts)

  defp t({:msg, meta, [key, given]}, %{messages: messages} = env, facts)
       when is_atom(key) and is_list(given) do
    case Map.fetch(messages, key) do
      {:ok, {text, variables}} ->
        names = Keyword.keys(variables)

        cond do
          not Keyword.keyword?(given) ->
            fail("`msg(#{inspect(key)}, ...)` takes its variables as `name: value`.", meta)

          given == [] and variables != [] ->
            fail(
              "the message #{inspect(key)} has variables: write `msg(#{inspect(key)}, #{Enum.map_join(names, ", ", &"#{&1}: ...")})`.",
              meta
            )

          Enum.sort(Keyword.keys(given)) != Enum.sort(names) ->
            fail(
              "`msg(#{inspect(key)}, ...)` gives #{inspect(Keyword.keys(given))}, but the message's variables are #{inspect(names)}.",
              meta
            )

          true ->
            args =
              for {name, type} <- variables do
                tv = t(Keyword.fetch!(given, name), env, facts)

                unless assignable?(type_of(tv), type),
                  do:
                    fail(
                      "The variable `#{name}` of the message #{inspect(key)} is #{show(type)}, but this is #{show(type_of(tv))}.",
                      meta
                    )

                {name, tv}
              end

            {:msg, :string, {env.msgctxt, key, text, args}}
        end

      :error ->
        fail(
          "`msg(#{inspect(key)})` names no message.#{did_you_mean(key, Map.keys(messages))} Add `message #{inspect(key)}, \"...\"` to `messages`.",
          meta
        )
    end
  end

  # `msg(pref.name)`: the message whose key is the string, or the string when
  # no message has it. Only messages without variables can be read this way.
  defp t({:msg, meta, [key]}, %{messages: messages} = env, facts) when not is_list(key) do
    tk = t(key, env, facts)

    unless type_of(tk) == :string,
      do:
        fail(
          "`msg(...)` takes the key of a message, an atom, or a string that names one, but this is #{show(type_of(tk))}.",
          meta
        )

    keys = for {k, {text, []}} <- Enum.sort(messages), do: {k, text}
    {:msg_key, :string, {env.msgctxt, tk, keys}}
  end

  # `preferences()`: the user preferences of the design, the theme and each
  # mode (`Pyro.IR.Design.preferences/1`).
  defp t({:preferences, _meta, []}, env, _facts) do
    {:preferences,
     {:list,
      {:map, [name: :string, attribute: :string, default: :string, values: {:list, :string}]}},
     Map.get(env, :preferences, [])}
  end

  defp t({:msg, meta, _args}, _env, _facts),
    do:
      fail(
        "`msg` takes the key of a message and its variables, such as `msg(:dismiss)` or `msg(:page, page: n)`.",
        meta
      )

  defp t({fun, meta, args}, env, facts) when is_atom(fun) and is_list(args) do
    with :error <- Map.fetch(Map.get(env, :helpers, %{}), fun),
         :error <- Map.fetch(functions(env), fun) do
      case Pyro.Template.Extension.renamed(Map.get(env, :extensions, []), Atom.to_string(fun)) do
        nil -> not_in_expr(fun, args, meta)
        message -> fail(message, meta)
      end
    else
      {:ok, {params, returns}} -> helper_call(fun, params, returns, args, meta, env, facts)
      {:ok, %Pyro.Expr.Function{} = spec} -> function_call(spec, args, meta, env, facts)
    end
  end

  defp t(other, _env, _facts), do: fail("`#{Macro.to_string(other)}` is not in Expr.", nil)

  # A name: a state, an argument of a helper, an arg of a fragment or a prop.
  defp variable({name, meta, _ctx} = var, env, facts) do
    cond do
      Map.has_key?(Map.get(env, :states, %{}), name) ->
        {type, default} = Map.fetch!(env.states, name)
        {:state, type, name, t(default, %{props: %{}}, [])}

      Map.has_key?(env[:params] || %{}, name) ->
        # An optional argument of a helper narrows as a prop does.
        case Map.fetch!(env.params, name) do
          {:optional, inner} = type ->
            if present?(name, facts), do: {:param, inner, name}, else: {:param, type, name}

          type ->
            {:param, type, name}
        end

      env[:helper?] ->
        fail("`#{name}` is not an argument or a variable of the helper.", meta)

      # An arg of the fragment being typed (`fragment :group, ..., args:`).
      Map.has_key?(env[:args] || %{}, name) ->
        case Map.fetch!(env.args, name) do
          {:optional, inner} = type ->
            if present?(name, facts), do: {:arg, inner, name}, else: {:arg, type, name}

          type ->
            {:arg, type, name}
        end

      Map.has_key?(env.props, name) ->
        type = Map.fetch!(env.props, name)

        case type do
          {:optional, inner} ->
            if present?(name, facts), do: {:var, inner, name}, else: {:var, type, name}

          _ ->
            {:var, type, name}
        end

      true ->
        _ = var

        fail(
          "`#{name}` is not a prop of the component.#{did_you_mean(name, Map.keys(env.props))}",
          meta
        )
    end
  end

  # A public helper of another component, such as
  # `Pyro.Components.Field.described_by(...)`: typed as that component
  # declares it, so a shared piece of logic is written once.
  defp helper_of(module, fun, args, meta, env, facts) do
    ir = if is_list(args) and Map.has_key?(env, :component), do: env.component.(module)

    case ir && Enum.find(ir.helpers, &(&1.name == fun and not &1.private?)) do
      %{params: params, returns: returns} ->
        {:helper, returns, ^fun, typed} =
          helper_call(fun, params, returns, args, meta, env, facts)

        {:helper_of, returns, {module, ir.name, fun}, typed}

      _ when ir != nil ->
        fail("#{inspect(module)} has no public helper `#{fun}`.", meta)

      _ ->
        fail("`#{inspect(module)}.#{fun}` is not in Expr.", meta)
    end
  end

  # True when the facts prove a variant's icon there: directly, or through
  # an `or` whose other side is a prop that is missing here.
  defp present_variant?(key, arg, facts) do
    fact = {:present_variant, key, arg}

    fact in facts or
      Enum.any?(facts, fn
        {:any, xs, ys} -> other_side?(fact, xs, ys, facts) or other_side?(fact, ys, xs, facts)
        _ -> false
      end)
  end

  defp other_side?(fact, missing, holds, facts) do
    fact in holds and Enum.any?(missing, &match?({:present, name} when is_atom(name), &1)) and
      Enum.all?(for({:present, name} <- missing, do: name), &({:absent, &1} in facts))
  end

  defp date_arg(x, type, name, env, facts, meta) do
    tx = t(x, env, facts)

    unless type_of(tx) == type,
      do:
        fail(
          "#{name} takes #{show(type)} that is never nil, but this is #{show(type_of(tx))}.",
          meta
        )

    tx
  end

  # `format(value, kind, options)`: `{:format, :string, kind, values,
  # options}`, the values typed, an option a literal or, for an expression
  # option (`currency:`), typed.
  defp format!(value, kind, options, env, facts, meta) do
    spec =
      case Pyro.Format.spec(kind) do
        {:ok, spec} ->
          spec

        :error ->
          fail(
            "`format/3` has no kind #{inspect(kind)}.#{did_you_mean(kind, Pyro.Format.kinds())} The kinds are: #{names(Pyro.Format.kinds())}.",
            meta
          )
      end

    values =
      case {spec.values, value} do
        {[_, _], {a, b}} ->
          [a, b]

        {[_, _], _} ->
          fail(
            "`format(..., #{inspect(kind)})` takes two values: `format({from, to}, #{inspect(kind)})`.",
            meta
          )

        {[_], _} ->
          [value]
      end

    typed =
      values
      |> Enum.zip(spec.values)
      |> Enum.map(fn {v, types} -> format_value!(v, types, kind, env, facts, meta) end)

    unless Keyword.keyword?(options),
      do:
        fail(
          "the options of `format/3` are a literal keyword list, such as `style: :short`.",
          meta
        )

    opts =
      Enum.map(options, fn {k, v} -> {k, format_option!(kind, spec, k, v, env, facts, meta)} end)

    for key <- Map.get(spec, :required, []),
        not Keyword.has_key?(opts, key),
        do: fail("`format(..., #{inspect(kind)})` needs `#{key}:`.", meta)

    fields = Pyro.Format.date_fields() ++ Pyro.Format.time_fields()
    named = Enum.filter(Keyword.keys(opts), &(&1 in fields))
    styles = Enum.filter(Keyword.keys(opts), &(&1 in [:style, :date, :time]))

    if kind in [:date, :time, :datetime, :date_range] and named != [] and styles != [],
      do:
        fail(
          "`format(..., #{inspect(kind)})` takes a style or fields, not both: #{names(styles)} with #{names(named)}.",
          meta
        )

    with min when is_integer(min) <- opts[:min_fraction],
         max when is_integer(max) <- opts[:max_fraction],
         true <- min > max,
         do: fail("`min_fraction:` is more than `max_fraction:`.", meta)

    {:format, :string, kind, typed, opts}
  end

  # A date, a time or a date-time in text: `<time datetime="...">`, with the
  # value as given. A relative time that follows the clock carries its
  # options and the locale, for LiveView's hook.
  defp time_element(%Expr{} = e, typed, value, kind, opts) do
    at = fn name, v -> %Attr{name: name, value: v, line: e.line, column: e.column} end

    live =
      if kind == :relative and opts[:live] == true,
        do: [
          at.("data-live", {:string, "relative"}),
          at.("data-numeric", {:string, Atom.to_string(Keyword.get(opts, :numeric, :auto))}),
          at.("data-style", {:string, Atom.to_string(Keyword.get(opts, :style, :long))}),
          at.("data-locale", %Expr{e | typed: {:local_locale, :string, nil}, source: "locale"})
        ],
        else: []

    %Element{
      tag: "time",
      line: e.line,
      column: e.column,
      attrs: [at.("datetime", %Expr{e | typed: value})] ++ live,
      children: [%Expr{e | typed: typed}]
    }
  end

  defp native_date_input?(attrs),
    do:
      Enum.any?(attrs, fn
        %Attr{name: "type", value: {:string, t}} -> t in ~w(date time datetime-local)
        _ -> false
      end)

  defp format_value!(v, types, kind, env, facts, meta) do
    tv = t(v, env, facts)
    type = type_of(tv)

    ok? =
      Enum.any?(types, fn
        {:list, item} -> assignable?(type, {:list, item}) and not match?({:optional, _}, type)
        want -> type == want or (want == :string and match?({:enum, _}, type))
      end)

    unless ok?,
      do:
        fail(
          "`format(..., #{inspect(kind)})` takes #{Enum.map_join(types, " or ", &show/1)} that is never nil, but this is #{show(type)}.#{if match?({:optional, _}, type), do: " Test it with `!= nil` first.", else: ""}",
          meta
        )

    tv
  end

  defp format_option!(kind, spec, key, value, env, facts, meta) do
    case Keyword.fetch(spec.options, key) do
      :error ->
        fail(
          "`format(..., #{inspect(kind)})` has no option `#{key}:`. Its options are: #{names(Keyword.keys(spec.options))}.",
          meta
        )

      {:ok, :boolean} when is_boolean(value) ->
        value

      {:ok, {:integer, range}} when is_integer(value) ->
        if value in range,
          do: value,
          else: fail("`#{key}:` is from #{range.first} to #{range.last}.", meta)

      {:ok, :string} ->
        tv = t(value, env, facts)

        unless base(type_of(tv)) == :string and not match?({:optional, _}, type_of(tv)),
          do:
            fail(
              "`#{key}:` takes a string that is never nil, but this is #{show(type_of(tv))}.",
              meta
            )

        tv

      {:ok, values} when is_list(values) and is_atom(value) ->
        if value in values,
          do: value,
          else:
            fail(
              "`#{key}:` of `format(..., #{inspect(kind)})` is one of #{Enum.map_join(values, ", ", &inspect/1)}.",
              meta
            )

      {:ok, values} ->
        want =
          case values do
            :boolean -> "true or false"
            {:integer, _} -> "an integer"
            list -> Enum.map_join(list, ", ", &inspect/1)
          end

        fail("`#{key}:` of `format/3` takes a literal: #{want}.", meta)
    end
  end

  # Helpers -------------------------------------------------------------------------

  @doc """
  Types the body of a helper, one expression of Expr. `env` has `:params`
  (each argument's type), `:helpers` (every helper of the component, the
  private ones too, as `{params, returns}`) and `:functions` (the
  functions in scope). Returns `{:ok, typed}` or `{:error, message, meta}`.
  """
  def helper(body, env) do
    env =
      env
      |> Map.put(:helper?, true)
      |> Map.put_new(:props, %{})
      |> Map.put_new(:slots, [])

    {:ok, t(body, env, [])}
  catch
    {:type_error, message, meta} -> {:error, message, meta}
  end

  defp statement_error(:case, _ast),
    do:
      "`case` is not in Expr. Write `if`, or compare with `in`: `if unit == :minute, do: \"PT\", else: ...`."

  defp statement_error(:cond, _ast),
    do:
      "`cond` is not in Expr (only in an `:on-*` binding that picks its event). Write nested `if`s: `if a, do: x, else: if(b, do: y, else: z)`."

  defp statement_error(:|>, _ast), do: "`|>` is not in Expr. Write the calls nested: `f(g(x))`."

  defp statement_error(form, _ast) when form in [:__block__, :=],
    do:
      "An expression of Expr is one value, with no `name = value` lines. Write the value where it is read, or move it into a helper of its own."

  defp kernel(fun, typed, meta) do
    case {fun, Enum.map(typed, &type_of/1)} do
      {fun, [:integer, :integer]} when fun in [:rem, :div] -> {:call, :integer, fun, typed, []}
      {:abs, [n]} when n in [:integer, :float] -> {:call, n, :abs, typed, []}
      {fun, [:integer, :integer]} when fun in [:min, :max] -> {:call, :integer, fun, typed, []}
      {_, types} -> fail("`#{fun}` does not take #{Enum.map_join(types, ", ", &show/1)}.", meta)
    end
  end

  # Functions -----------------------------------------------------------------------

  # The functions in scope: the env's, else the built-ins.
  defp functions(env) do
    case Map.fetch(env, :functions) do
      {:ok, functions} when is_map(functions) -> functions
      _ -> Pyro.Expr.Functions.builtins()
    end
  end

  # A call of a function (`Pyro.Expr.Function`): each argument fits its
  # type, which binds the type variables; the result has them substituted.
  defp function_call(%Pyro.Expr.Function{} = spec, args, meta, env, facts) do
    unless length(args) == length(spec.args) do
      fail(
        "The function `#{spec.name}` takes #{length(spec.args)} arguments (#{Enum.map_join(Keyword.keys(spec.args), ", ", &"`#{&1}`")}), but it got #{length(args)}.",
        meta
      )
    end

    {typed, vars} =
      args
      |> Enum.zip(spec.args)
      |> Enum.with_index(1)
      |> Enum.map_reduce(%{}, fn {{arg, {name, declared}}, i}, vars ->
        ta = t(arg, env, facts)

        case unify(declared, type_of(ta), vars) do
          {:ok, vars} ->
            {ta, vars}

          :error ->
            fail(
              "Argument #{i} (`#{name}`) of the function `#{spec.name}` is #{show(type_of(ta))}, but it takes #{show(substitute_vars(declared, vars))}.",
              meta
            )
        end
      end)

    typed = typed ++ typed_args(spec, typed, meta)

    {:fun, substitute_vars(spec.returns, vars), {spec.name, spec.module}, typed}
  end

  # The values of a function's `typed_args`, from its typed arguments, as
  # literals after them.
  defp typed_args(%Pyro.Expr.Function{typed_args: []}, _typed, _meta), do: []

  defp typed_args(%Pyro.Expr.Function{} = spec, typed, meta) do
    values = spec.module.typed_args(typed)

    unless is_list(values) and length(values) == length(spec.typed_args) do
      fail(
        "`#{inspect(spec.module)}.typed_args/1` gave #{inspect(values)}, not a list of #{length(spec.typed_args)} values.",
        meta
      )
    end

    Enum.map(values, &typed_literal/1)
  end

  defp typed_literal([]), do: {:lit, {:list, nil}, []}

  defp typed_literal([_ | _] = v) do
    [first | _] = items = Enum.map(v, &typed_literal/1)
    {:list_lit, {:list, type_of(first)}, items}
  end

  defp typed_literal(v) when is_atom(v) and not is_nil(v) and not is_boolean(v),
    do: typed_literal(Atom.to_string(v))

  defp typed_literal(v), do: t(v, %{}, [])

  # Whether a value of type `actual` fits the declared type, binding its
  # variables: `{:ok, vars}` or `:error`.
  defp unify({:var, name}, actual, vars), do: unify({:var, name, nil}, actual, vars)

  defp unify({:var, name, constraint}, actual, vars) do
    case Map.fetch(vars, name) do
      {:ok, bound} ->
        cond do
          assignable?(actual, bound) -> {:ok, vars}
          assignable?(bound, actual) -> {:ok, Map.put(vars, name, actual)}
          true -> :error
        end

      :error ->
        cond do
          actual == nil ->
            {:ok, vars}

          constraint == nil or unify(constraint, actual, vars) != :error ->
            {:ok, Map.put(vars, name, actual)}

          true ->
            :error
        end
    end
  end

  defp unify({:list, d}, {:list, nil}, vars), do: unify_empty(d, vars)
  defp unify({:list, d}, {:list, a}, vars), do: unify(d, a, vars)
  defp unify({:optional, _}, nil, vars), do: {:ok, vars}
  defp unify({:optional, d}, {:optional, a}, vars), do: unify(d, a, vars)
  defp unify({:optional, d}, a, vars), do: unify(d, a, vars)

  defp unify({:map, fields}, {:map, actual}, vars) when is_list(fields) and is_list(actual) do
    Enum.reduce_while(fields, {:ok, vars}, fn {key, d}, {:ok, vars} ->
      result =
        case Keyword.fetch(actual, key) do
          {:ok, a} -> unify(d, a, vars)
          :error -> if match?({:optional, _}, d), do: {:ok, vars}, else: :error
        end

      case result do
        {:ok, vars} -> {:cont, {:ok, vars}}
        :error -> {:halt, :error}
      end
    end)
  end

  defp unify(declared, actual, vars),
    do: if(assignable?(actual, declared), do: {:ok, vars}, else: :error)

  # `[]` fits any list; its variables stay unbound.
  defp unify_empty(_declared, vars), do: {:ok, vars}

  # A declared type with the bound variables in place; an unbound one is
  # a list of any type's item (`nil`).
  defp substitute_vars({:var, name}, vars), do: Map.get(vars, name)
  defp substitute_vars({:var, name, _}, vars), do: Map.get(vars, name)
  defp substitute_vars({:list, t}, vars), do: {:list, substitute_vars(t, vars)}

  defp substitute_vars({:optional, t}, vars) do
    case substitute_vars(t, vars) do
      nil -> nil
      {:optional, _} = inner -> inner
      inner -> {:optional, inner}
    end
  end

  defp substitute_vars({:map, fields}, vars) when is_list(fields),
    do: {:map, for({k, t} <- fields, do: {k, substitute_vars(t, vars)})}

  defp substitute_vars(t, _vars), do: t

  # A call of a `helper` of the component: its arguments are checked
  # against the declared types, and it has the declared return type.
  defp helper_call(fun, params, returns, args, meta, env, facts) do
    unless length(args) == length(params) do
      fail(
        "The helper `#{fun}` takes #{length(params)} arguments, but it got #{length(args)}.",
        meta
      )
    end

    typed =
      args
      |> Enum.zip(params)
      |> Enum.with_index(1)
      |> Enum.map(fn {{arg, param}, i} ->
        ta = t(arg, env, facts)

        unless assignable?(type_of(ta), param) do
          fail(
            "Argument #{i} of the helper `#{fun}` is #{show(type_of(ta))}, but the helper takes #{show(param)}.",
            meta
          )
        end

        ta
      end)

    {:helper, returns, fun, typed}
  end

  defp not_in_expr(fun, args, meta) do
    cond do
      Map.has_key?(@excluded, {Kernel, fun}) ->
        fail(Map.fetch!(@excluded, {Kernel, fun}), meta)

      Map.has_key?(@not_in_expr, {Kernel, fun}) ->
        fail(
          "`#{fun}/#{length(args)}` is not in Expr. Use #{Map.fetch!(@not_in_expr, {Kernel, fun})}.",
          meta
        )

      true ->
        fail(
          "`#{fun}/#{length(args)}` is not in Expr: it is not a form of Expr, a helper of the component or a function in scope (`Pyro.Expr.Function`).",
          meta
        )
    end
  end

  defp local_errors(var, e) do
    if reserved_local?(var), do: [err(e, reserved_local(var))], else: []
  end

  defp reserved_local?(var) when is_atom(var) and var != nil do
    camel = Pyro.IR.Names.camel(var)
    Pyro.IR.Names.pyro?(camel) or camel == "globalThis" or Pyro.IR.Names.js_reserved?(camel)
  end

  defp reserved_local?(_var), do: false

  defp reserved_local(var) do
    camel = Pyro.IR.Names.camel(var)

    if Pyro.IR.Names.js_reserved?(camel),
      do: "`#{var}` is a reserved word of JavaScript; give the variable another name.",
      else:
        "`#{var}` is a name of the generated Solid code (a name that starts with `pyro`, or `global_this`); give the variable another name."
  end

  # `& &1.done` or `fn item -> item.done end`.
  defp lambda!({:&, _, [body]}, _meta), do: {:"&1", Macro.prewalk(body, &capture_arg/1)}

  defp lambda!({:fn, _, [{:->, _, [[{param, _, ctx}], body]}]}, meta)
       when is_atom(param) and is_atom(ctx) do
    if reserved_local?(param), do: fail(reserved_local(param), meta)
    {param, body}
  end

  defp lambda!(_, meta),
    do: fail("A list function takes a capture (`& &1.done`) or `fn item -> ... end`.", meta)

  defp capture_arg({:&, meta, [1]}), do: {:"&1", meta, nil}
  defp capture_arg(ast), do: ast

  # A decimal compares with a decimal or an integer, both never nil: Elixir
  # through `Decimal` (which takes an integer, not a float), TypeScript on
  # `Number(...)` of the decimal's string.
  defp decimal_operands!(ta, tb, what, meta) do
    types = [type_of(ta), type_of(tb)]

    unless Enum.all?(types, &(&1 in [:decimal, :integer])) do
      fail(
        "#{what} compares a decimal with a decimal or an integer that is never nil, but these are #{Enum.map_join(types, " and ", &show/1)}.#{if Enum.any?(types, &match?({:optional, _}, &1)), do: " Test it with `!= nil` first.", else: ""}",
        meta
      )
    end
  end

  defp comparable?(a, b) do
    a = base(a)
    b = base(b)

    cond do
      a == b -> true
      match?({:enum, _}, a) and match?({:enum, _}, b) -> true
      a in [:string, :icon, :id] and b in [:string, :icon, :id] -> true
      a in [:integer, :float] and b in [:integer, :float] -> true
      true -> false
    end
  end

  defp join!(same, same, _meta), do: same
  defp join!({:list, nil}, {:list, _} = t, _meta), do: t
  defp join!({:list, _} = t, {:list, nil}, _meta), do: t
  defp join!(nil, t, _meta), do: optional(t)
  defp join!(t, nil, _meta), do: optional(t)
  defp join!({:enum, a}, {:enum, b}, _meta), do: {:enum, Enum.uniq(a ++ b)}
  defp join!({:optional, a}, b, meta), do: optional(join!(a, b, meta))
  defp join!(a, {:optional, b}, meta), do: optional(join!(a, b, meta))
  defp join!(:integer, :float, _meta), do: :float
  defp join!(a, :string, _meta) when a in [:icon, :id], do: :string
  defp join!(:string, b, _meta) when b in [:icon, :id], do: :string
  defp join!(:float, :integer, _meta), do: :float

  # Two maps with the same fields, such as an item and a literal that
  # changes one of its fields: each field joined.
  defp join!({:map, a}, {:map, b}, meta)
       when is_list(a) and is_list(b) and length(a) == length(b) do
    if Enum.sort(Keyword.keys(a)) == Enum.sort(Keyword.keys(b)),
      do: {:map, for({k, ta} <- a, do: {k, join!(ta, Keyword.fetch!(b, k), meta)})},
      else: fail("The branches of `if` are maps with different fields.", meta)
  end

  defp join!(a, b, meta),
    do: fail("The branches of `if` have different types: #{show(a)} and #{show(b)}.", meta)

  defp optional({:optional, _} = t), do: t
  defp optional(t), do: {:optional, t}

  defp expect!(typed, type, what, meta) do
    if type_of(typed) == type,
      do: true,
      else:
        fail("#{String.capitalize(what)} is #{show(type_of(typed))}, not #{show(type)}.", meta)
  end

  defp fail(message, meta), do: throw({:type_error, message, meta})

  defp did_you_mean(name, candidates) do
    case Pyro.Dsl.Error.did_you_mean(name, candidates) do
      [] -> ""
      [one | _] -> " Did you mean `#{one}`?"
    end
  end

  defp names([]), do: "none"
  defp names(list), do: list |> Enum.map(&"`#{&1}`") |> Enum.join(", ")

  defp err(%{line: line, column: column}, message),
    do: %{line: line, column: column, message: message}

  defp err_meta(meta, fallback, message) do
    %{
      line: (is_list(meta) && meta[:line]) || fallback.line,
      column: (is_list(meta) && meta[:column]) || fallback.column,
      message: message
    }
  end

  @doc false
  def template_nodes(%Template{nodes: nodes}), do: nodes
end
