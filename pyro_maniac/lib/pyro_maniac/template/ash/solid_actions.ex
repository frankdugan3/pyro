defmodule PyroManiac.Template.Ash.SolidActions do
  @moduledoc """
  The Solid lowering of the action directives (`PyroManiac.Template.Ash.Actions`):
  the hooks of `pyro-maniac-solid` (`createAction`, `createCan`,
  `createForm`, `createEdits`) in the component's setup, and the handlers,
  props and conditions that they add to the nodes.

      <Button :pm-run={advance(b)} :pm-confirm="Move it on?">Next</Button>

  gives

      const runL12C9 = pyroCreateAction({ resource: "MyApp.Batch", action: "advance", rpc: "advanceBatch", kind: "update", ... });

      <Show when={runL12C9.allowed(b)}>
        <Button onClick={runL12C9.handler(b, { confirm: "Move it on?" })} busy={runL12C9.busy(b)}>Next</Button>
      </Show>
  """

  alias Pyro.IR.Names
  alias Pyro.Template.{Attr, Component, Directive, Element, Expr, For, If, SlotEntry}
  alias PyroManiac.Template.Ash.Actions.Call
  alias PyroManiac.Template.Ash.{Prediction, Solid, SolidLists}

  @doc "Lowers `:pm-each-input` and `:pm-steps` (with the list values of the template's first directive)."
  def lower(%Directive{name: name} = d, node, ctx) do
    ctx = Map.put_new_lazy(ctx, :lists, fn -> SolidLists.info(ctx) end)

    case name do
      :"each-input" -> lower_inputs(d, node, ctx)
      :input -> lower_inputs(d, node, ctx)
      :steps -> lower_steps(d, node, ctx)
    end
  end

  # `:pm-run` ------------------------------------------------------------------------

  @doc "Lowers `:pm-run`: the action's setup, the handler of the node's event, `busy`, and `allowed`."
  def lower_run(%Directive{value: %{rows: :add, form: form, client: client}}, node, ctx) do
    handler = {:helper, :any, :pyroField, [form, {:lit, :string, "add"}, {:lit, :string, client}]}
    %{node: add_handler(node, ctx, handler), imports: [pyro_field_import()]}
  end

  def lower_run(%Directive{value: %{rows: :remove, row: row}}, node, ctx) do
    handler = {:helper, :any, :pyroField, [row, {:lit, :string, "remove"}, {:lit, :string, ""}]}
    %{node: add_handler(node, ctx, handler), imports: [pyro_field_import()]}
  end

  def lower_run(%Directive{value: %Call{} = call} = d, node, ctx) do
    name = Solid.const(d)
    record = record_arg(call)
    {fragment, fragment_imports} = fragment(node)

    options =
      base_options(call) ++
        [
          "can: true",
          ~s(title: #{Jason.encode!(call.title)}),
          ~s(key: #{Jason.encode!("#{inspect(ctx[:module])}:#{name}")})
        ] ++
        form_options(call, node) ++
        record_options(call, call.fields == []) ++
        fragment ++ bulk_options(call) ++ attachment_options(call, fragment)

    lines = ["const #{name} = pyroCreateAction({"] ++ Enum.map(options, &"  #{&1},") ++ ["});"]

    run_options =
      {:map_lit, :map,
       Enum.reject(
         [
           confirm: confirm(node),
           input:
             if(call.input != [],
               do: {:map_lit, :map, Enum.map(call.input, fn {k, v} -> {String.to_atom(k), v} end)}
             )
         ],
         &match?({_, nil}, &1)
       )}

    handler = {:helper, :any, :"#{name}.handler", [record, run_options]}
    node = add_handler(node, ctx, handler)
    node = add_busy(node, {:helper, :boolean, :"#{name}.busy", [record]})
    allowed = %Expr{typed: {:helper, :boolean, :"#{name}.allowed", [record]}}

    %{
      node: %If{condition: allowed, then: node},
      setup: lines,
      imports: [~s(import { createAction } from "#{Solid.package()}";)] ++ fragment_imports
    }
  end

  defp base_options(%Call{} = call) do
    [
      ~s(resource: #{Jason.encode!(inspect(call.resource))}),
      ~s(action: #{Jason.encode!(Atom.to_string(call.fun))}),
      ~s(rpc: #{Jason.encode!(call.rpc)}),
      ~s(kind: #{Jason.encode!(Atom.to_string(call.kind))}),
      ~s(name: #{Jason.encode!(PyroManiac.Template.Ash.Schema.short(call.resource))})
    ]
  end

  @doc """
  The options of an update outside a form (and of an update's form): what
  it sets (`prediction`, `PyroManiac.Template.Ash.Prediction`), and with
  `read?` (no form, which has it already) the read of the record as it is
  now, for an edit conflict. `bound` maps more inputs to the fields that
  the template binds them to (`Prediction.of/3`).
  """
  def record_options(call, read?, bound \\ %{})

  def record_options(%Call{kind: :update} = call, read?, bound) do
    prediction =
      case Prediction.ts(Prediction.of(call.resource, call.action, bound)) do
        nil -> []
        ts -> ["prediction: " <> ts]
      end

    read =
      if read? && call.read, do: [~s(read: #{Jason.encode!(call.read)})], else: []

    prediction ++ read
  end

  def record_options(_call, _read?, _bound), do: []

  defp pyro_field_import, do: ~s(import { pyroField } from "#{Solid.package()}";)

  # Every input of the action, a managed argument's rows too: the runtime
  # sends the rows as an AshPhoenix form does (`Actions.manage/3`).
  defp form_options(%Call{} = call, node) do
    fields = call.fields
    clone = if call.clone, do: ["clone: true"], else: []
    fields = if fields == [], do: [], else: ["fields: " <> fields_ts(fields)] ++ clone

    read =
      if call.read && call.fields != [], do: [~s(read: #{Jason.encode!(call.read)})], else: []

    version = if call.version, do: [~s(version: #{Jason.encode!(call.version)})], else: []

    fields ++
      read ++ version ++ mode_option(node, :draft, :draft) ++ mode_option(node, :"open-in", :open)
  end

  # `draft: "recover"`, `open: "modal"`: the mode of a directive beside the form.
  defp mode_option(node, name, key) do
    case find(node, name) do
      %Directive{value: %Expr{quoted: mode}} when is_atom(mode) ->
        [~s(#{key}: #{Jason.encode!(Atom.to_string(mode))})]

      %Directive{value: mode} when is_atom(mode) and mode not in [nil, true] ->
        [~s(#{key}: #{Jason.encode!(Atom.to_string(mode))})]

      _ ->
        []
    end
  end

  defp bulk_options(%Call{kind: :bulk} = call) do
    table = PyroManiac.Template.Ash.SolidLists.const(call.table)

    [
      "selection: () => #{table}.selectionInput()",
      ~s(readAction: #{Jason.encode!(Atom.to_string(call.read_action))})
    ]
  end

  defp bulk_options(_call), do: []

  # The files of a generated form (no fragment) of a create or an update of
  # a resource with AshStorage attachments: each a FileInput, and an
  # update's current files when its read loads them.
  defp attachment_options(%Call{kind: kind, fields: [_ | _]} = call, [])
       when kind in [:create, :update] do
    case storage_attachments(call.resource) do
      [] ->
        []

      attachments ->
        ["attachments: [" <> Enum.map_join(attachments, ", ", &attachment_ts(call, &1)) <> "]"]
    end
  end

  defp attachment_options(_call, _fragment), do: []

  defp attachment_ts(%Call{resource: resource} = call, %{name: name} = attachment) do
    files =
      if call.kind == :update and call.read != nil and loaded?(resource, name) do
        destination = Ash.Resource.Info.relationship(resource, name).destination
        blob = Ash.Resource.Info.relationship(destination, :blob).destination
        client = &PyroManiac.Template.Ash.Schema.client/2

        [
          "files: " <>
            Jason.encode!(
              Jason.OrderedObject.new(
                field: client.(resource, name),
                url: client.(destination, :url),
                blob: client.(destination, :blob),
                id: client.(blob, :id),
                filename: client.(blob, :filename),
                size: client.(blob, :byte_size),
                type: client.(blob, :content_type)
              )
            )
        ]
      else
        []
      end

    "{ " <>
      Enum.join(
        [
          ~s(name: #{Jason.encode!(Atom.to_string(name))}),
          "label: pyroManiacT(#{Jason.encode!(PyroManiac.Info.field_label(name))})",
          "multiple: #{attachment.type == :many}"
        ] ++ files,
        ", "
      ) <> " }"
  end

  defp storage_attachments(resource) do
    info = Module.concat([AshStorage, Info])

    if Code.ensure_loaded?(info) and AshStorage in Spark.extensions(resource),
      do: info.attachments(resource),
      else: []
  end

  defp loaded?(resource, name) do
    case PyroManiac.Template.Ash.Schema.exposed(resource, :read) do
      nil -> false
      exposed -> PyroManiac.Template.Ash.Schema.in_list?(exposed.loads, [name])
    end
  end

  # `:pm-run-form={MyAppWeb.BatchFields}`: the form renders the component.
  defp fragment(node) do
    with %Directive{value: %Expr{quoted: module}} <- find(node, :"run-form"),
         %{as: as} <- PyroManiac.Template.Ash.Actions.fragment(module),
         %Pyro.IR.Component{name: name} <- Pyro.Component.Info.ir(module) do
      component = Names.pascal(name)

      {["render: (form) => <#{component} #{Names.camel(as)}={form} />"],
       [~s(import { #{component} } from "./#{Names.kebab(name)}";)]}
    else
      _ -> {[], []}
    end
  end

  # A quoted question is a text, translated in the page's locale.
  defp confirm(node) do
    case find(node, :confirm) do
      %Directive{value: %Expr{typed: typed}} = d when typed != nil ->
        case Pyro.Template.Extension.directive_text(d) do
          nil -> typed
          text -> translated(text, typed)
        end

      _ ->
        nil
    end
  end

  defp translated(text, typed) do
    text = Pyro.Template.Extension.normalize_text(text)

    if PyroManiac.Gettext.template_text?(text),
      do: {:helper, :string, :pyroManiacT, [{:lit, :string, text}]},
      else: typed
  end

  defp record_arg(%Call{record: nil}), do: {:lit, nil, nil}
  defp record_arg(%Call{record: record}), do: record

  defp find(%{ext: ext}, name), do: Enum.find(ext, &(&1.name == name))
  defp find(_node, _name), do: nil

  # The handler of the node's event: a component's (`onClick`), an element's `onClick`.
  defp add_handler(%Component{} = c, _ctx, typed) do
    ir = Pyro.Component.Info.ir(c.module)

    event =
      cond do
        match?(%{event: e} when e != nil, ir.navigation) -> ir.navigation.event
        e = Enum.find(ir.events, &(&1.name in [:click, :select, :run])) -> e.name
      end

    put_attr(c, "on_#{event}", typed)
  end

  defp add_handler(%Element{} = e, _ctx, typed), do: put_attr(e, "onClick", typed)

  defp add_busy(%Component{} = c, typed) do
    ir = Pyro.Component.Info.ir(c.module)
    if Enum.any?(ir.props, &(&1.name == :busy)), do: put_attr(c, "busy", typed), else: c
  end

  defp add_busy(node, _typed), do: node

  defp put_attr(node, name, typed) do
    if Enum.any?(node.attrs, &(&1.name == name)) do
      node
    else
      attr = %Attr{
        name: name,
        value: %Expr{typed: typed, source: "", line: node.line, column: node.column},
        line: node.line,
        column: node.column
      }

      %{node | attrs: node.attrs ++ [attr]}
    end
  end

  # `:pm-if-can` ----------------------------------------------------------------------------

  @doc "Lowers `:pm-if-can`: the node renders when the actor may run the action."
  def lower_can(%Directive{value: %Call{} = call} = d, node, _ctx) do
    name = Solid.const(d)

    lines = [
      "const #{name} = pyroCreateCan({ resource: #{Jason.encode!(inspect(call.resource))}, action: #{Jason.encode!(Atom.to_string(call.fun))}, kind: #{Jason.encode!(Atom.to_string(call.kind))} });"
    ]

    allowed = %Expr{typed: {:helper, :boolean, :"#{name}.allowed", [record_arg(call)]}}

    %{
      node: %If{condition: allowed, then: node},
      setup: lines,
      imports: [~s(import { createCan } from "#{Solid.package()}";)]
    }
  end

  # `:pm-form` ---------------------------------------------------------------------------

  @doc """
  Lowers `:pm-form`: the form's setup and its values (`const form =
  pyroLazyForm(...)`); a `<form>` gets its submit, and its `ref` makes its
  submit buttons the Save command (Mod+S) while the focus is in it; the
  notice (a restored draft, a conflict) comes first.
  """
  def lower_form(%Directive{value: %{call: %Call{} = call, name: values}} = d, node, ctx) do
    name = Solid.const(d)

    kind = if call.kind in [:create, :update], do: call.kind, else: :action

    editable = card_editable(node)

    options =
      base_options(%{call | kind: kind}) ++
        [~s(key: #{Jason.encode!("#{inspect(ctx[:module])}:#{name}")})] ++
        form_options(call, node) ++
        record_options(call, false) ++ card_options(editable, node, ctx)

    setup = ["const #{name} = pyroCreateForm({"] ++ Enum.map(options, &"  #{&1},") ++ ["});"]

    {lines, form, node} =
      if per_item?(call, ctx),
        do: item_form(call, name, values, setup, node),
        else: lazy_form(call, name, values, setup, node, ctx)

    notice = %Expr{typed: field_call(form, "notice", "")}

    node =
      case node do
        %Element{} = e ->
          e
          |> put_attr("onSubmit", field_call(form, "onSubmit", ""))
          |> put_attr("ref", field_call(form, "shortcut", ""))

        %Component{} = c when editable != nil ->
          card(c, editable, form)

        other ->
          other
      end

    node = %{node | children: [notice | node.children]}
    node = if steps?(node), do: save_on_last(node, form), else: node

    %{
      node: node,
      setup: lines,
      imports: [~s(import { createForm, lazyForm, pyroField } from "#{Solid.package()}";)]
    }
  end

  # `:pm-form` on a component that edits a record in place (`editable`, a
  # Card): its modes, its events, its errors and its notice from the form,
  # and with its `presence`, the others who edit the record.
  defp card_editable(%Component{module: module}) do
    if Pyro.Component.component?(module), do: Pyro.Component.Info.editable(module)
  end

  defp card_editable(_node), do: nil

  defp card_options(nil, _node, _ctx), do: []

  # `idle`: the milliseconds of `:pm-edit-idle` beside it.
  defp card_options(%Pyro.IR.Editable{} = e, node, ctx) do
    presence = if e.presence, do: ", presence: true", else: ""

    idle =
      case find(node, :"edit-idle") do
        %Directive{value: ms} when is_integer(ms) -> ", idle: #{ms}"
        _ -> ""
      end

    [
      "editable: { channel: #{Jason.encode!(PyroManiac.Template.Ash.SolidLive.channel(ctx))}#{presence}#{idle} }"
    ]
  end

  defp card(node, %Pyro.IR.Editable{} = e, form) do
    props =
      [
        {e.name, "editing"},
        {e.busy, "busy"},
        {e.errors, "formErrors"},
        {e.notice, "cardNotice"}
      ] ++
        if(e.presence,
          do: [{e.presence.prop, "presence"}, {e.presence.editors, "editors"}],
          else: []
        )

    events =
      [{e.edit, "edit"}, {e.save, "save"}, {e.cancel, "cancel"}, {e.reload, "reload"}] ++
        if(e.presence,
          do: [{e.presence.start, "startEdit"}, {e.presence.stop, "stopEdit"}],
          else: []
        )

    node =
      Enum.reduce(props, node, fn
        {nil, _method}, node -> node
        {prop, method}, node -> put_attr(node, Atom.to_string(prop), field_call(form, method, ""))
      end)

    node =
      Enum.reduce(events, node, fn
        {nil, _method}, node -> node
        {event, method}, node -> put_attr(node, "on_#{event}", field_call(form, method, ""))
      end)

    # Mod+S saves the Card's form while the focus is in it.
    put_attr(node, "ref", field_call(form, "shortcut", ""))
  end

  # A form in steps: a Steps in it (`:pm-steps`), or in a form fragment that it
  # renders.
  defp steps?(node) do
    Pyro.Template.reduce([node], false, fn
      %Component{module: module, ext: ext}, acc ->
        acc or steps_ext?(ext) or fragment_steps?(module)

      %{ext: ext}, acc when is_list(ext) ->
        acc or steps_ext?(ext)

      _, acc ->
        acc
    end)
  end

  defp steps_ext?(ext), do: Enum.any?(ext, &(&1.name == :steps))

  defp fragment_steps?(module) do
    case Pyro.Component.component?(module) && Pyro.Component.Info.ir(module) do
      %{template: template, app: app} when app != nil ->
        Enum.any?(Pyro.Template.Extension.occurrences(template), fn {d, _} -> d.name == :steps end)

      _ ->
        false
    end
  end

  # The template's own submit buttons of a form in steps show on the last
  # step only, as the action's Save does: before it, the submit is Next.
  defp save_on_last(node, form) do
    condition = %Expr{typed: field_call(form, "submittable", ""), source: ""}
    descend(node, condition)
  end

  defp wrap_submit(node, condition) do
    if submit?(node),
      do: %If{condition: condition, then: node},
      else: descend(node, condition)
  end

  defp descend(%Component{ext: ext} = c, condition) do
    if steps_ext?(ext),
      do: c,
      else: %{
        c
        | children: Enum.map(c.children, &wrap_submit(&1, condition)),
          slots:
            Enum.map(c.slots, fn s ->
              %{s | children: Enum.map(s.children, &wrap_submit(&1, condition))}
            end)
      }
  end

  defp descend(%Element{} = e, condition),
    do: %{e | children: Enum.map(e.children, &wrap_submit(&1, condition))}

  defp descend(%If{} = i, condition),
    do: %{
      i
      | then: wrap_submit(i.then, condition),
        else: i.else && wrap_submit(i.else, condition)
    }

  defp descend(%For{} = f, condition), do: %{f | body: wrap_submit(f.body, condition)}
  defp descend(other, _condition), do: other

  # `<Button type={:submit}>`, `<button type="submit">`, `<input type="submit">`.
  defp submit?(%Component{attrs: attrs}),
    do: Enum.any?(attrs, &match?(%Attr{name: "type", value: %Expr{quoted: :submit}}, &1))

  defp submit?(%Element{tag: tag, attrs: attrs}) when tag in ["button", "input"],
    do: Enum.any?(attrs, &match?(%Attr{name: "type", value: {:string, "submit"}}, &1))

  defp submit?(_node), do: false

  # A form of a loop's item (`:for={line <- lines} :pm-form={update(line)}`):
  # each item's form is `formL5C3.at(line)`, in place of the values.
  defp item_form(call, name, values, setup, node) do
    input =
      case call.input do
        [] -> []
        pairs -> [{:map_lit, :map, Enum.map(pairs, fn {k, v} -> {String.to_atom(k), v} end)}]
      end

    at = {:helper, :any, :"#{name}.at", [call.record | input]}
    {setup, at, substitute(node, values, at)}
  end

  defp lazy_form(call, name, values, setup, node, ctx) do
    record = if call.record, do: "() => #{ctx.ts.(call.record)}", else: "undefined"

    input =
      case call.input do
        [] ->
          ""

        pairs ->
          ", () => ({ " <>
            Enum.map_join(pairs, ", ", fn {k, v} -> "#{k}: #{ctx.ts.(v)}" end) <> " })"
      end

    {setup ++ ["const #{Names.camel(values)} = pyroLazyForm(#{name}, #{record}#{input});"],
     {:param, :any, values}, node}
  end

  defp field_call(form, method, field),
    do: {:helper, :any, :pyroField, [form, {:lit, :string, method}, {:lit, :string, field}]}

  # A form whose record (or fixed input) is a loop's variable or a slot's
  # `:let`, which the setup cannot read: only props, the template's
  # bindings and the records of gets and reads are there.
  defp per_item?(%Call{} = call, ctx) do
    own =
      for {%Directive{name: kind, value: %PyroManiac.Template.Ash.Query{name: n}} = o, _} <-
            Pyro.Template.Extension.occurrences(all_nodes(ctx)),
          kind in [:read, :get],
          name <- [n, PyroManiac.Template.Ash.hidden(o)],
          do: name

    Enum.any?(params([call.record, call.input]), &(&1 not in own))
  end

  defp all_nodes(ctx) do
    ctx.component.template ++
      Enum.flat_map(Map.values(ctx.component.fragments || %{}), & &1.nodes)
  end

  defp params({:param, _, name}), do: [name]
  defp params(%Expr{typed: typed}), do: params(typed)
  defp params(%_{} = s), do: s |> Map.from_struct() |> Map.values() |> params()
  defp params(%{} = m), do: params(Map.values(m))
  defp params(l) when is_list(l), do: Enum.flat_map(l, &params/1)
  defp params(t) when is_tuple(t), do: params(Tuple.to_list(t))
  defp params(_), do: []

  # Every read of the values `name` in the subtree is `with` instead.
  defp substitute({:param, _, name}, name, with), do: with

  defp substitute(%{__struct__: _} = s, name, with),
    do:
      Map.new(Map.from_struct(s), fn {k, v} -> {k, substitute(v, name, with)} end)
      |> then(&struct(s.__struct__, &1))

  defp substitute(%{} = m, name, with),
    do: Map.new(m, fn {k, v} -> {k, substitute(v, name, with)} end)

  defp substitute(l, name, with) when is_list(l), do: Enum.map(l, &substitute(&1, name, with))

  defp substitute(t, name, with) when is_tuple(t),
    do: t |> Tuple.to_list() |> Enum.map(&substitute(&1, name, with)) |> List.to_tuple()

  defp substitute(other, _name, _with), do: other

  # `:pm-each-input` -------------------------------------------------------------------------

  # `:pm-input` is the same: its field has one row.
  @doc "Lowers `:pm-each-input` and `:pm-input`: the node, for each row of the form's field (`pyroField(form, \"rows\", ...)`)."
  def lower_inputs(%Directive{value: %{name: name, client: client, form: form}}, node, _ctx) do
    list =
      {:helper, {:list, :any}, :pyroField,
       [form, {:lit, :string, "rows"}, {:lit, :string, client}]}

    %{
      node: %For{var: name, list: list, body: node, line: node.line, column: node.column},
      imports: [pyro_field_import()]
    }
  end

  # Steps --------------------------------------------------------------------------

  @doc """
  Lowers `:pm-steps`: the steps' state of the form (`pyroSteps(form, {...})`),
  `select` on the Steps, and the status of each Step.
  """
  def lower_steps(%Directive{value: %{steps: steps, form: form}} = d, %Component{} = node, ctx) do
    name = Solid.const(d)
    lines = ["const #{name} = pyroSteps(#{ctx.ts.(form)}, { steps: #{Jason.encode!(steps)} });"]
    member = Enum.find(Pyro.Component.Info.ir(node.module).slots, &(&1.member != nil)).member

    children =
      Enum.map(node.children, fn
        %Component{module: ^member} = c ->
          value =
            Enum.find_value(c.attrs, fn
              %Attr{name: "value", value: {:string, v}} -> v
              _attr -> nil
            end)

          put_attr(c, "status", {:helper, :any, :"#{name}.status", [{:lit, :string, value}]})

        other ->
          other
      end)

    node =
      put_attr(%{node | children: children}, "on_select", {:helper, :any, :"#{name}.select", []})

    %{node: node, setup: lines, imports: [~s(import { pyroSteps } from "#{Solid.package()}";)]}
  end

  # `:pm-field` on an input ------------------------------------------------------------

  @doc "Lowers `:pm-field` on an input: its `form_field` props and its change handler."
  def lower_input(%Directive{value: %{spec: spec, form: form} = v} = d, %Component{} = node, ctx) do
    client = spec["client"]
    ff = v.ir
    ir = Pyro.Component.Info.ir(node.module)

    combobox? = combobox?(ir)
    {options_setup, options_imports, relation} = options_relation(d, Map.get(v, :options), ctx)

    node =
      Enum.reduce(input_props(ff, spec, ir, combobox?), node, fn
        {nil, _method}, node ->
          node

        {prop, method}, node ->
          put_attr(node, Atom.to_string(prop), relation_call(form, method, client, relation))
      end)

    node =
      if v.event,
        do: put_attr(node, "on_#{v.event}", field_call(form, "set", client)),
        else: node

    node = put_unit(node, spec, ir, form, client)
    node = put_list(node, spec, ir)

    # An input with a view mode (`field view:`) shows the value while the
    # form's Card shows the record; never on another form.
    node =
      if Enum.any?(ir.props, &(&1.name == :view)) and
           not Enum.any?(node.attrs, &(&1.name == "view")),
         do: put_attr(node, "view", field_call(form, "view", "")),
         else: node

    %{
      node: node,
      setup: options_setup,
      imports: [~s(import { pyroField } from "#{Solid.package()}";)] ++ options_imports
    }
  end

  # A list field on a Combobox: several values (`multiple`); a list of
  # texts also takes the typed text (`free_text`), a tag input.
  defp put_list(node, %{"kind" => "list"} = spec, ir) do
    for {prop, on?} <- [multiple: true, free_text: not Map.has_key?(spec, "options")],
        on?,
        Enum.any?(ir.props, &(&1.name == prop)),
        not Enum.any?(node.attrs, &(&1.name == Atom.to_string(prop))),
        reduce: node do
      node -> put_attr(node, Atom.to_string(prop), {:lit, :boolean, true})
    end
  end

  defp put_list(node, _spec, _ir), do: node

  defp input_props(ff, spec, ir, combobox?) do
    options? =
      Enum.any?(ir.props, &(&1.name == :options)) and
        (spec["kind"] in ["enum", "id"] or
           (spec["kind"] == "list" and Map.has_key?(spec, "options")))

    [
      {ff.name, "name"},
      {if(spec["kind"] != "boolean", do: ff.value), "text"},
      {ff.checked, "checked"},
      {ff.errors, "errors"},
      {if(options?, do: :options), if(combobox?, do: "searchOptions", else: "options")}
    ] ++
      if combobox?,
        do: [{:selected, "selected"}, {:loading, "loading"}, {:on_search, "search"}],
        else: []
  end

  defp relation_call(form, method, client, nil), do: field_call(form, method, client)

  defp relation_call(form, method, client, relation),
    do:
      {:helper, :any, :pyroField,
       [form, {:lit, :string, method}, {:lit, :string, client}, relation]}

  # The options of a key from a `:pm-read` on its input: an object of the
  # setup (`const optionsL12C5 = { rpc: "listStaff", filter: ... };`), which
  # the input's calls pass.
  defp options_relation(_d, nil, _ctx), do: {[], [], nil}

  defp options_relation(d, query, ctx) do
    name = "options" <> String.replace_prefix(Solid.const(d), "field", "")
    {lines, helpers} = Solid.relation_options(query, ctx)
    setup = ["const #{name} = {"] ++ Enum.map(lines, &"  #{&1},") ++ ["};"]

    imports =
      if helpers == [],
        do: [],
        else: [~s(import { #{Enum.join(helpers, ", ")} } from "#{Solid.package()}";)]

    {setup, imports, {:param, :any, String.to_atom(name)}}
  end

  # A unit or a percentage (ash_localize) shows inside the input's box, as
  # its `suffix`, unless the template gives one.
  defp put_unit(node, spec, ir, form, client) do
    if (spec["unit"] || spec["percent"]) && Enum.any?(ir.props, &(&1.name == :suffix)) &&
         not Enum.any?(node.attrs, &(&1.name == "suffix")),
       do: put_attr(node, "suffix", field_call(form, "unit", client)),
       else: node
  end

  # A searchable choice (Combobox): its caller runs the search and keeps the
  # chosen options.
  defp combobox?(ir) do
    Enum.any?(ir.props, &(&1.name == :selected)) and Enum.any?(ir.events, &(&1.name == :search))
  end

  # `:pm-inline-edit` on the columns of a read ---------------------------------------------------

  @doc """
  The inline edits of a DataTable with `:pm-read` whose columns have `:pm-inline-edit`:
  `{node, setup, imports}`. The rows carry the cell being edited, the
  table's `edit_cell` starts an edit, and its `editor` slot renders the
  input.
  """
  def edits(%Directive{} = d, %Component{} = node, rows_prop) do
    columns =
      for %SlotEntry{ext: ext} <- node.slots,
          %Directive{name: :"inline-edit", value: %{spec: _} = v} <- ext,
          do: v

    if columns == [] do
      {node, [], []}
    else
      name = Names.camel(:"edits_l#{d.line}_c#{d.column}")

      specs =
        Enum.map_join(columns, ", ", fn v ->
          "#{Jason.encode!(v.column)}: { resource: #{Jason.encode!(inspect(v.resource))}, action: #{Jason.encode!(Atom.to_string(v.action))}, rpc: #{Jason.encode!(v.rpc)}, client: #{Jason.encode!(v.spec["client"])}, spec: #{Jason.encode!(Map.delete(v.spec, "client"))}#{conflict_ts(v)} }"
        end)

      # A table that ends an edit itself (`commit_cell`, `cancel_cell`): the
      # editor leaves Enter, Escape and the focus to it.
      ends? = event?(node, :commit_cell) and event?(node, :cancel_cell)
      managed = if ends?, do: ", managed: true", else: ""

      lines = ["const #{name} = pyroCreateEdits({ columns: { #{specs} }#{managed} });"]

      attrs =
        Enum.map(node.attrs, fn
          %Attr{name: ^rows_prop, value: %Expr{typed: typed} = e} = a when typed != nil ->
            %{a | value: %{e | typed: {:helper, :any, :"#{name}.rows", [typed]}}}

          a ->
            a
        end)

      slots = Enum.map(node.slots, &editable/1)

      editor = %SlotEntry{
        name: :editor,
        let: :pyro_cell,
        line: node.line,
        column: node.column,
        children: [%Expr{typed: {:helper, :any, :"#{name}.editor", [{:param, :any, :pyro_cell}]}}]
      }

      node = %{node | attrs: attrs, slots: slots ++ [editor]}
      node = put_attr(node, "on_edit_cell", {:helper, :any, :"#{name}.start", []})

      node =
        if ends?,
          do:
            node
            |> put_attr("on_commit_cell", {:helper, :any, :"#{name}.commit", []})
            |> put_attr("on_cancel_cell", {:helper, :any, :"#{name}.cancel", []}),
          else: node

      # A DataTable edits its cells in grid mode.
      node = if grid?(node), do: put_attr(node, "grid", {:lit, :boolean, true}), else: node

      {node, lines, [~s(import { createEdits } from "#{Solid.package()}";)]}
    end
  end

  # The version that an inline edit sends (`conflicts`), and the read of
  # the record as it is now, for a conflict.
  defp conflict_ts(v) do
    action = Ash.Resource.Info.action(v.resource, v.action)

    case PyroManiac.Template.Ash.Actions.version(v.resource, action) do
      nil ->
        ""

      version ->
        read = PyroManiac.Template.Ash.Actions.read_rpc(v.resource)

        ", version: #{Jason.encode!(version)}" <>
          if(read, do: ", read: #{Jason.encode!(read)}", else: "")
    end
  end

  defp event?(%Component{module: module}, event) do
    Enum.any?(Pyro.Component.Info.ir(module).events, &(&1.name == event))
  end

  defp grid?(%Component{module: module}) do
    Enum.any?(Pyro.Component.Info.ir(module).props, &(&1.name == :grid))
  end

  defp editable(%SlotEntry{} = s) do
    if find(s, :"inline-edit"), do: put_attr(s, "editable", {:lit, :boolean, true}), else: s
  end

  # Fields -----------------------------------------------------------------------

  defp fields_ts(fields) do
    "{ " <>
      Enum.map_join(fields, ", ", fn spec ->
        "#{Jason.encode!(spec["client"])}: #{Jason.encode!(Map.delete(spec, "client"))}"
      end) <> " }"
  end
end
