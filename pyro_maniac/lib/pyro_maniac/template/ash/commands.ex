defmodule PyroManiac.Template.Ash.Commands do
  @moduledoc """
  The built-in commands of PyroManiac, and the check that an app
  `:shortcut` leaves their keys to them.

  The runtime defines the commands: `COMMANDS` of
  `pyro_maniac_solid/assets/src/shortcuts.ts`. Their ids and default keys
  here are the same, and change with them. A page has a command when its
  template uses the feature that renders it:

    * `PyroManiac:record_previous` (K) and `PyroManiac:record_next` (J):
      the record navigation of a layer, which a `:pm-to` with
      `:pm-open-in="modal"` or `"drawer"` in the rows of a `:pm-read` opens
      (`BatchPage(id: {b.id})`), and which a page with a `:pm-get` has when a
      list opens it so;
    * `PyroManiac:save` (Mod+S): the Save of the form that a `:pm-run` opens
      (an action with inputs);
    * `PyroManiac:view_next` (V) and `PyroManiac:view_previous` (Shift+V):
      a component with `:pm-bind` and two or more values (the tabs of a view
      switcher).

  An app `:shortcut` of the template whose keys overlap a command's
  (`Pyro.Keys.overlap?/2`: `Mod` is Ctrl or Meta) is an error, which names
  the command.

      iex> PyroManiac.Template.Ash.Commands.command(:save)
      %{id: "PyroManiac:save", keys: "Mod+S", label: "Save"}
  """

  alias Pyro.Keys
  alias Pyro.Keys.Shortcut
  alias Pyro.Template.{Attr, Component, Directive, Expr, Extension, For, If, Slot, SlotEntry}
  alias PyroManiac.Template.Ash.Actions.Call
  alias PyroManiac.Template.Ash.{Query, To}

  # `COMMANDS` of `pyro_maniac_solid/assets/src/shortcuts.ts`: the keys and
  # the English label of each.
  @commands [
    record_previous: {"K", "Previous record"},
    record_next: {"J", "Next record"},
    save: {"Mod+S", "Save"},
    view_next: {"V", "Next view"},
    view_previous: {"Shift+V", "Previous view"}
  ]

  @doc "The names of the built-in commands."
  def names, do: Keyword.keys(@commands)

  @doc "A built-in command by its name: its `id`, its default `keys` and its `label`."
  def command(name) do
    {keys, label} = Keyword.fetch!(@commands, name)
    %{id: "PyroManiac:#{name}", keys: keys, label: label}
  end

  @doc """
  The result of the check of a directive, with an error at each app
  `:shortcut` of the template (`env.nodes`) whose keys a built-in command
  that the directive puts on the page takes. A result with errors stays
  as it was.
  """
  def check({:ok, node} = result, %Directive{} = d, env),
    do: with_errors(result, node, %{}, d, env)

  def check({:ok, node, bindings} = result, %Directive{} = d, env),
    do: with_errors(result, node, bindings, d, env)

  def check(result, _d, _env), do: result

  defp with_errors(result, node, bindings, d, env) do
    {names, why} = added(d, node, env)

    case errors(names, why, env) do
      [] -> result
      errors when bindings == %{} -> {:error, errors, node}
      errors -> {:error, errors, node, bindings}
    end
  end

  # The built-in commands that a checked directive puts on the page, and
  # what puts them there.
  defp added(%Directive{name: :run} = d, node, _env) do
    case Enum.find(node.ext, &same?(&1, d)) do
      %Directive{value: %Call{fields: [_ | _]}} ->
        {[:save], "the Save of the form that `:pm-run` opens"}

      _ ->
        {[], nil}
    end
  end

  defp added(%Directive{name: :bind}, node, _env) do
    if PyroManiac.Template.Ash.Lists.bind_kind(node) == :value and
         length(choice_values(node)) > 1,
       do: {[:view_next, :view_previous], "the `:pm-bind` view switcher"},
       else: {[], nil}
  end

  defp added(%Directive{name: :get, value: %Query{source: %{type: :action}}}, _node, _env),
    do:
      {[:record_previous, :record_next],
       "the record navigation of the layer that a list opens this record in"}

  defp added(%Directive{name: :to, value: %To{} = to} = d, node, env) do
    if layer_from_rows?(to, d, node, env),
      do:
        {[:record_previous, :record_next],
         "the record navigation of the layer that this `:pm-to` opens"},
      else: {[], nil}
  end

  defp added(_d, _node, _env), do: {[], nil}

  defp errors([], _why, _env), do: []

  defp errors(names, why, env) do
    for %Shortcut{} = s <- shortcuts(env),
        name <- names,
        command = command(name),
        {:ok, [[builtin]]} = Keys.parse(command.keys),
        first =
          Enum.find_value(s.keys, fn [first | _] -> Keys.overlap?(first, builtin) && first end),
        first != nil do
      %{
        line: s.line,
        column: s.column,
        message:
          "`:shortcut=\"#{s.id}: #{s.text}\"` takes #{Keys.combo_text(first)}, which the built-in command `#{command.id}` (#{command.label}, #{command.keys}) has on this page: #{why}. Give the shortcut other keys."
      }
    end
  end

  defp shortcuts(env) do
    for {%Directive{extension: Pyro.Keys.Extension, name: :shortcut, value: %Shortcut{} = s}, _} <-
          Extension.occurrences(Map.get(env, :nodes, [])),
        do: s
  end

  defp same?(%Directive{} = a, %Directive{} = b),
    do: a.name == b.name and a.line == b.line and a.column == b.column

  # The values of the children (the tabs) that have a `value`: the lowering
  # of `:pm-bind` puts Next view and Previous view on them.
  defp choice_values(%Component{children: children}) do
    for %Component{attrs: attrs} <- children,
        %Attr{name: "value", value: {:string, text}} <- attrs,
        do: text
  end

  defp choice_values(_node), do: []

  # A link that opens a layer (`:pm-open-in="modal"` or `"drawer"`) from an item
  # slot (`:let={b}`) of a component that a `:pm-read` fills, with the row's id
  # as a route param (`BatchPage(id: {b.id})`): the layer has Previous and
  # Next through the read's rows.
  defp layer_from_rows?(to, d, node, env) do
    with %Directive{value: open} when open in [:modal, :drawer] <-
           Enum.find(node.ext, &(&1.name == :"open-in")),
         path when path != nil <- path_to(Map.get(env, :nodes, []), d) do
      path
      |> Enum.reverse()
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.any?(&row_link?(&1, to, env))
    else
      _ -> false
    end
  end

  defp row_link?([%SlotEntry{let: let}, %Component{module: module, ext: ext}], to, env) do
    var = let_name(let)
    ir = is_function(env[:component], 1) && env.component.(module)

    var != nil and Enum.any?(ext, &(&1.name == :read)) and
      match?(%{collections: [_ | _]}, ir) and id_param?(to, var)
  end

  defp row_link?(_pair, _to, _env), do: false

  defp let_name(%Expr{quoted: {name, _, ctx}}) when is_atom(name) and is_atom(ctx), do: name
  defp let_name(name) when is_atom(name), do: name
  defp let_name(_let), do: nil

  defp id_param?(%To{params: params}, var) do
    Enum.any?(params, fn
      {_, {:hole, %Expr{typed: {:field, _, {:var, _, ^var}, :id}}, _}} ->
        true

      {_, {:hole, %Expr{quoted: {{:., _, [{^var, _, c}, :id]}, _, []}}, _}} when is_atom(c) ->
        true

      _ ->
        false
    end)
  end

  # The nodes from the template's root to the node with `d` (that node last).
  defp path_to(nodes, d) when is_list(nodes), do: Enum.find_value(nodes, &path_to(&1, d))

  defp path_to(%If{then: then, else: else_} = n, d),
    do: on(n, path_to(then, d) || path_to(else_, d))

  defp path_to(%For{body: body} = n, d), do: on(n, path_to(body, d))
  defp path_to(%Slot{children: children} = n, d), do: on(n, path_to(children, d))

  defp path_to(%{ext: ext} = n, d) do
    if Enum.any?(ext, &same?(&1, d)), do: [n], else: on(n, path_to(inner(n), d))
  end

  defp path_to(_node, _d), do: nil

  defp on(_n, nil), do: nil
  defp on(n, path), do: [n | path]

  defp inner(%Component{children: children, slots: slots}), do: children ++ slots
  defp inner(%{children: children}), do: children
  defp inner(_node), do: []
end
