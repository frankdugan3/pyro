defmodule Pyro.Keys.Extension do
  @moduledoc """
  Pyro's own directives for keys, built on the template extension API
  (`Pyro.Template.Extension`); every template has them.

  ## Widget keys: `:keys`

  Keys that move and act inside an element, while the focus is in it,
  following the ARIA patterns. A keymap, one binding per line
  (`Pyro.Keys.KeymapSyntax`):

      <td :part="cell" :keys="
        F2 | Enter when cell.editable -> emit(:edit_cell, id: row.id)  # Edit the cell
      ">

  The action is an `emit(...)`, an action of the component or a
  `controller(...)` function, typed as an `:on-keydown` handler. A key
  that matches runs it and prevents the key's default; a key that an
  element inside already handled (its default prevented) does nothing.
  `Enter.self` fires only when the key is pressed on the element itself
  (not on an element inside it), and `action |> pass()` runs the action
  without preventing the default, so the key goes on to the element's
  other handlers (`active_descendant`, `roving`), the elements around it
  and the browser (Tab moves the focus).

  On a nested component (`<Button :part="trigger" :keys="...">`), the
  keys are bound on its root element; the component takes native events
  (it is not `composite?`) and has a `:part`. Elements in the content of
  a nested component's slots take `:keys` as any element.
  Solid lowers the keymap to one `keydown` handler on the element; the
  help of the bindings goes to `data-keys-help`, which KeyboardHelp lists
  while the focus is inside. LiveView's colocated hook runs the keys of a
  component (one `keydown` listener on the root, the element found by its
  part); the values that read a loop variable go in `data-keys-args`, as
  the server renders them. A template outside a component has no hook, so
  `:keys` there is Solid's only.

  ## Commands: `:shortcut`

  An app shortcut that activates (clicks) its element from anywhere on
  the page: `id: keys` (`Pyro.Keys.ShortcutSyntax`):

      <Button :shortcut="new_batch: N" ...>New batch</Button>

  Its id is the template's module and the name
  (`BreweryWeb.BatchesPage:new_batch`); the user's settings key on it. The
  element gets `data-shortcut` (the id), `data-shortcut-keys` (the
  default keys), `aria-keyshortcuts`, and `data-shortcut-label` when the
  shortcut has a label; a component with a `shortcut` prop (Button) shows
  the keys. KeyboardHelp (`Pyro.Components.KeyboardHelp`) runs the
  commands of the page: it listens for the keys, lists the commands on
  `?`, and keeps the user's changes. Both targets lower `:shortcut`.

  A template has each command id once (or with the same keys in each
  place), and a key for one command only. A command's key that a
  component of the template takes while the focus is in it is an error,
  since there the key would not reach the command: the component's
  `keys` (`Pyro.IR.Component`) are its `:keys`, `roving`,
  `active_descendant` and `zoom_keys`, and those of its components
  (typeahead, which takes the printable keys, is not one).
  """
  use Pyro.Template.Extension

  alias Pyro.Keys
  alias Pyro.Keys.{Binding, KeymapSyntax, Shortcut}
  alias Pyro.Template
  alias Pyro.Template.{Component, Element}

  @impl true
  def directives do
    [
      keys: [
        syntax: Pyro.Keys.KeymapSyntax,
        on: [:element, :component],
        doc: "The widget keys of the element: `Keys -> action  # help`, one per line."
      ],
      shortcut: [
        syntax: Pyro.Keys.ShortcutSyntax,
        on: [:element, :component],
        doc: "A command that activates the element from anywhere on the page: `id: keys`."
      ]
    ]
  end

  # One command per id, and a key for one command, in the template.
  @impl true
  def prepare(pairs, env) do
    shortcuts = for {%Directive{name: :shortcut, value: %Shortcut{} = s}, _} <- pairs, do: s

    id_errors =
      shortcuts
      |> Enum.group_by(& &1.id)
      |> Enum.flat_map(fn {id, [first | rest]} ->
        for s <- rest,
            s.text != first.text,
            do:
              error(
                s,
                "The command `#{id}` has other keys at line #{first.line} (`#{first.text}`). A command has one set of keys; give this one another id."
              )
      end)

    owners =
      for s <- Enum.uniq_by(shortcuts, & &1.id), seq <- s.keys, reduce: %{} do
        acc -> Map.update(acc, Keys.text([seq]), [s], &(&1 ++ [s]))
      end

    key_errors =
      Enum.flat_map(owners, fn
        {key, [first, _ | _] = all} ->
          for s <- tl(all),
              do:
                error(
                  s,
                  "`#{key}` is already the key of the command `#{first.id}` (line #{first.line}). Give `#{s.id}` another key."
                )

        _ ->
          []
      end)

    case id_errors ++ key_errors ++ taken_errors(shortcuts, env) do
      [] -> {:ok, %{}}
      errors -> {:error, errors}
    end
  end

  # A command whose key a component of the template takes while the focus
  # is in it (its `:keys`, `roving`, `active_descendant` or `zoom_keys`,
  # `Pyro.IR.Component` `keys`): the key would not reach the command there.
  defp taken_errors([], _env), do: []

  defp taken_errors(shortcuts, env) do
    resolve = env[:component]

    modules =
      if is_function(resolve, 1),
        do:
          Template.reduce(Map.get(env, :nodes, []), [], fn
            %Component{module: m}, acc when is_atom(m) and m != nil -> [m | acc]
            _, acc -> acc
          end),
        else: []

    taken =
      for m <- modules |> Enum.reverse() |> Enum.uniq(),
          ir = resolve.(m),
          ir != nil,
          k <- ir.keys,
          {:ok, keys} = Keys.parse(k.keys),
          [combo | _] <- keys,
          do: {combo, k}

    for s <- shortcuts,
        [first | _] <- s.keys,
        {combo, k} = Enum.find(taken, {nil, nil}, fn {c, _} -> Keys.overlap?(first, c) end),
        combo != nil,
        uniq: true do
      help = if k.help, do: " (#{k.help})", else: ""

      error(
        s,
        "`#{Keys.combo_text(first)}` is a key of #{inspect(k.component)}#{help}: while the focus is in it, the key does not reach the command `#{s.id}`. Give the command another key."
      )
    end
  end

  @impl true
  def check(%Directive{name: :keys, value: %{bindings: bindings}} = d, node, env)
      when is_struct(node, Element) or is_struct(node, Component) do
    on = Enum.reject(node.on, &keyed?/1)

    cond do
      Enum.any?(on, fn {event, _} -> event == "keydown" end) ->
        {:error,
         [
           error(
             d,
             "`:keys` and `:on-keydown` on one element: bind the keys in `:keys`, or handle them all in `:on-keydown`."
           )
         ]}

      message = component_error(node, env) ->
        {:error, [error(d, message)]}

      true ->
        {bindings, errors} = Enum.map_reduce(bindings, [], &check_binding(&1, &2, env))
        errors = errors ++ twice(bindings)

        entries =
          for %Binding{} = b <- bindings,
              do:
                {"keydown",
                 %{
                   b.action
                   | modifiers: [{:keys, b.keys, b.when}] ++ if(b.pass, do: [:pass], else: [])
                 }}

        node = Extension.put(%{node | on: on ++ entries}, %{d | value: %{bindings: bindings}})

        if errors == [], do: {:ok, node}, else: {:error, Enum.reverse(errors), node}
    end
  end

  # A component that shows keys (Button's `shortcut`) shows the command's.
  def check(%Directive{name: :shortcut, value: %Shortcut{} = s}, %Component{} = node, env) do
    ir = is_function(env[:component], 1) && env.component.(node.module)

    shows? =
      ir && Enum.any?(ir.props, &(&1.name == :shortcut)) &&
        not Enum.any?(node.attrs, &(&1.name == "shortcut"))

    if shows? do
      attr = %Attr{
        name: "shortcut",
        value: {:string, display(s.keys)},
        line: s.line,
        column: s.column
      }

      {:ok, %{node | attrs: node.attrs ++ [attr]}}
    else
      {:ok, node}
    end
  end

  def check(_directive, node, _env), do: {:ok, node}

  defp keyed?({_event, %Expr{modifiers: mods}}), do: Enum.any?(mods, &match?({:keys, _, _}, &1))
  defp keyed?(_), do: false

  # A component's keys are bound on its root element: the component
  # forwards native events to it, and LiveView's hook finds it by its part.
  defp component_error(%Component{} = node, env) do
    ir = is_function(env[:component], 1) && env.component.(node.module)

    cond do
      node.part == nil ->
        "`:keys` on #{inspect(node.module)} needs a `:part`: LiveView's hook finds the component's root element by it."

      ir && not ir.native_root ->
        "`:keys` on #{inspect(node.module)}: its keys are bound on its root element, but it is `composite?` and does not take native events. Put `:keys` on an element around it or inside its slot."

      true ->
        nil
    end
  end

  defp component_error(_node, _env), do: nil

  defp check_binding(%Binding{} = b, errors, env) do
    b =
      case b.action.quoted do
        {:|>, _, [action, {:pass, _, args}]} when args in [[], nil] ->
          source = String.replace(b.action.source, ~r/\s*\|>\s*pass\(\s*\)\s*$/, "")
          %{b | action: %{b.action | quoted: action, source: source}, pass: true}

        _ ->
          b
      end

    errors =
      case b.action.quoted do
        {:|>, _, _} ->
          [
            error(
              b.action,
              "A key runs its action at once: `debounce`, `throttle` and `then_focus` do not go in `:keys`; `|> pass()` lets the key go on."
            )
            | errors
          ]

        _ ->
          errors
      end

    case check_when(b.when, env) do
      {:ok, condition} -> {%{b | when: condition}, errors}
      {:error, e} -> {b, [e | errors]}
    end
  end

  defp check_when(nil, _env), do: {:ok, nil}

  defp check_when(%Expr{} = c, env) do
    # A condition may read the element's value (`target_value()`).
    with {:ok, %Expr{typed: typed} = c} <- Types.type_expr(c, Map.put(env, :handler, true)) do
      type = Types.type_of(typed)

      if Types.base(type) == :boolean,
        do: {:ok, c},
        else:
          {:error,
           error(c, "The condition of a key is a boolean, but this is #{Types.show(type)}.")}
    end
  end

  # A key bound twice, both without a condition.
  defp twice(bindings) do
    bindings
    |> Enum.filter(&is_nil(&1.when))
    |> Enum.flat_map(fn b -> for [c] <- b.keys, do: {KeymapSyntax.keys_text([[c]]), b} end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.flat_map(fn
      {key, [_, _ | _] = all} ->
        for b <- tl(all), do: error(b, "`#{key}` is bound twice in `:keys`; give one a `when`.")

      _ ->
        []
    end)
  end

  defp error(%{line: line, column: column}, message),
    do: %{line: line, column: column, message: message}

  @doc """
  Adds the help of keys, `[%{keys: text, help: text}]`, to an element's
  `data-keys-help` (a JSON list, which KeyboardHelp reads), after the help
  that it has; `at` places the attribute (`%{line:, column:}`).
  """
  def put_help(node, [], _at), do: node

  def put_help(%{attrs: attrs} = node, help, at) do
    help = for %{keys: keys, help: text} <- help, text != nil, do: %{keys: keys, help: text}

    case Enum.split_with(attrs, &(&1.name == "data-keys-help")) do
      _ when help == [] ->
        node

      {[%Attr{value: {:string, json}} = attr], rest} ->
        had = for m <- Jason.decode!(json), do: %{keys: m["keys"], help: m["help"]}
        value = {:string, Jason.encode!(had ++ help)}
        %{node | attrs: rest ++ [%{attr | value: value}]}

      {[], _} ->
        attr = %Attr{
          name: "data-keys-help",
          value: {:string, Jason.encode!(help)},
          line: at.line,
          column: at.column
        }

        %{node | attrs: attrs ++ [attr]}
    end
  end

  @doc "The keys as a control shows them: the first alternative, `Mod` as `Ctrl`."
  def display([first | _]),
    do:
      Enum.map_join(first, " ", fn c ->
        c |> Keys.combo_text() |> String.replace("Mod+", "Ctrl+")
      end)

  @impl true
  # LiveView's colocated hook runs the keys of a component's template; a
  # template outside a component has no hook.
  def lower(:live_view, %Directive{name: :keys}, _node, ctx)
      when not is_map_key(ctx, :component) or ctx.component == nil,
      do: :unsupported

  def lower(target, %Directive{name: :keys, value: %{bindings: bindings}} = d, node, _ctx)
      when target in [:solid, :live_view] do
    help =
      for %Binding{help: help, text: text} <- bindings,
          help != nil,
          do: %{keys: text, help: help}

    %{node: put_help(node, help, d)}
  end

  def lower(_target, %Directive{name: :shortcut, value: %Shortcut{} = s} = d, node, ctx) do
    module = ctx[:component] && ctx.component.module
    id = if module, do: "#{inspect(module)}:#{s.id}", else: Atom.to_string(s.id)

    attrs =
      [
        {"data-shortcut", id},
        {"data-shortcut-keys", s.text},
        {"aria-keyshortcuts", Keys.aria(s.keys)},
        {"data-shortcut-label", s.label}
      ]
      |> Enum.reject(fn {name, value} ->
        value == nil or Enum.any?(node.attrs, &(&1.name == name))
      end)
      |> Enum.map(fn {name, value} ->
        %Attr{name: name, value: {:string, value}, line: d.line, column: d.column}
      end)

    %{node: %{node | attrs: node.attrs ++ attrs}}
  end

  def lower(_target, _directive, _node, _ctx), do: :unsupported
end
