defmodule Pyro.Component.Transformers.BuildIR do
  @moduledoc """
  The transformer that builds `%Pyro.IR.Component{}` and persists it as
  `:pyro_ir`. Every check raises a `Pyro.Dsl.Error`, so a bad component
  fails compilation.

  It types the template (`Pyro.Template.Types`), adds the props of the
  concepts (`variant` and `intent` when the template reads them and the
  component does not declare them), finds the root, collects the parts and
  what each fragment reads, builds the stories, their cells and the
  expectations, and lowers the style (`Pyro.Component.Style`).
  """

  use Spark.Dsl.Transformer

  alias Pyro.Component.Dsl, as: D
  alias Pyro.Component.{Info, Style}
  alias Pyro.Dsl.Error
  alias Pyro.IR
  alias Pyro.IR.Names
  alias Pyro.Template
  alias Pyro.Template.{Attr, Component, Element, Expr, FragmentCall, If, Slot, Text, Types}
  alias Spark.Dsl.Transformer

  @reserved ~w(class style children ref id rest)a
  @scalar [:string, :boolean, :integer, :float, :decimal, :icon, :id]

  @impl true
  def transform(dsl) do
    module = Transformer.get_persisted(dsl, :module)
    file = Transformer.get_persisted(dsl, :file)
    design = design!(Transformer.get_persisted(dsl, :pyro_design), dsl, module)
    opt = &Transformer.get_option(dsl, [:component], &1)
    name = opt.(:name)

    ctx = %{
      module: module,
      design: design,
      dsl: dsl,
      file: file,
      name: name,
      concept_defaults: opt.(:concept_defaults) || [],
      # An app component (`Pyro.App`) needs no documentation.
      app: Transformer.get_persisted(dsl, :pyro_app),
      extensions: Transformer.get_persisted(dsl, :pyro_template_extensions) || []
    }

    # A collection is a prop, and its item slot a slot, of the component.
    entities =
      Enum.flat_map(Transformer.get_entities(dsl, [:component]), fn
        %D.Collection{} = c ->
          c = collection_shape!(c, ctx)
          [c | collection_entities(c)]

        e ->
          [e]
      end)

    docs!(opt.(:description), :description, ctx)
    docs!(opt.(:guide), :guide, ctx)

    template =
      opt.(:template) ||
        Error.raise!(
          code: :missing_template,
          module: module,
          path: [:component],
          location: Error.section_location(dsl, [:component]),
          why: "component #{inspect(name)} has no `template`.",
          fix: ~s(add `template ~PYRO"""...""" ` to the `component` section.)
        )

    fragment_entities = for %D.Fragment{} = f <- entities, do: f
    props = props!(entities, ctx) ++ from_parent_props!(entities, ctx)
    {route, route_params, route_props} = route!(opt.(:route), props, ctx)

    props =
      props ++ route_props ++ view_props!(for(%D.Field{} = f <- entities, do: f), props, ctx)

    members = for %D.Member{} = m <- Transformer.get_entities(dsl, [:component, :family]), do: m
    slots = slots!(entities, props, ctx) ++ member_slots!(members, ctx)
    open_map = open_map!(entities, ctx)

    {template, fragment_entities} =
      field!(
        for(%D.Field{} = f <- entities, do: f),
        template,
        fragment_entities,
        props,
        slots,
        ctx
      )

    {template, fragment_entities} =
      describe!(for(%D.Describe{} = d <- entities, do: d), template, fragment_entities, ctx)

    roots = roots!(template, ctx)

    {props, concepts} =
      concepts!(template, fragment_entities, roots, props, design, ctx)

    events = events!(entities, roots, opt.(:composite?), ctx)
    functions = functions!(Transformer.get_persisted(dsl, :pyro_functions) || [], ctx)
    helpers = helpers!(entities, functions, ctx)
    messages = messages!(dsl, ctx)
    states = states!(entities, props, ctx)
    controller = controller!(for(%D.Controller{} = c <- entities, do: c), props, events, ctx)

    env = %{
      states: Map.new(states, &{&1.name, {&1.type, &1.default}}),
      actions: for(%D.Action{name: n} <- entities, do: n),
      action_args:
        for(
          %D.Action{name: n, arguments: args} <- entities,
          into: %{},
          do: {n, for(%D.HelperArg{name: a, type: t} <- args, do: {a, t})}
        ),
      controller: controller && controller.exports,
      messages:
        Map.new(messages, fn m ->
          text = if m.plural, do: {:plural, elem(m.plural, 0), elem(m.plural, 1)}, else: m.text
          {m.key, {text, m.variables}}
        end),
      msgctxt: Atom.to_string(name),
      helpers: for(h <- helpers, not h.private?, into: %{}, do: {h.name, {h.params, h.returns}}),
      functions: functions,
      # A slot with entries reads as the list of its entries' attributes.
      props:
        Map.merge(
          Map.new(props, &{&1.name, Types.prop_type(&1)}),
          for(
            %IR.Slot{entry: e} = s <- slots,
            e != nil,
            into: %{},
            do: {s.name, {:list, {:map, e}}}
          )
        ),
      entry_slots: for(%IR.Slot{entry: e} = s <- slots, e != nil, into: %{}, do: {s.name, e}),
      slots: Enum.map(slots, & &1.name),
      slot_args: for(%IR.Slot{arg: a} = s <- slots, a != nil, into: %{}, do: {s.name, a}),
      fragments: Map.new(fragment_entities, &{&1.name, &1.template.nodes}),
      fragment_args:
        Map.new(fragment_entities, &{&1.name, fragment_args!(&1, props, slots, states, ctx)}),
      icons: Map.keys(design.icons),
      events: Enum.map(events, & &1.name),
      event_details: Map.new(events, &{&1.name, &1.detail}),
      native_events: for(%IR.Event{native: true, name: n} <- events, do: n),
      concepts: design.concepts,
      member?: opt.(:member_of) != nil,
      preferences: IR.Design.preferences(design),
      component: &component_ir/1,
      route_params: route_params,
      # Every template extension prepares the template (its bindings of the
      # app, such as the user of the session), and knows the app.
      extensions: ctx.extensions,
      app: ctx.app
    }

    nodes = typed!(template.nodes, env, ctx)

    fragments =
      Map.new(fragment_entities, fn f ->
        args = Map.fetch!(env.fragment_args, f.name)

        {f.name,
         %IR.Fragment{
           name: f.name,
           args: args,
           nodes: typed!(f.template.nodes, Map.put(env, :args, Map.new(args)), ctx),
           location: Error.entity_location(f)
         }}
      end)

    fragments = Map.new(fragments, fn {k, f} -> {k, %{f | reads: reads(f.nodes, fragments)}} end)
    collections = collections!(entities, nodes, fragments, slots, ctx)

    declarations =
      declarations!(entities, props, slots, events, collections, controller, ctx)

    {mount, mount_entities} = focus_on_mount!(entities, ctx)
    actions = actions!(entities ++ mount_entities, env, events, ctx)

    family =
      family!(members, Transformer.get_entities(dsl, [:component, :family]), env, events, ctx)

    member_of!(opt.(:member_of), props, events, ctx)
    loop_ids!(nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes), [], fragments, ctx)
    # The root elements, typed.
    typed_roots =
      Enum.flat_map(nodes, fn
        %Element{} = el -> [el]
        %If{then: t, else: e} -> Enum.filter([t, e], &match?(%Element{}, &1))
        _ -> []
      end)

    state_reads!(nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes), typed_roots, ctx)
    unused_fragments!(nodes, fragments, ctx)
    preference_messages!({nodes, fragments}, messages, ctx)
    unused_slots!(nodes, fragments, slots, ctx)

    root_tags = roots |> Enum.map(& &1.tag) |> Enum.uniq()
    link!(props, roots, ctx)
    navigate!(props, nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes), ctx)
    parts = parts!(nodes, fragments, concepts, ctx)
    on_parts!(events, parts, ctx)
    id_parts = id_parts!({nodes, fragments}, parts, ctx)

    {nodes, fragments} =
      announce!(for(%D.Announce{} = a <- entities, do: a), {nodes, fragments}, ctx)

    # A component with state runs a hook in LiveView, which needs the id.
    root_class = "#{design.prefix}-#{Names.kebab(name)}"

    roving =
      rovings!(for(%D.Roving{} = r <- entities, do: r), parts, slots, events, root_class, ctx)

    active_descendant =
      actives!(
        for(%D.ActiveDescendant{} = a <- entities, do: a),
        parts,
        events,
        root_class,
        Map.put(ctx, :action_args, env.action_args)
      )

    modal = modal!(opt.(:modal), nodes, roots, props, events, ctx)

    toggles =
      toggles!(
        for(%mod{} = t <- entities, mod in [D.Popover, D.Disclosure], do: t),
        %{
          nodes: nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes),
          roots: roots,
          parts: parts,
          props: props,
          events: events
        },
        root_class,
        ctx
      )

    keep_focus =
      keeps!(for(%D.KeepFocus{} = k <- entities, do: k), parts, root_class, ctx)

    all_nodes = nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes)
    zoom_keys = zooms!(for(%D.ZoomKeys{} = z <- entities, do: z), parts, props, events, ctx)

    scroll_range =
      ranges!(for(%D.ScrollRange{} = r <- entities, do: r), all_nodes, parts, events, ctx)

    zoned =
      zoned!(
        for(%D.Zoned{} = z <- entities, do: z),
        all_nodes,
        props,
        events,
        Map.put(ctx, :fields, for(%D.Field{on: on} <- entities, do: on))
      )

    dates =
      if scroll_range != nil or Pyro.Dates.imported?(controller && controller.source),
        do: %{source: Pyro.Dates.source()}

    action_parts!(actions, all_nodes, ctx)
    reorder_entities = for %D.Reorder{} = r <- entities, do: r
    motion_entities = for %D.Motion{} = m <- entities, do: m
    motion = motions!(motion_entities, reorder_entities, parts, props, controller, ctx)

    reorder =
      reorders!(
        reorder_entities,
        %{
          parts: parts,
          nodes: all_nodes,
          props: props,
          events: events,
          controller: controller,
          root_class: root_class
        },
        ctx
      )

    # The props that the generated runtimes read (a presence's switch, a
    # flash's `moved`) come to the controller's `update` in both targets.
    controller =
      if controller do
        runtime =
          if(reorder, do: for(r <- reorder.reorders, r.presence, do: r.presence.prop), else: []) ++
            if motion, do: for(m <- motion.motions, m.flash, do: m.flash.moved), else: []

        %{controller | props: Enum.uniq(controller.props ++ runtime)}
      end

    nodes = keep_open(nodes, modal)

    # An event detail that reads `target_value()` is sent by the hook too,
    # and so is a nested component's event fired with its detail; the hook
    # sets a DOM property (`indeterminate`).
    reads_target? =
      Template.reduce(nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes), false, fn
        %Pyro.Template.Element{on: on, attrs: attrs}, acc ->
          acc or Enum.any?(on, fn {_, e} -> Types.reads_target?(e.typed) end) or
            Enum.any?(attrs, &(Pyro.Template.Attributes.kind(&1.name) == :property))

        %Pyro.Template.Component{on: on}, acc ->
          acc or
            Enum.any?(
              on,
              &(match?({_, %{typed: {:relay, _, _}}}, &1) or
                  match?({_, %{typed: {:relay_cond, _}}}, &1) or
                  match?({_, %{typed: {:relay_action, _, _}}}, &1))
            )

        _, acc ->
          acc
      end)

    # An emit that moves the focus after the caller's render finds its
    # element under the root.
    then_focus? =
      Template.reduce(all_nodes, false, fn
        %Element{on: on}, acc ->
          acc or
            Enum.any?(on, fn {_, e} ->
              Enum.any?(e.modifiers, &match?({:then_focus, _, _}, &1))
            end)

        _, acc ->
          acc
      end)

    Template.walk(all_nodes, fn
      %Element{on: on} ->
        for {_, e} <- on, {:then_focus, part, _} <- e.modifiers, not part?(parts, part) do
          state_read_error!(
            "`then_focus(#{inspect(part)})` names a part that the template does not declare.",
            ctx
          )
        end

      _ ->
        :ok
    end)

    # LiveView's hook finds an element with widget keys by its part.
    Template.walk(all_nodes, fn
      %Element{part: nil, on: on} = el ->
        keyed? =
          Enum.any?(on, fn {_, e} -> Enum.any?(e.modifiers, &match?({:keys, _, _}, &1)) end)

        if keyed? and el not in typed_roots,
          do:
            state_read_error!(
              "an element with `:keys` has no `:part`; LiveView's hook finds it by its part. Give it a `:part`.",
              ctx
            )

      _ ->
        :ok
    end)

    reads_target? = reads_target? or then_focus?
    read_only = read_only!(opt.(:read_only), all_nodes, props, ctx)
    picker = picker!(opt.(:picker), all_nodes, ctx)

    # A relative time that follows the clock runs LiveView's hook too.
    live_clock? =
      all_nodes
      |> Pyro.Template.Lower.find_all(:format)
      |> Enum.any?(fn
        {:format, _, kind, _, opts} -> kind == :relative and opts[:live] == true
        _ -> false
      end)

    id_parts =
      if (states != [] or controller) || roving || active_descendant || toggles || keep_focus ||
           zoom_keys || scroll_range || zoned || modal ||
           reads_target? || live_clock? ||
           read_only || picker || Enum.any?(collections, &(not &1.whole)),
         do: [:root | id_parts],
         else: id_parts

    prop_reads = prop_reads(props, nodes, fragments)

    # The keys of the directives that bind keys, in the help of their
    # elements (`data-keys-help`), and every key that the component takes.
    directive_keys =
      if(roving, do: for(r <- roving.rovings, do: {r.on, Pyro.Roving.keys(r)}), else: []) ++
        if(active_descendant,
          do: for(a <- active_descendant.actives, do: {a.control, Pyro.ActiveDescendant.keys(a)}),
          else: []
        ) ++
        if zoom_keys, do: for(z <- zoom_keys.zooms, do: {:root, Pyro.ZoomKeys.keys(z)}), else: []

    {nodes, fragments} = keys_help({nodes, fragments}, directive_keys)
    keys = component_keys(module, directive_keys, nodes, fragments)

    ir = %IR.Component{
      module: module,
      name: name,
      root_class: "#{design.prefix}-#{Names.kebab(name)}",
      description: opt.(:description),
      guide: opt.(:guide),
      file: file,
      line: Error.anno_line(Error.section_location(dsl, [:component])),
      design: Transformer.get_persisted(dsl, :pyro_design),
      focus_part: opt.(:focus_part),
      native_root: not opt.(:composite?),
      root_tags: root_tags,
      root_style: Enum.any?(roots, fn r -> Enum.any?(r.attrs, &(&1.name == "style")) end),
      uses_id: id_parts != [],
      states: states,
      actions: actions,
      mount: mount,
      controller: controller,
      roving: roving,
      active_descendant: active_descendant,
      toggles: toggles,
      keep_focus: keep_focus,
      zoom_keys: zoom_keys,
      scroll_range: scroll_range,
      zoned: zoned,
      dates: dates,
      reorder: reorder,
      motion: motion,
      modal: modal,
      read_only: read_only,
      picker: picker,
      form_field: form_field!(opt.(:form_field), props, id_parts != [], ctx),
      transparent: transparent!(nodes, fragments, parts, ctx),
      family: family,
      member_of: opt.(:member_of),
      props: narrow_props(props, prop_reads),
      events: events,
      slots: slots,
      open_map: open_map,
      collections: collections,
      list_values: declarations.list_values,
      navigation: declarations.navigation,
      lanes: declarations.lanes,
      ranges: declarations.ranges,
      measures: declarations.measures,
      editable: declarations.editable,
      prop_reads: prop_reads,
      parts: parts,
      concepts: concepts,
      custom_properties: custom_properties(entities, design.prefix, name),
      template: nodes,
      fragments: fragments,
      propagate: opt.(:propagate),
      uses_components: used_components(nodes, fragments),
      keys: keys,
      helpers: helpers,
      messages: messages,
      app: ctx.app,
      route: route,
      route_params: route_params,
      title: opt.(:title)
    }

    focus_part!(ir, ctx)
    ir = %{ir | stories: stories!(dsl, ir, ctx), expectations: expectations!(dsl, ir, ctx)}
    ir = %{ir | behaviors: behaviors!(dsl, ir, ctx)}

    style = Style.build(motion_style(opt.(:style), motion, ctx), ir, concepts, design, ctx)
    ir = %{ir | style: style, custom_properties: style.custom_properties}

    dsl =
      if route,
        do: Transformer.eval(dsl, [], quote(do: def(route, do: unquote(route)))),
        else: dsl

    {:ok, Transformer.persist(dsl, :pyro_ir, ir)}
  end

  # A page's route: its params, and a string prop for each that the
  # component does not declare.
  defp route!(nil, _props, _ctx), do: {nil, [], []}

  defp route!(route, props, ctx) do
    error = fn why, fix ->
      Error.raise!(
        code: :invalid_route,
        module: ctx.module,
        path: [:component, :route],
        location: Error.option_location(ctx.dsl, [:component], :route),
        why: why,
        fix: fix
      )
    end

    unless String.starts_with?(route, "/"),
      do: error.("the route #{inspect(route)} does not start with `/`.", ~s(write "/#{route}".))

    params =
      for ":" <> name <- String.split(route, "/") do
        unless Regex.match?(~r/^[a-z_][a-z0-9_]*$/, name),
          do:
            error.(
              "the param `:#{name}` of the route #{inspect(route)} is not a snake_case name.",
              "name it like a prop, such as `:id`."
            )

        String.to_atom(name)
      end

    added =
      for name <- params do
        case Enum.find(props, &(&1.name == name)) do
          nil ->
            [
              %IR.Prop{
                name: name,
                type: :string,
                required: true,
                doc: "The `:#{name}` param of the route.",
                location: Error.option_location(ctx.dsl, [:component], :route)
              }
            ]

          %IR.Prop{type: type} when type in [:string, :id] ->
            []

          %IR.Prop{type: type} ->
            error.(
              "the route #{inspect(route)} has the param `:#{name}`, but prop #{inspect(name)} is #{Types.show(type)}; a param of the URL is a string.",
              "declare it as `prop #{inspect(name)}, :string, required?: true`, or leave it out."
            )
        end
      end

    {route, params, List.flatten(added)}
  end

  # The motions' default rules (`Pyro.Motion.style/1`) come before the
  # component's own, which restyle them.
  defp motion_style(style, nil, _ctx), do: style

  defp motion_style(style, motion, ctx) do
    {:ok, %Pyro.CSS.CST.Stylesheet{} = generated} =
      Pyro.CSS.parse_stylesheet_or_value(motion.style,
        line: Error.anno_line(Error.section_location(ctx.dsl, [:component])) || 1
      )

    case style do
      %Pyro.CSS.CST.Stylesheet{children: children} = sheet ->
        %{sheet | children: generated.children ++ children}

      _ ->
        generated
    end
  end

  # Design ------------------------------------------------------------------------

  defp design!(path, dsl, module) do
    if is_binary(path) and File.regular?(path) do
      Pyro.Design.load!(path)
    else
      Error.raise!(
        code: :design_invalid,
        module: module,
        path: [:design],
        location: Error.use_location(dsl),
        why: "the design file #{inspect(path)} does not exist.",
        fix:
          "pass the path of a design file, from the project root, as `use Pyro.Component, design: ...`."
      )
    end
  end

  defp docs!(_text, _field, %{app: app}) when app != nil, do: :ok

  defp docs!(text, field, ctx) when text in [nil, ""] do
    Error.raise!(
      code: :missing_documentation,
      module: ctx.module,
      path: [:component, field],
      location: Error.section_location(ctx.dsl, [:component]),
      why: "component #{inspect(ctx.name)} has no `#{field}`.",
      fix: "add `#{field} \"...\"` to the `component` section."
    )
  end

  defp docs!(_text, _field, _ctx), do: :ok

  # Collections -------------------------------------------------------------------

  # A map type as the shape gives the fields and whether it is open.
  defp collection_shape!(%D.Collection{shape: {:map, fields, open: true}} = c, _ctx)
       when is_list(fields),
       do: %{c | shape: fields, open: true}

  defp collection_shape!(%D.Collection{shape: {:map, fields}} = c, _ctx) when is_list(fields),
    do: %{c | shape: fields, open: false}

  defp collection_shape!(%D.Collection{shape: [{k, _} | _] = fields} = c, _ctx)
       when is_atom(k),
       do: %{c | shape: fields}

  defp collection_shape!(%D.Collection{} = c, ctx),
    do:
      collection_error!(
        c,
        "the shape of collection #{inspect(c.name)} is #{inspect(c.shape)}, not its fields or a map type.",
        "give its fields, such as `shape id: :string, label: :string`.",
        ctx
      )

  # The prop of a collection, a list of its records, and its item slot.
  defp collection_entities(%D.Collection{} = c) do
    item = collection_item(c)

    prop = %D.Prop{
      name: c.name,
      type: {:list, item},
      default: [],
      doc: c.doc,
      __spark_metadata__: c.__spark_metadata__
    }

    slot =
      if c.item_slot,
        do: [
          %D.Slot{
            name: c.item_slot,
            arg: item,
            doc: c.item_doc || "The markup of an item of `#{c.name}`. It gets the item.",
            __spark_metadata__: c.__spark_metadata__
          }
        ],
        else: []

    [prop | slot]
  end

  defp collection_item(%D.Collection{shape: shape, open: true}), do: {:map, shape, open: true}
  defp collection_item(%D.Collection{shape: shape}), do: {:map, shape}

  # Each collection: its key is a field of its shape, every `:for` over it
  # keys by it, and one that LiveView may stream (not `whole`) renders in
  # one `:for`, whose item is an element and whose parent is an element
  # with a part and nothing else, and is read nowhere else.
  defp collections!(entities, nodes, fragments, slots, ctx) do
    all = nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes)

    for %D.Collection{} = c <- entities do
      case Keyword.fetch(c.shape, c.key) do
        {:ok, t} when t in [:string, :id, :integer] ->
          :ok

        _ ->
          collection_error!(
            c,
            "collection #{inspect(c.name)} is keyed by #{inspect(c.key)}, which is not a string, id or integer field of its shape.",
            "add `#{c.key}: :string` to `shape`, or set `key` to the field that tells the records apart.",
            ctx
          )
      end

      loops = collection_loops(all, c.name, nil, false, [])

      for {f, _, _} <- loops, not keyed_by?(f, c.key) do
        collection_error!(
          c,
          "the `:for` over collection #{inspect(c.name)} is not keyed by its key #{inspect(c.key)}.",
          "add `:key={#{f.var}.#{c.key}}`.",
          ctx,
          f
        )
      end

      container = if c.whole, do: nil, else: stream_container!(c, loops, all, ctx)
      item = type!(collection_item(c), %D.Prop{name: c.name}, ctx)

      %IR.Collection{
        name: c.name,
        key: c.key,
        item: item,
        item_slot: c.item_slot,
        # The slots that get an item: the item slot, and any slot whose
        # argument is the item's type (`slot :col, arg: @row`).
        item_slots: for(%IR.Slot{arg: ^item, name: n} <- slots, do: n),
        open: c.open,
        whole: c.whole,
        container: container,
        location: Error.entity_location(c)
      }
    end
  end

  # The `:for`s over the collection `name`: `{for, parent element, inside
  # another :for?}`.
  defp collection_loops(nodes, name, parent, in_for?, acc) when is_list(nodes),
    do: Enum.reduce(nodes, acc, &collection_loop(&1, name, parent, in_for?, &2))

  defp collection_loop(%Pyro.Template.For{list: {:var, _, n}} = f, name, parent, in_for?, acc)
       when n == name,
       do: collection_loops([f.body], name, parent, true, acc ++ [{f, parent, in_for?}])

  defp collection_loop(%Pyro.Template.For{} = f, name, parent, _in_for?, acc),
    do: collection_loops([f.body], name, parent, true, acc)

  defp collection_loop(%Element{} = el, name, _parent, in_for?, acc),
    do: collection_loops(el.children, name, el, in_for?, acc)

  defp collection_loop(%Component{} = c, name, _parent, in_for?, acc),
    do: collection_loops(Template.children(c), name, nil, in_for?, acc)

  defp collection_loop(node, name, parent, in_for?, acc),
    do: collection_loops(Template.children(node), name, parent, in_for?, acc)

  defp keyed_by?(%Pyro.Template.For{key: %Expr{quoted: quoted}, var: var}, key) do
    match?({{:., _, [{^var, _, c}, ^key]}, _, []} when is_atom(c), quoted)
  end

  defp keyed_by?(_f, _key), do: false

  defp stream_container!(c, loops, all, ctx) do
    fix = "declare `whole true`: LiveView then takes only a list."

    case loops do
      [{f, parent, in_for?}] ->
        cond do
          in_for? ->
            collection_error!(
              c,
              "collection #{inspect(c.name)} renders inside another `:for`, so LiveView cannot stream it.",
              fix,
              ctx,
              f
            )

          not is_struct(f.body, Element) ->
            collection_error!(
              c,
              "the item of collection #{inspect(c.name)} is not an element, so a stream cannot give it its DOM id.",
              "render each item as an element (`<li :for={...}>`), or #{fix}",
              ctx,
              f
            )

          Enum.any?(f.body.attrs, &(&1.name == "id")) ->
            collection_error!(
              c,
              "the item of collection #{inspect(c.name)} sets its own `id`, which a stream sets.",
              "remove the `id`, or #{fix}",
              ctx,
              f
            )

          not match?(%Element{part: p} when p != nil, parent) ->
            collection_error!(
              c,
              "the `:for` over collection #{inspect(c.name)} is not in an element with a `:part`, which a stream updates.",
              "put it in an element with a `:part`, such as `<ul :part=\"items\">`.",
              ctx,
              f
            )

          Enum.any?(parent.children, &(&1 != f and not blank?(&1))) ->
            collection_error!(
              c,
              "the parent of the `:for` over collection #{inspect(c.name)} has other children, which a stream would remove.",
              "move them out of the #{inspect(parent.part)} part, or #{fix}",
              ctx,
              f
            )

          true ->
            whole_reads!(c, all, fix, ctx)
            parent.part
        end

      [] ->
        collection_error!(
          c,
          "the template does not render collection #{inspect(c.name)} with a `:for`.",
          "render it: `:for={item <- #{c.name}} :key={item.#{c.key}}`.",
          ctx
        )

      [_, {f, _, _} | _] ->
        collection_error!(
          c,
          "collection #{inspect(c.name)} renders in more than one `:for`, but a stream renders once.",
          fix,
          ctx,
          f
        )
    end
  end

  defp blank?(%Text{text: t}), do: String.trim(t) == ""
  defp blank?(%Pyro.Template.Comment{}), do: true
  defp blank?(_), do: false

  # A stream holds only the items that changed, so the template reads the
  # collection only in its `:for`.
  defp whole_reads!(c, all, fix, ctx) do
    name = c.name

    stripped =
      Template.map(all, fn
        %Pyro.Template.For{list: {:var, _, ^name}} = f -> %{f | list: nil, expr: nil}
        node -> node
      end)

    reads =
      stripped
      |> Pyro.Template.Lower.find_all(:var)
      |> Enum.count(&match?({:var, _, ^name}, &1))

    if reads > 0,
      do:
        collection_error!(
          c,
          "the template reads collection #{inspect(name)} outside its `:for`, but a LiveView stream holds only the items that changed.",
          "read a prop that the caller computes instead (a count, a checked state), or #{fix}",
          ctx
        )
  end

  defp collection_error!(c, why, fix, ctx, at \\ nil) do
    Error.raise!(
      code: :invalid_collection,
      module: ctx.module,
      path: [:component, :collection, c.name],
      location:
        if(at,
          do: Error.source_location(ctx.file, at.line, at.column),
          else: Error.entity_location(c)
        ),
      why: why,
      fix: fix
    )
  end

  # Reads -------------------------------------------------------------------------

  # The fields that the template reads of each prop that is a map or a
  # list of maps, through the nested components (`Pyro.Template.Reads`).
  defp prop_reads(props, nodes, fragments) do
    for %IR.Prop{name: name, type: type} <- props,
        record_type?(type),
        reads = Types.reads(nodes, {:var, name}, component: &component_ir/1, fragments: fragments),
        reads != [],
        into: %{},
        do: {name, reads}
  end

  defp record_type?({:optional, t}), do: record_type?(t)
  defp record_type?({:list, t}), do: record_type?(t)
  defp record_type?({:map, _}), do: true
  defp record_type?(_), do: false

  # Declarations ------------------------------------------------------------------

  # What template extensions fill: `list_value`, `navigation`, `lanes`,
  # `range` and `measure`. Each names props, slots, fields, events and
  # collections that the component declares.
  defp declarations!(entities, props, slots, events, collections, controller, ctx) do
    names = %{
      prop: Enum.map(props, & &1.name),
      event: Enum.map(events, & &1.name),
      slot: for(%IR.Slot{entry: e, name: n} <- slots, e != nil, do: n),
      collection: Enum.map(collections, & &1.name)
    }

    list_values = for %D.ListValue{} = l <- entities, do: list_value!(l, props, slots, names, ctx)

    for {name, [_, _ | _]} <- Enum.group_by(list_values, & &1.name),
        do:
          declaration_error!(
            entities |> Enum.filter(&match?(%D.ListValue{name: ^name}, &1)) |> Enum.at(1),
            :name,
            "`list_value #{inspect(name)}` is declared twice.",
            ctx
          )

    %{
      list_values: list_values,
      navigation: navigation!(for(%D.Navigation{} = n <- entities, do: n), names, ctx),
      lanes: for(%D.Lanes{} = l <- entities, do: lanes!(l, names, ctx)),
      ranges:
        for(
          %D.Range{} = r <- entities,
          do: range!(r, names, %{props: props, events: events, controller: controller}, ctx)
        ),
      measures: for(%D.Measure{} = m <- entities, do: measure!(m, names, ctx)),
      editable:
        editable!(
          for(%D.Editable{} = e <- entities, do: e),
          %{props: props, events: events, controller: nil},
          ctx
        )
    }
  end

  defp editable!([], _env, _ctx), do: nil

  defp editable!([_, second | _], _env, ctx),
    do: declaration_error!(second, :name, "`editable` is declared twice.", ctx)

  defp editable!([e], env, ctx) do
    label = "`editable #{inspect(e.name)}`"
    prop = fn name -> Enum.find(env.props, &(&1.name == name)) end

    bool = fn field, name ->
      case prop.(name) do
        %IR.Prop{type: :boolean} ->
          :ok

        _ ->
          declaration_error!(
            e,
            field,
            "#{label} reads #{inspect(name)} as `#{field}`, which is not a boolean prop.",
            ctx,
            "declare `prop #{inspect(name)}, :boolean, default: false, doc: \"...\"`."
          )
      end
    end

    bool.(:name, e.name)
    if e.busy, do: bool.(:busy, e.busy)

    errors = e.errors && prop.(e.errors)

    if e.errors && (errors == nil or errors.type != {:list, :string}),
      do:
        declaration_error!(
          e,
          :errors,
          "#{label} shows #{inspect(e.errors)} as `errors`, which is not a `{:list, :string}` prop.",
          ctx,
          "declare `prop #{inspect(e.errors)}, {:list, :string}, default: [], doc: \"...\"`."
        )

    case e.notice && prop.(e.notice) do
      nil when e.notice == nil ->
        :ok

      %IR.Prop{type: t} when t in [:string, {:optional, :string}] ->
        :ok

      _ ->
        declaration_error!(
          e,
          :notice,
          "#{label} shows #{inspect(e.notice)} as `notice`, which is not a string prop.",
          ctx,
          "declare `prop #{inspect(e.notice)}, :string, doc: \"...\"`."
        )
    end

    for field <- [:edit, :save, :cancel] ++ if(e.reload, do: [:reload], else: []),
        do:
          sent_event!(
            field,
            Map.fetch!(e, field),
            [],
            env,
            label,
            &declaration_error!(e, field, &1, ctx, &2)
          )

    %IR.Editable{
      name: e.name,
      edit: e.edit,
      save: e.save,
      cancel: e.cancel,
      busy: e.busy,
      errors: e.errors,
      notice: e.notice,
      reload: e.reload,
      presence: e.presence && edit_presence!(e, e.presence, env, label, ctx)
    }
  end

  defp edit_presence!(e, %D.EditPresence{} = p, env, label, ctx) do
    label = "#{label}'s `presence`"

    fail = fn field, why, fix ->
      Error.raise!(
        code: :invalid_declaration,
        module: ctx.module,
        path: [:component, :editable, e.name, :presence],
        location: Error.property_location(p, field),
        why: why,
        fix: fix
      )
    end

    prop = fn name -> Enum.find(env.props, &(&1.name == name)) end

    case prop.(p.prop) do
      %IR.Prop{type: :boolean, default: d} when d in [nil, false] ->
        :ok

      _ ->
        fail.(
          :prop,
          "#{label} is turned on by #{inspect(p.prop)}, which is not a boolean prop with the default false.",
          "declare `prop #{inspect(p.prop)}, :boolean, default: false, doc: \"...\"`."
        )
    end

    user = [id: :string, name: :string, initials: :string]

    if not records?(prop.(p.editors), user),
      do:
        fail.(
          :editors,
          "#{label} reads #{inspect(p.editors)} as `editors`, which is not a prop of type #{show_records(user)}.",
          "declare `prop #{inspect(p.editors)}, {:list, {:map, [...]}}, default: []` with these fields."
        )

    for field <- [:start, :stop],
        do: sent_event!(field, Map.fetch!(p, field), [], env, label, &fail.(field, &1, &2))

    %{prop: p.prop, editors: p.editors, start: p.start, stop: p.stop}
  end

  defp navigation!([], _names, _ctx), do: nil

  defp navigation!([%D.Navigation{prop: nil, event: nil} = n], _names, ctx) do
    declaration_error!(
      n,
      :prop,
      "`navigation` names neither a `prop:` nor an `event:`.",
      ctx,
      "write `navigation prop: :href` or `navigation event: :click`."
    )
  end

  defp navigation!([n], names, ctx) do
    known!(n, :prop, n.prop, :prop, names, ctx)
    known!(n, :event, n.event, :event, names, ctx)
    %IR.Navigation{prop: n.prop, event: n.event}
  end

  defp navigation!([_, second | _], _names, ctx),
    do: declaration_error!(second, :prop, "`navigation` is declared twice.", ctx)

  defp lanes!(l, names, ctx) do
    known!(l, :name, l.name, :prop, names, ctx)
    known!(l, :event, l.event, :event, names, ctx)
    known!(l, :rows, l.rows, :prop, names, ctx)
    known!(l, :add_row, l.add_row, :event, names, ctx)
    known!(l, :row_search, l.row_search, :event, names, ctx)
    known!(l, :row_options, l.row_options, :prop, names, ctx)

    for key <- [:add_lane, :rename_lane, :cancel_rename, :move_lane, :lane_menu, :load_more],
        do: known!(l, key, Map.get(l, key), :event, names, ctx)

    %IR.Lanes{
      name: l.name,
      event: l.event,
      rows: l.rows,
      add_row: l.add_row,
      row_search: l.row_search,
      row_options: l.row_options,
      add_lane: l.add_lane,
      rename_lane: l.rename_lane,
      cancel_rename: l.cancel_rename,
      move_lane: l.move_lane,
      lane_menu: l.lane_menu,
      load_more: l.load_more
    }
  end

  defp range!(r, names, env, ctx) do
    known!(r, :name, r.name, :prop, names, ctx)
    known!(r, :event, r.event, :event, names, ctx)
    known!(r, :period, r.period, :prop, names, ctx)
    known!(r, :date, r.date, :prop, names, ctx)

    %IR.Range{
      name: r.name,
      event: r.event,
      period: r.period,
      date: r.date,
      presence: r.presence && presence!(r, r.presence, env, "`range #{inspect(r.name)}`", ctx)
    }
  end

  defp measure!(m, names, ctx) do
    known!(m, :name, m.name, :prop, names, ctx)
    known!(m, :by, m.by, :prop, names, ctx)
    %IR.Measure{name: m.name, by: m.by}
  end

  defp list_value!(%D.ListValue{} = l, props, slots, names, ctx) do
    list_value_place!(l, ctx)
    known!(l, :prop, l.prop, :prop, names, ctx)
    known!(l, :slot, l.slot, :slot, names, ctx)
    known!(l, :event, l.event, :event, names, ctx)
    known!(l, :size, l.size, :prop, names, ctx)
    known!(l, :total, l.total, :prop, names, ctx)
    for e <- l.events, do: known!(l, :events, e, :event, names, ctx)
    list_value_fields!(l, props, slots, ctx)

    %IR.ListValue{
      name: l.name,
      prop: l.prop,
      slot: l.slot,
      fields: l.fields,
      event: l.event,
      events: l.events,
      size: l.size,
      total: l.total,
      doc: l.doc
    }
  end

  # A list value is in a prop or a slot, or changes by an event.
  defp list_value_place!(l, ctx) do
    if l.prop == nil and l.slot == nil and l.event == nil and l.events == [],
      do:
        declaration_error!(
          l,
          :name,
          "`list_value #{inspect(l.name)}` names no prop, slot or event that holds or changes it.",
          ctx,
          "name its prop (`prop: :value`), the slot of its entries (`slot: :col`) or its event (`event: :change`)."
        )

    if l.prop && l.slot,
      do:
        declaration_error!(
          l,
          :slot,
          "`list_value #{inspect(l.name)}` names both a prop and a slot; the value is in one of them.",
          ctx
        )
  end

  # The fields of a list value are fields of the prop's items or of the
  # slot's entries.
  defp list_value_fields!(l, props, slots, ctx) do
    item_fields =
      cond do
        l.slot != nil ->
          Enum.find(slots, &(&1.name == l.slot)).entry

        l.prop != nil ->
          props |> Enum.find(&(&1.name == l.prop)) |> Map.fetch!(:type) |> item_fields()

        true ->
          []
      end

    for f <- l.fields, not Keyword.has_key?(item_fields, f) do
      where =
        if l.slot,
          do: "an entry of the slot #{inspect(l.slot)}",
          else: "an item of #{inspect(l.prop)}"

      declaration_error!(
        l,
        :fields,
        "`list_value #{inspect(l.name)}` names the field #{inspect(f)}, which #{where} does not have.",
        ctx,
        "use one of its fields: #{Enum.map_join(Keyword.keys(item_fields), ", ", &inspect/1)}.",
        Error.did_you_mean(f, Keyword.keys(item_fields))
      )
    end
  end

  # The fields of a prop's item: of its map, or of the maps of its list.
  defp item_fields({:optional, t}), do: item_fields(t)
  defp item_fields({:list, t}), do: item_fields(t)
  defp item_fields({:map, fields}) when is_list(fields), do: fields
  defp item_fields({:map, fields, _opts}) when is_list(fields), do: fields
  defp item_fields(_type), do: []

  defp known!(_entity, _field, nil, _kind, _names, _ctx), do: :ok

  defp known!(entity, field, name, kind, names, ctx) do
    known = Map.fetch!(names, kind)

    if name not in known do
      what =
        case kind do
          :slot -> "a slot with entries"
          other -> "a #{other}"
        end

      declaration_error!(
        entity,
        field,
        "#{declaration_label(entity)} names #{inspect(name)} as #{what}, but the component declares no #{kind} #{inspect(name)}.",
        ctx,
        case known do
          [] -> "declare it, or remove `#{field}:`."
          _ -> "use one of: #{Enum.map_join(known, ", ", &inspect/1)}."
        end,
        Error.did_you_mean(name, known)
      )
    end
  end

  defp declaration_label(%D.ListValue{name: n}), do: "`list_value #{inspect(n)}`"
  defp declaration_label(%D.Navigation{}), do: "`navigation`"
  defp declaration_label(%D.Lanes{name: n}), do: "`lanes #{inspect(n)}`"
  defp declaration_label(%D.Range{name: n}), do: "`range #{inspect(n)}`"
  defp declaration_label(%D.Measure{name: n}), do: "`measure #{inspect(n)}`"
  defp declaration_label(%D.Editable{name: n}), do: "`editable #{inspect(n)}`"

  defp declaration_path(%D.ListValue{name: n}), do: [:component, :list_value, n]
  defp declaration_path(%D.Navigation{}), do: [:component, :navigation]
  defp declaration_path(%D.Lanes{name: n}), do: [:component, :lanes, n]
  defp declaration_path(%D.Range{name: n}), do: [:component, :range, n]
  defp declaration_path(%D.Measure{name: n}), do: [:component, :measure, n]
  defp declaration_path(%D.Editable{name: n}), do: [:component, :editable, n]

  defp declaration_error!(entity, field, why, ctx, fix \\ nil, suggestions \\ []) do
    Error.raise!(
      code: :invalid_declaration,
      module: ctx.module,
      path: declaration_path(entity),
      location: Error.property_location(entity, field),
      why: why,
      fix: fix,
      suggestions: suggestions
    )
  end

  # Props -------------------------------------------------------------------------

  defp props!(entities, ctx) do
    props = for %D.Prop{} = p <- entities, do: prop!(p, ctx)

    case props |> Enum.group_by(& &1.name) |> Enum.find(fn {_, l} -> length(l) > 1 end) do
      nil ->
        props

      {name, _} ->
        prop_error!(
          Enum.find(entities, &(Map.get(&1, :name) == name)),
          "prop #{inspect(name)} is declared twice.",
          nil,
          ctx
        )
    end
  end

  defp prop!(%D.Prop{} = p, ctx) do
    if p.name in @reserved,
      do:
        Error.raise!(
          code: :reserved_prop_name,
          module: ctx.module,
          path: [:component, :prop, p.name],
          location: Error.property_location(p, :name),
          why: "prop #{inspect(p.name)} uses a name that Pyro reserves.",
          fix: "rename it. #{Enum.map_join(@reserved, ", ", &inspect/1)} are reserved."
        )

    type = type!(p.type, p, ctx)

    if p.doc in [nil, ""] and ctx.app == nil,
      do:
        Error.raise!(
          code: :missing_documentation,
          module: ctx.module,
          path: [:component, :prop, p.name],
          location: Error.entity_location(p),
          why: "prop #{inspect(p.name)} has no `doc`.",
          fix: ~s(add `doc: "..."`.)
        )

    if p.default != nil and not fits?(p.default, type, ctx),
      do:
        prop_error!(
          p,
          "the default #{inspect(p.default)} of prop #{inspect(p.name)} does not fit its type #{Types.show(type)}.",
          :default,
          ctx
        )

    if p.reflect? and not reflectable?(type),
      do:
        prop_error!(
          p,
          "prop #{inspect(p.name)} is #{Types.show(type)}, which cannot reflect to a `data-*` attribute.",
          :reflect?,
          ctx
        )

    if p.text? and type != :string,
      do:
        prop_error!(
          p,
          "prop #{inspect(p.name)} is #{Types.show(type)}; only a string prop is a text.",
          :text?,
          ctx
        )

    %IR.Prop{
      name: p.name,
      type: type,
      default: p.default,
      required: p.required?,
      reflect: p.reflect?,
      text: p.text?,
      doc: p.doc,
      guide: p.guide,
      live_view: p.live_view,
      attribute: if(p.reflect?, do: "data-" <> Names.kebab(p.name)),
      location: Error.entity_location(p),
      declared: if(extension_type?(p.type), do: p.type)
    }
  end

  defp extension_type?(t) when is_atom(t), do: t not in @scalar and t not in [:upload, :atom]
  defp extension_type?({:list, t}), do: extension_type?(t)
  defp extension_type?(_), do: false

  # A prop whose type a template extension resolved is, for its callers, the
  # part of the type that the component reads.
  defp narrow_props(props, prop_reads) do
    Enum.map(props, fn
      %IR.Prop{declared: d, type: type, name: name} = p when d != nil ->
        %{p | type: narrow(type, Map.get(prop_reads, name, []))}

      p ->
        p
    end)
  end

  defp narrow({:list, t}, paths), do: {:list, narrow(t, paths)}
  defp narrow({:optional, t}, paths), do: {:optional, narrow(t, paths)}

  defp narrow({:map, fields}, paths) do
    groups = Enum.group_by(Enum.reject(paths, &(&1 == [])), &hd/1, &tl/1)

    {:map,
     for {k, t} <- fields, Map.has_key?(groups, k) do
       rests = Map.fetch!(groups, k)
       {k, if(Enum.any?(rests, &(&1 == [])), do: t, else: narrow(t, rests))}
     end}
  end

  defp narrow(t, _paths), do: t

  defp type!(t, _p, _ctx) when t in @scalar, do: t

  # A LiveView upload's config (`live_view: :upload`), which a template
  # does not read.
  defp type!(:upload, %D.Prop{live_view: :upload}, _ctx), do: :upload

  defp type!({:enum, [_ | _] = values} = t, p, ctx) do
    if Enum.all?(values, &(is_atom(&1) and &1 not in [nil, true, false])),
      do: t,
      else:
        prop_error!(
          p,
          "the values of an enum are atoms, but prop #{inspect(p.name)} has #{inspect(values)}.",
          :type,
          ctx
        )
  end

  defp type!({:list, inner}, p, ctx), do: {:list, type!(inner, p, ctx)}

  # A field of a map may be optional: `description: {:optional, :string}`
  # is nil or missing in Elixir, and `description?: string` in TypeScript.
  # An open map (`{:map, fields, open: true}`) is a map with these fields
  # and maybe more: the caller's records pass as they are. Its type is the
  # map's; the component's `open_map` names it (`open_map!/2`).
  defp type!({:map, fields, open: true}, p, ctx), do: type!({:map, fields}, p, ctx)

  defp type!({:map, fields}, p, ctx) when is_list(fields),
    do:
      {:map,
       Enum.map(fields, fn
         {k, {:optional, v}} -> {k, {:optional, type!(v, p, ctx)}}
         {k, v} -> {k, type!(v, p, ctx)}
       end)}

  defp type!(:atom, p, ctx),
    do:
      prop_error!(
        p,
        "prop #{inspect(p.name)} has the type `:atom`.",
        :type,
        ctx,
        "use `{:enum, [:a, :b]}`, which lists the values."
      )

  # A type that a template extension knows, such as a resource module
  # (`Pyro.Template.Extension.prop_type/2`).
  defp type!(other, p, ctx) do
    case Pyro.Template.Extension.prop_type(ctx.extensions, other) do
      nil ->
        prop_error!(
          p,
          "prop #{inspect(p.name)} has the type #{inspect(other)}, which Pyro does not know.",
          :type,
          ctx,
          "use :string, :boolean, :integer, :float, :decimal, :icon, :id, {:enum, [...]}, {:list, type} or {:map, fields}#{extension_forms(ctx.extensions)}."
        )

      {:error, message} ->
        prop_error!(
          p,
          "prop #{inspect(p.name)} has the type #{inspect(other)}: #{message}",
          :type,
          ctx
        )

      type ->
        type!(type, p, ctx)
    end
  end

  # The type forms of the template extensions, for the fix of an unknown type.
  defp extension_forms([]), do: ""

  defp extension_forms(extensions) do
    case Pyro.Template.Extension.prop_types(extensions) do
      [] ->
        ", or a type that a template extension knows"

      forms ->
        ", or a type of a template extension: " <>
          Enum.map_join(forms, ", ", fn {form, doc} -> "`#{form}` (#{doc})" end)
    end
  end

  defp prop_error!(entity, why, field, ctx, fix \\ nil) do
    Error.raise!(
      code: :prop_type,
      module: ctx.module,
      path: [:component, :prop, Map.get(entity, :name)],
      location:
        if(field, do: Error.property_location(entity, field), else: Error.entity_location(entity)),
      why: why,
      fix: fix
    )
  end

  defp fits?(v, :string, _), do: is_binary(v)
  defp fits?(v, :id, _), do: is_binary(v)
  defp fits?(v, :icon, ctx), do: is_binary(v) and Map.has_key?(ctx.design.icons, v)

  defp fits?(v, :boolean, _), do: is_boolean(v)
  defp fits?(v, :integer, _), do: is_integer(v)
  defp fits?(v, :float, _), do: is_number(v)
  # A decimal is a `Decimal` or its string, as JSON has it: `"4.50"`.
  defp fits?(v, :decimal, _),
    do: is_struct(v, Decimal) or (is_binary(v) and v =~ ~r/^[+-]?\d+(\.\d+)?$/)

  defp fits?(v, {:enum, values}, _), do: v in values
  defp fits?(v, {:list, t}, ctx), do: is_list(v) and Enum.all?(v, &fits?(&1, t, ctx))
  defp fits?(v, {:map, _}, _), do: is_map(v)

  defp reflectable?(t),
    do: t in [:string, :boolean, :integer, :icon, :id] or match?({:enum, _}, t)

  # Helpers -----------------------------------------------------------------------

  # The functions in scope (`Pyro.Expr.Functions.scope/1`): the built-ins,
  # the component's `functions:`, its app's and its app's libraries', and
  # its template extensions'.
  defp functions!(own, ctx) do
    app_sources =
      if ctx.app do
        config = Pyro.App.config(ctx.app)

        [{ctx.app, Pyro.Expr.Functions.modules(config.functions)}] ++
          for lib <- config.libraries, do: {lib, Pyro.Library.Info.functions(lib)}
      else
        []
      end

    extension_sources =
      for ext <- ctx.extensions,
          Pyro.Template.Extension.compiled?(ext),
          function_exported?(ext, :functions, 0),
          do: {ext, Pyro.Expr.Functions.modules(ext.functions())}

    own = Pyro.Expr.Functions.modules(own)

    with :ok <- extension_functions(extension_sources),
         {:ok, functions} <-
           Pyro.Expr.Functions.scope([{ctx.module, own} | app_sources] ++ extension_sources) do
      functions
    else
      {:error, why} ->
        Error.raise!(
          code: :invalid_function,
          module: ctx.module,
          path: [:component],
          location: Error.use_location(ctx.dsl),
          why: why,
          fix:
            "give each function its own name, and list only modules that `use Pyro.Expr.Function`."
        )
    end
  end

  # The functions of each extension are named with its prefix (`pm_text`).
  defp extension_functions(sources) do
    Enum.reduce_while(sources, :ok, fn {ext, modules}, :ok ->
      case Pyro.Template.Extension.check_functions(ext, modules) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  # Each helper's body is one expression of Expr, typed against its
  # arguments, the other helpers and the functions in scope; both targets
  # lower it (`Pyro.Template.Lower`).
  defp helpers!(entities, functions, ctx) do
    entities = for %D.Helper{} = h <- entities, do: h

    for [h, _ | _] <- entities |> Enum.group_by(& &1.name) |> Map.values() do
      helper_error!(
        h,
        "two helpers are named `#{h.name}`.",
        "give each helper its own name.",
        ctx
      )
    end

    for h <- entities, Map.has_key?(functions, h.name) do
      helper_error!(
        h,
        "the helper `#{h.name}` has the name of a function (#{inspect(functions[h.name].module)}).",
        "call the function, or give the helper another name.",
        ctx
      )
    end

    # A helper is a TypeScript function too, whose name has no `?` or `!`.
    for h <- entities, not Regex.match?(~r/^[a-z][a-z0-9_]*$/, Atom.to_string(h.name)) do
      helper_error!(
        h,
        "the helper name `#{h.name}` is not a TypeScript name: helpers are snake_case, with no `?` or `!`.",
        "rename it, such as `has_choice` for `choice?`.",
        ctx
      )
    end

    helpers = Enum.map(entities, &helper!(&1, ctx))

    signatures =
      Map.new(helpers, &{&1.name, {&1.params, &1.returns}})

    Enum.map(helpers, fn h ->
      env = %{
        params: Map.new(Enum.zip(h.args, h.params)),
        helpers: signatures,
        functions: functions
      }

      case Types.helper(h.body, env) do
        {:ok, typed} ->
          unless Types.assignable?(Types.type_of(typed), h.returns) do
            helper_error!(
              h,
              "the helper `#{h.name}` gives #{Types.show(Types.type_of(typed))}, but it declares #{Types.show(h.returns)}.",
              "change the body or the declared type.",
              ctx
            )
          end

          %{h | typed: typed}

        {:error, message, meta} ->
          line = (is_list(meta) && meta[:line]) || nil

          # The call in the body, or else the helper.
          location =
            if line, do: Error.source_location(ctx.file, line, meta[:column]), else: h.location

          Error.raise!(
            code: :invalid_helper,
            module: ctx.module,
            path: [:component, :helper, h.name],
            location: location,
            why: "the body of the helper `#{h.name}`: " <> message
          )
      end
    end)
  end

  defp helper!(%D.Helper{} = h, ctx) do
    for [a, _ | _] <- h.arguments |> Enum.group_by(& &1.name) |> Map.values() do
      helper_error!(h, "the helper `#{h.name}` has two arguments named `#{a.name}`.", nil, ctx)
    end

    params = Enum.map(h.arguments, &helper_type!(&1.type, h, ctx))
    returns = helper_type!(h.returns, h, ctx)
    arity = length(params)

    for {args, _} = example <- h.examples do
      unless is_list(args) and length(args) == arity do
        helper_error!(
          h,
          "the example #{inspect(example)} of the helper `#{h.name}` does not give #{arity} arguments.",
          "write each example as `{[argument, ...], result}`.",
          ctx
        )
      end
    end

    if h.private? and h.examples != [] do
      helper_error!(
        h,
        "the private helper `#{h.name}` has examples, but a test cannot call it.",
        "test it through the examples of the helper that calls it.",
        ctx
      )
    end

    if not h.private? and h.doc in [nil, ""] and ctx.app == nil do
      Error.raise!(
        code: :missing_documentation,
        module: ctx.module,
        path: [:component, :helper, h.name],
        location: Error.entity_location(h),
        why: "helper #{inspect(h.name)} has no `doc`.",
        fix: ~s(add `doc "..."`.)
      )
    end

    %IR.Helper{
      name: h.name,
      args: Enum.map(h.arguments, & &1.name),
      params: params,
      returns: returns,
      doc: h.doc,
      examples: h.examples,
      private?: h.private?,
      body: unwrap_body(h.body),
      location: Error.entity_location(h)
    }
  end

  # `body do ... end` gives `[do: ast]`.
  defp unwrap_body(do: ast), do: ast
  defp unwrap_body(ast), do: ast

  defp helper_type!(t, _h, _ctx) when t in @scalar, do: t
  defp helper_type!({:list, inner}, h, ctx), do: {:list, helper_type!(inner, h, ctx)}

  # An optional argument: `nil` in Elixir, `undefined` in TypeScript.
  defp helper_type!({:optional, inner}, h, ctx), do: {:optional, helper_type!(inner, h, ctx)}

  defp helper_type!({:enum, [_ | _] = values} = t, h, ctx) do
    if Enum.all?(values, &is_atom/1),
      do: t,
      else: helper_error!(h, "the enum #{inspect(t)} has values that are not atoms.", nil, ctx)
  end

  # A map of known fields (Calendar's events, weeks and lanes); an open map
  # is the caller's, so its other fields would be lost in TypeScript.
  defp helper_type!({:map, _fields, open: true}, h, ctx),
    do:
      helper_error!(
        h,
        "the helper `#{h.name}` takes an open map, whose other fields a helper cannot keep.",
        "give the helper a map of the fields it reads: {:map, [id: :string, ...]}.",
        ctx
      )

  defp helper_type!({:map, fields}, h, ctx) when is_list(fields),
    do: {:map, Enum.map(fields, fn {k, t} -> {k, helper_type!(t, h, ctx)} end)}

  defp helper_type!(t, h, ctx),
    do:
      helper_error!(
        h,
        "the helper `#{h.name}` uses the type #{inspect(t)}, which a helper cannot take or give.",
        "use :string, :boolean, :integer, :float, :decimal, :icon, :id, {:enum, [...]} or {:list, type}.",
        ctx
      )

  # `h` is the entity, or the helper once it is built.
  defp helper_error!(h, why, fix, ctx) do
    location = if is_struct(h, IR.Helper), do: h.location, else: Error.entity_location(h)

    Error.raise!(
      code: :invalid_helper,
      module: ctx.module,
      path: [:component, :helper, h.name],
      location: location,
      why: why,
      fix: fix
    )
  end

  defp handle_name({name, _}), do: name
  defp handle_name(name), do: name

  # `handles select: {:selected, :id}`: the event's detail key becomes the
  # prop, as a controlled component's caller does.
  defp controls!(handles, ir, entity, ctx) do
    for {event, control} <- handles, into: %{}, do: control!(event, control, ir, entity, ctx)
  end

  # `handles remove: {:drop, :attachment, :id}`: the slot entry whose
  # `value` is the detail's `id` goes, as a caller that removes it does.
  defp control!(event, {:drop, slot, key}, ir, entity, ctx) do
    e = Enum.find(ir.events, &(&1.name == event))

    cond do
      not Enum.any?(ir.slots, &(&1.name == slot)) ->
        story_error!(
          entity,
          :handles,
          "`handles #{event}: {:drop, #{inspect(slot)}, ...}` names no slot #{inspect(slot)}.",
          [],
          ctx
        )

      e && not Keyword.has_key?(e.detail, key) ->
        story_error!(
          entity,
          :handles,
          "`handles #{event}: {:drop, ..., #{inspect(key)}}`: the event's detail has no #{inspect(key)}.",
          [],
          ctx
        )

      true ->
        {event, {:drop, slot, key}}
    end
  end

  defp control!(event, {prop, key}, ir, entity, ctx) do
    e = Enum.find(ir.events, &(&1.name == event))

    cond do
      not Enum.any?(ir.props, &(&1.name == prop)) ->
        story_error!(
          entity,
          :handles,
          "`handles #{event}: {#{inspect(prop)}, ...}` names no prop #{inspect(prop)}.",
          [],
          ctx
        )

      e && not Keyword.has_key?(e.detail, key) ->
        story_error!(
          entity,
          :handles,
          "`handles #{event}: {..., #{inspect(key)}}`: the event's detail has no #{inspect(key)}.",
          [],
          ctx
        )

      true ->
        {event, {prop, key}}
    end
  end

  # The events that a story or an expectation renders with a handler.
  defp handles!(names, ir, entity, ctx) do
    events = for %IR.Event{native: false, name: n} <- ir.events, do: n

    for name <- names do
      unless name in events do
        Error.raise!(
          code: :unknown_event,
          module: ctx.module,
          path: [:component, :stories, entity.name],
          location: Error.entity_location(entity),
          why: "`handles` names #{inspect(name)}, which is not an event of the component.",
          fix: "name one of #{inspect(events)}, or declare `event #{inspect(name)}`."
        )
      end

      name
    end
  end

  # Controllers -------------------------------------------------------------------

  # A TypeScript module beside the source: its exported functions.
  defp controller!([], _props, _events, _ctx), do: nil

  defp controller!([%D.Controller{} = c | more], props, events, ctx) do
    path = c.path

    if more != [] do
      Error.raise!(
        code: :invalid_controller,
        module: ctx.module,
        path: [:component, :controller],
        location: Error.entity_location(hd(more)),
        why: "a component has one controller.",
        fix: "export all the functions from #{path}."
      )
    end

    for name <- c.props, not Enum.any?(props, &(&1.name == name)) do
      Error.raise!(
        code: :unknown_reference,
        module: ctx.module,
        path: [:component, :controller],
        location: Error.entity_location(c),
        why: "the controller reads the prop #{inspect(name)}, which is not declared.",
        fix: "declare it with `prop #{inspect(name)}, ...`, or remove it from `props:`."
      )
    end

    for name <- c.emits, not Enum.any?(events, &(&1.name == name and not &1.native)) do
      Error.raise!(
        code: :unknown_reference,
        module: ctx.module,
        path: [:component, :controller],
        location: Error.entity_location(c),
        why: "the controller emits #{inspect(name)}, which is not an event of the component.",
        fix: "declare it with `event #{inspect(name)}, ...`, or remove it from `emits:`."
      )
    end

    full = Path.join(Path.dirname(ctx.file), path)
    Module.put_attribute(ctx.module, :external_resource, full)

    source =
      if File.regular?(full),
        do: File.read!(full),
        else:
          Error.raise!(
            code: :invalid_controller,
            module: ctx.module,
            path: [:component, :controller],
            location: Error.section_location(ctx.dsl, [:component]),
            why:
              "the controller #{inspect(path)} is not a file beside #{Path.basename(ctx.file)}.",
            fix:
              "write #{path} beside the component, with exported functions such as `keydown(root, event)`."
          )

    exports =
      ~r/export\s+function\s+([a-zA-Z_][a-zA-Z0-9_]*)/
      |> Regex.scan(source, capture: :all_but_first)
      |> Enum.map(fn [name] -> name |> Macro.underscore() |> String.to_atom() end)

    if c.props != [] and :update not in exports do
      Error.raise!(
        code: :invalid_controller,
        module: ctx.module,
        path: [:component, :controller],
        location: Error.entity_location(c),
        why: "the controller names `props:`, but #{path} exports no `update` that reads them.",
        fix: "export `function update(root: HTMLElement, props: {...}): void` from #{path}."
      )
    end

    # `all?`: the controller names no props, so its `update` runs after
    # every render (the generated runtimes may still add props to read).
    %{
      path: path,
      source: source,
      exports: exports,
      props: c.props,
      emits: c.emits,
      all?: c.props == [],
      # `format: true`: the context has the page's formats (`format`).
      format?: c.format,
      # A controller that imports its `Context` type gets the context (its
      # `js` at least), with or without props and events.
      context?: c.format or Regex.match?(~r/from "\.\/[\w-]+\.context";/, source)
    }
  end

  # Families ----------------------------------------------------------------------

  # A member's `from_parent` values: props that the root gives, which a
  # caller does not set (`source: :parent`).
  defp from_parent_props!(entities, ctx) do
    for %D.FromParent{} = f <- entities do
      {optional?, type} =
        case f.type do
          {:optional, t} -> {true, t}
          t -> {false, t}
        end

      %IR.Prop{
        name: f.name,
        type: type!(type, f, ctx),
        required: not optional?,
        doc: f.doc || "From the family root.",
        source: :parent,
        location: Error.entity_location(f)
      }
    end
  end

  # A family root's member slots: `member Tab, as: :tab` is the slot `:tab`.
  defp member_slots!(members, ctx) do
    for m <- members do
      ir = component_ir(m.module)

      unless ir && ir.member_of == ctx.module do
        Error.raise!(
          code: :invalid_family,
          module: ctx.module,
          path: [:component, :family, :member],
          location: Error.entity_location(m),
          why:
            "#{inspect(m.module)} is not a member of #{inspect(ctx.module)}: it does not say `member_of #{inspect(ctx.module)}`.",
          fix: "add `member_of #{inspect(ctx.module)}` to #{inspect(m.module)}."
        )
      end

      %IR.Slot{name: m.as, doc: "The #{ir.name} members. #{ir.description}", member: m.module}
    end
  end

  # The root's `provide` values, typed in the root and checked against
  # what each member takes, and its events that members send it.
  defp family!([], _entities, _env, _events, _ctx), do: nil

  defp family!(members, entities, env, events, ctx) do
    provides =
      for %D.Provide{} = p <- entities do
        case Types.expr(%Pyro.Template.Expr{quoted: p.value}, env) do
          {:ok, typed} ->
            {p.name, typed}

          {:error, message, _} ->
            family_error!(p, "`provide #{inspect(p.name)}`: " <> message, ctx)
        end
      end

    for m <- members, ir = component_ir(m.module) do
      for %IR.Prop{source: :parent} = taken <- ir.props do
        case List.keyfind(provides, taken.name, 0) do
          nil ->
            family_error!(
              m,
              "#{inspect(m.module)} takes #{inspect(taken.name)} from its parent, but this root does not `provide` it.",
              ctx
            )

          {_, typed} ->
            want = if taken.required, do: taken.type, else: {:optional, taken.type}

            unless Types.assignable?(Types.type_of(typed), want),
              do:
                family_error!(
                  m,
                  "`provide #{inspect(taken.name)}` is #{Types.show(Types.type_of(typed))}, but #{inspect(m.module)} takes #{Types.show(want)}.",
                  ctx
                )
        end
      end

      for %IR.Event{from_parent: true} = e <- ir.events,
          not Enum.any?(events, &(&1.name == e.name and &1.detail == e.detail)) do
        family_error!(
          m,
          "#{inspect(m.module)} sends #{inspect(e.name)} to its parent, but this root has no event #{inspect(e.name)} with the same detail.",
          ctx
        )
      end
    end

    %{members: Enum.map(members, &%{module: &1.module, as: &1.as}), provides: provides}
  end

  # A member's events to its parent need the member to have a parent.
  defp member_of!(nil, props, events, ctx) do
    if Enum.any?(props, &(&1.source == :parent)) or Enum.any?(events, & &1.from_parent) do
      Error.raise!(
        code: :invalid_family,
        module: ctx.module,
        path: [:component, :member_of],
        location: Error.section_location(ctx.dsl, [:component]),
        why: "the component takes values or sends events from a parent, but has no `member_of`.",
        fix: "add `member_of Pyro.Components.Tabs` (its family root)."
      )
    end
  end

  defp member_of!(_root, _props, _events, _ctx), do: :ok

  defp family_error!(entity, why, ctx) do
    Error.raise!(
      code: :invalid_family,
      module: ctx.module,
      path: [:component, :family],
      location: Error.entity_location(entity),
      why: why
    )
  end

  # Popovers and disclosures that the caller can own (`Pyro.Toggle`):
  # `popover on: ...` and `disclosure on: ...`, any number, one module.
  # Kept focus (`Pyro.KeepFocus`): `keep_focus list do ... end`, any
  # number, one generated module.
  # Live regions (`announce`): the part gets LiveRegion's attributes.
  @announce_attrs ~w(role aria-live aria-atomic)

  defp announce!([], tree, _ctx), do: tree

  defp announce!(entities, {nodes, fragments}, ctx) do
    fail = fn a, why ->
      Error.raise!(
        code: :invalid_announce,
        module: ctx.module,
        path: [:component, :announce, a.name],
        location: Error.entity_location(a),
        why: why
      )
    end

    case Enum.frequencies_by(entities, & &1.name) |> Enum.find(fn {_, n} -> n > 1 end) do
      {name, _} ->
        fail.(Enum.find(entities, &(&1.name == name)), "two `announce` name #{inspect(name)}.")

      nil ->
        :ok
    end

    all = nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes)

    for a <- entities do
      els =
        Template.reduce(all, [], fn
          %Element{part: p} = el, acc when p == a.name -> [el | acc]
          _, acc -> acc
        end)

      if els == [],
        do:
          fail.(
            a,
            "`announce` names #{inspect(a.name)}, which is not an element's part in the template."
          )

      for el <- els, %Attr{name: n} <- el.attrs, n in @announce_attrs do
        fail.(
          a,
          "`announce #{inspect(a.name)}` sets `#{n}`, which the part sets itself; remove it from the template."
        )
      end
    end

    by_part = Map.new(entities, &{&1.name, &1})

    add = fn
      %Element{part: p} = el when is_map_key(by_part, p) ->
        {role, live} =
          case by_part[p].politeness do
            :polite -> {"status", "polite"}
            :assertive -> {"alert", "assertive"}
          end

        attrs =
          for {n, v} <- [{"role", role}, {"aria-live", live}, {"aria-atomic", "true"}],
              do: %Attr{name: n, value: {:string, v}, line: el.line, column: el.column}

        %{el | attrs: el.attrs ++ attrs}

      other ->
        other
    end

    {Template.map(nodes, add),
     Map.new(fragments, fn {k, f} -> {k, %{f | nodes: Template.map(f.nodes, add)}} end)}
  end

  defp keeps!([], _parts, _root_class, _ctx), do: nil

  defp keeps!(entities, parts, root_class, ctx) do
    fail = fn entity, field, why ->
      Error.raise!(
        code: :invalid_keep_focus,
        module: ctx.module,
        path: [:component, :keep_focus, entity.name],
        location:
          if(field,
            do: Error.property_location(entity, field),
            else: Error.entity_location(entity)
          ),
        why: why
      )
    end

    sel = &~s([data-part~="#{Names.kebab(&1)}"])

    keeps =
      Enum.map(entities, fn k ->
        label = "`keep_focus #{inspect(k.name)}`"

        unless part?(parts, k.name),
          do:
            fail.(
              k,
              nil,
              "#{label} names #{inspect(k.name)}, which is not a part of the template."
            )

        if k.fallback && not part?(parts, k.fallback),
          do:
            fail.(
              k,
              :fallback,
              "#{label} falls back to #{inspect(k.fallback)}, which is not a part of the template."
            )

        %{
          name: k.name,
          fun: Pyro.KeepFocus.fun(k.name),
          list: sel.(k.name),
          focus: k.focus && sel.(k.focus),
          fallback: k.fallback && sel.(k.fallback),
          previous: k.previous
        }
      end)

    case Enum.frequencies_by(entities, & &1.name) |> Enum.find(fn {_, n} -> n > 1 end) do
      {name, _} ->
        entity = entities |> Enum.filter(&(&1.name == name)) |> List.last()
        fail.(entity, nil, "two `keep_focus` name the list #{inspect(name)}.")

      nil ->
        :ok
    end

    %{keeps: keeps, source: Pyro.KeepFocus.source(keeps, "." <> root_class)}
  end

  # + and − on a zoom (`Pyro.ZoomKeys`): `zoom_keys prop do ... end`, any
  # number, one generated module.
  defp zooms!([], _parts, _props, _events, _ctx), do: nil

  defp zooms!(entities, parts, props, events, ctx) do
    fail = fn entity, field, why ->
      Error.raise!(
        code: :invalid_zoom_keys,
        module: ctx.module,
        path: [:component, :zoom_keys, entity.name],
        location:
          if(field,
            do: Error.property_location(entity, field),
            else: Error.entity_location(entity)
          ),
        why: why
      )
    end

    sel = &~s([data-part~="#{Names.kebab(&1)}"])

    zooms =
      Enum.map(entities, fn z ->
        label = "`zoom_keys #{inspect(z.name)}`"

        levels =
          case Enum.find(props, &(&1.name == z.name)) do
            %IR.Prop{type: {:enum, values}} ->
              values

            _ ->
              fail.(
                z,
                nil,
                "#{label} names #{inspect(z.name)}, which is not an enum prop (its levels, from the finest to the coarsest)."
              )
          end

        event = z.event || z.name

        unless Enum.any?(
                 events,
                 &(&1.name == event and &1.detail == [{z.name, {:enum, levels}}])
               ),
               do:
                 fail.(
                   z,
                   if(z.event, do: :event),
                   "#{label} sends #{inspect(event)}, which the component does not declare with `detail: [#{z.name}: #{inspect({:enum, levels})}]`."
                 )

        for item <- z.items, not part?(parts, item) do
          fail.(
            z,
            :items,
            "#{label} names the item #{inspect(item)}, which is not a part of the template."
          )
        end

        %{
          name: z.name,
          fun: Pyro.ZoomKeys.fun(z.name),
          prop: z.name,
          event: event,
          levels: Enum.map(levels, &Atom.to_string/1),
          items: Enum.map_join(z.items, ", ", sel)
        }
      end)

    case Enum.frequencies_by(entities, & &1.name) |> Enum.find(fn {_, n} -> n > 1 end) do
      {name, _} ->
        entity = entities |> Enum.filter(&(&1.name == name)) |> List.last()
        fail.(entity, nil, "two `zoom_keys` name the prop #{inspect(name)}.")

      nil ->
        :ok
    end

    %{zooms: zooms, source: Pyro.ZoomKeys.source(zooms)}
  end

  # The days to load near an end of an axis (`Pyro.ScrollRange`):
  # `scroll_range event do ... end`, any number, one generated module, which
  # calls `Pyro.Dates`.
  defp ranges!([], _nodes, _parts, _events, _ctx), do: nil

  defp ranges!(entities, nodes, parts, events, ctx) do
    fail = fn entity, field, why ->
      Error.raise!(
        code: :invalid_scroll_range,
        module: ctx.module,
        path: [:component, :scroll_range, entity.name],
        location:
          if(field,
            do: Error.property_location(entity, field),
            else: Error.entity_location(entity)
          ),
        why: why
      )
    end

    ranges =
      Enum.map(entities, fn r ->
        label = "`scroll_range #{inspect(r.name)}`"

        unless Enum.any?(
                 events,
                 &(&1.name == r.name and Enum.sort(&1.detail) == [end: :string, start: :string])
               ),
               do:
                 fail.(
                   r,
                   nil,
                   "#{label} sends #{inspect(r.name)}, which the component does not declare with `detail: [start: :string, end: :string]`."
                 )

        unless part?(parts, r.on),
          do:
            fail.(
              r,
              :on,
              "#{label} is `on` #{inspect(r.on)}, which is not a part of the template."
            )

        Template.walk(nodes, fn
          %Element{part: part, attrs: attrs} when part == r.on ->
            names = Enum.map(attrs, & &1.name)

            for a <- ~w(data-start data-px), a not in names do
              fail.(
                r,
                :on,
                "#{label} reads `#{a}` of the part #{inspect(r.on)}, which does not set it: give it `data-start` (the ISO day at its start edge) and `data-px` (the width of a day in pixels)."
              )
            end

          _ ->
            :ok
        end)

        %{
          name: r.name,
          fun: Pyro.ScrollRange.fun(r.name),
          on: r.on,
          margin: r.margin,
          debounce: r.debounce
        }
      end)

    case Enum.frequencies_by(entities, & &1.on) |> Enum.find(fn {_, n} -> n > 1 end) do
      {on, _} ->
        entity = entities |> Enum.filter(&(&1.on == on)) |> List.last()
        fail.(entity, :on, "two `scroll_range` are `on` the part #{inspect(on)}.")

      nil ->
        :ok
    end

    %{ranges: ranges, source: Pyro.ScrollRange.source(ranges, Names.kebab(ctx.name))}
  end

  # A date-time input with a canonical value (`Pyro.Zoned`): one per
  # component, a hidden input and a `datetime-local` control.
  defp zoned!([], _nodes, _props, _events, _ctx), do: nil

  defp zoned!([z | rest], nodes, props, events, ctx) do
    label = "`zoned #{inspect(z.name)}`"

    case rest do
      [] ->
        :ok

      [other | _] ->
        zoned_fail!(other, nil, "a component has one `zoned`; #{label} is the first.", ctx)
    end

    zoned_hidden!(z, zoned_element(nodes, z.name), label, ctx)
    zoned_control!(z, zoned_element(nodes, z.control), label, ctx)
    zoned_props!(z, props, label, ctx)
    emits = Enum.map(z.emit, &zoned_emit!(z, &1, events, label, ctx))

    %{
      name: z.name,
      control: z.control,
      value: z.value,
      time_zone: z.time_zone,
      kind: z.kind,
      emits: emits,
      source: Pyro.Zoned.source()
    }
  end

  defp zoned_fail!(entity, field, why, ctx) do
    location =
      if field, do: Error.property_location(entity, field), else: Error.entity_location(entity)

    Error.raise!(
      code: :invalid_zoned,
      module: ctx.module,
      path: [:component, :zoned, entity.name],
      location: location,
      why: why
    )
  end

  defp zoned_element(nodes, part) do
    Template.reduce(nodes, nil, fn
      %Element{part: ^part} = el, nil -> el
      _, acc -> acc
    end)
  end

  defp input_type(%Element{attrs: attrs}) do
    Enum.find_value(attrs, fn
      %Attr{name: "type", value: {:string, t}} -> t
      _ -> nil
    end)
  end

  defp zoned_hidden!(z, %Element{tag: "input"} = el, label, ctx) do
    unless input_type(el) == "hidden",
      do:
        zoned_fail!(
          z,
          nil,
          "#{label} names the part #{inspect(z.name)}, which is not an `<input type=\"hidden\">`.",
          ctx
        )
  end

  defp zoned_hidden!(z, _el, label, ctx),
    do:
      zoned_fail!(
        z,
        nil,
        "#{label} names #{inspect(z.name)}, which is not an `<input>` part of the template.",
        ctx
      )

  defp zoned_control!(z, %Element{tag: "input"} = el, label, ctx) do
    control = "#{label}'s control #{inspect(z.control)}"

    unless input_type(el) == "datetime-local",
      do: zoned_fail!(z, :control, "#{control} is not an `<input type=\"datetime-local\">`.", ctx)

    for %Attr{name: name} <- el.attrs, name in ~w(name value) do
      zoned_fail!(
        z,
        :control,
        "#{control} sets `#{name}`, which the hidden input #{inspect(z.name)} carries: the control shows the wall time.",
        ctx
      )
    end

    # LiveView leaves the control to the hook (`phx-update="ignore"`),
    # which needs an id: its own, or the one of its `field`.
    unless z.control in ctx.fields or Enum.any?(el.attrs, &(&1.name == "id")),
      do:
        zoned_fail!(
          z,
          :control,
          "#{control} has no `id`: give it `id={id_of(#{inspect(z.control)})}`.",
          ctx
        )

    for {native, _} <- el.on, native in ~w(input change) do
      zoned_fail!(
        z,
        :control,
        "#{control} binds `#{native}`, which `zoned` sends: list the event in `emit`.",
        ctx
      )
    end
  end

  defp zoned_control!(z, _el, label, ctx),
    do:
      zoned_fail!(
        z,
        :control,
        "#{label}'s control #{inspect(z.control)} is not an `<input>` part of the template.",
        ctx
      )

  defp zoned_props!(z, props, label, ctx) do
    prop = fn name -> Enum.find(props, &(&1.name == name)) end

    for {field, name} <- [value: z.value, time_zone: z.time_zone],
        name != nil,
        not match?(%IR.Prop{type: :string}, prop.(name)) do
      zoned_fail!(
        z,
        field,
        "#{label}'s `#{field}` names #{inspect(name)}, which is not a string prop.",
        ctx
      )
    end

    case z.kind && {:kind, prop.(z.kind)} do
      nil ->
        :ok

      {:kind, %IR.Prop{type: {:enum, values}}} ->
        unless :naive in values,
          do:
            zoned_fail!(
              z,
              :kind,
              "#{label}'s `kind` #{inspect(z.kind)} has no value `:naive`.",
              ctx
            )

      _ ->
        zoned_fail!(
          z,
          :kind,
          "#{label}'s `kind` names #{inspect(z.kind)}, which is not an enum prop.",
          ctx
        )
    end
  end

  defp zoned_emit!(z, event, events, label, ctx) do
    unless event in [:input, :change],
      do:
        zoned_fail!(
          z,
          :emit,
          "#{label} sends `:input` and `:change`, not #{inspect(event)}.",
          ctx
        )

    unless Enum.any?(events, &(&1.name == event and &1.detail == [value: :string])),
      do:
        zoned_fail!(
          z,
          :emit,
          "#{label} sends #{inspect(event)}, which the component does not declare with `detail: [value: :string]`.",
          ctx
        )

    %{event: event, native: Pyro.Zoned.native(event)}
  end

  defp toggles!([], _t, _root_class, _ctx), do: nil

  defp toggles!(entities, t, root_class, ctx) do
    toggles = Enum.map(entities, &toggle!(&1, t, root_class, ctx))

    case toggles |> Enum.group_by(& &1.on) |> Enum.find(fn {_, l} -> length(l) > 1 end) do
      {on, _} ->
        entity = entities |> Enum.filter(&(&1.on == on)) |> List.last()
        toggle_error!(entity, :on, "two popovers or disclosures are `on` #{inspect(on)}.", ctx)

      nil ->
        :ok
    end

    %{toggles: toggles, source: Pyro.Toggle.source(toggles, "." <> root_class)}
  end

  defp toggle_error!(entity, field, why, ctx, fix \\ nil) do
    {code, kind} =
      case entity do
        %D.Popover{} -> {:invalid_popover, :popover}
        %D.Disclosure{} -> {:invalid_disclosure, :disclosure}
      end

    Error.raise!(
      code: code,
      module: ctx.module,
      path: [:component, kind],
      location:
        if(field, do: Error.property_location(entity, field), else: Error.entity_location(entity)),
      why: why,
      fix: fix
    )
  end

  defp toggle!(entity, t, _root_class, ctx) do
    {kind, label} =
      case entity do
        %D.Popover{} -> {:popover, "`popover`"}
        %D.Disclosure{} -> {:disclosure, "`disclosure`"}
      end

    on = entity.on

    elements =
      if on == :root,
        do: t.roots,
        else:
          Template.reduce(t.nodes, [], fn
            %Element{part: ^on} = el, acc -> [el | acc]
            _, acc -> acc
          end)

    if elements == [] do
      toggle_error!(
        entity,
        :on,
        "#{label} is `on` #{inspect(on)}, which is not an element's part in the template.",
        ctx
      )
    end

    case kind do
      :popover ->
        unless Enum.all?(elements, fn el -> Enum.any?(el.attrs, &(&1.name == "popover")) end) do
          toggle_error!(
            entity,
            :on,
            "#{label} is `on` #{inspect(on)}, which has no `popover` attribute.",
            ctx,
            ~s|add `popover="auto"` (or "manual") to #{inspect(on)}.|
          )
        end

      :disclosure ->
        case Enum.find(elements, &(&1.tag != "details")) do
          nil ->
            :ok

          el ->
            toggle_error!(
              entity,
              :on,
              "#{label} is `on` #{inspect(on)}, a `<#{el.tag}>`; only a `<details>` is a disclosure.",
              ctx
            )
        end
    end

    if entity.open do
      case Enum.find(t.props, &(&1.name == entity.open)) do
        %IR.Prop{type: :boolean} ->
          :ok

        _ ->
          toggle_error!(
            entity,
            :open,
            "#{label} reads `open` from #{inspect(entity.open)}, which is not a boolean prop.",
            ctx,
            "declare `prop #{inspect(entity.open)}, :boolean`, or name another with `open:`."
          )
      end
    end

    {event, detail} =
      case kind do
        :popover -> {entity.dismiss, []}
        :disclosure -> {entity.toggle, [open: :boolean]}
      end

    field = if kind == :popover, do: :dismiss, else: :toggle

    if event do
      case Enum.find(t.events, &(&1.name == event and not &1.native)) do
        %IR.Event{detail: d} when d == detail or (detail == [] and d == nil) ->
          :ok

        _ ->
          toggle_error!(
            entity,
            field,
            "#{label} sends #{inspect(event)}, which the component does not declare with the detail `#{inspect(detail)}`.",
            ctx,
            "declare `event #{inspect(event)}#{if detail == [], do: "", else: ", detail: #{inspect(detail)}"}`."
          )
      end
    end

    trigger = Map.get(entity, :trigger)

    if trigger && not part?(t.parts, trigger) do
      toggle_error!(
        entity,
        :trigger,
        "#{label} names the trigger #{inspect(trigger)}, which is not a part of the template.",
        ctx
      )
    end

    sel = &~s([data-part~="#{Names.kebab(&1)}"])

    %{
      kind: kind,
      on: on,
      fun: Atom.to_string(kind) <> Names.pascal(if on == :root, do: :root, else: on),
      selector: if(on == :root, do: nil, else: sel.(on)),
      open: entity.open,
      dismiss: if(kind == :popover, do: entity.dismiss),
      toggle: if(kind == :disclosure, do: entity.toggle),
      trigger: trigger && sel.(trigger)
    }
  end

  # Active options by `aria-activedescendant` (`Pyro.ActiveDescendant`):
  # `active_descendant list do ... end`, any number, one generated module.
  defp actives!([], _parts, _events, _root_class, _ctx), do: nil

  defp actives!(entities, parts, events, root_class, ctx) do
    actives = Enum.map(entities, &active!(&1, parts, events, ctx))

    case actives |> Enum.group_by(& &1.name) |> Enum.find(fn {_, l} -> length(l) > 1 end) do
      {name, _} ->
        entity = entities |> Enum.filter(&(&1.name == name)) |> List.last()
        active_error!(entity, nil, "two active descendants name the list #{inspect(name)}.", ctx)

      nil ->
        :ok
    end

    %{actives: actives, source: Pyro.ActiveDescendant.source(actives, "." <> root_class)}
  end

  defp active_error!(entity, field, why, ctx, fix \\ nil) do
    Error.raise!(
      code: :invalid_active_descendant,
      module: ctx.module,
      path: [:component, :active_descendant, entity.name],
      location:
        if(field, do: Error.property_location(entity, field), else: Error.entity_location(entity)),
      why: why,
      fix: fix
    )
  end

  defp active!(%D.ActiveDescendant{} = a, parts, events, ctx) do
    label = "`active_descendant #{inspect(a.name)}`"

    for field <- [:name, :control, :options, :filter],
        name = Map.get(a, field),
        not part?(parts, name) do
      active_error!(
        a,
        if(field == :name, do: nil, else: field),
        "#{label} names #{inspect(name)}#{if field == :name, do: "", else: " as `#{field}`"}, which is not a part of the template.",
        ctx
      )
    end

    for field <- [:empty], name = Map.get(a, field), not part?(parts, name) do
      active_error!(
        a,
        field,
        "#{label} names #{inspect(name)} as `#{field}`, which is not a part of the template.",
        ctx
      )
    end

    action? = Map.get(Map.get(ctx, :action_args, %{}), a.choose) != nil

    if a.choose && action? do
      case Map.fetch!(ctx.action_args, a.choose) do
        [{_, :string}] ->
          :ok

        _ ->
          active_error!(
            a,
            :choose,
            "#{label} runs the action #{inspect(a.choose)} with the option's value, so the action takes one string: `arg :id, :string`.",
            ctx
          )
      end
    end

    if a.choose && !action? do
      case Enum.find(events, &(&1.name == a.choose and not &1.native)) do
        nil ->
          active_error!(
            a,
            :choose,
            "#{label} sends #{inspect(a.choose)}, which the component does not declare.",
            ctx,
            "declare `event #{inspect(a.choose)}, detail: [id: :string]`."
          )

        %{detail: detail} when detail != [id: :string] ->
          active_error!(
            a,
            :choose,
            "#{label} sends #{inspect(a.choose)} with the detail `[id: :string]`, but the event declares `#{inspect(detail)}`.",
            ctx
          )

        _ ->
          :ok
      end
    end

    sel = &~s([data-part~="#{Names.kebab(&1)}"])
    control = a.control || a.name

    %{
      name: a.name,
      fun: Names.camel(a.name),
      list: sel.(a.name),
      control: control,
      control_selector: sel.(control),
      options: if(a.options, do: sel.(a.options), else: ~s([role="option"])),
      wrap: a.wrap,
      page: a.page,
      reset: a.reset,
      typeahead: a.typeahead,
      filter: a.filter && sel.(a.filter),
      filter_part: a.filter,
      choose: a.choose,
      choose_action: a.choose != nil and action?,
      empty: a.empty && sel.(a.empty),
      selection_follows: a.selection_follows
    }
  end

  # Roving focus (`Pyro.Roving`): `roving name do ... end`, any number. One
  # generated module runs them all.
  defp rovings!([], _parts, _slots, _events, _root_class, _ctx), do: nil

  defp rovings!(entities, parts, slots, events, root_class, ctx) do
    rovings = Enum.map(entities, &roving!(&1, parts, slots, events, root_class, ctx))

    case rovings |> Enum.group_by(& &1.name) |> Enum.find(fn {_, l} -> length(l) > 1 end) do
      {name, _} ->
        entity = entities |> Enum.filter(&(&1.name == name)) |> List.last()
        roving_error!(entity, nil, "two rovings are named #{inspect(name)}.", ctx)

      nil ->
        :ok
    end

    %{rovings: rovings, source: Pyro.Roving.source(rovings, "." <> root_class)}
  end

  defp roving_error!(entity, field, why, ctx, fix \\ nil) do
    Error.raise!(
      code: :invalid_roving,
      module: ctx.module,
      path: [:component, :roving, if(is_atom(entity.name), do: entity.name, else: :roving)],
      location:
        if(field, do: Error.property_location(entity, field), else: Error.entity_location(entity)),
      why: why,
      fix: fix
    )
  end

  @roving_form """
  roving :items do
    on :list
    items :item
  end
  """

  defp roving!(%D.Roving{name: {:__keyword__, opts}} = r, _parts, _slots, _events, _rc, ctx),
    do:
      roving_error!(
        r,
        nil,
        "`roving` takes a name and a block now, not the keyword list #{inspect(opts)}.",
        ctx,
        "write it as\n\n" <>
          @roving_form <>
          "\n(`activate: :click` is `click_on_focus true` now)."
      )

  defp roving!(%D.Roving{name: name} = r, _parts, _slots, _events, _rc, ctx)
       when not is_atom(name),
       do: roving_error!(r, nil, "`roving` takes a name, an atom, not #{inspect(name)}.", ctx)

  defp roving!(%D.Roving{} = r, parts, slots, events, root_class, ctx) do
    label = "`roving #{inspect(r.name)}`"
    fail = fn field, why -> roving_error!(r, field, why, ctx) end
    items = List.wrap(r.items)

    member =
      case items do
        [one] -> Enum.find(slots, &(&1.name == one and &1.member))
        _ -> nil
      end

    for name <- [r.on | items],
        name not in [:root, :focusable],
        member == nil or name != member.name,
        not part?(parts, name) do
      fail.(
        if(name == r.on, do: :on, else: :items),
        "#{label} names #{inspect(name)}, which is not a part of the template."
      )
    end

    if :focusable in items and length(items) > 1,
      do: fail.(:items, "#{label} takes `items :focusable` alone, not with parts.")

    {layout, columns} =
      case r.layout do
        {:grid, n} when is_integer(n) and n > 0 ->
          {:grid, n}

        layout when is_atom(layout) ->
          if layout in Pyro.Roving.layouts(),
            do: {layout, nil},
            else:
              fail.(
                :layout,
                "#{label} takes a `layout` of #{Enum.map_join(Pyro.Roving.layouts(), ", ", &inspect/1)} or `{:grid, n}`, not #{inspect(layout)}."
              )

        other ->
          fail.(
            :layout,
            "#{label} takes a `layout` of #{Enum.map_join(Pyro.Roving.layouts(), ", ", &inspect/1)} or `{:grid, n}`, not #{inspect(other)}."
          )
      end

    if r.orientation != :auto and layout != :list,
      do:
        fail.(
          :orientation,
          "#{label}'s `orientation` is for a `:list`, not a #{inspect(layout)}."
        )

    if r.page && layout not in [:list, :cells],
      do:
        fail.(:page, "#{label}'s `page` is for a `:list` or `:cells`, not a #{inspect(layout)}.")

    if r.expand && layout != :tree,
      do: fail.(:expand, "#{label}'s `expand` is for a `:tree`, not a #{inspect(layout)}.")

    if r.past_edge && layout not in [:list, :grid],
      do:
        fail.(
          :past_edge,
          "#{label}'s `past_edge` is for a `:list` or a `:grid`, not a #{inspect(layout)}."
        )

    if r.past_edge && not r.tab_stop,
      do:
        fail.(
          :past_edge,
          "#{label}'s `past_edge` needs `tab_stop true`: the caller's render moves the tab stop and the focus to the current item."
        )

    event = fn field, name ->
      case Enum.find(events, &(&1.name == name and not &1.native)) do
        nil ->
          roving_error!(
            r,
            field,
            "#{label} sends #{inspect(name)} as `#{field}`, which the component does not declare.",
            ctx,
            "declare `event #{inspect(name)}, detail: [...]`."
          )

        e ->
          e
      end
    end

    detail! = fn field, name, want ->
      e = event.(field, name)

      if Enum.sort(Keyword.keys(e.detail)) != Enum.sort(Keyword.keys(want)),
        do:
          roving_error!(
            r,
            field,
            "#{label} sends #{inspect(name)} with the detail `#{inspect(want)}`, but the event declares `#{inspect(e.detail)}`.",
            ctx,
            "declare its detail as `#{inspect(want)}`."
          )
    end

    if r.activate, do: detail!.(:activate, r.activate, id: :string)
    if r.expand, do: detail!.(:expand, r.expand, id: :string, expanded: :boolean)

    past_edge =
      if r.past_edge do
        case event.(:past_edge, r.past_edge).detail do
          [] ->
            {r.past_edge, nil}

          [{key, :string}] ->
            {r.past_edge, key}

          detail ->
            roving_error!(
              r,
              :past_edge,
              "#{label} sends #{inspect(r.past_edge)} with no detail or one ISO day, but the event declares `#{inspect(detail)}`.",
              ctx,
              "declare its detail as `[]`, or as one `:string` key such as `[date: :string]`, whose `data-date` the items carry."
            )
        end
      end

    sel = &~s([data-part~="#{Names.kebab(&1)}"])

    selector =
      cond do
        items == [:focusable] -> Pyro.Roving.focusable()
        member -> "." <> component_ir(member.member).root_class
        true -> Enum.map_join(items, ", ", sel)
      end

    %{
      name: r.name,
      fun: Names.camel(r.name),
      on: r.on,
      on_selector: if(r.on == :root, do: "." <> root_class, else: sel.(r.on)),
      items: selector,
      layout: layout,
      columns: columns,
      orientation: r.orientation,
      wrap: r.wrap,
      page: r.page,
      tab_stop: r.tab_stop,
      typeahead: r.typeahead,
      click_on_focus: r.click_on_focus,
      activate: r.activate,
      expand: r.expand,
      past_edge: past_edge
    }
  end

  # Reordering (`Pyro.Reorder`): `reorder name do ... end`, any number. Each
  # names parts for its items, their handles, the groups and the status, an
  # event that the controller sends with `id`, `target` and `position` (and
  # `group`), and maybe a `presence`. One generated module runs them all.
  defp reorders!([], _env, _ctx), do: nil

  defp reorders!(entities, env, ctx) do
    reorders = Enum.map(entities, &reorder!(&1, env, ctx))

    case reorders |> Enum.group_by(& &1.name) |> Enum.find(fn {_, l} -> length(l) > 1 end) do
      {name, _} ->
        entity = entities |> Enum.filter(&(&1.name == name)) |> List.last()
        reorder_error!(entity, nil, "two reorders are named #{inspect(name)}.", ctx)

      nil ->
        :ok
    end

    source =
      Pyro.Reorder.source(
        root_class: env.root_class,
        reorders: Enum.map(reorders, & &1.config)
      )

    %{reorders: Enum.map(reorders, &Map.delete(&1, :config)), source: source}
  end

  defp reorder_error!(entity, field, why, ctx, fix \\ nil) do
    Error.raise!(
      code: :invalid_reorder,
      module: ctx.module,
      path: [:component, :reorder, if(is_atom(entity.name), do: entity.name, else: :reorder)],
      location:
        if(field, do: Error.property_location(entity, field), else: Error.entity_location(entity)),
      why: why,
      fix: fix
    )
  end

  @reorder_form """
  reorder :items do
    items :item
    handle :handle
    emit :move
  end
  """

  defp reorder!(%D.Reorder{name: {:__keyword__, opts}} = r, _env, ctx),
    do:
      reorder_error!(
        r,
        nil,
        "`reorder` takes a name and a block now, not the keyword list #{inspect(opts)}.",
        ctx,
        "write it as\n\n" <> @reorder_form
      )

  defp reorder!(%D.Reorder{name: name} = r, _env, ctx) when not is_atom(name),
    do: reorder_error!(r, nil, "`reorder` takes a name, an atom, not #{inspect(name)}.", ctx)

  defp reorder!(%D.Reorder{} = r, env, ctx) do
    fail = fn field, why -> reorder_error!(r, field, why, ctx) end
    label = "`reorder #{inspect(r.name)}`"

    for key <- [:items, :handle, :emit], Map.get(r, key) == nil do
      reorder_error!(r, nil, "#{label} needs `#{key}`.", ctx, "add `#{key} :name` to its block.")
    end

    if r.rows && r.groups == nil,
      do: fail.(:rows, "#{label} has `rows` without `groups`: the rows hold the groups.")

    for key <- [:items, :handle, :groups, :rows, :status],
        name = Map.get(r, key),
        not part?(env.parts, name) do
      reorder_error!(
        r,
        key,
        "#{label} names #{inspect(name)} as `#{key}`, which is not a part of the template.",
        ctx,
        nil
      )
    end

    handle = Enum.find(env.parts, &(&1.name == r.handle))

    if handle.tag != "button",
      do:
        fail.(
          :handle,
          "#{label}'s handle #{inspect(r.handle)} is a `<#{handle.tag}>`, not a `<button>`: the keyboard moves from it."
        )

    if r.status && not role_status?(env.nodes, r.status),
      do:
        fail.(
          :status,
          "#{label}'s status #{inspect(r.status)} has no `role=\"status\"`, so its messages are not announced."
        )

    if r.axis not in [:x, :y],
      do: fail.(:axis, "#{label} takes `axis :x` or `axis :y`, not #{inspect(r.axis)}.")

    if r.drag not in [:handle, :item] and not part?(env.parts, r.drag),
      do:
        fail.(
          :drag,
          "#{label} takes `drag :handle`, `drag :item` or a part of the item, and #{inspect(r.drag)} is not a part of the template."
        )

    if r.nest && r.groups,
      do:
        fail.(
          :nest,
          "#{label} takes `nest` or `groups`, not both: a tree has no lists to move between."
        )

    keys =
      [:id, :target, :position] ++
        if(r.groups, do: [:group], else: []) ++ if(r.rows, do: [:row], else: [])

    reorder_event!(r, :emit, r.emit, keys, env, label, ctx)

    presence = r.presence && presence!(r, r.presence, env, label, ctx)

    runs_in_controller!(r, env, label, ctx)

    sel = &~s([data-part~="#{Names.kebab(&1)}"])

    config = %{
      items: sel.(r.items),
      handle: sel.(r.handle),
      groups: r.groups && sel.(r.groups),
      rows: r.rows && sel.(r.rows),
      status: r.status && sel.(r.status),
      axis: Atom.to_string(r.axis),
      event: Names.kebab(r.emit),
      drag: if(r.drag in [:handle, :item], do: Atom.to_string(r.drag), else: sel.(r.drag)),
      nest: r.nest == true,
      presence:
        presence &&
          %{
            prop: Names.camel(presence.prop),
            pickUp: Names.kebab(presence.pick_up),
            putDown: Names.kebab(presence.put_down),
            dropTarget: presence.drop_target && Names.kebab(presence.drop_target)
          }
    }

    %{
      name: r.name,
      items: r.items,
      handle: r.handle,
      emit: r.emit,
      groups: r.groups,
      rows: r.rows,
      presence: presence,
      config: config
    }
  end

  # The generated module runs beside the controller: it sends the
  # controller's events, and both targets call `reorderMount`,
  # `reorderUpdate` and `reorderUnmount` around the controller's own
  # `mount`, `update` and `unmount`, so the controller does not.
  defp runs_in_controller!(entity, %{controller: controller}, label, ctx) do
    {kind, prefix} =
      case entity do
        %D.Motion{} -> {:motion, "motion"}
        _ -> {:reorder, "reorder"}
      end

    fail = fn why, fix ->
      if kind == :motion,
        do: motion_error!(entity, nil, why, ctx, fix),
        else: reorder_error!(entity, nil, why, ctx, fix)
    end

    calls = Enum.map(~w(Mount Update Unmount), &(prefix <> &1))

    cond do
      controller == nil ->
        fail.(
          "#{label} runs in the controller, and the component has none.",
          "declare `controller \"x.ts\"`, which may export no function: the generated code calls #{Enum.map_join(calls, ", ", &"`#{&1}`")} itself."
        )

      called = Enum.find(calls, &String.contains?(controller.source, &1 <> "(")) ->
        fail.(
          "#{controller.path} calls `#{called}`, which the generated code calls itself, around the controller's `mount`, `update` and `unmount`.",
          "remove the calls of #{Enum.map_join(calls, ", ", &"`#{&1}`")} and their import."
        )

      true ->
        :ok
    end
  end

  # An event that a reorder sends: declared, with exactly these keys, and in
  # the controller's `emits:`.
  defp reorder_event!(r, field, name, keys, env, label, ctx),
    do: sent_event!(field, name, keys, env, label, &reorder_error!(r, field, &1, ctx, &2))

  # An event that the controller sends: declared, with exactly these keys,
  # and in its `emits:`. `fail` raises with a reason and a fix.
  defp sent_event!(field, name, keys, env, label, fail) do
    event = Enum.find(env.events, &(&1.name == name and not &1.native))
    shown = fn keys -> "`{" <> Enum.map_join(keys, ", ", &Atom.to_string/1) <> "}`" end

    cond do
      event == nil ->
        fail.(
          "#{label} sends #{inspect(name)} as `#{field}`, which the component does not declare.",
          "declare `event #{inspect(name)}, detail: [...]` with #{shown.(keys)}."
        )

      Enum.sort(Keyword.keys(event.detail)) != Enum.sort(keys) ->
        fail.(
          "#{label} sends #{inspect(name)} with the detail #{shown.(keys)}, but the event declares #{shown.(Keyword.keys(event.detail))}.",
          "declare its detail as `#{event_detail_doc(keys)}`."
        )

      env.controller != nil and name not in env.controller.emits ->
        fail.(
          "#{label} sends #{inspect(name)} from the controller, whose `emits:` does not list it.",
          "add #{inspect(name)} to the controller's `emits:`."
        )

      true ->
        :ok
    end
  end

  defp event_detail_doc(keys) do
    Enum.map_join(keys, ", ", fn
      :id -> "id: :string"
      :target -> "target: {:optional, :string}"
      :position -> "position: {:enum, [:before, :after, :last]}"
      :group -> "group: {:optional, :string}"
      :row -> "row: {:optional, :string}"
      :start -> "start: :string"
      :end -> "end: :string"
    end)
  end

  # `presence prop do ... end`, in a `reorder` or a `range`: a boolean prop
  # that turns it on, the props of the other users' moves, and the events
  # that the controller sends. A reorder's items move by its `emit` and
  # drop between items; a range's move by `move` and drop on a new start
  # and end.
  defp presence!(owner, %D.Presence{} = p, env, label, ctx) do
    range? = match?(%D.Range{}, owner)

    fail = fn field, why, fix ->
      Error.raise!(
        code: if(range?, do: :invalid_declaration, else: :invalid_reorder),
        module: ctx.module,
        path: [:component, if(range?, do: :range, else: :reorder), owner.name, :presence],
        location:
          if(field, do: Error.property_location(p, field), else: Error.entity_location(p)),
        why: why,
        fix: fix
      )
    end

    label = "#{label}'s `presence`"
    prop = fn name -> Enum.find(env.props, &(&1.name == name)) end

    case prop.(p.prop) do
      %IR.Prop{type: :boolean, default: d} when d in [nil, false] ->
        :ok

      _ ->
        fail.(
          :prop,
          "#{label} is turned on by #{inspect(p.prop)}, which is not a boolean prop with the default false.",
          "declare `prop #{inspect(p.prop)}, :boolean, default: false, doc: \"...\"`."
        )
    end

    required = if(range?, do: [:move], else: []) ++ [:moving, :pick_up, :put_down]

    for key <- required, Map.get(p, key) == nil do
      fail.(nil, "#{label} needs `#{key}`.", "add `#{key} :name` to its block.")
    end

    if p.move != nil and not range?,
      do:
        fail.(
          :move,
          "#{label} names `move`, but a reorder's items move by its `emit`.",
          "remove `move` from the block."
        )

    user = {:map, [id: :string, name: :string, initials: :string]}

    moving = [id: :string, user: user]

    drops =
      if range? do
        [id: :string, start: :string, end: :string, user: user]
      else
        [id: :string, target: :string, position: :position, user: user] ++
          if(owner.groups, do: [group: :string], else: []) ++
          if(owner.rows, do: [row: :string], else: [])
      end

    for {field, fields} <- [moving: moving, drops: drops],
        name = Map.get(p, field),
        not records?(prop.(name), fields) do
      fail.(
        field,
        "#{label} reads #{inspect(name)} as `#{field}`, which is not a prop of type #{show_records(fields)}.",
        "declare `prop #{inspect(name)}, {:list, {:map, [...]}}, default: []` with these fields."
      )
    end

    case p.label && prop.(p.label) do
      nil when p.label == nil ->
        :ok

      %IR.Prop{type: t} when t == :string or t == {:optional, :string} ->
        :ok

      _ ->
        fail.(
          :label,
          "#{label} shows #{inspect(p.label)} as `label`, which is not a string prop.",
          "declare `prop #{inspect(p.label)}, :string, doc: \"...\"`."
        )
    end

    places =
      if range? do
        [move: [:id, :start, :end], drop_target: [:id, :start, :end]]
      else
        group =
          if(owner.groups, do: [:group], else: []) ++ if(owner.rows, do: [:row], else: [])

        [drop_target: [:id, :target, :position] ++ group]
      end

    for {field, keys} <- [pick_up: [:id], put_down: [:id]] ++ places,
        name = Map.get(p, field) do
      sent_event!(field, name, keys, env, label, &fail.(field, &1, &2))
    end

    Map.merge(if(range?, do: %{move: p.move}, else: %{}), %{
      prop: p.prop,
      moving: p.moving,
      drops: p.drops,
      pick_up: p.pick_up,
      put_down: p.put_down,
      drop_target: p.drop_target,
      label: p.label
    })
  end

  # A list of maps with at least these fields: `:string` is a string (maybe
  # optional), `:position` an enum of places, `:scalar` a string or a
  # number, a map its fields.
  defp records?(%IR.Prop{type: {:list, {:map, have}}}, fields), do: fields?(have, fields)
  defp records?(_, _), do: false

  defp fields?(have, fields) do
    Enum.all?(fields, fn {k, want} ->
      case Keyword.fetch(have, k) do
        {:ok, {:optional, t}} -> field?(t, want)
        {:ok, t} -> field?(t, want)
        :error -> false
      end
    end)
  end

  defp field?(t, :string), do: t in [:string, :id]
  defp field?(t, :scalar), do: t in [:string, :id, :integer, :float]
  defp field?({:enum, values}, :position), do: values -- [:before, :after, :last] == []
  defp field?({:map, have}, {:map, fields}), do: fields?(have, fields)
  defp field?(_, _), do: false

  defp show_records(fields), do: "`{:list, {:map, [#{show_fields(fields)}]}}`"

  defp show_fields(fields) do
    Enum.map_join(fields, ", ", fn
      {k, :string} -> "#{k}: :string"
      {k, :scalar} -> "#{k}: :integer"
      {k, :position} -> "#{k}: {:enum, [:before, :after, :last]}"
      {k, {:map, f}} -> "#{k}: {:map, [#{show_fields(f)}]}"
    end)
  end

  defp part?(parts, name), do: is_atom(name) and Enum.any?(parts, &(&1.name == name))

  defp role_status?(nodes, part) do
    Template.reduce(nodes, false, fn
      %Element{part: ^part, attrs: attrs}, acc ->
        acc or Enum.any?(attrs, &match?(%Attr{name: "role", value: {:string, "status"}}, &1))

      _, acc ->
        acc
    end)
  end

  # Motion (`Pyro.Motion`): `motion name do ... end`, any number, each over
  # the items of a part, measured in `within`; its tokens are the design's.
  defp motions!([], _reorders, _parts, _props, _controller, _ctx), do: nil

  defp motions!(entities, reorders, parts, props, controller, ctx) do
    motions = Enum.map(entities, &motion!(&1, reorders, parts, props, controller, ctx))

    for {key, label} <- [name: "named", items: "over the items"],
        {value, [_, _ | _]} <- Enum.group_by(motions, &Map.fetch!(&1, key)) do
      entity = entities |> Enum.filter(&(Map.fetch!(&1, key) == value)) |> List.last()
      motion_error!(entity, nil, "two motions are #{label} #{inspect(value)}.", ctx)
    end

    %{
      motions: Enum.map(motions, &Map.drop(&1, [:config])),
      source:
        Pyro.Motion.source(Enum.map(motions, & &1.config),
          root_class: "#{ctx.design.prefix}-#{Names.kebab(ctx.name)}",
          file: Names.kebab(ctx.name),
          reorder?: reorders != []
        ),
      style: Pyro.Motion.style(motions)
    }
  end

  defp motion_error!(entity, field, why, ctx, fix \\ nil) do
    Error.raise!(
      code: :invalid_motion,
      module: ctx.module,
      path: [:component, :motion, Map.get(entity, :name, :motion)],
      location:
        if(field, do: Error.property_location(entity, field), else: Error.entity_location(entity)),
      why: why,
      fix: fix
    )
  end

  defp motion!(%D.Motion{} = m, reorders, parts, props, controller, ctx) do
    label = "`motion #{inspect(m.name)}`"
    fail = fn entity, field, why -> motion_error!(entity, field, why, ctx) end

    if m.items == nil,
      do: motion_error!(m, nil, "#{label} needs `items`.", ctx, "add `items :part` to its block.")

    if not part?(parts, m.items),
      do:
        fail.(
          m,
          :items,
          "#{label} names #{inspect(m.items)} as `items`, which is not a part of the template."
        )

    if m.within != :root and not part?(parts, m.within),
      do:
        fail.(
          m,
          :within,
          "#{label} measures `within` #{inspect(m.within)}, which is not a part of the template (or `:root`)."
        )

    if m.lift not in [:tilt, :raise, :none],
      do:
        fail.(
          m,
          :lift,
          "#{label} takes `lift :tilt`, `:raise` or `:none`, not #{inspect(m.lift)}."
        )

    if m.lift != :none and not token?(ctx.design, :shadow, :floating),
      do:
        fail.(
          m,
          :lift,
          "#{label}'s `lift #{inspect(m.lift)}` casts the design's floating shadow, which the design does not define."
        )

    token! = fn entity, field, kind, what ->
      value = Map.fetch!(entity, field)

      unless token?(ctx.design, kind, value) do
        known = ctx.design.scales |> Map.get(kind, []) |> Enum.map(&elem(&1, 0))

        motion_error!(
          entity,
          field,
          "#{label}'s `#{field} #{inspect(value)}` is not #{what} of the design (#{Enum.map_join(known, ", ", &":#{&1}")}).",
          ctx
        )
      end
    end

    if s = m.slide do
      token!.(s, :duration, :duration, "a duration")
      token!.(s, :easing, :easing, "an easing")
    end

    flash =
      if f = m.flash do
        if f.moved == nil,
          do:
            motion_error!(
              f,
              nil,
              "#{label}'s `flash` needs `moved`.",
              ctx,
              "add `moved :prop` to its block."
            )

        if not records?(Enum.find(props, &(&1.name == f.moved)), id: :string, at: :scalar),
          do:
            fail.(
              f,
              :moved,
              "#{label}'s `flash` reads #{inspect(f.moved)} as `moved`, which is not a prop of type `{:list, {:map, [id: :string, at: :integer]}}` (`at` a counter or a time)."
            )

        token!.(f, :duration, :duration, "a duration")

        if f.color not in Enum.map(ctx.design.roles, & &1.name),
          do:
            fail.(
              f,
              :color,
              "#{label}'s `flash` color #{inspect(f.color)} is not a color role of the design (#{Enum.map_join(ctx.design.roles, ", ", &":#{&1.name}")})."
            )

        %{moved: f.moved, duration: f.duration, color: f.color}
      end

    runs_in_controller!(m, %{controller: controller}, label, ctx)

    sel = &~s([data-part~="#{Names.kebab(&1)}"])
    reorder? = Enum.any?(reorders, &(&1.items == m.items))

    %{
      name: m.name,
      items: m.items,
      within: m.within,
      lift: m.lift,
      slide: m.slide && %{duration: m.slide.duration, easing: m.slide.easing},
      flash: flash,
      config: %{
        items: sel.(m.items),
        within: if(m.within == :root, do: nil, else: sel.(m.within)),
        slide: m.slide != nil,
        flash: flash && Names.camel(flash.moved),
        reorder: reorder?
      }
    }
  end

  defp token?(design, kind, name) when is_atom(name) do
    key = name |> Atom.to_string() |> String.replace("_", "-")
    design.scales |> Map.get(kind, []) |> Enum.any?(&(elem(&1, 0) in [key, Atom.to_string(name)]))
  end

  defp token?(_, _, _), do: false

  # The read-only guard: the boolean prop, and the component's own
  # checkboxes, radios and selects, each with a part (LiveView's hook finds
  # it by), and none binding the event that the guard takes.
  defp read_only!(nil, _nodes, _props, _ctx), do: nil

  defp read_only!(prop, nodes, props, ctx) do
    fail = fn why, fix ->
      Error.raise!(
        code: :invalid_guard,
        module: ctx.module,
        path: [:component, :read_only],
        location: Error.option_location(ctx.dsl, [:component], :read_only),
        why: why,
        fix: fix
      )
    end

    case Enum.find(props, &(&1.name == prop)) do
      %IR.Prop{type: :boolean} ->
        :ok

      nil ->
        fail.(
          "`read_only` names #{inspect(prop)}, which is not a prop.",
          "declare `prop #{inspect(prop)}, :boolean`."
        )

      p ->
        fail.(
          "`read_only` names #{inspect(prop)}, a prop of type #{inspect(p.type)}, not a boolean.",
          nil
        )
    end

    controls =
      Template.reduce(nodes, [], fn
        %Element{tag: "select"} = el, acc -> acc ++ [{el, true}]
        %Element{tag: "input"} = el, acc -> if check?(el), do: acc ++ [{el, false}], else: acc
        _, acc -> acc
      end)

    if controls == [],
      do:
        fail.(
          "`read_only #{inspect(prop)}` guards the checkboxes, radios and selects of the template, and it has none.",
          "remove `read_only`, or render the control."
        )

    for {el, select?} <- controls do
      what = if select?, do: "a `<select>`", else: "a checkbox or radio"

      if el.part == nil,
        do:
          fail.(
            "`read_only` guards #{what} without a `:part` (LiveView's hook finds it by its part).",
            "give it a `:part`."
          )

      guarded = if select?, do: ["keydown", "mousedown"], else: ["click"]

      for {native, _} <- el.on, native in guarded do
        fail.(
          "`read_only` guards the `#{native}` of the part #{inspect(el.part)}, which binds it itself.",
          "remove its `:on-#{native}`: the guard is generated."
        )
      end
    end

    %{
      prop: prop,
      controls:
        controls
        |> Enum.map(fn {el, select?} -> %{part: el.part, select?: select?} end)
        |> Enum.uniq()
    }
  end

  defp check?(%Element{attrs: attrs}),
    do:
      Enum.any?(attrs, fn
        %Attr{name: "type", value: {:string, t}} -> t in ["checkbox", "radio"]
        _ -> false
      end)

  # The part that opens a date or time input's picker: a `<button>` that
  # binds no `click` of its own.
  defp picker!(nil, _nodes, _ctx), do: nil

  defp picker!(part, nodes, ctx) do
    fail = fn why, fix ->
      Error.raise!(
        code: :invalid_guard,
        module: ctx.module,
        path: [:component, :picker],
        location: Error.option_location(ctx.dsl, [:component], :picker),
        why: why,
        fix: fix
      )
    end

    els =
      Template.reduce(nodes, [], fn
        %Element{part: ^part} = el, acc -> [el | acc]
        _, acc -> acc
      end)

    cond do
      els == [] ->
        fail.("`picker` names #{inspect(part)}, which is not a part of the template.", nil)

      Enum.any?(els, &(&1.tag != "button")) ->
        fail.(
          "`picker` names #{inspect(part)}, which is not a `<button>`.",
          "make the part that opens the picker a `<button type=\"button\">`."
        )

      Enum.any?(els, fn el -> Enum.any?(el.on, &(elem(&1, 0) == "click")) end) ->
        fail.(
          "`picker` takes the `click` of the part #{inspect(part)}, which binds it itself.",
          "remove its `:on-click`: the picker is generated."
        )

      true ->
        %{on: part, source: Pyro.Picker.source()}
    end
  end

  # A modal dialog (`Pyro.Modal`): `on` a `<dialog>`, shown by a boolean
  # prop, and an event with a `reason` that takes "escape" and "outside".
  defp modal!(nil, _nodes, _roots, _props, _events, _ctx), do: nil

  defp modal!(opts, nodes, roots, props, events, ctx) do
    on = Keyword.get(opts, :on, :root)
    open = Keyword.get(opts, :open, :open)
    dismiss = Keyword.get(opts, :dismiss, :dismiss)

    fail = fn why, fix ->
      Error.raise!(
        code: :invalid_modal,
        module: ctx.module,
        path: [:component, :modal],
        location: Error.section_location(ctx.dsl, [:component]),
        why: why,
        fix: fix
      )
    end

    tags =
      if on == :root,
        do: Enum.map(roots, & &1.tag),
        else:
          Template.reduce(nodes, [], fn
            %Element{part: ^on, tag: tag}, acc -> [tag | acc]
            _, acc -> acc
          end)

    cond do
      tags == [] ->
        fail.(
          "`modal` names #{inspect(on)}, which is not a part of the template.",
          "name the `<dialog>` part: `modal on: :panel`."
        )

      Enum.any?(tags, &(&1 != "dialog")) ->
        fail.(
          "`modal` names #{inspect(on)}, a `<#{hd(tags -- ["dialog"])}>`; only a `<dialog>` can be modal.",
          "make #{inspect(on)} a `<dialog>`."
        )

      true ->
        :ok
    end

    case Enum.find(props, &(&1.name == open)) do
      %IR.Prop{type: :boolean} ->
        :ok

      _ ->
        fail.(
          "`modal` shows the dialog with the prop #{inspect(open)}, which is not a boolean prop.",
          "declare `prop #{inspect(open)}, :boolean, default: false`, or name another with `open:`."
        )
    end

    reason =
      case Enum.find(events, &(&1.name == dismiss)) do
        %IR.Event{detail: detail} -> Keyword.get(detail || [], :reason)
        nil -> nil
      end

    reason_ok? =
      case reason do
        :string -> true
        {:enum, values} -> Enum.all?(Pyro.Modal.reasons(), &(&1 in values))
        _ -> false
      end

    unless reason_ok? do
      fail.(
        "`modal` sends #{inspect(dismiss)} with a `reason` of \"escape\" or \"outside\", but the component has no such event.",
        "declare `event #{inspect(dismiss)}, detail: [reason: {:enum, [:close, :escape, :outside]}]`, or name another with `dismiss:`."
      )
    end

    %{on: on, open: open, dismiss: dismiss, source: Pyro.Modal.source()}
  end

  # The field of an input (`Pyro.Field`): the template with the frame
  # around the root's children and the control's attributes, before typing.
  # A part described by another (`Pyro.Describe`): a template-level
  # expansion, as `field` is.
  defp describe!([], template, fragments, _ctx), do: {template, fragments}

  defp describe!(entities, template, fragments, ctx) do
    describes =
      Enum.map(entities, fn d ->
        anno = Error.entity_location(d)

        %{
          entity: d,
          on: d.on,
          by: d.by,
          key: d.key && Macro.to_string(d.key),
          base: d.base && Macro.to_string(d.base),
          invalid: d.invalid,
          line: (anno && Error.anno_line(anno)) || template.line,
          column: (anno && Error.anno_column(anno)) || 1
        }
      end)

    by_name = Map.new(fragments, &{&1.name, &1.template.nodes})

    case Pyro.Describe.expand(template, by_name, describes) do
      {:ok, template, by_name} ->
        {template,
         Enum.map(fragments, &%{&1 | template: %{&1.template | nodes: by_name[&1.name]}})}

      {:error, d, why} ->
        Error.raise!(
          code: :invalid_describe,
          module: ctx.module,
          path: [:component, :describe, d.on],
          location: Error.entity_location(d.entity),
          why: why
        )
    end
  end

  # An input whose field has a `view:` has the boolean prop `view`.
  defp view_props!([%D.Field{view: view} = f | _], props, ctx) when view != nil do
    if Enum.any?(props, &(&1.name == :view)),
      do:
        Error.raise!(
          code: :invalid_field,
          module: ctx.module,
          path: [:component, :field],
          location: Error.entity_location(f),
          why: "`field view:` adds the prop `view`, which the component declares itself.",
          fix: "remove `prop :view`."
        )

    [
      %IR.Prop{
        name: :view,
        type: :boolean,
        default: false,
        doc:
          "When true, the input shows its value as text, with its label, instead of the control: a form in view mode.",
        location: Error.entity_location(f)
      }
    ]
  end

  defp view_props!(_fields, _props, _ctx), do: []

  # `display do ... end` and `masked do ... end` of a `field`: quoted
  # Elixir, which `Pyro.Field` writes into the template as an expression.
  defp expression_source(nil), do: nil
  defp expression_source(do: quoted), do: expression_source(quoted)
  defp expression_source(quoted), do: Macro.to_string(quoted)

  defp field!([], template, fragments, _props, _slots, _ctx), do: {template, fragments}

  defp field!([f | more], template, fragments, props, slots, ctx) do
    fail = fn why, fix ->
      Error.raise!(
        code: :invalid_field,
        module: ctx.module,
        path: [:component, :field],
        location: Error.entity_location(if(more == [], do: f, else: List.last(more))),
        why: why,
        fix: fix
      )
    end

    if more != [], do: fail.("a component has one `field`.", "remove the second `field`.")

    case Pyro.Field.check_frame(component_ir(f.frame), f.frame) do
      :ok -> :ok
      {:error, why, fix} -> fail.(why, fix)
    end

    if f.view do
      case Pyro.Field.check_view(component_ir(f.view), f.view) do
        :ok -> :ok
        {:error, why, fix} -> fail.(why, fix)
      end
    end

    anno = Error.entity_location(f)

    field = %{
      on: f.on,
      frame: f.frame,
      view: f.view,
      display: expression_source(f.display),
      masked: expression_source(f.masked),
      describe: f.describe,
      inline: f.inline,
      group: f.group,
      also: f.also,
      line: (anno && Error.anno_line(anno)) || template.line,
      column: (anno && Error.anno_column(anno)) || 1
    }

    component = %{
      props: Map.new(props, &{&1.name, &1.type}),
      slots: Enum.map(slots, & &1.name)
    }

    by_name = Map.new(fragments, &{&1.name, &1.template.nodes})

    case Pyro.Field.expand(template, by_name, field, component) do
      {:ok, template, by_name} ->
        {template,
         Enum.map(fragments, &%{&1 | template: %{&1.template | nodes: by_name[&1.name]}})}

      {:error, why, fix} ->
        fail.(why, fix)
    end
  end

  # An input of a LiveView form: the props that `field` fills, each of
  # the type that the field gives, and optional, since a caller with
  # `field` does not pass them. The field's id is the component's.
  @form_field_keys [:id, :name, :value, :checked, :errors, :multiple]

  defp form_field!(nil, _props, _uses_id, _ctx), do: nil

  defp form_field!(opts, props, uses_id, ctx) do
    fail = fn why, fix ->
      Error.raise!(
        code: :invalid_form_field,
        module: ctx.module,
        path: [:component, :form_field],
        location: Error.section_location(ctx.dsl, [:component]),
        why: why,
        fix: fix
      )
    end

    case Keyword.keys(opts) -- @form_field_keys do
      [] ->
        :ok

      [key | _] ->
        fail.(
          "`form_field` has the key #{inspect(key)}.",
          "use #{Enum.map_join(@form_field_keys, ", ", &"`#{&1}:`")}."
        )
    end

    if Keyword.get(opts, :id, :id) != :id,
      do:
        fail.(
          "`form_field` gives the field's id to `id`, not a prop.",
          "write `id: :id`, or leave it out."
        )

    unless uses_id,
      do:
        fail.(
          "`form_field` sets the component's `id`, but the template reads no id.",
          "give the control `id={id_of(:control)}`, so its label can name it."
        )

    check = fn key, ok?, want ->
      case Keyword.fetch(opts, key) do
        :error ->
          nil

        {:ok, name} ->
          case Enum.find(props, &(&1.name == name)) do
            nil ->
              fail.(
                "`form_field` fills `#{key}:` into the prop #{inspect(name)}, which does not exist.",
                "declare the prop, or name another."
              )

            %IR.Prop{required: true} ->
              fail.(
                "`form_field` fills the prop #{inspect(name)}, which is required, so a caller with `field` would have to pass it.",
                "make #{inspect(name)} optional."
              )

            %IR.Prop{type: type} ->
              unless ok?.(type),
                do:
                  fail.(
                    "`form_field` fills `#{key}:` into the prop #{inspect(name)}, which is #{Types.show(type)}, not #{want}.",
                    "declare #{inspect(name)} as #{want}."
                  )

              name
          end
      end
    end

    %{
      name: check.(:name, &(&1 == :string), "a string"),
      value: check.(:value, fn _ -> true end, "a value"),
      checked: check.(:checked, &(&1 == :boolean), "a boolean"),
      errors: check.(:errors, &(&1 == {:list, :string}), "`{:list, :string}`"),
      multiple: Keyword.get(opts, :multiple, false) == true
    }
  end

  # LiveView keeps the `open` attribute that `showModal()` sets through a
  # patch, as `:keep="open"` does.
  defp keep_open(nodes, nil), do: nodes

  defp keep_open(nodes, %{on: :root}), do: Enum.map(nodes, &keep_open_node/1)

  defp keep_open(nodes, %{on: on}) do
    Template.map(nodes, fn
      %Element{part: ^on} = el -> keep_open_node(el)
      other -> other
    end)
  end

  defp keep_open_node(%Element{tag: "dialog"} = el),
    do: %{el | keep: Enum.uniq(el.keep ++ ["open"])}

  defp keep_open_node(other), do: other

  # State and actions -------------------------------------------------------------

  @state_types [:boolean, :string, :integer]

  defp states!(entities, props, ctx) do
    for %D.State{} = s <- entities do
      error = fn why -> state_error!(s, why, ctx) end

      for prop <- s.reset_on, not Enum.any?(props, &(&1.name == prop)) do
        error.("state #{inspect(s.name)} resets on #{inspect(prop)}, which is not a prop.")
      end

      unless s.type in @state_types or match?({:enum, [_ | _]}, s.type),
        do:
          error.(
            "state #{inspect(s.name)} is #{inspect(s.type)}; a state is :boolean, :string, :integer or an enum."
          )

      if s.server?,
        do:
          error.(
            "state #{inspect(s.name)} has `server?: true`, which is not built yet (a LiveComponent, plans/dsl.md 8.4.5)."
          )

      %IR.State{
        name: s.name,
        type: s.type,
        default: s.default,
        doc: s.doc,
        server?: s.server?,
        reset_on: s.reset_on,
        location: Error.entity_location(s)
      }
    end
  end

  @action_locals [:p, :props, :a, :id, :m, :message, :format, :preferences, :parent] ++
                   [:s, :el, :e, :args, :focus, :detail]

  # Each step is typed with the states; a `set` gives a state its new type.
  defp actions!(entities, env, events, ctx) do
    for %D.Action{} = a <- entities do
      args = Map.get(env.action_args, a.name, [])

      # The names that the generated code gives its own locals.
      for {arg, _} <- args, arg in @action_locals do
        state_error!(
          a,
          "action #{inspect(a.name)} takes #{inspect(arg)}, a name of the generated code (#{Enum.map_join(@action_locals, ", ", &"`#{&1}`")}); give the value another name.",
          ctx
        )
      end

      env =
        Map.update(env, :params, Map.new(args), &Map.merge(&1, Map.new(args)))

      steps =
        for step <- Enum.map(a.steps, &step_options/1) do
          case step.kind do
            :set ->
              {type, _} =
                Map.get(env.states, step.state) ||
                  state_error!(
                    a,
                    "action #{inspect(a.name)} sets #{inspect(step.state)}, which is not a state.",
                    ctx
                  )

              typed = action_expr!(step.value, env, a, ctx)

              unless Types.assignable?(Types.type_of(typed), type),
                do:
                  state_error!(
                    a,
                    "action #{inspect(a.name)} sets #{inspect(step.state)} (#{Types.show(type)}) to #{Types.show(Types.type_of(typed))}.",
                    ctx
                  )

              {:set, step.state, typed}

            :emit ->
              event =
                Enum.find(events, &(&1.name == step.event)) ||
                  state_error!(
                    a,
                    "action #{inspect(a.name)} emits #{inspect(step.event)}, which is not an event.",
                    ctx
                  )

              unless Enum.sort(Keyword.keys(step.detail)) == Enum.sort(Keyword.keys(event.detail)),
                do:
                  state_error!(
                    a,
                    "action #{inspect(a.name)} emits #{inspect(step.event)} with #{inspect(Keyword.keys(step.detail))}, but its detail is #{inspect(Keyword.keys(event.detail))}.",
                    ctx
                  )

              {:emit, step.event,
               for({k, v} <- step.detail, do: {k, action_expr!(v, env, a, ctx)})}

            :reset ->
              {:reset, step.part}

            kind when kind in [:focus, :select] ->
              parts = List.wrap(step.part)

              if kind == :select and length(parts) != 1,
                do:
                  state_error!(
                    a,
                    "action #{inspect(a.name)} selects #{inspect(step.part)}; `select` takes one part.",
                    ctx
                  )

              {kind,
               %{
                 parts: parts,
                 key: step_key!(step, env, a, ctx),
                 first: step.first == true,
                 when: step_when!(step, env, a, ctx)
               }}

            kind when kind in [:set_value, :set_checked] ->
              typed = action_expr!(step.value, env, a, ctx)
              want = if kind == :set_value, do: :string, else: :boolean

              unless Types.assignable?(Types.type_of(typed), want),
                do:
                  state_error!(
                    a,
                    "action #{inspect(a.name)} #{kind}s #{inspect(step.part)} to #{Types.show(Types.type_of(typed))}, not #{Types.show(want)}.",
                    ctx
                  )

              {:set_value,
               %{
                 part: step.part,
                 key: step_key!(step, env, a, ctx),
                 value: typed,
                 prop: if(kind == :set_value, do: "value", else: "checked")
               }}

            :guard ->
              typed = action_expr!(step.value, env, a, ctx)

              unless Types.type_of(typed) == :boolean,
                do:
                  state_error!(
                    a,
                    "action #{inspect(a.name)} guards with #{Types.show(Types.type_of(typed))}, not a boolean.",
                    ctx
                  )

              {:guard, typed}
          end
        end

      %IR.Action{
        name: a.name,
        doc: a.doc,
        args: args,
        steps: steps,
        location: Error.entity_location(a)
      }
    end
  end

  # `focus_on_mount`: an action of `focus` steps, which both targets run
  # after the first render. Returns its name (nil without one) and the
  # action, as entities.
  defp focus_on_mount!(entities, ctx) do
    case for %D.FocusOnMount{} = f <- entities, do: f do
      [] ->
        {nil, []}

      [first | _] = mounts ->
        if Enum.any?(entities, &match?(%D.Action{name: :focus_on_mount}, &1)),
          do:
            state_error!(
              first,
              "`focus_on_mount` makes the action :focus_on_mount, which the component declares too; give that action another name.",
              ctx
            )

        steps =
          for f <- mounts do
            %D.ActionStep{
              kind: :focus,
              part: f.part,
              first: f.first,
              when: f.when,
              __spark_metadata__: f.__spark_metadata__
            }
          end

        {:focus_on_mount,
         [
           %D.Action{
             name: :focus_on_mount,
             doc: "Moves the focus after the first render (`focus_on_mount`).",
             steps: steps,
             __spark_metadata__: first.__spark_metadata__
           }
         ]}
    end
  end

  # `focus :part, when: ...` without a key: Spark gives the options
  # escaped (`Macro.escape/1` of the quoted expression).
  defp step_options(%{} = step),
    do: %{step | key: unescape(step.key), when: unescape(step.when)}

  defp unescape({:{}, _, [name, meta, args]}) when is_atom(name) and is_list(meta),
    do: {name, meta, unescape_args(args)}

  defp unescape(other), do: other

  defp unescape_args(args) when is_list(args), do: Enum.map(args, &unescape/1)
  defp unescape_args(args), do: args

  # The key of a step's part in a loop (`focus :apply, id`): a string or an
  # integer, matched against the element's `data-key`.
  defp step_key!(%{key: nil}, _env, _a, _ctx), do: nil

  defp step_key!(step, env, a, ctx) do
    typed = action_expr!(step.key, env, a, ctx)

    unless Types.base(Types.type_of(typed)) in [:string, :integer, :id],
      do:
        state_error!(
          a,
          "action #{inspect(a.name)}: the key of #{inspect(step.part)} is #{Types.show(Types.type_of(typed))}, not a string or an integer.",
          ctx
        )

    typed
  end

  defp step_when!(%{when: nil}, _env, _a, _ctx), do: nil

  defp step_when!(step, env, a, ctx) do
    typed = action_expr!(step.when, env, a, ctx)

    unless Types.type_of(typed) == :boolean,
      do:
        state_error!(
          a,
          "action #{inspect(a.name)}: the `when:` of #{inspect(step.part)} is #{Types.show(Types.type_of(typed))}, not a boolean.",
          ctx
        )

    typed
  end

  # The parts that the steps of the actions name: `focus` an element,
  # `select` an `<input>`, `reset` a `<form>`; `value_of` and `checked_of`
  # an `<input>`.
  defp action_parts!(actions, nodes, ctx) do
    # A nested component's part takes `focus` (its root, or its first
    # control with `first: true`).
    tags =
      Template.reduce(nodes, %{}, fn
        %Element{part: p, tag: tag}, acc when p != nil ->
          Map.update(acc, p, [tag], &[tag | &1])

        %Pyro.Template.Component{part: p}, acc when p != nil ->
          Map.update(acc, p, [nil], &[nil | &1])

        _, acc ->
          acc
      end)

    for a <- actions, step <- a.steps do
      {uses, want} =
        case step do
          {:focus, %{parts: parts}} -> {parts, nil}
          {:select, %{parts: parts}} -> {parts, "input"}
          {:set_value, %{part: part}} -> {[part], "input"}
          {:reset, part} -> {[part], "form"}
          other -> {Types.part_reads(other), "input"}
        end

      for part <- uses do
        case Map.get(tags, part) do
          nil ->
            state_error!(
              a,
              "action #{inspect(a.name)} names the part #{inspect(part)}, which is not an element of the template.",
              ctx
            )

          found ->
            if want && Enum.any?(found, &(&1 != want)),
              do:
                state_error!(
                  a,
                  "action #{inspect(a.name)} needs the part #{inspect(part)} to be an `<#{want}>`.",
                  ctx
                )
        end
      end
    end

    :ok
  end

  defp action_expr!(quoted, env, a, ctx) do
    case Types.expr(%Pyro.Template.Expr{quoted: quoted}, Map.put(env, :action, true)) do
      {:ok, typed} -> typed
      {:error, message, _meta} -> state_error!(a, "action #{inspect(a.name)}: " <> message, ctx)
    end
  end

  # LiveView's hook owns the attributes that read a state, so a state is read
  # only in an attribute of the root or of a part, and an action is bound
  # only there.
  defp state_reads!(nodes, roots, ctx) do
    Template.reduce(nodes, :ok, fn node, :ok ->
      case node do
        %Element{} = el ->
          addressable? = el.part != nil or Enum.member?(roots, el)

          for {_, %Pyro.Template.Expr{typed: t}} <- el.on,
              match?({:action, _, _}, t),
              not addressable? do
            state_read_error!("an element that binds an action has no `:part`. Give it one.", ctx)
          end

          for %Attr{value: %Pyro.Template.Expr{typed: t}} <- el.attrs,
              reads_state?(t),
              not addressable? do
            state_read_error!(
              "an element whose attribute reads a state has no `:part`. Give it one.",
              ctx
            )
          end

        %If{condition: %Pyro.Template.Expr{typed: t}} ->
          if reads_state?(t),
            do:
              state_read_error!(
                "`:if` reads a state, but LiveView's hook changes attributes, not elements. Use `hidden={...}`.",
                ctx
              )

        %Pyro.Template.Expr{typed: t} ->
          if reads_state?(t),
            do: state_read_error!("text reads a state; a state is read only in attributes.", ctx)

        %Component{attrs: attrs} ->
          for %Attr{value: %Pyro.Template.Expr{typed: t}} <- attrs, reads_state?(t) do
            state_read_error!(
              "a nested component's attribute reads a state; a state is read only in attributes of elements.",
              ctx
            )
          end

        _ ->
          :ok
      end

      :ok
    end)
  end

  defp reads_state?({:state, _, _, _}), do: true
  defp reads_state?(t) when is_tuple(t), do: t |> Tuple.to_list() |> Enum.any?(&reads_state?/1)
  defp reads_state?(l) when is_list(l), do: Enum.any?(l, &reads_state?/1)
  defp reads_state?(_), do: false

  defp state_read_error!(why, ctx) do
    Error.raise!(
      code: :template_type,
      module: ctx.module,
      path: [:component, :template],
      location: Error.section_location(ctx.dsl, [:component]),
      why: why
    )
  end

  defp state_error!(entity, why, ctx) do
    location = Error.entity_location(entity)

    Error.raise!(
      code: :unknown_state,
      module: ctx.module,
      path: [:component, :state],
      location: location,
      why: why
    )
  end

  # Messages ----------------------------------------------------------------------

  # The strings of the component, MessageFormat 2 with variables and plurals.
  defp messages!(dsl, ctx) do
    entities =
      for %D.Message{} = m <- Transformer.get_entities(dsl, [:component, :messages]), do: m

    for [m, _ | _] <- entities |> Enum.group_by(& &1.key) |> Map.values() do
      message_error!(
        m,
        "two messages have the key `#{m.key}`.",
        "give each message its own key.",
        ctx
      )
    end

    messages = Enum.map(entities, &message!(&1, ctx))
    duplicate_messages!(messages, ctx)
    messages
  end

  # A PO entry is the component's name and the text, so two messages with
  # the same text would be one entry, and one translation.
  defp duplicate_messages!(messages, ctx) do
    groups = Enum.group_by(messages, & &1.text)

    messages
    |> Enum.find_value(fn m ->
      case groups[m.text] do
        [first, second | _] -> {m.text, first, second}
        _ -> nil
      end
    end)
    |> case do
      nil ->
        :ok

      {text, first, second} ->
        Error.raise!(
          code: :duplicate_message,
          module: ctx.module,
          path: [:component, :messages, second.key],
          location: second.location,
          why:
            "the messages `#{first.key}` and `#{second.key}` have the same text, #{inspect(text)}: the PO file holds one entry, and one translation, for both.",
          fix:
            "read one message for both (`msg(:#{first.key})`), or tell them apart in English, which also tells translators which is which."
        )
    end
  end

  defp message!(m, ctx) do
    if String.trim(m.text) == "",
      do: message_error!(m, "the message `#{m.key}` is empty.", "write its English text.", ctx)

    parts =
      case Pyro.Message.parse(m.text) do
        {:ok, parts} ->
          parts

        {:error, why} ->
          message_error!(
            m,
            "the message `#{m.key}` is not valid: #{why}.",
            ~s(write plain text with variables such as `"Page {$page :integer}"`.),
            ctx
          )
      end

    case parts do
      # A plural: one text per category, the `other` one the main text.
      {:match, var, variants} ->
        vars =
          variants
          |> Enum.flat_map(fn {_, p} -> Pyro.Message.variables(p) end)
          |> Enum.reject(&(elem(&1, 0) == var))

        %IR.Message{
          key: m.key,
          text: variants |> List.keyfind!("other", 0) |> elem(1) |> Pyro.Message.gettext(),
          source: m.text,
          variables: Enum.uniq([{var, :integer} | vars]),
          plural: {var, Enum.map(variants, fn {c, p} -> {c, Pyro.Message.gettext(p)} end)},
          doc: m.doc,
          location: Error.entity_location(m)
        }

      parts ->
        %IR.Message{
          key: m.key,
          text: Pyro.Message.gettext(parts),
          source: m.text,
          variables: Pyro.Message.variables(parts),
          doc: m.doc,
          location: Error.entity_location(m)
        }
    end
  end

  # A component that reads `preferences()` and `msg(key)` names the
  # preferences and their values by key, so each needs a message.
  defp preference_messages!(typed, messages, ctx) do
    with {:preferences, _, list} <- Pyro.Template.Lower.find(typed, :preferences),
         {:msg_key, _, _} <- Pyro.Template.Lower.find(typed, :msg_key) do
      keys = MapSet.new(messages, &Names.kebab(&1.key))
      needed = list |> Enum.flat_map(&[&1.name | &1.values]) |> Enum.uniq()

      case Enum.reject(needed, &MapSet.member?(keys, &1)) do
        [] ->
          :ok

        missing ->
          Error.raise!(
            code: :unknown_message,
            module: ctx.module,
            path: [:component, :messages],
            location: Error.section_location(ctx.dsl, [:component]),
            why:
              "the template reads the design's preferences with `msg(key)`, but these have no message: #{Enum.join(missing, ", ")}.",
            fix:
              "add a message for each, such as `message :#{String.replace(hd(missing), "-", "_")}, \"...\"`."
          )
      end
    end
  end

  defp message_error!(m, why, fix, ctx) do
    location = Error.entity_location(m)

    Error.raise!(
      code: :invalid_message,
      module: ctx.module,
      path: [:component, :messages, m.key],
      location: location,
      why: why,
      fix: fix
    )
  end

  # Slots -------------------------------------------------------------------------

  defp slots!(entities, props, ctx) do
    for %D.Slot{} = s <- entities do
      cond do
        s.name == :slot ->
          slot_error!(s, "a slot cannot be named `:slot`: `<:slot>` renders slots.", ctx)

        Enum.any?(props, &(&1.name == s.name)) ->
          Error.raise!(
            code: :slot_name_clash,
            module: ctx.module,
            path: [:component, :slot, s.name],
            location: Error.entity_location(s),
            why: "slot #{inspect(s.name)} has the name of a prop."
          )

        s.doc in [nil, ""] and ctx.app == nil ->
          Error.raise!(
            code: :missing_documentation,
            module: ctx.module,
            path: [:component, :slot, s.name],
            location: Error.entity_location(s),
            why: "slot #{inspect(s.name)} has no `doc`.",
            fix: ~s(add `doc: "..."`.)
          )

        true ->
          %IR.Slot{
            name: s.name,
            doc: s.doc,
            required: s.required?,
            arg: slot_arg!(s, ctx),
            entry: slot_entry!(s, ctx),
            texts: slot_texts!(s, ctx)
          }
      end
    end
  end

  # `slot :item, arg: @item`: the type of the value the slot gets.
  # The open map of the component's props, slot arguments and fragment
  # args, typed; one at most, which Solid makes the component generic over.
  defp open_map!(entities, ctx) do
    found =
      entities
      |> Enum.flat_map(fn
        %D.Prop{type: t} = e -> [{e, t}]
        %D.Slot{arg: t} = e -> [{e, t}]
        %D.Fragment{args: args} = e -> Enum.map(args || [], &{e, elem(&1, 1)})
        _ -> []
      end)
      |> Enum.flat_map(fn {e, t} -> Enum.map(open_maps(t), &{e, &1}) end)
      |> Enum.uniq_by(&elem(&1, 1))

    case found do
      [] ->
        nil

      [{_, {:map, fields, _}}] ->
        type!({:map, fields}, %D.Prop{name: :open_map}, ctx)

      [_, {second, _} | _] ->
        Error.raise!(
          code: :prop_type,
          module: ctx.module,
          path: [:component, second.name],
          location: Error.entity_location(second),
          why:
            "the component has #{length(found)} different open maps; it may have one, the type of its items.",
          fix: "give the open maps the same fields, or close all but one."
        )
    end
  end

  defp open_maps({:map, fields, open: true} = t),
    do: [t | Enum.flat_map(fields, &open_maps(elem(&1, 1)))]

  defp open_maps({:map, fields}) when is_list(fields),
    do: Enum.flat_map(fields, &open_maps(elem(&1, 1)))

  defp open_maps({:list, t}), do: open_maps(t)
  defp open_maps({:optional, t}), do: open_maps(t)
  defp open_maps(_), do: []

  defp slot_arg!(%D.Slot{arg: nil}, _ctx), do: nil
  defp slot_arg!(%D.Slot{arg: {:optional, inner}} = s, ctx), do: {:optional, type!(inner, s, ctx)}
  defp slot_arg!(%D.Slot{arg: type} = s, ctx), do: type!(type, s, ctx)

  # `slot :col, entry: [id: :string, label: :string]`: the typed
  # attributes of each entry. An entry's content is `inner_block` in
  # LiveView and `children` in Solid, so neither is an attribute.
  defp slot_entry!(%D.Slot{entry: nil}, _ctx), do: nil

  defp slot_entry!(%D.Slot{entry: fields} = s, ctx) do
    for {name, _} <- fields,
        name in [:inner_block, :children, :__slot__],
        do: slot_error!(s, "an entry attribute cannot be named `#{inspect(name)}`.", ctx)

    case type!({:map, fields}, s, ctx) do
      {:map, typed} -> typed
    end
  end

  # `texts: [:label]`: string attributes of the entry.
  defp slot_texts!(%D.Slot{texts: texts, entry: entry} = s, ctx) do
    for name <- texts,
        Keyword.get(entry || [], name) not in [:string, {:optional, :string}],
        do:
          slot_error!(
            s,
            "`texts:` names #{inspect(name)}, which is not a string attribute of the entry.",
            ctx
          )

    texts
  end

  defp slot_error!(s, why, ctx),
    do:
      Error.raise!(
        code: :duplicate_slot,
        module: ctx.module,
        path: [:component, :slot, s.name],
        location: Error.entity_location(s),
        why: why
      )

  # The root -----------------------------------------------------------------------

  defp roots!(%Template{} = t, ctx) do
    case significant(t.nodes) do
      [%Element{} = el] ->
        root_element!(el, t, ctx)
        [el]

      [%If{then: %Element{} = a, else: %Element{} = b}] ->
        root_element!(a, t, ctx)
        root_element!(b, t, ctx)
        [a, b]

      [%If{else: nil} = node] ->
        root_error!(
          t,
          node.then,
          "the root renders only when `:if` is true; a component always renders its root.",
          "give it an `:else` element, or move the `:if` inside the root.",
          ctx
        )

      [] ->
        root_error!(t, nil, "the template is empty.", nil, ctx)

      [node] ->
        root_error!(t, node, "the root is #{what(node)}; it must be an element.", nil, ctx)

      [_, second | _] ->
        root_error!(
          t,
          second,
          "the template has more than one root.",
          "wrap them in one element, or use `:if` and `:else` for two roots.",
          ctx
        )
    end
  end

  defp root_element!(%Element{part: nil}, _t, _ctx), do: :ok

  defp root_element!(%Element{} = el, t, ctx),
    do:
      root_error!(
        t,
        el,
        "the root has `:part=\"#{el.part}\"`. The root has no part name.",
        "remove `:part` and style the root with `:host`.",
        ctx
      )

  defp root_error!(t, node, why, fix, ctx) do
    {line, column} = if node, do: {node_line(node), node_column(node)}, else: {t.line, t.column}

    Error.raise!(
      code: :template_root,
      module: ctx.module,
      path: [:component, :template],
      location: Error.source_location(ctx.file, line, column),
      why: why,
      fix: fix
    )
  end

  defp what(%Component{module: m}), do: "the component #{inspect(m)}"
  defp what(%Slot{}), do: "a slot"
  defp what(%Text{}), do: "text"
  defp what(%Expr{}), do: "an expression"
  defp what(%FragmentCall{}), do: "a fragment"
  defp what(_), do: "not an element"

  defp node_line(%{line: l}), do: l
  defp node_line(%If{then: t}), do: node_line(t)
  defp node_line(_), do: nil
  defp node_column(%{column: c}), do: c
  defp node_column(%If{then: t}), do: node_column(t)
  defp node_column(_), do: nil

  defp significant(nodes) do
    Enum.reject(nodes, fn
      %Text{text: t} -> String.trim(t) == ""
      %Pyro.Template.Comment{} -> true
      _ -> false
    end)
  end

  # Concepts ----------------------------------------------------------------------

  defp concepts!(template, fragments, roots, props, design, ctx) do
    nodes = template.nodes ++ Enum.flat_map(fragments, & &1.template.nodes)

    uses =
      collect(nodes, fn
        %Element{concept: %Expr{} = e} = el -> [{el, e}]
        _ -> []
      end)

    {concepts, added} =
      Enum.map_reduce(uses, [], fn {el, e}, added ->
        part = if Enum.any?(roots, &(&1 == el)), do: nil, else: el.part

        if part == nil and not Enum.any?(roots, &(&1 == el)) do
          expr_error!(
            e,
            "`:concept` is on an element with no `:part`. Give the element a part name, so `style` and the concept can select it.",
            ctx
          )
        end

        concept_call!(e, part, props ++ added, design, ctx)
        |> then(fn {concept, new} -> {concept, added ++ new} end)
      end)

    for {axis, _} <- ctx.concept_defaults, not Enum.any?(added, &(&1.name == axis)) do
      concept_defaults_error!(
        "`concept_defaults` sets #{inspect(axis)}, but no concept adds that prop to the component.",
        ctx,
        "`concept_defaults` sets the props that a concept adds (`variant`, `intent`); give a declared prop its own `default`."
      )
    end

    {props ++ added, Enum.uniq(concepts)}
  end

  defp concept_defaults_error!(why, ctx, fix \\ nil) do
    Error.raise!(
      code: :unknown_concept,
      module: ctx.module,
      path: [:component, :concept_defaults],
      location: Error.section_location(ctx.dsl, [:component]),
      why: why,
      fix: fix
    )
  end

  # `:concept={rich_text()}`: Pyro's own concept (`Pyro.Component.Style`),
  # for a part that holds HTML that the component does not render.
  defp concept_call!(%Expr{quoted: {:rich_text, _, args}} = e, part, _props, _design, ctx)
       when is_list(args) do
    cond do
      args != [] ->
        expr_error!(e, "`rich_text()` takes no options.", ctx)

      part == nil ->
        expr_error!(
          e,
          "`rich_text()` styles the content of a part; put it on an element inside the root.",
          ctx
        )

      true ->
        {%IR.Concept{name: :rich_text, part: part}, []}
    end
  end

  defp concept_call!(%Expr{quoted: {name, _, args}} = e, part, props, design, ctx)
       when is_atom(name) and is_list(args) do
    concept =
      Pyro.IR.Design.concept(design, name) ||
        expr_error!(
          e,
          "`#{name}` is not a concept of the design. The concepts are: #{Enum.map_join(design.concepts, ", ", &"`#{&1.name}`")}, and Pyro's `rich_text`.",
          ctx
        )

    axes =
      case args do
        [kw] when is_list(kw) -> kw
        positional -> Enum.zip([:variant, :intent, :size], positional)
      end

    {axes, added} =
      Enum.map_reduce(axes, [], fn {axis, arg}, added ->
        unless axis in [:variant, :intent, :size],
          do:
            expr_error!(
              e,
              "`#{name}(...)` takes `variant`, `intent` and `size`, not `#{axis}`.",
              ctx
            )

        allowed = axis_values(axis, concept, design)

        axis_value!(axis, arg, allowed, props ++ added, concept, e, ctx)
        |> then(fn {value, new} -> {{axis, value}, added ++ new} end)
      end)

    {struct(IR.Concept, [name: name, part: part] ++ axes), added}
  end

  defp concept_call!(e, _part, _props, _design, ctx),
    do:
      expr_error!(
        e,
        "`:concept` takes a concept call, such as `control(variant, intent, size)`.",
        ctx
      )

  defp axis_values(:variant, concept, _design), do: Enum.map(concept.variants, & &1.name)
  defp axis_values(:size, concept, _design), do: Enum.map(concept.sizes, & &1.name)
  defp axis_values(:intent, _concept, design), do: Enum.map(design.intents, & &1.name)

  defp axis_value!(_axis, nil, _allowed, _props, _concept, _e, _ctx), do: {nil, []}

  defp axis_value!(axis, value, allowed, _props, concept, e, ctx) when is_atom(value) do
    if value in allowed,
      do: {{:literal, value}, []},
      else:
        expr_error!(
          e,
          "`#{inspect(value)}` is not a #{axis} of the concept #{inspect(concept.name)}. They are: #{inspect(allowed)}.",
          ctx
        )
  end

  defp axis_value!(axis, {var, _, c}, allowed, props, concept, e, ctx)
       when is_atom(var) and is_atom(c) do
    case Enum.find(props, &(&1.name == var)) do
      %IR.Prop{type: {:enum, values}} = p ->
        extra = values -- allowed

        if extra != [],
          do:
            expr_error!(
              e,
              "prop #{inspect(p.name)} has the values #{inspect(extra)}, which are not #{axis}s of the concept #{inspect(concept.name)} (#{inspect(allowed)}).",
              ctx
            )

        {{:prop, var}, []}

      %IR.Prop{} = p ->
        expr_error!(
          e,
          "prop #{inspect(p.name)} is #{Types.show(p.type)}; a concept axis takes an enum prop.",
          ctx
        )

      nil when var == axis and axis in [:variant, :intent] ->
        default =
          case Keyword.fetch(ctx.concept_defaults, axis) do
            {:ok, value} ->
              if value in allowed,
                do: value,
                else:
                  concept_defaults_error!(
                    "`concept_defaults` sets #{axis} to #{inspect(value)}, which is not a #{axis} of the concept #{inspect(concept.name)}. They are: #{inspect(allowed)}.",
                    ctx
                  )

            :error ->
              if axis == :intent and :neutral in allowed, do: :neutral, else: hd(allowed)
          end

        prop = %IR.Prop{
          name: var,
          type: {:enum, allowed},
          default: default,
          reflect: true,
          attribute: "data-" <> Names.kebab(var),
          doc: "The #{axis} of the #{Names.kebab(concept.name)} concept.",
          source: :concept
        }

        {{:prop, var}, [prop]}

      nil ->
        expr_error!(
          e,
          "`#{var}` is not a prop. A concept axis reads an enum prop; `variant` and `intent` are added when the component does not declare them.",
          ctx
        )
    end
  end

  defp axis_value!(axis, _other, _allowed, _props, _concept, e, ctx),
    do:
      expr_error!(
        e,
        "the #{axis} of a concept is a prop name, an atom such as `:ghost`, or nil.",
        ctx
      )

  defp expr_error!(%{line: line, column: column}, why, ctx) do
    Error.raise!(
      code: :template_type,
      module: ctx.module,
      path: [:component, :template],
      location: Error.source_location(ctx.file, line, column),
      why: why
    )
  end

  # Events --------------------------------------------------------------------------

  defp events!(entities, roots, composite?, ctx) do
    for %D.Event{} = e <- entities do
      error = fn why ->
        Error.raise!(
          code: :invalid_event,
          module: ctx.module,
          path: [:component, :event, e.name],
          location: Error.entity_location(e),
          why: why
        )
      end

      if e.doc in [nil, ""] and ctx.app == nil,
        do: error.("event #{inspect(e.name)} has no `doc`.")

      if e.native and composite?,
        do:
          error.(
            "event #{inspect(e.name)} is `native`, but the component is `composite?`: its root's native events are not its events."
          )

      if e.native and e.on, do: error.("event #{inspect(e.name)} has both `native` and `on:`.")

      # A named event with no `on:` is fired by `emit(:name)` in the
      # template, with its detail: `emit(:page, page: n)`.
      for {key, type} <- e.detail, not detail_type?(type) do
        error.(
          "the detail `#{key}` of event #{inspect(e.name)} is #{inspect(type)}; a detail is :string, :boolean, :integer, :float, :id or an enum, optional, a list or a map of them."
        )
      end

      case e.on do
        nil -> :ok
        {event, part} when is_atom(event) and is_atom(part) -> :ok
        other -> error.("`on: #{inspect(other)}` is not `{native_event, part}`.")
      end

      _ = roots

      %IR.Event{
        name: e.name,
        doc: e.doc,
        native: e.native,
        on: e.on,
        detail: e.detail,
        from_parent: e.from_parent?,
        location: Error.entity_location(e)
      }
    end
  end

  defp on_parts!(events, parts, ctx) do
    for %IR.Event{on: {_, part}} = e <- events, not Enum.any?(parts, &(&1.name == part)) do
      Error.raise!(
        code: :invalid_event,
        module: ctx.module,
        path: [:component, :event, e.name],
        location: e.location,
        why:
          "event #{inspect(e.name)} is on the part #{inspect(part)}, which the template does not declare.",
        suggestions: Error.did_you_mean(part, Enum.map(parts, & &1.name))
      )
    end
  end

  # Typing --------------------------------------------------------------------------

  defp typed!(nodes, env, ctx) do
    case Types.check(nodes, env) do
      {nodes, []} ->
        nodes

      {_nodes, [first | _] = errors} ->
        why =
          case errors do
            [one] ->
              one.message

            many ->
              "the template has #{length(many)} type errors:\n" <>
                Enum.map_join(
                  many,
                  "\n",
                  &"  * line #{&1.line}, column #{&1.column}: #{&1.message}"
                )
          end

        Error.raise!(
          code: :template_type,
          module: ctx.module,
          path: [:component, :template],
          location: Error.source_location(ctx.file, first.line, first.column),
          why: why
        )
    end
  end

  defp component_ir(module) do
    case Code.ensure_compiled(module) do
      {:module, _} -> if Pyro.Component.component?(module), do: Info.ir(module)
      _ -> nil
    end
  end

  # Parts, fragments and slots ----------------------------------------------------

  defp collect(nodes, fun), do: Template.reduce(nodes, [], fn node, acc -> acc ++ fun.(node) end)

  # The parts of the template, through the fragments that it renders. Two
  # elements may have one part name only in the two branches of an `:if`.
  # The nested components whose slots hold parts of this component, such
  # as the Field around an input's control: the component's style reaches
  # into them (`Pyro.CSS.Printer`), so a part of this component may not
  # share a name with one of theirs.
  defp transparent!(nodes, fragments, parts, ctx) do
    all = nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes)
    own = MapSet.new(parts, & &1.name)

    modules =
      Template.reduce(all, [], fn
        %Pyro.Template.Component{} = n, acc ->
          inside = n.children ++ Enum.flat_map(n.slots, & &1.children)

          holds? =
            Template.reduce(inside, false, fn
              %Element{part: p}, found -> found or p != nil
              _, found -> found
            end)

          if holds?, do: [n.module | acc], else: acc

        _, acc ->
          acc
      end)
      |> Enum.uniq()

    for module <- modules, ir = component_ir(module), ir != nil do
      case Enum.filter(ir.parts, &MapSet.member?(own, &1.name)) do
        [] ->
          ir.root_class

        [part | _] ->
          Error.raise!(
            code: :duplicate_part,
            module: ctx.module,
            path: [:component, :template],
            location: Error.section_location(ctx.dsl, [:component]),
            why:
              "the part #{inspect(part.name)} is in a slot of #{inspect(module)}, which has a part of that name, so their styles would mix.",
            fix: "rename the part."
          )
      end
    end
  end

  # A fragment's elements are its own wherever it renders, as a `:for`'s
  # are in each item: its parts count once, however many calls render it.
  defp parts!(nodes, fragments, concepts, ctx) do
    parts =
      nodes
      |> called_fragments(fragments, [])
      |> Enum.reduce(node_parts(nodes, fragments, ctx), fn name, acc ->
        merge_parts!(acc, node_parts(Map.fetch!(fragments, name).nodes, fragments, ctx), ctx)
      end)

    Enum.map(parts, fn part ->
      %{part | concepts: for(c <- concepts, c.part == part.name, do: c.name) |> Enum.uniq()}
    end)
  end

  # The fragments that the nodes render, and those that they render, once
  # each, in the order of their first call.
  defp called_fragments(nodes, fragments, seen) do
    Template.reduce(nodes, seen, fn
      %FragmentCall{name: name}, acc ->
        if name in acc,
          do: acc,
          else: called_fragments(Map.fetch!(fragments, name).nodes, fragments, acc ++ [name])

      _, acc ->
        acc
    end)
  end

  defp node_parts(nodes, fragments, ctx) do
    Enum.reduce(nodes, [], fn node, acc ->
      merge_parts!(acc, one_parts(node, fragments, ctx), ctx)
    end)
  end

  defp one_parts(%Pyro.Template.For{body: b}, fragments, ctx), do: one_parts(b, fragments, ctx)

  defp one_parts(%If{then: t, else: e}, fragments, ctx) do
    yes = one_parts(t, fragments, ctx)
    no = if e, do: one_parts(e, fragments, ctx), else: []
    yes ++ Enum.reject(no, fn p -> Enum.any?(yes, &(&1.name == p.name)) end)
  end

  defp one_parts(%Element{} = el, fragments, ctx) do
    inner = node_parts(el.children, fragments, ctx)

    if el.part do
      own = %IR.Part{
        name: el.part,
        tag: el.tag,
        location: Error.source_location(ctx.file, el.line, el.column),
        contains_slot: contains?(el.children, fragments, &match?(%Slot{}, &1)),
        contains_component: contains?(el.children, fragments, &match?(%Component{}, &1))
      }

      # Shared names repeat: each is one part, of any element that has it.
      shared =
        for name <- el.shared_parts,
            do: %IR.Part{
              name: name,
              tag: el.tag,
              shared: true,
              location: Error.source_location(ctx.file, el.line, el.column)
            }

      merge_parts!(merge_parts!([own], shared, ctx), inner, ctx)
    else
      inner
    end
  end

  defp one_parts(%Component{} = c, fragments, ctx) do
    inner = node_parts(c.children ++ Enum.flat_map(c.slots, & &1.children), fragments, ctx)

    if c.part,
      do:
        merge_parts!(
          [
            %IR.Part{
              name: c.part,
              location: Error.source_location(ctx.file, c.line, c.column),
              contains_component: true
            }
          ],
          inner,
          ctx
        ),
      else: inner
  end

  defp one_parts(%Slot{children: c}, fragments, ctx),
    do: node_parts(c, fragments, ctx)

  # A fragment's parts are counted once, apart (`parts!/4`).
  defp one_parts(_node, _fragments, _ctx), do: []

  defp merge_parts!(acc, new, ctx) do
    # A shared name that is already there is the same part.
    new =
      Enum.reject(new, fn p -> Enum.any?(acc, &(&1.name == p.name and &1.shared and p.shared)) end)

    for p <- new, dup = Enum.find(acc, &(&1.name == p.name)) do
      Error.raise!(
        code: :duplicate_part,
        module: ctx.module,
        path: [:component, :template],
        location: p.location || dup.location,
        why:
          "two elements have `:part=\"#{p.name}\"`. A part name is used once, or in the two branches of an `:if` (a fragment's parts count once, wherever it renders)."
      )
    end

    acc ++ new
  end

  # `seen`: the fragments on the way, since a fragment may render itself.
  defp contains?(nodes, fragments, pred, seen \\ []) do
    Enum.any?(nodes, fn
      %FragmentCall{name: name} ->
        name not in seen and
          contains?(Map.fetch!(fragments, name).nodes, fragments, pred, [name | seen])

      node ->
        pred.(node) or contains?(Template.children(node), fragments, pred, seen)
    end)
  end

  # A fragment's args (`args: [node: {:map, ...}]`): typed as props are,
  # and named unlike the props, slots and states that a fragment reads, and
  # `id`, which it reads for `id_of`.
  defp fragment_args!(%D.Fragment{} = f, props, slots, states, ctx) do
    taken =
      [:id] ++
        Enum.map(props, & &1.name) ++ Enum.map(slots, & &1.name) ++ Enum.map(states, & &1.name)

    for {name, type} <- f.args do
      if name in taken,
        do:
          Error.raise!(
            code: :invalid_fragment,
            module: ctx.module,
            path: [:component, :fragment, f.name],
            location: Error.entity_location(f),
            why:
              "fragment #{inspect(f.name)} has the arg #{inspect(name)}, which is also the name of a prop, a slot, a state or `id`.",
            fix: "give the arg another name."
          )

      case type do
        {:optional, inner} -> {name, {:optional, type!(inner, f, ctx)}}
        _ -> {name, type!(type, f, ctx)}
      end
    end
  end

  # What a fragment reads: the props in its expressions and the slots it
  # renders or tests, through the fragments it renders, and in the args
  # that it passes.
  @doc false
  # Public through `Pyro.IR.Fragment.reads/2`.
  def reads(nodes, fragments, seen \\ []) do
    Enum.flat_map(nodes, fn
      %FragmentCall{name: name, attrs: attrs} ->
        Enum.flat_map(attrs, &attr_reads/1) ++
          if name in seen,
            do: [],
            else: reads(Map.fetch!(fragments, name).nodes, fragments, [name | seen])

      %Slot{name: name} = s ->
        [{:slot, name} | reads(s.children, fragments, seen)]

      %If{condition: c} = node ->
        expr_reads(c) ++ reads(Template.children(node), fragments, seen)

      %Pyro.Template.For{from: f, to: t, list: l, body: b} ->
        typed_reads(f) ++ typed_reads(t) ++ typed_reads(l) ++ reads([b], fragments, seen)

      %Element{} = el ->
        Enum.flat_map(el.attrs, &attr_reads/1) ++
          Enum.flat_map(el.on, fn {_, e} -> expr_reads(e) end) ++
          reads(el.children, fragments, seen)

      %Component{} = c ->
        Enum.flat_map(c.attrs, &attr_reads/1) ++
          Enum.flat_map(c.on, fn {_, e} -> expr_reads(e) end) ++
          Enum.flat_map(c.slots, fn s ->
            Enum.flat_map(s.attrs, &attr_reads/1) ++
              if(s.condition, do: expr_reads(s.condition), else: [])
          end) ++
          reads(Template.children(c), fragments, seen)

      %Expr{} = e ->
        expr_reads(e)

      _ ->
        []
    end)
    |> Enum.uniq()
  end

  defp attr_reads(%Attr{value: %Expr{} = e}), do: expr_reads(e)
  defp attr_reads(_), do: []

  defp expr_reads(%Expr{typed: typed}), do: typed_reads(typed)

  defp typed_reads({:var, _, name}), do: [{:prop, name}]
  defp typed_reads({:slotted, _, name}), do: [{:slot, name}]
  defp typed_reads({:id_of, :id, _}), do: [:id]
  defp typed_reads({:handled, _, name}), do: [{:event, name}]

  defp typed_reads({:emit, detail, name}) when is_atom(name),
    do: [{:event, name} | typed_reads(detail)]

  # A nested component's event, fired by the parent with a detail.
  defp typed_reads({:emit, _native?, name, detail}) when is_atom(name),
    do: [{:event, name} | typed_reads(detail)]

  # A nested component's event fired with its detail and this one's.
  defp typed_reads({:relay, name, detail}) when is_atom(name),
    do: [{:event, name} | typed_reads(detail)]

  # A function of the controller reads the values that it gets.
  defp typed_reads({:controller, args, fun}) when is_atom(fun), do: typed_reads(args)

  defp typed_reads(tuple) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> Enum.flat_map(&typed_reads/1)

  defp typed_reads(list) when is_list(list), do: Enum.flat_map(list, &typed_reads/1)
  defp typed_reads(_), do: []

  defp unused_fragments!(nodes, fragments, ctx) do
    used = fragment_calls(nodes, fragments, [])

    for {name, f} <- fragments, name not in used do
      Error.raise!(
        code: :unused_fragment,
        module: ctx.module,
        path: [:component, :fragment, name],
        location: f.location,
        why: "fragment #{inspect(name)} is not rendered by the template.",
        fix: "render it with `<.#{name} />`, or remove it."
      )
    end
  end

  # A nested component inside a `:for` gets an id that reads the loop's
  # variable (or its index), so each item renders its own id: both targets
  # render the component once per item, and LiveView and the DOM need
  # unique ids. `loops` holds a frame for each enclosing `:for`, innermost
  # first: `{:for, vars}`, or `{:fragment, name, args, loop_vars}` for the
  # body of a fragment that a `:for` calls, where `args` are the fragment's
  # args whose value reads `loop_vars`.
  defp loop_ids!(nodes, loops, fragments, ctx) when is_list(nodes),
    do: Enum.each(nodes, &loop_ids!(&1, loops, fragments, ctx))

  defp loop_ids!(%Pyro.Template.For{} = n, loops, fragments, ctx),
    do:
      loop_ids!(
        n.body,
        [{:for, Enum.reject([n.var, n.index], &is_nil/1)} | loops],
        fragments,
        ctx
      )

  defp loop_ids!(%FragmentCall{name: name} = n, [frame | _] = loops, fragments, ctx) do
    in_fragment? = Enum.any?(loops, &match?({:fragment, ^name, _, _}, &1))

    with false <- in_fragment?, %{nodes: nodes} <- Map.get(fragments, name) do
      loop_vars = frame_vars(frame)

      args =
        for %Attr{name: arg, value: %Expr{quoted: quoted}} <- n.attrs,
            reads_any?(quoted, loop_vars),
            do: String.to_atom(arg)

      loop_ids!(nodes, [{:fragment, name, args, loop_vars} | loops], fragments, ctx)
    end
  end

  defp loop_ids!(%Component{} = n, [frame | _] = loops, fragments, ctx) do
    vars = frame_vars(frame)

    for %Attr{name: "id", value: %Expr{quoted: quoted}} = a <- n.attrs,
        not reads_any?(quoted, vars) do
      Error.raise!(
        [
          code: :loop_id,
          module: ctx.module,
          path: [:component, :template],
          location: Error.source_location(ctx.file, a.line, a.column)
        ] ++ loop_id_text(frame, n.module, quoted)
      )
    end

    loop_ids!(Template.children(n), loops, fragments, ctx)
  end

  defp loop_ids!(node, loops, fragments, ctx),
    do: loop_ids!(Template.children(node), loops, fragments, ctx)

  defp frame_vars({:for, vars}), do: vars
  defp frame_vars({:fragment, _name, args, _loop_vars}), do: args

  defp loop_id_text({:for, [var | _] = vars}, module, quoted) do
    [
      why:
        "the `id` of #{inspect(module)} inside a `:for` does not read the loop variable #{Enum.map_join(vars, " or ", &"`#{&1}`")}, so every item renders the same id.",
      fix:
        "add a value of the item that tells it apart: `id={#{Macro.to_string(quoted)} <> \"-\" <> #{var}.id}`."
    ]
  end

  defp loop_id_text({:fragment, name, [], [var | _]}, module, quoted) do
    [
      why:
        "the `id` of #{inspect(module)} in fragment #{inspect(name)}, which a `:for` renders, does not read an arg that tells the items apart: no arg of the call reads the loop variable `#{var}`, so every item renders the same id.",
      fix:
        "pass the item to the fragment (`<.#{name} #{var}={#{var}} />`, with `args: [#{var}: ...]`), and read it in the id: `id={#{Macro.to_string(quoted)} <> \"-\" <> #{var}.id}`."
    ]
  end

  defp loop_id_text({:fragment, name, [arg | _] = args, _loop_vars}, module, quoted) do
    [
      why:
        "the `id` of #{inspect(module)} in fragment #{inspect(name)}, which a `:for` renders, does not read the arg #{Enum.map_join(args, " or ", &"`#{&1}`")} that the call passes from the loop, so every item renders the same id.",
      fix:
        "add a value of the item that tells it apart: `id={#{Macro.to_string(quoted)} <> \"-\" <> #{arg}.id}`."
    ]
  end

  defp reads_any?(quoted, vars) do
    {_, found?} =
      Macro.prewalk(quoted, false, fn
        {name, _, context} = ast, acc when is_atom(name) and is_atom(context) ->
          {ast, acc or name in vars}

        ast, acc ->
          {ast, acc}
      end)

    found?
  end

  defp fragment_calls(nodes, fragments, seen) do
    calls =
      collect(nodes, fn
        %FragmentCall{name: n} -> [n]
        _ -> []
      end)
      |> Enum.uniq()

    Enum.reduce(calls -- seen, seen ++ calls, fn name, acc ->
      fragment_calls(Map.fetch!(fragments, name).nodes, fragments, acc)
    end)
    |> Enum.uniq()
  end

  defp unused_slots!(nodes, fragments, slots, ctx) do
    rendered =
      collect(nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes), fn
        %Slot{name: n} -> [n]
        _ -> []
      end)

    for slot <- slots, slot.name not in rendered do
      Error.raise!(
        code: :unused_slot,
        module: ctx.module,
        path: [:component, :slot, slot.name],
        location: Error.section_location(ctx.dsl, [:component]),
        why: "slot #{inspect(slot.name)} is declared, but the template does not render it.",
        fix:
          if(slot.name == :inner_block,
            do: "render it with `<:slot>`.",
            else: ~s(render it with `<:slot name="#{slot.name}">`.)
          )
      )
    end
  end

  # The help of the keys of the directives (`roving`, `active_descendant`,
  # `zoom_keys`): `data-keys-help` on the element that they bind, the root
  # or a part, as `:keys` writes it (`Pyro.Keys.Extension`).
  defp keys_help(nodes_and_fragments, []), do: nodes_and_fragments

  defp keys_help({nodes, fragments}, directive_keys) do
    by_target =
      directive_keys
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Map.new(fn {target, lists} -> {target, List.flatten(lists)} end)

    put = fn %Element{} = el, entries ->
      Pyro.Keys.Extension.put_help(el, entries, %{line: el.line, column: el.column})
    end

    root = fn
      %Element{} = el -> put.(el, Map.get(by_target, :root, []))
      other -> other
    end

    parts = fn
      %Element{part: part} = el when is_map_key(by_target, part) and part != nil ->
        put.(el, Map.fetch!(by_target, part))

      other ->
        other
    end

    nodes =
      nodes
      |> Enum.map(fn
        %If{} = n -> %{n | then: root.(n.then), else: n.else && root.(n.else)}
        n -> root.(n)
      end)
      |> Template.map(parts)

    fragments =
      Map.new(fragments, fn {name, f} -> {name, %{f | nodes: Template.map(f.nodes, parts)}} end)

    {nodes, fragments}
  end

  # Every key that the component takes while the focus is in it: its
  # directives', its template's `:keys`, and those of the components in
  # its template, `[%{keys: text, help: text | nil, component: module}]`.
  defp component_keys(module, directive_keys, nodes, fragments) do
    all = nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes)

    own =
      for {_target, entries} <- directive_keys,
          e <- entries,
          do: %{keys: e.keys, help: e.help, component: module}

    template =
      collect(all, fn
        # An element's, or a nested component's (on its root element).
        %{ext: ext} when is_list(ext) ->
          for %Pyro.Template.Directive{name: :keys, value: %{bindings: bindings}} <- ext,
              b <- bindings,
              do: %{keys: b.text, help: b.help, component: module}

        _ ->
          []
      end)

    nested =
      for m <- used_components(nodes, fragments),
          m != module,
          ir = component_ir(m),
          k <- ir.keys,
          do: k

    Enum.uniq(own ++ template ++ nested)
  end

  defp used_components(nodes, fragments) do
    collect(nodes ++ Enum.flat_map(Map.values(fragments), & &1.nodes), fn
      %Component{module: m} -> [m]
      _ -> []
    end)
    |> Enum.uniq()
  end

  defp link!(props, roots, ctx) do
    for %IR.Prop{live_view: :link} = p <- props do
      ok =
        Enum.all?(roots, fn root ->
          root.tag == "a" and
            Enum.any?(
              root.attrs,
              &match?(
                %Attr{name: "href", value: %Expr{quoted: {name, _, c}}}
                when name == p.name and is_atom(c),
                &1
              )
            )
        end)

      unless ok do
        Error.raise!(
          code: :prop_type,
          module: ctx.module,
          path: [:component, :prop, p.name],
          location: p.location,
          why:
            "prop #{inspect(p.name)} has `live_view: :link`, but the root is not an `<a href={#{p.name}}>`.",
          fix: "use `live_view: :link` only for the href of a link root."
        )
      end
    end
  end

  defp detail_type?(t) when t in [:string, :boolean, :integer, :float, :id], do: true
  defp detail_type?({:enum, [_ | _] = values}), do: Enum.all?(values, &is_atom/1)
  # A value that may be missing, such as a choice of "none": nil in
  # LiveView's detail, undefined in Solid's.
  defp detail_type?({:optional, t}), do: detail_type?(t)
  # A browser `File`, which a controller sends (FileInput's `change` in
  # Solid); LiveView takes files through its uploads.
  defp detail_type?(:file), do: true
  # A list of values, such as the checked options of a group.
  defp detail_type?({:list, t}), do: detail_type?(t)
  # A record of them, such as a chosen option `%{value:, label:}`.
  defp detail_type?({:map, [_ | _] = fields}), do: Enum.all?(fields, &detail_type?(elem(&1, 1)))
  defp detail_type?(_), do: false

  # A `live_view: :navigate` prop is read by the `href` of an `<a>`, alone or
  # in an `||` with other props (`href={back_href || back_navigate}`).
  defp navigate!(props, nodes, ctx) do
    hrefs =
      collect(nodes, fn
        %Element{tag: "a", attrs: attrs} ->
          for %Attr{name: "href", value: %Expr{typed: t}} <- attrs, do: href_vars(t)

        _ ->
          []
      end)
      |> List.flatten()

    for %IR.Prop{live_view: :navigate} = p <- props, p.name not in hrefs do
      Error.raise!(
        code: :prop_type,
        module: ctx.module,
        path: [:component, :prop, p.name],
        location: p.location,
        why:
          "prop #{inspect(p.name)} has `live_view: :navigate`, but no `<a>` reads it in its `href`.",
        fix: "write `href={#{p.name}}` (or `href={other || #{p.name}}`) on the link."
      )
    end
  end

  @doc false
  # The props that an `href` reads: `back_href || back_navigate` gives both.
  def href_vars({:var, _, name}), do: [name]
  def href_vars({:op, _, :default, [a, b]}), do: href_vars(a) ++ href_vars(b)
  def href_vars(_), do: []

  # The parts that `id_of/1` names, each a part of the template.
  defp id_parts!(term, parts, ctx) do
    names = term |> id_uses([]) |> Enum.uniq()

    for name <- names, not Enum.any?(parts, &(&1.name == name)) do
      Error.raise!(
        code: :unknown_reference,
        module: ctx.module,
        path: [:component, :template],
        location: Error.section_location(ctx.dsl, [:component]),
        why: "`id_of(#{inspect(name)})` names no part of the template.",
        fix: "give the element `:part=\"#{name}\"`, or name one of its parts."
      )
    end

    names
  end

  defp id_uses({:id_of, :id, name}, acc) when is_atom(name), do: [name | acc]
  defp id_uses(%_{} = s, acc), do: s |> Map.from_struct() |> Map.values() |> id_uses(acc)
  defp id_uses(t, acc) when is_tuple(t), do: t |> Tuple.to_list() |> id_uses(acc)
  defp id_uses(l, acc) when is_list(l), do: Enum.reduce(l, acc, &id_uses/2)
  defp id_uses(m, acc) when is_map(m), do: m |> Map.values() |> id_uses(acc)
  defp id_uses(_, acc), do: acc

  defp focus_part!(%IR.Component{focus_part: nil}, _ctx), do: :ok

  defp focus_part!(ir, ctx) do
    unless Enum.any?(ir.parts, &(&1.name == ir.focus_part)) do
      Error.raise!(
        code: :unknown_focus_part,
        module: ctx.module,
        path: [:component, :focus_part],
        location: Error.option_location(ctx.dsl, [:component], :focus_part),
        why: "`focus_part` names #{inspect(ir.focus_part)}, which the template does not declare.",
        suggestions: Error.did_you_mean(ir.focus_part, Enum.map(ir.parts, & &1.name))
      )
    end
  end

  defp custom_properties(entities, prefix, component) do
    for %D.CustomProperty{} = cp <- entities do
      %IR.CustomProperty{
        name: cp.name,
        type: cp.type,
        css_name: "--#{prefix}-#{Names.kebab(component)}-#{Names.kebab(cp.name)}",
        description: cp.description,
        guide: cp.guide,
        themeable: cp.themeable?,
        location: Error.entity_location(cp)
      }
    end
  end

  # Stories ---------------------------------------------------------------------------

  defp stories!(dsl, ir, ctx) do
    entities = Transformer.get_entities(dsl, [:component, :stories])

    stories =
      for %D.Story{} = s <- entities do
        props = story_props!(s.props, ir, s, :props, ctx)
        slots = story_slots!(s.slots, ir, s, ctx)

        %IR.Story{
          name: s.name,
          description: s.description,
          locale: s.locale,
          time_zone: s.time_zone,
          handles: handles!(Enum.map(s.handles, &handle_name/1), ir, s, ctx),
          controls: controls!(s.handles, ir, s, ctx),
          dir: s.dir,
          frame: frame!(s, ctx),
          props: props,
          slots: slots,
          expect: Enum.map(s.checks, &dsl_check!(&1, ir, s, ctx)),
          cells: [
            %IR.Story.Cell{
              id: Atom.to_string(s.name),
              label: Atom.to_string(s.name),
              props: props
            }
          ]
        }
      end

    entities
    |> Enum.filter(&is_struct(&1, D.Matrix))
    |> Enum.reduce(stories, &apply_matrix(&1, &2, ir))
  end

  # The element around the component in Studio: one of `IR.Story.frames/0`.
  defp frame!(%D.Story{frame: nil}, _ctx), do: nil

  defp frame!(%D.Story{frame: frame} = s, ctx) do
    if frame in IR.Story.frames() do
      frame
    else
      Error.raise!(
        code: :unknown_story_frame,
        module: ctx.module,
        path: [:component, :stories, s.name],
        location: Error.property_location(s, :frame),
        why:
          "#{label(s)} has the frame #{inspect(frame)}, which is not one of #{Enum.map_join(IR.Story.frames(), ", ", &inspect/1)}.",
        suggestions: Error.did_you_mean(frame, IR.Story.frames())
      )
    end
  end

  defp story_props!(given, ir, entity, field, ctx) do
    Map.new(given, fn {name, value} ->
      case Enum.find(ir.props, &(&1.name == name)) do
        nil ->
          story_error!(
            entity,
            field,
            "#{label(entity)} sets the unknown prop #{inspect(name)}.",
            Error.did_you_mean(name, Enum.map(ir.props, & &1.name)),
            ctx
          )

        prop ->
          if value != nil and not fits?(value, prop.type, ctx) do
            code = if prop.type == :icon, do: :unknown_icon, else: :unknown_story_value

            Error.raise!(
              code: code,
              module: ctx.module,
              path: [:component, :stories, Map.get(entity, :name)],
              location: Error.property_location(entity, field),
              why:
                "#{label(entity)} sets #{inspect(name)} to #{inspect(value)}, which does not fit its type #{Types.show(prop.type)}."
            )
          end

          {name, value}
      end
    end)
  end

  defp story_slots!(given, ir, entity, ctx) do
    Map.new(given, fn {name, content} ->
      unless Enum.any?(ir.slots, &(&1.name == name)),
        do:
          story_error!(
            entity,
            :slots,
            "#{label(entity)} fills the unknown slot #{inspect(name)}.",
            Error.did_you_mean(name, Enum.map(ir.slots, & &1.name)),
            ctx
          )

      arg = Enum.find_value(ir.slots, &(&1.name == name && &1.arg))
      content = slot_content!(content, entity, ctx)

      if arg == nil and IR.Story.Arg.used?(content),
        do:
          story_error!(
            entity,
            :slots,
            "#{label(entity)} reads `{:arg, ...}` in the slot #{inspect(name)}, which gets no value.",
            [],
            ctx
          )

      {name, content}
    end)
  end

  defp label(%D.Story{name: n}), do: "story #{inspect(n)}"
  defp label(%D.Expect{name: n}), do: "expectation #{inspect(n)}"

  defp story_error!(entity, field, why, suggestions, ctx) do
    Error.raise!(
      code: :unknown_story_value,
      module: ctx.module,
      path: [:component, :stories, Map.get(entity, :name)],
      location: Error.property_location(entity, field),
      why: why,
      suggestions: suggestions
    )
  end

  @lorem ~w(lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua)

  defp slot_content!({:lorem, words}, _e, _ctx),
    do: @lorem |> Stream.cycle() |> Enum.take(words) |> Enum.join(" ") |> String.capitalize()

  defp slot_content!(text, _e, _ctx) when is_binary(text), do: text
  defp slot_content!(list, e, ctx) when is_list(list), do: Enum.map(list, &slot_item!(&1, e, ctx))
  defp slot_content!({:arg, _} = arg, e, ctx), do: [slot_item!(arg, e, ctx)]

  defp slot_content!(other, e, ctx),
    do: story_error!(e, :slots, "#{label(e)} has the slot content #{inspect(other)}.", [], ctx)

  defp slot_item!({:lorem, _} = l, e, ctx), do: slot_content!(l, e, ctx)
  defp slot_item!({:arg, path}, _e, _ctx), do: %IR.Story.Arg{path: List.wrap(path)}

  # An entry of a slot with entries: `{[id: "name"], content}`.
  defp slot_item!({attrs, content}, e, ctx) when is_list(attrs) and attrs != [],
    do: %IR.Story.Entry{attrs: Map.new(attrs), content: slot_content!(content, e, ctx)}

  defp slot_item!({module, props}, e, ctx) when is_atom(module),
    do: slot_item!({module, props, []}, e, ctx)

  defp slot_item!({module, props, slots}, e, ctx) when is_atom(module) and is_list(props),
    do: slot_item!({module, props, slots, []}, e, ctx)

  # `{Module, props, slots, handles: [:run]}`: the child's events that the
  # story handles.
  defp slot_item!({module, props, slots, opts}, e, ctx)
       when is_atom(module) and is_list(props) and is_list(opts) do
    handles =
      case Keyword.split(opts, [:handles]) do
        {handles, []} ->
          Keyword.get(handles, :handles, [])

        {_, other} ->
          story_error!(
            e,
            :slots,
            "#{label(e)} gives #{inspect(module)} the options #{inspect(Keyword.keys(other))}; a component in a slot takes only `handles:`.",
            [],
            ctx
          )
      end

    %IR.Story.Child{
      handles: List.wrap(handles),
      module: module,
      props:
        Map.new(props, fn
          {k, {:arg, path}} -> {k, %IR.Story.Arg{path: List.wrap(path)}}
          kv -> kv
        end),
      slots: Map.new(slots, fn {k, v} -> {k, slot_content!(v, e, ctx)} end)
    }
  end

  defp slot_item!(text, _e, _ctx) when is_binary(text), do: text
  defp slot_item!(other, e, ctx), do: slot_content!(other, e, ctx)

  defp apply_matrix(%D.Matrix{} = m, stories, ir) do
    base =
      Enum.find(stories, &(&1.name == m.story)) ||
        %IR.Story{name: m.story, cells: []}

    axes =
      Enum.map(m.variant, fn name ->
        values =
          case Enum.find(ir.props, &(&1.name == name)) do
            %{type: {:enum, values}} -> values
            %{type: :boolean} -> [false, true]
            _ -> []
          end

        {name, values}
      end) ++ m.props

    themes = if m.theme == [], do: [nil], else: m.theme

    cells =
      for combo <- combos(axes), theme <- themes do
        label =
          [Enum.map(combo, fn {k, v} -> "#{k}=#{v}" end), theme && "#{theme}"]
          |> List.flatten()
          |> Enum.reject(&(&1 in [nil, false]))

        %IR.Story.Cell{
          id: Enum.join([base.name | Enum.map(label, &String.replace(&1, "=", "-"))], "--"),
          label: Enum.join(label, " "),
          theme: theme,
          props: Map.merge(base.props, Map.new(combo))
        }
      end

    story = %{base | cells: cells}

    if Enum.any?(stories, &(&1.name == story.name)),
      do: Enum.map(stories, &if(&1.name == story.name, do: story, else: &1)),
      else: stories ++ [story]
  end

  defp combos([]), do: [[]]

  defp combos([{name, values} | rest]),
    do: for(v <- values, c <- combos(rest), do: [{name, v} | c])

  # Expectations ------------------------------------------------------------------

  # Behavior specs: each step's element as data for the browser test
  # (`%{"part" => "toggle"}`, `%{"root" => true}`, or a member by its
  # position among the members, `%{"member" => ".pyro-tab", "index" => 1}`).
  defp behaviors!(dsl, ir, ctx) do
    for %D.Behavior{} = b <- Transformer.get_entities(dsl, [:component, :conformance]) do
      story =
        Enum.find(ir.stories, &(&1.name == b.story)) ||
          behavior_error!(
            b,
            "the behavior names the story #{inspect(b.story)}, which does not exist.",
            ctx
          )

      # A story that drops a slot entry on an event (`handles remove:
      # {:drop, :attachment, :id}`) drops it here too, after the step that
      # sees the event, so later steps find the entries by their new place.
      {steps, _story} =
        Enum.map_reduce(b.steps, story, fn step, story ->
          {behavior_step!(step, ir, story, b, ctx), dropped(story, step)}
        end)

      %{name: b.name, story: b.story, viewport: b.viewport, steps: steps}
    end
  end

  defp dropped(story, %D.Step{kind: :emitted, event: event, detail: detail}) do
    case story.controls[event] do
      {:drop, slot, key} ->
        value = Keyword.get(detail, key)

        entries =
          story.slots
          |> Map.get(slot, [])
          |> List.wrap()
          |> Enum.reject(&match?(%IR.Story.Child{props: %{value: ^value}}, &1))

        %{story | slots: Map.put(story.slots, slot, entries)}

      _ ->
        story
    end
  end

  # `set_props`: the later steps see the story with the new props.
  defp dropped(story, %D.Step{kind: :set_props, props: props}),
    do: %{story | props: Map.merge(story.props, Map.new(props))}

  defp dropped(story, _step), do: story

  defp behavior_step!(step, ir, story, b, ctx) do
    case step do
      %D.Step{kind: :not_emitted, event: event} ->
        unless Enum.any?(ir.events, &(&1.name == event)),
          do:
            behavior_error!(
              b,
              "`not_emitted #{inspect(event)}` names no event of the component.",
              ctx
            )

        %{"kind" => "not_emitted", "event" => Atom.to_string(event)}

      # `attrs part: :trigger, aria_expanded: "true"`: the element's key,
      # then the attributes.
      %D.Step{kind: :attrs, target: [element | attrs]} ->
        # `where:` belongs to the element.
        {where, attrs} = Keyword.split(attrs, [:where])

        %{
          "kind" => "attrs",
          "target" => behavior_target!([element | where], ir, story, b, ctx),
          "attrs" =>
            Map.new(attrs, fn {k, v} ->
              {Names.kebab(k), if(v == true, do: "", else: v && to_string(v))}
            end)
        }

      # `property part: :control, checked: false`: DOM properties, by
      # their camelCase names.
      %D.Step{kind: :property, target: [element | props]} ->
        %{
          "kind" => "property",
          "target" => behavior_target!([element], ir, story, b, ctx),
          "properties" => Map.new(props, fn {k, v} -> {Names.camel(k), v} end)
        }

      # `click part: :panel, outside: true`: a press just outside the
      # element, such as on a modal dialog's backdrop.
      %D.Step{kind: :click, target: target} when is_list(target) ->
        {outside, target} = Keyword.pop(target, :outside, false)

        %{
          "kind" => "click",
          "target" => behavior_target!(target, ir, story, b, ctx),
          "outside" => outside == true
        }

      # `drag part: :event, to: [part: :hours], at: {0.5, 0.25}`: the
      # element, where it goes, and the point of it (fractions of its box).
      %D.Step{kind: :drag, target: target} when is_list(target) ->
        drag_step!(target, ir, story, b, ctx)

      %D.Step{kind: :drop, target: target} when is_list(target) ->
        {at, target} = Keyword.pop(target, :at, {0.5, 0.5})

        %{
          "kind" => "drop",
          "target" => behavior_target!(target, ir, story, b, ctx),
          "at" => behavior_point!(at, b, ctx)
        }

      %D.Step{kind: kind, target: target}
      when kind in [:focus, :focused, :open, :closed, :hover, :visible, :not_visible, :in_view] ->
        %{
          "kind" => Atom.to_string(kind),
          "target" => behavior_target!(target, ir, story, b, ctx)
        }

      %D.Step{kind: kind, key: key} when kind in [:press, :selection] ->
        %{"kind" => Atom.to_string(kind), "key" => key}

      %D.Step{kind: :wait, ms: ms} ->
        %{"kind" => "wait", "ms" => ms}

      # `set_props open: false`: the caller renders the component again
      # with the props merged into the story's.
      %D.Step{kind: :set_props, props: props} ->
        %{
          "kind" => "set_props",
          "props" =>
            Map.new(props, fn {name, value} ->
              {Atom.to_string(name), set_prop!(name, value, ir, step, ctx)}
            end)
        }

      %D.Step{kind: :emitted, event: event, detail: detail} ->
        unless Enum.any?(ir.events, &(&1.name == event)),
          do:
            behavior_error!(
              b,
              "`emitted #{inspect(event)}` names no event of the component.",
              ctx
            )

        %{
          "kind" => "emitted",
          "event" => Atom.to_string(event),
          "detail" => Map.new(detail, fn {k, v} -> {Atom.to_string(k), v} end)
        }
    end
  end

  # `in: {Toast, "saved"}`, alone or with a `part:` of that component: the
  # slotted component by its `value`, as the story's children give it, by
  # its position among the story's children of that module.
  defp behavior_target!(target, ir, story, b, ctx) when is_list(target) do
    case Keyword.pop(target, :in) do
      {nil, target} ->
        element_target!(target, ir, story, b, ctx)

      {{module, value}, []} when is_atom(module) ->
        inner_target!(module, value, nil, story, b, ctx)

      {{module, value}, [part: part]} when is_atom(module) ->
        inner_target!(module, value, part, story, b, ctx)

      {other, _} ->
        behavior_error!(
          b,
          "`in: #{inspect(other)}` is not a slotted component: write `in: {Pyro.Components.Toast, \"saved\"}`, alone or with `part: :x`.",
          ctx
        )
    end
  end

  defp behavior_target!(target, ir, story, b, ctx),
    do: element_target!(target, ir, story, b, ctx)

  defp drag_step!(target, ir, story, b, ctx) do
    {to, target} = Keyword.pop(target, :to)
    {at, target} = Keyword.pop(target, :at, {0.5, 0.5})

    unless Keyword.keyword?(to) and to != [],
      do:
        behavior_error!(
          b,
          "`drag` takes the element where it goes, `to: [part: :x]` (or another element).",
          ctx
        )

    %{
      "kind" => "drag",
      "target" => behavior_target!(target, ir, story, b, ctx),
      "to" => behavior_target!(to, ir, story, b, ctx),
      "at" => behavior_point!(at, b, ctx)
    }
  end

  # `at: {0.5, 0.25}`: a point of an element, as fractions of its width and
  # height.
  defp behavior_point!({x, y}, _b, _ctx) when is_number(x) and is_number(y),
    do: %{"x" => x, "y" => y}

  defp behavior_point!(at, b, ctx),
    do:
      behavior_error!(
        b,
        "`at: #{inspect(at)}` is not a point: write `at: {0.5, 0.25}`, fractions of the element's width and height.",
        ctx
      )

  defp inner_target!(module, value, part, story, b, ctx) do
    inner =
      component_ir(module) ||
        behavior_error!(b, "`in:` names #{inspect(module)}, which is not a component.", ctx)

    if part != nil and not Enum.any?(inner.parts, &(&1.name == part)),
      do:
        behavior_error!(
          b,
          "the behavior names the part #{inspect(part)} of #{inspect(module)}, which its template does not declare.",
          ctx
        )

    index =
      story.slots
      |> Map.values()
      |> Enum.flat_map(&List.wrap/1)
      |> Enum.filter(&match?(%IR.Story.Child{module: ^module}, &1))
      |> Enum.find_index(&(Map.get(&1.props, :value) == value))

    if index == nil,
      do:
        behavior_error!(
          b,
          "the story has no #{inspect(module)} with the value #{inspect(value)}.",
          ctx
        )

    target = %{"in" => "." <> inner.root_class, "index" => index}
    if part, do: Map.put(target, "part", Names.kebab(part)), else: target
  end

  defp element_target!([root: true], _ir, _story, _b, _ctx), do: %{"root" => true}

  # `text: "Edit"`: the innermost element with this text, such as a
  # slotted menu item.
  defp element_target!([text: text], _ir, _story, _b, _ctx) when is_binary(text),
    do: %{"text" => text}

  # `label: "B-1"`: the element with this `aria-label`, such as a button
  # without text.
  defp element_target!([label: label], _ir, _story, _b, _ctx) when is_binary(label),
    do: %{"label" => label}

  defp element_target!([part: part], ir, _story, b, ctx) do
    unless Enum.any?(ir.parts, &(&1.name == part)),
      do:
        behavior_error!(
          b,
          "the behavior names the part #{inspect(part)}, which the template does not declare.",
          ctx
        )

    %{"part" => Names.kebab(part)}
  end

  # `part: :day, where: [data_day: "2026-11-12"]`: the first such part
  # with these attributes.
  defp element_target!([part: part, where: where], ir, story, b, ctx) do
    unless Keyword.keyword?(where) and where != [],
      do:
        behavior_error!(
          b,
          "`where:` takes attributes, such as `where: [data_day: \"2026-11-12\"]`.",
          ctx
        )

    [part: part]
    |> element_target!(ir, story, b, ctx)
    |> Map.put("where", Map.new(where, fn {k, v} -> {Names.kebab(k), to_string(v)} end))
  end

  defp element_target!([{slot, value}], ir, story, b, ctx) do
    with %IR.Slot{member: m} when m != nil <- Enum.find(ir.slots, &(&1.name == slot)),
         index when index != nil <-
           story.slots
           |> Map.get(slot, [])
           |> List.wrap()
           |> Enum.find_index(&match?(%IR.Story.Child{props: %{value: ^value}}, &1)) do
      %{"member" => "." <> component_ir(m).root_class, "index" => index}
    else
      _ ->
        behavior_error!(
          b,
          "the behavior names `#{slot}: #{inspect(value)}`, but the story has no #{slot} member with that value.",
          ctx
        )
    end
  end

  defp element_target!(target, _ir, _story, b, ctx),
    do:
      behavior_error!(
        b,
        "#{inspect(target)} is not an element: use `part: :x`, `root: true`, `text: \"x\"`, `label: \"x\"`, a member, such as `tab: \"x\"`, or `in: {Component, \"value\"}`.",
        ctx
      )

  # A prop of `set_props`: a prop of the component, with a value of its
  # type. Returns the value as JSON has it (an enum value as a string).
  defp set_prop!(name, value, ir, step, ctx) do
    {why, suggestions, code} =
      case Enum.find(ir.props, &(&1.name == name)) do
        nil ->
          {"`set_props` sets the unknown prop #{inspect(name)}.",
           Error.did_you_mean(name, Enum.map(ir.props, & &1.name)), :unknown_story_value}

        prop ->
          if value == nil or fits?(value, prop.type, ctx),
            do: {nil, [], nil},
            else:
              {"`set_props` sets #{inspect(name)} to #{inspect(value)}, which does not fit its type #{Types.show(prop.type)}.",
               [], if(prop.type == :icon, do: :unknown_icon, else: :unknown_story_value)}
      end

    if why,
      do:
        Error.raise!(
          code: code,
          module: ctx.module,
          path: [:component, :conformance, :behavior],
          location: Error.property_location(step, :props),
          why: why,
          suggestions: suggestions
        )

    if is_atom(value) and value not in [true, false, nil], do: Atom.to_string(value), else: value
  end

  defp behavior_error!(b, why, ctx) do
    Error.raise!(
      code: :invalid_expectation,
      module: ctx.module,
      path: [:component, :conformance, :behavior],
      location: Error.entity_location(b),
      why: why
    )
  end

  defp expectations!(dsl, ir, ctx) do
    for %D.Expect{} = x <- Transformer.get_entities(dsl, [:component, :conformance]) do
      %IR.Expectation{
        name: x.name,
        location: Error.entity_location(x),
        given: story_props!(x.given, ir, x, :given, ctx),
        slots: story_slots!(x.slots, ir, x, ctx),
        handles: handles!(x.handles, ir, x, ctx),
        checks: Enum.map(x.checks, &dsl_check!(&1, ir, x, ctx))
      }
    end
  end

  defp dsl_check!(%D.Check{kind: :root} = c, ir, x, ctx),
    do:
      check!(:root, %{tag: c.tag && Atom.to_string(c.tag), attrs: attrs_map(c.attrs)}, ir, x, ctx)

  defp dsl_check!(%D.Check{kind: kind} = c, ir, x, ctx) when kind in [:attr],
    do: check!(:attr, %{name: Names.kebab(c.name), value: attr_value(c.value)}, ir, x, ctx)

  defp dsl_check!(%D.Check{kind: :no_attr} = c, ir, x, ctx),
    do: check!(:no_attr, %{name: Names.kebab(c.name)}, ir, x, ctx)

  defp dsl_check!(%D.Check{kind: kind} = c, ir, x, ctx) when kind in [:part, :no_part],
    do: check!(kind, %{name: c.name}, ir, x, ctx)

  defp dsl_check!(%D.Check{kind: :text} = c, ir, x, ctx),
    do: check!(:text, %{name: c.name, value: c.value}, ir, x, ctx)

  defp dsl_check!(%D.Check{kind: kind} = c, ir, x, ctx) when kind in [:component, :no_component],
    do: check!(kind, %{module: c.module}, ir, x, ctx)

  defp check!(kind, args, ir, entity, ctx) do
    parts = Enum.map(ir.parts, & &1.name)

    cond do
      kind in [:part, :no_part, :text] and args.name not in parts ->
        expectation_error!(
          entity,
          :expect,
          "#{label(entity)} checks the part #{inspect(args.name)}, which the template does not declare.",
          ctx
        )

      kind in [:component, :no_component] and args.module not in ir.uses_components and
          not Enum.any?(ir.slots, &(&1.member == args.module)) ->
        expectation_error!(
          entity,
          :expect,
          "#{label(entity)} checks #{inspect(args.module)}, which the template does not render.",
          ctx
        )

      true ->
        %IR.Check{kind: kind, args: args}
    end
  end

  defp expectation_error!(entity, field, why, ctx) do
    Error.raise!(
      code: :invalid_expectation,
      module: ctx.module,
      path: [:component, :conformance],
      location: Error.property_location(entity, field) || Error.entity_location(entity),
      why: why
    )
  end

  defp attrs_map(attrs), do: Map.new(attrs, fn {k, v} -> {Names.kebab(k), attr_value(v)} end)

  defp attr_value(true), do: true
  defp attr_value(v) when is_binary(v), do: v
  defp attr_value(v), do: to_string(v)
end
