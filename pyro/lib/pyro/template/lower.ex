defmodule Pyro.Template.Lower do
  @moduledoc """
  Lowers typed expressions (`Pyro.Template.Types`) to plain Elixir, for
  HEEx, and to plain TypeScript, for Solid. A call of an Expr function
  (`Pyro.Expr.Function`) is `Functions.name(...)` in Elixir (the
  package's `<Lib>.Live.Functions`) and `fn.name(...)` in TypeScript
  (`import * as fn from "./functions"`); LiveView's hook script has none.

  Each target prints the shortest form that is correct in its language:

    * Elixir, in a condition: only `nil` and `false` are falsy, so a test
      of an optional value against nil is the value itself
      (`:if={@shortcut}`), and `and`/`or` become `&&`/`||` when a side is
      not a boolean. An optional boolean keeps `!= nil`, because `false`
      is a value. `cond and value` is `@label && "status"`.
    * TypeScript: a missing prop is `undefined` (`p.x !== undefined`), `||`
      on an optional value is `??`, `cond and value` is
      `cond ? value : undefined`, and `<>` is a template literal.

  Parentheses follow the precedence of each language, so only the needed
  ones are printed.

  The options name how a prop is read: `:assign` (`"@"`) for Elixir, and
  `:props` (`"p"`) for TypeScript. `:bound` maps a narrowed prop to the
  accessor that Solid's `<Show>` gives (`%{icon: "icon"}` reads `icon()`),
  `:narrowed` maps the `ref_key/1` of a narrowed value to the local that
  reads it (so TypeScript needs no `!`), and `:accessors` the loop
  variables that are accessors (`item()`).

  The locals that TypeScript reads have options too, so a target names
  them where they cannot clash with a template's variables: `:args` (a
  fragment's args, `"a"`), `:id` (`"id"`), `:messages` (`"m()"`),
  `:message` (`"message"`), `:format` (`"format"`), `:preferences`,
  `:detail` (`"detail"`) and `:target` (`"e.currentTarget"`). Solid gives
  them a `pyro` prefix (`Pyro.Emitter.Solid`). `:imported` is a function
  from the name of an imported function (a helper, `statusIcon`) to its
  local: Solid imports them under a `pyro` alias (`pyroStatusIcon`).
  """

  # Elixir precedence, higher binds tighter.
  @ex %{
    atom: 20,
    unary: 12,
    mul: 11,
    add: 10,
    concat: 9,
    in: 8,
    cmp: 7,
    eq: 6,
    and: 5,
    or: 4
  }

  # Elixir -------------------------------------------------------------------------

  @doc "Lowers to Elixir in a value position."
  def elixir(typed, opts \\ []), do: typed |> ex(Keyword.put_new(opts, :assign, "@")) |> elem(0)

  @doc """
  Lowers to Elixir as one value among others (a call's argument, a map's
  or a keyword list's value): an `if` is a call, `if(c, do: x, else: y)`.
  """
  def elixir_arg(typed, opts \\ []), do: branch(typed, Keyword.put_new(opts, :assign, "@"))

  @doc "Lowers to Elixir in a condition (`:if`): truthiness is used where it is the same."
  def elixir_condition(typed, opts \\ []),
    do: typed |> exc(Keyword.put_new(opts, :assign, "@")) |> elem(0)

  # A condition: `{text, precedence, boolean?}`; `boolean?` is false when
  # the text is a truthy value rather than a boolean.
  defp exc({:op, :boolean, op, [{:var, t, _} = v, {:lit, nil, nil}]}, o)
       when op in [:neq, :eq] and t != {:optional, :boolean} do
    if truthy?(t) do
      {text, p} = ex(v, o)

      case op do
        :neq -> {text, p, false}
        :eq -> {"!" <> par(text, p, @ex.unary), @ex.unary, true}
      end
    else
      {text, p} = ex({:op, :boolean, op, [v, {:lit, nil, nil}]}, o)
      {text, p, true}
    end
  end

  defp exc({:op, :boolean, op, [a, b]}, o) when op in [:and, :or] do
    {ta, pa, ba} = exc(a, o)
    {tb, pb, bb} = exc(b, o)
    prec = if op == :and, do: @ex.and, else: @ex.or

    sym =
      case {op, ba and bb} do
        {:and, true} -> "and"
        {:or, true} -> "or"
        {:and, false} -> "&&"
        {:or, false} -> "||"
      end

    {"#{par(ta, pa, prec)} #{sym} #{par(tb, pb, prec)}", prec, ba and bb}
  end

  defp exc({:op, :boolean, :not, [{:list_fun, _, :empty?, _, _, _}]} = e, o) do
    {t, p} = ex(e, o)
    {t, p, true}
  end

  defp exc({:op, :boolean, :not, [{:op, _, :in, _}]} = e, o) do
    {t, p} = ex(e, o)
    {t, p, true}
  end

  defp exc({:op, :boolean, :not, [a]}, o) do
    {t, p, _} = exc(a, o)
    {"!" <> par(t, p, @ex.unary), @ex.unary, true}
  end

  # An event attr is nil or a handler (never false), so `:if` tests it as is.
  defp exc({:handled, _, name}, o),
    do: {"#{Keyword.fetch!(o, :assign)}on_#{name}", @ex.atom, false}

  defp exc(other, o) do
    {t, p} = ex(other, o)
    {t, p, true}
  end

  defp truthy?({:optional, inner}), do: inner != :boolean
  defp truthy?(_), do: false

  # A value: `{text, precedence}`.
  defp ex({:var, _, name}, o), do: {Keyword.fetch!(o, :assign) <> Atom.to_string(name), @ex.atom}
  # A fragment's arg is an assign of its function component.
  defp ex({:arg, _, name}, _o), do: {"@" <> Atom.to_string(name), @ex.atom}
  defp ex({:param, _, :"&1"}, _o), do: {"&1", @ex.atom}
  defp ex({:param, _, name}, _o), do: {Atom.to_string(name), @ex.atom}

  defp ex({:map_lit, _, pairs}, o),
    do:
      {"%{" <> Enum.map_join(pairs, ", ", fn {k, v} -> "#{k}: #{branch(v, o)}" end) <> "}",
       @ex.atom}

  defp ex({:lit, nil, nil}, _o), do: {"nil", @ex.atom}
  defp ex({:lit, {:enum, _}, a}, _o), do: {inspect(Atom.to_string(a)), @ex.atom}
  defp ex({:lit, _, v}, _o), do: {inspect(v), @ex.atom}

  defp ex({:op, type, :and, [a, b]}, o) do
    if type == :boolean do
      binary(a, "and", b, @ex.and, o)
    else
      # `cond and value`: the condition in its condition form.
      {ta, pa, _} = exc(a, o)
      {tb, pb} = ex(b, o)
      {"#{par(ta, pa, @ex.and)} && #{par(tb, pb, @ex.and + 1)}", @ex.and}
    end
  end

  defp ex({:op, _, :or, [a, b]}, o), do: binary(a, "or", b, @ex.or, o)

  # `not Enum.empty?(errors)`: `@errors != []`.
  defp ex({:op, _, :not, [{:list_fun, _, :empty?, l, _, _}]}, o) do
    {t, p} = ex(l, o)
    {"#{par(t, p, @ex.eq)} != []", @ex.eq}
  end

  # `x not in ["a", "b"]`.
  defp ex({:op, _, :not, [{:op, _, :in, [a, b]}]}, o),
    do: binary(a, "not in", b, @ex.in, o, :non_assoc)

  defp ex({:op, _, :not, [a]}, o) do
    {t, p} = ex(a, o)
    {"!" <> par(t, p, @ex.unary), @ex.unary}
  end

  # A narrowed enum reads as it is.
  defp ex({:narrow, _, a}, o), do: ex(a, o)

  # Decimals compare by value, through `Decimal` (which takes a `Decimal`,
  # its string or an integer).
  defp ex({:op, _, op, [a, b]}, o) when op in [:eq, :neq, :<, :>, :<=, :>=] do
    if decimal_compare?(a, b) do
      {call, negated?} =
        case op do
          :eq -> {"Decimal.equal?", false}
          :neq -> {"Decimal.equal?", true}
          :< -> {"Decimal.lt?", false}
          :> -> {"Decimal.gt?", false}
          :<= -> {"Decimal.gt?", true}
          :>= -> {"Decimal.lt?", true}
        end

      text = "#{call}(#{branch(a, o)}, #{branch(b, o)})"
      if negated?, do: {"not " <> text, @ex.unary}, else: {text, @ex.atom}
    else
      compare_ex(op, a, b, o)
    end
  end

  # `x in ["a", "b"]`.
  defp ex({:op, _, :in, [a, b]}, o), do: binary(a, "in", b, @ex.in, o, :non_assoc)

  defp ex({:op, _, :default, [a, b]}, o), do: binary(a, "||", b, @ex.or, o)
  defp ex({:op, _, :concat, [a, b]}, o), do: binary(a, "<>", b, @ex.concat, o)

  defp ex({:list_lit, _, items}, o),
    do: {"[" <> Enum.map_join(items, ", ", &branch(&1, o)) <> "]", @ex.atom}

  defp ex({:list_concat, _, a, b}, o), do: binary(a, "++", b, @ex.concat, o)

  # The right operand of the same precedence keeps its parentheses:
  # `0 - (acc + 1)`.
  defp ex({:op, _, op, [a, b]}, o) when op in [:+, :-],
    do: binary(a, to_string(op), b, @ex.add, o, :non_assoc)

  defp ex({:op, _, op, [a, b]}, o) when op in [:*, :/],
    do: binary(a, to_string(op), b, @ex.mul, o, :non_assoc)

  # A boolean value: `c && a` would be false, not nil, when `c` is false.
  # A condition that is an `if` itself keeps its parentheses.
  defp ex({:if, _, c, a, {:lit, nil, nil}}, o)
       when elem(a, 1) in [:boolean, {:optional, :boolean}] do
    {tc, pc, _} = exc(c, o)
    {"if #{par(tc, pc, 1)}, do: #{branch(a, o)}", 0}
  end

  # A helper's value (`value: true`) is nil, not false, when `c` is false.
  defp ex({:if, _, c, a, {:lit, nil, nil}}, o) do
    {tc, pc, _} = exc(c, o)

    if Keyword.get(o, :value, false) do
      {"if #{par(tc, pc, 1)}, do: #{branch(a, o)}", 0}
    else
      {ta, pa} = ex(a, o)
      {"#{par(tc, pc, @ex.and)} && #{par(ta, pa, @ex.and + 1)}", @ex.and}
    end
  end

  defp ex({:if, _, c, a, b}, o) do
    {tc, pc, _} = exc(c, o)
    {"if #{par(tc, pc, 1)}, do: #{branch(a, o)}, else: #{branch(b, o)}", 0}
  end

  defp ex({:handled, _, name}, o), do: {"#{Keyword.fetch!(o, :assign)}on_#{name} != nil", @ex.eq}

  # LiveView passes the default slot whenever the call has a body, even one
  # with only named slots: the module's `inner_block?/1` looks at its content.
  defp ex({:slotted, _, :inner_block}, o),
    do: {"inner_block?(#{Keyword.fetch!(o, :assign)}inner_block)", @ex.atom}

  defp ex({:slotted, _, name}, o), do: {"#{Keyword.fetch!(o, :assign)}#{name} != []", @ex.eq}

  # An optional field may be missing from the map: `option[:description]`.
  defp ex({:field, {:optional, _}, e, key}, o) do
    {t, p} = ex(e, o)
    {"#{par(t, p, @ex.atom)}[#{inspect(key)}]", @ex.atom}
  end

  defp ex({:field, _, e, key}, o) do
    {t, p} = ex(e, o)
    {"#{par(t, p, @ex.atom)}.#{key}", @ex.atom}
  end

  defp ex({:list_fun, _, :count, l, _, _}, o), do: {"length(#{branch(l, o)})", @ex.atom}

  defp ex({:list_fun, _, :empty?, l, _, _}, o) do
    {t, p} = ex(l, o)
    {"#{par(t, p, @ex.eq)} == []", @ex.eq}
  end

  defp ex({:list_fun, _, fun, l, param, body}, o),
    do: {"Enum.#{fun}(#{branch(l, o)}, #{lambda_ex(param, body, o)})", @ex.atom}

  # A helper of the component, a local function of the generated module.
  # The design's preferences and a message by key, from functions of the
  # generated module (`preferences/0`, `message/1`).
  defp ex({:preferences, _, _}, _o), do: {"preferences()", @ex.atom}
  defp ex({:msg_key, _, {_, key, _}}, o), do: {"message(#{branch(key, o)})", @ex.atom}

  defp ex({:call, _, :integer_to_string, [x], _}, o),
    do: {"Integer.to_string(#{branch(x, o)})", @ex.atom}

  defp ex({:call, _, :list_first, [x], _}, o), do: {"List.first(#{branch(x, o)})", @ex.atom}

  # `format/3` and the zone functions, from the library's `Format` module
  # (`alias <Lib>.Live.Format` in the component), in the page's locale
  # and zone. `live:` is the hook's (`Pyro.Format`).
  defp ex({:format, _, kind, values, opts}, o) do
    options =
      for {k, v} <- opts, k != :live do
        value = if is_tuple(v), do: branch(v, o), else: inspect(v)
        "#{k}: #{value}"
      end

    args =
      Enum.map(values, &branch(&1, o)) ++
        if(options == [], do: [], else: [Enum.join(options, ", ")])

    {"Format.#{kind}(#{Enum.join(args, ", ")})", @ex.atom}
  end

  defp ex({fun, _, at, zone}, o) when fun in [:local_day, :local_minutes],
    do: {"Format.#{fun}(#{branch(at, o)}, #{branch(zone, o)})", @ex.atom}

  defp ex({:local_zone, _, _}, _o), do: {"Format.local_zone()", @ex.atom}
  defp ex({:local_locale, _, _}, _o), do: {"Format.locale()", @ex.atom}

  # A message, through Gettext's macros (`use Gettext` in the module).
  # A plural message, through the module's `msg_errors(count: n)`, which
  # picks the text of the count's plural category.
  defp ex({:msg, _, {_context, key, {:plural, _, _}, args}}, o) do
    bindings = Enum.map_join(args, ", ", fn {k, v} -> "#{k}: #{branch(v, o)}" end)
    {"msg_#{key}(#{bindings})", @ex.atom}
  end

  defp ex({:msg, _, {context, _key, text, []}}, _o),
    do: {~s|dpgettext("pyro", #{inspect(context)}, #{inspect(text)})|, @ex.atom}

  defp ex({:msg, _, {context, _key, text, args}}, o) do
    # A binding that is an `if` is a call, `if(c, do: x, else: y)`, so its
    # keywords are not the call's.
    bindings = Enum.map_join(args, ", ", fn {k, v} -> "#{k}: #{branch(v, o)}" end)
    {~s|dpgettext("pyro", #{inspect(context)}, #{inspect(text)}, #{bindings})|, @ex.atom}
  end

  defp ex({:call, _, fun, args, _}, o) when fun in [:rem, :div, :min, :max, :abs],
    do: {"#{fun}(#{Enum.map_join(args, ", ", &branch(&1, o))})", @ex.atom}

  # The variants of a concept, from the generated module (`Status.icon/1`).
  defp ex({:variant, _, {fun, concept}, a}, o) do
    name = if fun == :variant_icon, do: "icon", else: "prefix"
    {"#{Pyro.IR.Names.pascal(concept)}.#{name}(#{branch(a, o)})", @ex.atom}
  end

  defp ex({:id_of, _, part}, o),
    do:
      {"\"\#{" <> Keyword.fetch!(o, :assign) <> "id}-" <> Pyro.IR.Names.kebab(part) <> "\"",
       @ex.atom}

  # A state in the server's first paint: its default (LiveView's hook owns
  # the attribute after).
  defp ex({:state, _, _name, default}, o), do: ex(default, o)

  defp ex({:helper, _, name, args}, o),
    do: {"#{name}(#{Enum.map_join(args, ", ", &branch(&1, o))})", @ex.atom}

  # A function (`Pyro.Expr.Function`), from the package's `Functions`
  # module (`alias <Lib>.Live.Functions`).
  defp ex({:fun, _, {name, _module}, args}, o),
    do: {"Functions.#{name}(#{Enum.map_join(args, ", ", &branch(&1, o))})", @ex.atom}

  # Another component's helper, through the alias of its module
  # (`alias MyLib.Live.Field`).
  defp ex({:helper_of, _, {_module, component, name}, args}, o),
    do:
      {"#{Pyro.IR.Names.pascal(component)}.#{name}(#{Enum.map_join(args, ", ", &branch(&1, o))})",
       @ex.atom}

  # A value among others (an argument, a branch, an item, a binding): an
  # `if` is a call, `if(c, do: x, else: y)`, so its keywords are not the
  # outer call's or `if`'s (`Format.local_day(if c, do: x, else: y, @zone)`
  # does not parse).
  defp branch(t, o) do
    case ex(t, o) do
      {"if " <> rest, 0} -> "if(" <> rest <> ")"
      {text, _} -> text
    end
  end

  defp lambda_ex(:"&1", body, o), do: "& " <> elixir(body, o)
  defp lambda_ex(param, body, o), do: "fn #{param} -> #{elixir(body, o)} end"

  defp compare_ex(:eq, a, b, o), do: binary(a, "==", b, @ex.eq, o, :non_assoc)
  defp compare_ex(:neq, a, b, o), do: binary(a, "!=", b, @ex.eq, o, :non_assoc)
  defp compare_ex(op, a, b, o), do: binary(a, to_string(op), b, @ex.cmp, o, :non_assoc)

  # A comparison of decimals (`Pyro.Template.Types`): a side is a decimal,
  # and neither is `nil`.
  defp decimal_compare?(a, b),
    do: (decimal?(a) or decimal?(b)) and {:lit, nil, nil} not in [a, b]

  defp decimal?(x), do: Pyro.Template.Types.base(Pyro.Template.Types.type_of(x)) == :decimal

  defp binary(a, sym, b, prec, o, assoc \\ :left) do
    {ta, pa} = ex(a, o)
    {tb, pb} = ex(b, o)
    right = if assoc == :non_assoc, do: prec + 1, else: prec
    {"#{par(ta, pa, prec)} #{sym} #{par(tb, pb, right)}", prec}
  end

  # TypeScript -------------------------------------------------------------------

  # TypeScript precedence, higher binds tighter.
  @js %{
    atom: 20,
    unary: 14,
    mul: 12,
    add: 11,
    shift: 10,
    cmp: 9,
    eq: 8,
    band: 7,
    bxor: 6,
    bor: 5,
    and: 4,
    or: 3,
    nullish: 3,
    ternary: 2
  }

  @doc """
  The first typed expression tagged `tag` (such as `:preferences`) in a
  template, its fragments or a typed tree, or nil.
  """
  def find(%Pyro.Template.Expr{typed: typed}, tag), do: find(typed, tag)
  def find(%_{} = s, tag), do: s |> Map.from_struct() |> Map.values() |> find(tag)
  def find(t, tag) when is_tuple(t) and tuple_size(t) > 0 and elem(t, 0) == tag, do: t
  def find(t, tag) when is_tuple(t), do: t |> Tuple.to_list() |> find(tag)
  def find(l, tag) when is_list(l), do: Enum.find_value(l, &find(&1, tag))
  def find(m, tag) when is_map(m), do: m |> Map.values() |> find(tag)
  def find(_, _), do: nil

  @doc "Every typed expression tagged `tag`, as `find/2` searches."
  def find_all(%Pyro.Template.Expr{typed: typed}, tag), do: find_all(typed, tag)
  def find_all(%_{} = s, tag), do: s |> Map.from_struct() |> Map.values() |> find_all(tag)

  def find_all(t, tag) when is_tuple(t) and tuple_size(t) > 0 and elem(t, 0) == tag,
    do: [t | t |> Tuple.to_list() |> tl() |> find_all(tag)]

  def find_all(t, tag) when is_tuple(t), do: t |> Tuple.to_list() |> find_all(tag)
  def find_all(l, tag) when is_list(l), do: Enum.flat_map(l, &find_all(&1, tag))
  def find_all(m, tag) when is_map(m), do: m |> Map.values() |> find_all(tag)
  def find_all(_, _), do: []

  # An arrow function's body: an object literal in parentheses.
  defp arrow_body({:map_lit, _, _} = body, o), do: "(" <> ts(body, o) <> ")"
  defp arrow_body(body, o), do: ts(body, o)

  @doc "Lowers to TypeScript."
  def ts(typed, opts \\ []), do: typed |> js(Keyword.put_new(opts, :props, "p")) |> elem(0)

  @doc "Lowers to plain JavaScript (LiveView's hook): TypeScript without its type assertions."
  def js_source(typed, opts \\ []), do: ts(typed, Keyword.put(opts, :plain, true))

  @doc """
  The key of a value that a condition can narrow (`x != nil`): a prop, a
  fragment's arg, a loop variable, a field of one of them, a state, a call
  of `variant_icon`, or `x || y` of two of them, without the types. `nil` for anything else.
  Solid binds a narrowed value to a local (`:narrowed`), so TypeScript
  reads it without a non-null assertion.
  """
  def ref_key({:var, _, name}), do: {:var, name}
  def ref_key({:arg, _, name}), do: {:arg, name}
  def ref_key({:param, _, name}), do: {:param, name}
  def ref_key({:state, _, name, _}), do: {:state, name}

  def ref_key({:field, _, e, key}) do
    case ref_key(e) do
      nil -> nil
      inner -> {:field, inner, key}
    end
  end

  def ref_key({:variant, _, {:variant_icon, concept}, a}) do
    case ref_key(a) do
      nil -> nil
      inner -> {:variant_icon, concept, inner}
    end
  end

  def ref_key({:op, _, :default, [a, b]}) do
    with ka when ka != nil <- ref_key(a), kb when kb != nil <- ref_key(b), do: {:or, ka, kb}
  end

  def ref_key(_), do: nil

  # A value bound to a narrowed local (`:narrowed`, keyed by `ref_key/1`)
  # reads the local.
  defp js(node, o) do
    narrowed = Keyword.get(o, :narrowed, %{})

    with true <- narrowed != %{},
         key when key != nil <- ref_key(node),
         {:ok, text} <- Map.fetch(narrowed, key) do
      {text, @js.atom}
    else
      _ -> js_node(node, o)
    end
  end

  defp js_node({:var, _, name}, o) do
    case Map.fetch(Keyword.get(o, :bound, %{}), name) do
      {:ok, accessor} ->
        {"#{accessor}()", @js.atom}

      :error ->
        # A slot with entries is a list that the caller may leave out.
        if name in Keyword.get(o, :entries, []),
          do: {"#{Keyword.fetch!(o, :props)}.#{prop_key(name)} ?? []", @js.nullish},
          else: {"#{Keyword.fetch!(o, :props)}.#{prop_key(name)}", @js.atom}
    end
  end

  # A value that the server rendered for LiveView's hook (`data-args`),
  # such as a loop variable's field in a detail that the hook computes.
  defp js_node({:lifted, _, i}, _o), do: {"args[#{i}]", @js.atom}

  # A fragment's arg is a field of its function's one parameter, `a`.
  defp js_node({:arg, _, name}, o),
    do: {"#{Keyword.get(o, :args, "a")}.#{Pyro.IR.Names.camel(name)}", @js.atom}

  defp js_node({:param, _, :"&1"}, o), do: {Keyword.get(o, :capture, "item"), @js.atom}
  # A loop variable of a keyed `<For>` is an accessor (`item()`).
  defp js_node({:param, _, name}, o) do
    if name in Keyword.get(o, :accessors, []),
      do: {Pyro.IR.Names.camel(name) <> "()", @js.atom},
      else: {Pyro.IR.Names.camel(name), @js.atom}
  end

  defp js_node({:map_lit, _, pairs}, o),
    do:
      {"{ " <>
         Enum.map_join(pairs, ", ", fn
           # An enum's value keeps its literal type in the object (not in
           # the plain JavaScript of LiveView's hook).
           {k, {:lit, {:enum, _}, _} = v} ->
             if Keyword.get(o, :plain),
               do: "#{Pyro.IR.Names.camel(k)}: #{elem(js(v, o), 0)}",
               else: "#{Pyro.IR.Names.camel(k)}: #{elem(js(v, o), 0)} as const"

           {k, v} ->
             "#{Pyro.IR.Names.camel(k)}: #{elem(js(v, o), 0)}"
         end) <>
         " }", @js.atom}

  defp js_node({:lit, nil, nil}, _o), do: {"undefined", @js.atom}
  defp js_node({:lit, {:list, _}, []}, _o), do: {"[]", @js.atom}
  defp js_node({:lit, {:enum, _}, a}, _o), do: {Jason.encode!(Atom.to_string(a)), @js.atom}
  defp js_node({:lit, _, s}, _o) when is_binary(s), do: {Jason.encode!(s), @js.atom}
  defp js_node({:lit, _, v}, _o), do: {to_string(v), @js.atom}

  defp js_node({:op, type, :and, [a, b]}, o) do
    if type == :boolean,
      do: jbin(a, "&&", b, @js.and, o),
      else: ternary(a, b, {:lit, nil, nil}, o)
  end

  defp js_node({:op, _, :or, [a, b]}, o), do: jbin(a, "||", b, @js.or, o)

  defp js_node({:op, _, :not, [{:list_fun, _, :empty?, l, _, _}]}, o) do
    {t, p} = js(l, o)
    {"#{par(t, p, @js.atom)}.length > 0", @js.eq}
  end

  defp js_node({:op, _, :not, [a]}, o) do
    {t, p} = js(a, o)
    {"!" <> par(t, p, @js.unary), @js.unary}
  end

  # A decimal is its string in TypeScript: it compares as a number.
  defp js_node({:op, _, op, [a, b]}, o)
       when op in [:eq, :neq, :<, :>, :<=, :>=] and is_tuple(a) do
    if decimal_compare?(a, b) do
      sym = %{eq: "===", neq: "!==", <: "<", >: ">", <=: "<=", >=: ">="}[op]
      prec = if op in [:eq, :neq], do: @js.eq, else: @js.cmp
      {"#{number_ts(a, o)} #{sym} #{number_ts(b, o)}", prec}
    else
      compare_js(op, a, b, o)
    end
  end

  # `x in ["a", "b"]`: `x === "a" || x === "b"` on a value that TypeScript
  # narrows by it, else `["a", "b"].includes(x)`.
  defp js_node({:op, _, :in, [a, {:list_lit, _, items} = list]}, o) do
    if ref_key(a) != nil do
      {t, p} = js(a, o)
      subject = par(t, p, @js.eq + 1)
      tests = Enum.map(items, &"#{subject} === #{ts(&1, o)}")
      {Enum.join(tests, " || "), if(length(tests) == 1, do: @js.eq, else: @js.or)}
    else
      {"#{ts(list, o)}.includes(#{ts(a, o)})", @js.atom}
    end
  end

  # A narrowed enum: TypeScript gets its type, which it does not infer in a
  # `<Show>`'s children (not in the plain JavaScript of LiveView's hook).
  defp js_node({:narrow, type, a}, o) do
    {t, p} = js(a, o)

    if Keyword.get(o, :plain),
      do: {t, p},
      else: {"(#{par(t, p, @js.cmp + 1)} as #{enum_ts(type)})", @js.atom}
  end

  defp js_node({:op, _, :default, [a, b]}, o), do: jbin(a, "??", b, @js.nullish, o)
  defp js_node({:op, _, :concat, _} = n, o), do: {template_literal(n, o), @js.atom}

  defp js_node({:list_lit, _, items}, o),
    do: {"[" <> Enum.map_join(items, ", ", &ts(&1, o)) <> "]", @js.atom}

  defp js_node({:list_concat, _, a, b}, o), do: {"[...#{ts(a, o)}, ...#{ts(b, o)}]", @js.atom}

  # The right operand of the same precedence keeps its parentheses:
  # `0 - (acc + 1)`.
  defp js_node({:op, _, op, [a, b]}, o) when op in [:+, :-],
    do: jbin(a, to_string(op), b, @js.add, o, :non_assoc)

  defp js_node({:op, _, op, [a, b]}, o) when op in [:*, :/],
    do: jbin(a, to_string(op), b, @js.mul, o, :non_assoc)

  defp js_node({:if, _, c, a, b}, o), do: ternary(c, a, b, o)

  defp js_node({:handled, _, name}, o),
    do: {"#{Keyword.fetch!(o, :props)}.on#{Pyro.IR.Names.pascal(name)} !== undefined", @js.eq}

  defp js_node({:slotted, _, name}, o) do
    props = Keyword.fetch!(o, :props)

    cond do
      # A member slot is `children` too, but reading it makes the members,
      # which read the family's context: ask only whether the caller gave it.
      name in Keyword.get(o, :members, []) ->
        {~s("children" in #{props}), @js.cmp}

      true ->
        key = if name == :inner_block, do: "children", else: prop_key(name)
        {"#{props}.#{key} !== undefined", @js.eq}
    end
  end

  # A narrowed optional field (`:if={record.note != nil}`) reads as it is:
  # Solid binds it to a local where TypeScript would not narrow it
  # (`:narrowed`).
  defp js_node({:field, _type, e, key}, o) do
    {t, p} = js(e, o)
    {"#{par(t, p, @js.atom)}.#{Pyro.IR.Names.camel(key)}", @js.atom}
  end

  defp js_node({:list_fun, _, :count, l, _, _}, o) do
    {t, p} = js(l, o)
    {"#{par(t, p, @js.atom)}.length", @js.atom}
  end

  defp js_node({:list_fun, _, :empty?, l, _, _}, o) do
    {t, p} = js(l, o)
    {"#{par(t, p, @js.atom)}.length === 0", @js.eq}
  end

  defp js_node({:list_fun, _, fun, l, param, body}, o) do
    method = %{filter: "filter", map: "map", any?: "some", all?: "every", find: "find"}[fun]

    {name, o} =
      if param == :"&1" do
        name = capture_name(body)
        {name, Keyword.put(o, :capture, name)}
      else
        {Pyro.IR.Names.camel(param), o}
      end

    {t, p} = js(l, o)
    {"#{par(t, p, @js.atom)}.#{method}((#{name}) => #{arrow_body(body, o)})", @js.atom}
  end

  # A helper of the component, imported from its `.helpers` module, under
  # the name that `:imported` gives it (Solid's `pyroTotal`).
  defp js_node({:helper, _, name, args}, o),
    do:
      {"#{imported(Pyro.IR.Names.camel(name), o)}(#{Enum.map_join(args, ", ", &ts(&1, o))})",
       @js.atom}

  # Another component's helper, imported from its `<file>.helpers.ts`.
  defp js_node({:helper_of, type, {_module, _component, name}, args}, o),
    do: js({:helper, type, name, args}, o)

  # `statusIcon(p.variant)` from `status.ts`; a prefix is a message of the
  # concept (`const statusMessages = useMessages("status")`).
  # Narrowed by `:if={variant_icon(...) != nil}`, Solid binds the call to a
  # local (`:narrowed`).
  defp js_node({:variant, _type, {:variant_icon, concept}, a}, o),
    do: {"#{imported("#{camel(concept)}Icon", o)}(#{ts(a, o)})", @js.atom}

  defp js_node({:variant, _, {:variant_prefix, concept}, a}, o) do
    lookup = "#{camel(concept)}Messages()[#{ts(a, o)}]"

    case Pyro.Template.Types.type_of(a) do
      {:optional, _} -> {"#{ts(a, o)} === undefined ? \"\" : #{lookup}", @js.ternary}
      _ -> {lookup, @js.atom}
    end
  end

  # A state: its signal (`ownOpen()`), or what `:state` maps it to (a step's
  # value in an action, `s.ownOpen` in LiveView's hook).
  defp js_node({:state, _, name, _}, o) do
    case Map.fetch(Keyword.get(o, :state, %{}), name) do
      {:ok, text} -> {text, @js.atom}
      :error -> {"#{camel(name)}()", @js.atom}
    end
  end

  # `const id = props.id ?? createUniqueId()` in the component.
  defp js_node({:id_of, _, part}, o),
    do: {"`${#{Keyword.get(o, :id, "id")}}-#{Pyro.IR.Names.kebab(part)}`", @js.atom}

  # A message of the locale (`const m = useMessages("notice")`), or what
  # `:messages` names (`m` in LiveView's hook, `const m = this.messages()`).
  defp js_node({:msg, _, {_context, key, _text, []}}, o),
    do: {"#{Keyword.get(o, :messages, "m()")}.#{camel(key)}", @js.atom}

  defp js_node({:msg, _, {_context, key, _text, args}}, o) do
    values = Enum.map_join(args, ", ", fn {k, v} -> "#{camel(k)}: #{ts(v, o)}" end)
    {"#{Keyword.get(o, :messages, "m()")}.#{camel(key)}({ #{values} })", @js.atom}
  end

  defp js_node({:preferences, _, _}, o),
    do: {Keyword.get(o, :preferences, "preferences"), @js.atom}

  defp js_node({:msg_key, _, {_, key, _}}, o),
    do: {"#{Keyword.get(o, :message, "message")}(#{ts(key, o)})", @js.atom}

  # Only on `target_value()` (`Pyro.Template.Types`): both targets parse it
  # here, in Solid's handler or LiveView's hook.
  defp js_node({:call, _, :string_to_integer, [x], _}, o),
    do: {"Number.parseInt(#{ts(x, o)}, 10)", @js.atom}

  defp js_node({:call, _, :trim, [x], _}, o) do
    {t, p} = js(x, o)
    {"#{par(t, p, @js.atom)}.trim()", @js.atom}
  end

  # The bound element's value: `e.currentTarget.value` in Solid's handler,
  # `el.value` in LiveView's hook (`:target`).
  # `format/3` and the zone functions: `const format = useFormat()`, in the
  # locale and the zone of the context (`Pyro.Format`).
  defp js_node({:format, _, kind, values, opts}, o) do
    options =
      Enum.map(opts, fn
        {k, v} when is_tuple(v) ->
          "#{camel(k)}: #{ts(v, o)}"

        {k, v} when is_atom(v) and not is_boolean(v) ->
          "#{camel(k)}: #{Jason.encode!(Atom.to_string(v))}"

        {k, v} ->
          "#{camel(k)}: #{v}"
      end)

    args =
      Enum.map(values, &ts(&1, o)) ++
        if(options == [], do: [], else: ["{ #{Enum.join(options, ", ")} }"])

    {"#{format(o)}.#{camel(kind)}(#{Enum.join(args, ", ")})", @js.atom}
  end

  defp js_node({:local_day, _, at, zone}, o),
    do: {"#{format(o)}.localDay(#{ts(at, o)}, #{ts(zone, o)})", @js.atom}

  defp js_node({:local_minutes, _, at, zone}, o),
    do: {"#{format(o)}.localMinutes(#{ts(at, o)}, #{ts(zone, o)})", @js.atom}

  defp js_node({:local_zone, _, _}, o), do: {"#{format(o)}.localZone()", @js.atom}
  defp js_node({:local_locale, _, _}, o), do: {"#{format(o)}.locale()", @js.atom}

  # An `<input>` part's value, or whether it is checked, in an action: the
  # component's own part, found by its `part` function (LiveView's hook:
  # `this.part`).
  defp js_node({:part_value, type, part, key}, o) do
    sel =
      ~s|[data-part~="#{Pyro.IR.Names.kebab(part)}"][data-key="${CSS.escape(String(#{ts(key, o)}))}"]|

    {prop, none} = if type == :boolean, do: {"checked", "false"}, else: {"value", ~s("")}
    find = Keyword.get(o, :part, "this.part")

    {"((el) => (el instanceof HTMLInputElement ? el.#{prop} : #{none}))(#{find}(`#{sel}`))",
     @js.atom}
  end

  defp js_node({:part_value, type, part}, o) do
    sel = Jason.encode!(~s([data-part~="#{Pyro.IR.Names.kebab(part)}"]))
    {prop, none} = if type == :boolean, do: {"checked", "false"}, else: {"value", ~s("")}
    find = Keyword.get(o, :part, "this.part")

    {"((el) => (el instanceof HTMLInputElement ? el.#{prop} : #{none}))(#{find}(#{sel}))",
     @js.atom}
  end

  # `uid()`: a new id where the event fires, in Solid's handler or
  # LiveView's hook (through `globalThis`, which no variable hides).
  defp js_node({:uid, _, _}, _o), do: {"globalThis.crypto.randomUUID()", @js.atom}

  defp js_node({:target_value, _, :checked}, o),
    do: {Keyword.get(o, :target, "e.currentTarget") <> ".checked", @js.atom}

  # A `toggle`'s `detail(:open)`: whether the popover (or `<details>`) is
  # open now; the event fires after the change.
  defp js_node({:target_value, _, :open}, o),
    do:
      {Keyword.get(o, :target, "e.currentTarget") <> ~s|.matches(":popover-open, [open]")|,
       @js.atom}

  defp js_node({:target_value, _, _}, o),
    do: {Keyword.get(o, :target, "e.currentTarget") <> ".value", @js.atom}

  # A field of a nested component's event detail: the parameter of Solid's
  # callback, or of LiveView's hook listener (`:detail`).
  defp js_node({:detail, _, key}, o),
    do: {"#{Keyword.get(o, :detail, "detail")}.#{Pyro.IR.Names.camel(key)}", @js.atom}

  defp js_node({:call, _, :list_first, [x], _}, o) do
    {t, p} = js(x, o)
    {"#{par(t, p, @js.atom)}[0]", @js.atom}
  end

  defp js_node({:call, _, :integer_to_string, [x], _}, o),
    do: {"String(#{ts(x, o)})", @js.atom}

  defp js_node({:call, _, :abs, [n], _}, o), do: {"Math.abs(#{ts(n, o)})", @js.atom}

  # A function (`Pyro.Expr.Function`), from the package's `functions.ts`
  # (`import * as fn from "./functions"`); LiveView's hook gets its own
  # `fn` with the functions that it calls.
  defp js_node({:fun, _, {name, _module}, args}, o),
    do:
      {"fn.#{Pyro.Expr.Function.ts_name(name)}(#{Enum.map_join(args, ", ", &ts(&1, o))})",
       @js.atom}

  defp js_node({:call, _, :div, [a, b], _}, o),
    do: {"Math.trunc(#{ts({:op, :float, :/, [a, b]}, o)})", @js.atom}

  defp js_node({:call, _, :rem, [a, b], _}, o), do: jbin(a, "%", b, @js.mul, o)

  defp js_node({:call, _, fun, args, _}, o) when fun in [:min, :max],
    do: {"Math.#{fun}(#{Enum.map_join(args, ", ", &ts(&1, o))})", @js.atom}

  defp compare_js(:eq, a, b, o), do: jbin(a, "===", b, @js.eq, o, :non_assoc)
  defp compare_js(:neq, a, b, o), do: jbin(a, "!==", b, @js.eq, o, :non_assoc)
  defp compare_js(op, a, b, o), do: jbin(a, to_string(op), b, @js.cmp, o, :non_assoc)

  defp number_ts(x, o) do
    {t, p} = js(x, o)
    if decimal?(x), do: "Number(#{t})", else: par(t, p, @js.cmp + 1)
  end

  defp enum_ts({:optional, t}), do: enum_ts(t) <> " | undefined"

  defp enum_ts({:enum, values}),
    do: Enum.map_join(values, " | ", &Jason.encode!(Atom.to_string(&1)))

  defp camel(name), do: Pyro.IR.Names.camel(name)

  # The local of an imported function (a helper, `statusIcon`): what
  # `:imported` makes of its name (Solid imports it as `pyroStatusIcon`),
  # else the name.
  defp imported(name, o) do
    case Keyword.get(o, :imported) do
      nil -> name
      fun -> fun.(name)
    end
  end

  # The local of the formats (`const format = useFormat()`).
  defp format(o), do: Keyword.get(o, :format, "format")

  defp ternary(c, a, b, o) do
    {tc, pc} = js(c, o)
    {ta, pa} = js(a, o)
    {tb, pb} = js(b, o)

    {"#{par(tc, pc, @js.ternary + 1)} ? #{par(ta, pa, @js.ternary)} : #{par(tb, pb, @js.ternary)}",
     @js.ternary}
  end

  # `??` cannot be mixed with `&&` or `||` without parentheses.
  defp jbin(a, sym, b, prec, o, assoc \\ :left) do
    {ta, pa} = js(a, o)
    {tb, pb} = js(b, o)
    right = if assoc == :non_assoc, do: prec + 1, else: prec
    {"#{jpar(ta, pa, prec, sym, a)} #{sym} #{jpar(tb, pb, right, sym, b)}", prec}
  end

  defp jpar(text, p, min, "??", node) do
    if logical?(node), do: "(" <> text <> ")", else: par(text, p, min)
  end

  defp jpar(text, p, min, sym, node) when sym in ["&&", "||"] do
    if nullish?(node), do: "(" <> text <> ")", else: par(text, p, min)
  end

  defp jpar(text, p, min, _sym, _node), do: par(text, p, min)

  defp logical?({:op, _, op, _}) when op in [:and, :or], do: true
  defp logical?(_), do: false
  defp nullish?({:op, _, :default, _}), do: true
  defp nullish?(_), do: false

  defp template_literal(n, o) do
    "`" <>
      Enum.map_join(concat_pieces(n), fn
        {:lit, _, s} when is_binary(s) -> String.replace(s, ["`", "${", "\\"], &("\\" <> &1))
        # A template literal prints an integer as its digits.
        {:call, _, :integer_to_string, [x], _} -> "${#{ts(x, o)}}"
        other -> "${#{ts(other, o)}}"
      end) <> "`"
  end

  defp concat_pieces({:op, _, :concat, [a, b]}), do: concat_pieces(a) ++ concat_pieces(b)
  defp concat_pieces(other), do: [other]

  @doc """
  The variant functions that a template or a typed tree uses:
  `[{:variant_icon, :status}, {:variant_prefix, :status}]`.
  """
  def variant_uses(term), do: term |> uses([]) |> Enum.uniq()

  defp uses({:variant, _, {fun, concept}, a}, acc), do: uses(a, [{fun, concept} | acc])
  defp uses(%_{} = s, acc), do: s |> Map.from_struct() |> Map.values() |> uses(acc)
  defp uses(t, acc) when is_tuple(t), do: t |> Tuple.to_list() |> uses(acc)
  defp uses(l, acc) when is_list(l), do: Enum.reduce(l, acc, &uses/2)
  defp uses(m, acc) when is_map(m), do: m |> Map.values() |> uses(acc)
  defp uses(_, acc), do: acc

  @doc """
  A typed node with each state at its default and the boolean operations
  on constants done: what the server's first paint shows.
  """
  def fold_state({:state, _, _, default}), do: default

  def fold_state({:op, :boolean, :not, [a]}) do
    case fold_state(a) do
      {:lit, :boolean, b} -> {:lit, :boolean, not b}
      other -> {:op, :boolean, :not, [other]}
    end
  end

  def fold_state({:op, :boolean, op, [a, b]}) when op in [:and, :or] do
    case {fold_state(a), fold_state(b)} do
      {{:lit, :boolean, x}, {:lit, :boolean, y}} ->
        {:lit, :boolean, if(op == :and, do: x and y, else: x or y)}

      # One constant side decides, or leaves the other (Expr has no side
      # effects): `type == "password" and false` is false.
      {{:lit, :boolean, x}, other} ->
        one_side(op, x, other)

      {other, {:lit, :boolean, y}} ->
        one_side(op, y, other)

      {fa, fb} ->
        {:op, :boolean, op, [fa, fb]}
    end
  end

  # An `if` on a constant is its branch.
  def fold_state({:if, type, c, a, b}) do
    case fold_state(c) do
      {:lit, :boolean, true} -> fold_state(a)
      {:lit, :boolean, false} -> fold_state(b)
      fc -> {:if, type, fc, a, b}
    end
  end

  def fold_state(other), do: other

  defp one_side(:and, false, _other), do: {:lit, :boolean, false}
  defp one_side(:and, true, other), do: other
  defp one_side(:or, true, _other), do: {:lit, :boolean, true}
  defp one_side(:or, false, other), do: other

  @doc "The key of a prop in Solid's props object: camelCase."
  def prop_key(name), do: Pyro.IR.Names.camel(name)

  @doc "The precedence of a typed node's Elixir form, for callers that wrap it."
  def elixir_atomic?(typed), do: typed |> ex(assign: "@") |> elem(1) == @ex.atom

  @doc """
  The bounds of a range in HEEx: `0..(@count - 1)//1`, so `b < a` gives no
  item (Elixir's `0..-1` counts down).
  """
  def elixir_range(from, to, opts \\ []) do
    o = Keyword.put_new(opts, :assign, "@")
    {f, pf} = ex(from, o)
    {t, pt} = ex(to, o)
    "#{par(f, pf, @ex.atom)}..#{par(t, pt, @ex.atom)}//1"
  end

  @doc """
  The `count` and the `from` of Solid's `<Repeat>` for `a..b`: `count` is
  `b - a + 1`, written `x` for `0..(x - 1)`, and never below 0.
  """
  def ts_repeat(from, to, opts \\ []) do
    o = Keyword.put_new(opts, :props, "p")

    # `b - a + 1`, with the constants folded: `0..(x - 1)` counts `x`,
    # `1..(i + 1)` counts `i + 1`.
    count =
      case {from, linear(to)} do
        {{:lit, :integer, a}, {nil, k}} ->
          {:lit, :integer, k - a + 1}

        {{:lit, :integer, a}, {x, k}} ->
          plus(x, k - a + 1)

        {from, {x, k}} ->
          plus({:op, :integer, :-, [x || {:lit, :integer, 0}, from]}, k + 1)
      end

    count_ts =
      case count do
        {:lit, :integer, n} -> to_string(max(n, 0))
        other -> "Math.max(0, #{ts(other, o)})"
      end

    from_ts = if from == {:lit, :integer, 0}, do: nil, else: ts(from, o)
    {count_ts, from_ts}
  end

  # A typed integer as `{expression, constant}`: `x + 2` is `{x, 2}`.
  defp linear({:lit, :integer, k}), do: {nil, k}
  defp linear({:op, :integer, :+, [x, {:lit, :integer, k}]}), do: add(linear(x), k)
  defp linear({:op, :integer, :-, [x, {:lit, :integer, k}]}), do: add(linear(x), -k)
  defp linear(x), do: {x, 0}

  defp add({x, k}, n), do: {x, k + n}

  defp plus(x, 0), do: x
  defp plus(x, k) when k > 0, do: {:op, :integer, :+, [x, {:lit, :integer, k}]}
  defp plus(x, k), do: {:op, :integer, :-, [x, {:lit, :integer, -k}]}

  @doc "True when the TypeScript of a typed node needs no parentheses as an operand."
  def ts_atomic?(typed), do: typed |> js(props: "p") |> elem(1) >= @js.unary

  defp par(text, p, min) when p < min, do: "(" <> text <> ")"
  defp par(text, _p, _min), do: text
  # A capture's parameter: `item`, unless the body reads a variable of
  # that name (a loop's `item`), then `x`, `y`, `z`.
  defp capture_name(body) do
    taken = params(body, MapSet.new())
    Enum.find(["item", "x", "y", "z"], &(not MapSet.member?(taken, &1))) || "item1"
  end

  defp params({:param, _, name}, acc) when name != :"&1",
    do: MapSet.put(acc, Pyro.IR.Names.camel(name))

  defp params(t, acc) when is_tuple(t), do: t |> Tuple.to_list() |> Enum.reduce(acc, &params/2)
  defp params(l, acc) when is_list(l), do: Enum.reduce(l, acc, &params/2)
  defp params(_, acc), do: acc
end
