defmodule Pyro.Emitter.LiveView.Hook do
  @moduledoc """
  The colocated hook of a LiveView component with state (`state` and
  `action` in the DSL).

  The server renders the first paint, with each state at its default. The
  hook keeps the state, runs the actions that the template binds
  (`:on-click={toggle()}`), and sets every attribute that reads a state,
  on the root or on a part, through `this.js()`, so a patch from the
  server keeps them. The props that those attributes and the actions read
  come in the root's `data-props` (JSON), and an event that an action
  emits goes to the root's `data-on-<event>`: an event name is pushed with
  the detail, a `%JS{}` is executed. A `JS.dispatch` alone is dispatched
  from the root with the event's detail in `detail`: a parent binds a
  nested component's event to its controller that way
  (`:on-change={controller(:picked)}`).

      <section id={@id} phx-hook=".Section" data-props={...} data-on-toggle={@on_toggle}>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".Section">
        export default { mounted() { ... }, updated() { ... }, toggle() { ... } }
      </script>
  """

  alias Pyro.IR
  alias Pyro.IR.Names
  alias Pyro.Template
  alias Pyro.Template.{Attr, Attributes, Element, Expr, Lower, Types}

  @not_bubbling ~w(toggle beforetoggle focus blur load error scroll mouseenter mouseleave)

  @doc """
  The DOM event that a nested component dispatches for
  `:on-x={controller(:fun)}`, such as `pyro-value-input:picked`.
  """
  def dispatched(%IR.Component{root_class: root_class}, fun),
    do: "#{root_class}:#{Names.kebab(fun)}"

  @doc """
  The DOM event that a nested component dispatches for an event that this
  component fires with the child's detail
  (`:on-select={emit(:row_menu, item: detail(:id))}`), such as
  `pyro-gantt:row-menu`; a second binding of the same event with another
  detail gets `-2`. `relay` is the binding's typed form: `{:relay, name,
  detail}`, or `{:relay_cond, clauses}` for an `if` or `cond` that picks
  the event, named by its first event.
  """
  def relayed(%IR.Component{} = c, relay) do
    name = relay_name(relay)

    index =
      c
      |> relays()
      |> Enum.filter(&(relay_name(&1) == name))
      |> Enum.find_index(&(&1 == relay))

    suffix = if index in [nil, 0], do: "", else: "-#{index + 1}"
    "#{c.root_class}:#{Names.kebab(name)}#{suffix}"
  end

  @doc """
  The values of the render that a relayed event's binding dispatches
  (`relayed/2`), which the hook cannot compute: the fields of the detail
  that do not read `detail(...)`, `[{key, typed}]`; for an `if` or `cond`,
  one such list per branch, in order.
  """
  def relay_values({:relay, _name, detail}),
    do: Enum.reject(detail, fn {_, v} -> Types.reads_detail?(v) end)

  def relay_values({:relay_action, _action, args}),
    do: Enum.reject(args, fn {_, v} -> Types.reads_detail?(v) end)

  def relay_values({:relay_cond, clauses}),
    do: for({_, relay} <- clauses, do: relay_values(relay))

  defp relay_name({:relay, name, _}), do: name
  defp relay_name({:relay_action, action, _}), do: action
  defp relay_name({:relay_cond, [{_, {:relay, name, _}} | _]}), do: name

  defp relay_events({:relay, name, _}), do: [name]
  defp relay_events({:relay_action, _, _}), do: []
  defp relay_events({:relay_cond, clauses}), do: for({_, {:relay, name, _}} <- clauses, do: name)

  # The events fired with a nested component's detail, as their typed
  # bindings (`relayed/2`), once each.
  defp relays(c) do
    nodes = c.template ++ Enum.flat_map(Map.values(c.fragments), & &1.nodes)

    nodes
    |> Template.reduce([], fn
      %Template.Component{on: on}, acc ->
        acc ++
          for {_, %Expr{typed: typed}} <- on,
              match?({:relay, _, _}, typed) or match?({:relay_cond, _}, typed) or
                match?({:relay_action, _, _}, typed),
              do: typed

      _, acc ->
        acc
    end)
    |> Enum.uniq()
  end

  @doc "The hook's name, such as `.Section`."
  def name(%IR.Component{name: name}), do: "." <> Names.pascal(name)

  @doc """
  True when the component runs a hook: it has state or actions, a controller, roving
  focus, or an event detail that reads `target_value()`.
  """
  def hook?(%IR.Component{} = c),
    do:
      c.states != [] or c.actions != [] or c.controller != nil or c.roving != nil or
        c.modal != nil or
        target_emits(c) != [] or relays(c) != [] or properties(c) != [] or
        c.read_only != nil or c.picker != nil or c.active_descendant != nil or c.toggles != nil or
        c.keep_focus != nil or then_focus(c) != [] or c.zoom_keys != nil or c.scroll_range != nil or
        c.zoned != nil or Pyro.Format.live?(c) or keyed(c) != []

  # The DOM properties that the template binds (`indeterminate={mixed}`):
  # `{part, name}`. The server renders `data-<name>`; the hook sets the
  # property from it after each render.
  defp properties(c) do
    Enum.uniq(
      for el <- elements(c),
          %Attr{name: name, value: %Expr{}} <- el.attrs,
          Attributes.kind(name) == :property,
          do: {el.part, name}
    )
  end

  defp property_lines(c) do
    for {part, name} <- properties(c) do
      "  this.each(#{selector(part)}, (el) => { el.#{name} = el.hasAttribute(#{Jason.encode!("data-" <> name)}); });"
    end
  end

  @doc """
  The attrs of the root: the hook, its props, the events that it emits and
  the messages that it reads (`messages_attr/2`, with the library's Gettext
  `backend`; without one, no messages).
  """
  def root_attrs(c, values \\ %{}, backend \\ nil) do
    messages = if backend, do: messages_attr(c, backend), else: []
    if hook?(c), do: hook_root_attrs(c, values) ++ messages, else: []
  end

  # `values`: the Elixir of a prop that the hook reads, in place of `@prop`
  # (`zoned`'s zone, which falls back to the page's).
  defp hook_root_attrs(c, values) do
    renamed = renamed_props(c)

    props =
      c
      |> read_props()
      |> Enum.map_join(", ", &prop_json(&1, Map.get(values, &1, "@#{&1}"), renamed))

    emitted =
      Enum.uniq(
        for(a <- c.actions, {:emit, e, _} <- a.steps, do: e) ++
          if(c.controller, do: c.controller.emits, else: []) ++
          if(c.modal, do: [c.modal.dismiss], else: []) ++
          if(c.roving, do: Pyro.Roving.events(c.roving.rovings), else: []) ++
          if(c.active_descendant,
            do: Pyro.ActiveDescendant.events(c.active_descendant.actives),
            else: []
          ) ++
          if(c.toggles, do: Pyro.Toggle.events(c.toggles.toggles), else: []) ++
          if(c.zoom_keys, do: Enum.map(c.zoom_keys.zooms, & &1.event), else: []) ++
          if(c.scroll_range, do: Enum.map(c.scroll_range.ranges, & &1.name), else: []) ++
          if(c.zoned, do: Enum.map(c.zoned.emits, & &1.event), else: []) ++
          for({_, _, {:emit, e, _}} <- target_emits(c), do: e) ++
          for({_, entries} <- keyed(c), {_, _, {:emit, _, e}, _} <- entries, do: e) ++
          Enum.flat_map(relays(c), &relay_events/1)
      )

    events =
      for e <- emitted do
        ~s(data-on-#{Names.kebab(e)}={@on_#{e}})
      end

    data_props = if props == "", do: [], else: ["data-props={JSON.encode!(%{#{props}})}"]
    [~s(phx-hook="#{name(c)}")] ++ data_props ++ events
  end

  # A prop in the JSON of the hook's props: its members renamed when its
  # typed maps have keys that are not camelCase (`functions/1`).
  defp prop_json(name, value, renamed) when is_map_key(renamed, name),
    do: ~s|"#{Names.camel(name)}" => camel_members(#{value}, hook_members(#{inspect(name)}))|

  defp prop_json(name, value, _renamed), do: ~s("#{Names.camel(name)}" => #{value})

  @doc "The `<script>` of the hook, for the end of the template."
  def script(c) do
    if hook?(c), do: hook_script(c), else: []
  end

  defp hook_script(c) do
    state_map = Map.new(c.states, &{&1.name, "s.#{Names.camel(&1.name)}"})
    # A message comes from the root's `data-messages` (`messages()`): `m`
    # where `apply()` or an action reads it once, else a call.
    o = [props: "p", state: state_map, messages: "this.messages()"]
    targets = targets(c)
    # Actions keep `this.state` and call `apply()`, even without a state.
    stateful? = c.states != [] or c.actions != []

    initial =
      Enum.map_join(c.states, ", ", fn s ->
        "#{Names.camel(s.name)}: #{Lower.js_source(Types.literal(s.default), o)}"
      end)

    listeners =
      for {native, items} <- Enum.group_by(bindings(c), &elem(&1, 0)) do
        calls =
          Enum.map_join(items, "\n", fn
            {_, :root, {:action, action, nil}} ->
              "  this.#{Names.camel(action)}();"

            {_, part, {:action, action, nil}} ->
              "  if (e.target.closest(#{selector(part)})) this.#{Names.camel(action)}();"

            {_, target, {:submit, action, nil}} ->
              at = if target == :root, do: "true", else: "e.target.closest(#{selector(target)})"
              "  if (#{at}) { e.preventDefault(); this.#{Names.camel(action)}(); }"

            # An action that takes values: those that read a loop variable
            # come from the element's `data-args`, which the server renders.
            {_, target, {kind, action, args}} when kind in [:action, :submit] ->
              find =
                if target == :root,
                  do: "const el = this.el; {",
                  else:
                    "const el = e.target.closest(#{selector(target)}); if (el && this.el.contains(el)) {"

              prevent = if kind == :submit, do: " e.preventDefault();", else: ""

              "  { #{find}#{prevent}#{reads(args)} this.#{Names.camel(action)}(#{call_args(args, o)}); } }"

            {_, :root, {:controller, fun}} ->
              "  #{Names.camel(fun)}(this.el, e#{emit_arg(c, fun)});"

            {_, part, {:controller, fun}} ->
              "  { const el = e.target.closest(#{selector(part)}); if (el && this.el.contains(el)) #{Names.camel(fun)}(el, e#{emit_arg(c, fun)}); }"

            # The read-only guard: a select keeps Tab.
            {native, part, {:read_only, prop}} ->
              tab = if native == "keydown", do: ~s| && e.key !== "Tab"|, else: ""

              "  { const el = e.target.closest(#{selector(part)}); if (el && this.el.contains(el) && this.props().#{Names.camel(prop)} === true#{tab}) e.preventDefault(); }"

            {_, :root, {:roving, fun}} ->
              "  #{fun}(this.el, e#{roving_arg(c)});"

            {_, part, {:roving, fun}} ->
              "  { const el = e.target.closest(#{selector(part)}); if (el && this.el.contains(el)) #{fun}(el, e#{roving_arg(c)}); }"

            {_, part, {:active, fun}} ->
              "  { const el = e.target.closest(#{selector(part)}); if (el && this.el.contains(el)) #{fun}(el, e, this.activeContext()); }"

            # A toggle's own part, not a nested component's.
            {_, :root, {:toggle, fun}} ->
              "  if (e.target === this.el) #{fun}(this.el, e, this.toggleContext());"

            {_, part, {:keep, fun}} ->
              "  { const el = e.target.closest(#{selector(part)}); if (el && el.closest(#{Jason.encode!("." <> c.root_class)}) === this.el) #{fun}(el, e); }"

            {_, part, {:toggle, fun}} ->
              "  { const el = e.target.closest(#{selector(part)}); if (el && el.closest(#{Jason.encode!("." <> c.root_class)}) === this.el) #{fun}(el, e, this.toggleContext()); }"

            {_, part, :picker} ->
              "  { const el = e.target.closest(#{selector(part)}); if (el && this.el.contains(el)) picker(el); }"

            # + and − on a zoom (`Pyro.ZoomKeys`), with the caller's level.
            {_, :root, {:zoom, z}} ->
              "  #{z.fun}(e, this.props().#{Names.camel(z.prop)}, (value) => this.emit(#{Jason.encode!(Names.kebab(z.event))}, { #{Names.camel(z.prop)}: value }));"

            # A scroll of an axis (`Pyro.ScrollRange`): the part itself, not
            # a scroller inside it.
            {_, part, {:range, r}} ->
              "  if (e.target instanceof HTMLElement && e.target.matches(#{selector(part)}) && this.el.contains(e.target)) #{r.fun}(e.target, (start, end) => this.emit(#{Jason.encode!(Names.kebab(r.name))}, { start, end }));"

            # An edit of `zoned`'s control (`Pyro.Zoned`): the hidden input
            # takes the canonical value and fires the event for a
            # `phx-change` form, in place of the control, which has no name.
            {native, part, {:zoned, emit}} ->
              z = c.zoned

              send =
                if emit,
                  do: " this.emit(#{Jason.encode!(Names.kebab(emit.event))}, { value });",
                  else: ""

              "  { const el = e.target.closest(#{selector(part)}); if (el && this.el.contains(el)) { e.stopPropagation(); const p = this.props(); const value = zonedValue(el.value, #{zoned_args(z)}); this.each(#{selector(z.name)}, (h) => { h.value = value; h.dispatchEvent(new Event(#{Jason.encode!(native)}, { bubbles: true })); });#{send} } }"

            {_, target, {:emit, event, detail}} ->
              # Each target its own block, so one listener serves several.
              {find, close} =
                if target == :root,
                  do: {"const el = this.el;", ""},
                  else:
                    {"const el = e.target.closest(#{selector(target)}); if (el && this.el.contains(el)) {",
                     " }"}

              # A control whose value the caller owns: once the server has
              # answered the change, it shows the server's value again, so
              # a change the caller did not take is undone. Typed text is
              # left to LiveView, which keeps the focused input's value.
              {props, answered} =
                case Map.get(controlled_emits(c), {native, target, event}) do
                  # A prop that the caller may leave out: then the control
                  # is the user's.
                  {_property, {:var, {:optional, _}, prop}} when native == "change" ->
                    {" const p = this.props();",
                     ", p.#{Names.camel(prop)} === undefined ? undefined : () => this.restore(el)"}

                  {_property, _} when native == "change" ->
                    {if(vars(detail, []) == [], do: "", else: " const p = this.props();"),
                     ", () => this.restore(el)"}

                  _ ->
                    {if(vars(detail, []) == [], do: "", else: " const p = this.props();"), ""}
                end

              # The values of the loop variables and args, which the server
              # rendered (`lifted/1`).
              props =
                if Lower.find(detail, :lifted),
                  do: props <> ~s| const args = JSON.parse(el.dataset.args ?? "[]");|,
                  else: props

              # A rate-limited emit reads its detail now, and sends it later.
              send = "this.emit(#{Jason.encode!(Names.kebab(event))}, detail#{answered})"
              key = Jason.encode!("#{native}:#{target}:#{event}")

              case Map.get(rates(c), {native, target, event}) do
                {:debounce, ms} ->
                  "  { #{find}#{props} const detail = #{detail_ts(detail)}; this.later(#{key}, #{ms}, () => #{send});#{close} }"

                {:throttle, ms} ->
                  "  { #{find}#{props} if (this.ready(#{key}, #{ms})) this.emit(#{Jason.encode!(Names.kebab(event))}, #{detail_ts(detail)}#{answered});#{close} }"

                nil ->
                  "  { #{find}#{props} this.emit(#{Jason.encode!(Names.kebab(event))}, #{detail_ts(detail)}#{answered});#{close} }"
              end

            # The widget keys of an element (`:keys`): the first binding
            # that matches runs and takes the key (`|> pass()` lets it go
            # on); a key that an element inside handled is left alone, and
            # `Enter.self` matches only on the element itself.
            {_, target, {:keys, entries}} ->
              find =
                if target == :root,
                  do: "const el = this.el; if (!e.defaultPrevented && !e.isComposing) {",
                  else:
                    "const el = e.target.closest(#{selector(target)}); if (el && el.closest(#{Jason.encode!("." <> c.root_class)}) === this.el && !e.defaultPrevented && !e.isComposing) {"

              typed = for {_, condition, call, _} <- entries, do: {condition, call}

              reads =
                if(vars(typed, []) != [], do: " const p = this.props();", else: "") <>
                  if(reads_state?(typed), do: " const s = this.state;", else: "") <>
                  if Lower.find(typed, :lifted),
                    do: ~s| const args = JSON.parse(el.dataset.keysArgs ?? "[]");|,
                    else: ""

              branches =
                Enum.map_join(entries, " else ", fn {keys, condition, call, pass?} ->
                  match = Enum.map_join(keys, " || ", fn [combo] -> key_match(combo) end)

                  test =
                    if condition,
                      do: "(#{match}) && (#{Lower.js_source(condition, o ++ [target: "el"])})",
                      else: match

                  prevent = if pass?, do: "", else: "e.preventDefault(); "
                  "if (#{test}) { #{prevent}#{key_call(c, call, o)}; }"
                end)

              "  { #{find}#{reads} #{branches} } }"

            {_, _, :then_focus} ->
              "  { const el = e.target.closest(\"[data-then-focus]\"); if (el && this.el.contains(el)) this.pending = el.dataset.thenFocus; }"
          end)

        # An event that does not bubble, such as `toggle`, reaches the root
        # in the capture phase.
        capture = if native in @not_bubbling, do: ", true", else: ""

        ["this.el.addEventListener(#{Jason.encode!(native)}, (e) => {"] ++
          String.split(calls, "\n") ++ ["}#{capture});"]
      end

    applies =
      for {target, attrs} <- targets, {name, typed} <- attrs do
        # A property's state goes to its `data-` attribute, as on the server.
        name = if Attributes.kind(name) == :property, do: "data-" <> name, else: name
        value = attr_value(name, typed, Keyword.put(o, :messages, "m"))
        set = "this.attr(el, #{Jason.encode!(name)}, #{value})"

        # The values of a row (a loop variable) come from the element's
        # `data-state-args`, which the server renders.
        args =
          if Lower.find(typed, :lifted),
            do: ~s|const args = JSON.parse(el.dataset.stateArgs ?? "[]"); |,
            else: ""

        case target do
          :root -> "{ const el = this.el; #{args}#{set}; }"
          part when args == "" -> "this.each(#{selector(part)}, (el) => #{set});"
          part -> "this.each(#{selector(part)}, (el) => { #{args}#{set}; });"
        end
      end

    actions =
      for a <- c.actions do
        # The last `focus` or `select` that runs moves the focus once
        # `apply()` shows the state (`focusTo`); a `guard` wraps the steps
        # after it.
        after? = Enum.any?(a.steps, &match?({k, _} when k in [:focus, :select], &1))
        guards = Enum.count(a.steps, &match?({:guard, _}, &1))
        id? = Lower.find(a.steps, :id_of) != nil
        msg? = Lower.find(a.steps, :msg) != nil
        o = if msg?, do: Keyword.put(o, :messages, "m"), else: o

        {steps, _} =
          a.steps
          |> Enum.map(fn
            {kind, %{} = f} when kind in [:focus, :select] ->
              mode =
                cond do
                  kind == :select -> "select"
                  f.first -> "first"
                  true -> "focus"
                end

              sels = Enum.map_join(f.parts, ", ", &keyed_selector(&1, f.key, o))
              set = "focus = [[#{sels}], #{Jason.encode!(mode)}];"
              if f.when, do: "  if (#{Lower.js_source(f.when, o)}) #{set}", else: "  " <> set

            {:set_value, %{part: part, key: key, value: v, prop: prop}} ->
              events = if prop == "checked", do: ~w(input change), else: ~w(input)

              fire =
                Enum.map_join(
                  events,
                  " ",
                  &"el.dispatchEvent(new Event(#{Jason.encode!(&1)}, { bubbles: true }));"
                )

              "  { const el = this.part(#{keyed_selector(part, key, o)}); if (el instanceof HTMLInputElement) { el.#{prop} = #{Lower.js_source(v, o)}; #{fire} } }"

            {:reset, part} ->
              "  { const el = this.part(#{selector(part)}); if (el instanceof HTMLFormElement) el.reset(); }"

            {:guard, typed} ->
              "  if (#{Lower.js_source(typed, o)}) {"

            {:set, state, typed} ->
              "  s.#{Names.camel(state)} = #{Lower.js_source(typed, o)};"

            {:emit, event, detail} ->
              arg =
                case detail do
                  [] ->
                    "{}"

                  _ ->
                    "{ " <>
                      Enum.map_join(detail, ", ", fn {k, v} ->
                        "#{Names.camel(k)}: #{Lower.js_source(v, o)}"
                      end) <>
                      " }"
                end

              "  this.emit(#{Jason.encode!(Names.kebab(event))}, #{arg});"
          end)
          |> Enum.map_reduce("", fn line, pad ->
            {pad <> line, if(String.ends_with?(line, ") {"), do: pad <> "  ", else: pad)}
          end)

        closes =
          for depth <- (guards - 1)..0//-1,
              guards > 0,
              do: "  " <> String.duplicate("  ", depth) <> "}"

        params = Enum.map_join(a.args, ", ", fn {name, _} -> Names.camel(name) end)

        [
          "#{Names.camel(a.name)}(#{params}) {",
          "  const p = this.props();",
          "  const s = this.state;"
        ] ++
          if(id?, do: ["  const id = this.el.id;"], else: []) ++
          if(msg?, do: ["  const m = this.messages();"], else: []) ++
          if(after?, do: ["  let focus = null;"], else: []) ++
          steps ++
          closes ++
          ["  this.apply();"] ++
          if(after?, do: ["  if (focus) this.focusTo(focus[0], focus[1], true);"], else: []) ++
          ["},"]
      end

    clock = if Pyro.Format.live?(c), do: :live, else: nil

    ["<script :type={Phoenix.LiveView.ColocatedHook} name=\"#{name(c)}\">"] ++
      indent(controller_js(c) ++ format_js(c) ++ clock_js(clock) ++ expr_js(c), 2) ++
      ["  export default {"] ++
      indent(
        ["mounted() {"] ++
          if(stateful?,
            do: ["  this.state = #{if initial == "", do: "{}", else: "{ #{initial} }"};"],
            else: []
          ) ++
          indent(List.flatten(listeners), 2) ++
          indent(nested_listeners(c), 2) ++
          indent(relay_listeners(c), 2) ++
          indent(modal_listeners(c), 2) ++
          if(resets?(c), do: ["  this.resets();"], else: []) ++
          if(stateful?, do: ["  this.apply();"], else: []) ++
          property_lines(c) ++
          (active_call(c, "Mount") ++ keep_call(c, "Mount")) ++
          lifecycle_call(c, :mount) ++
          if(c.mount,
            do: ["  requestAnimationFrame(() => this.#{Names.camel(c.mount)}());"],
            else: []
          ) ++
          if(clock, do: ["  pyroClock.add(this.el);"], else: []) ++
          zoned_sync(c) ++
          update_call(c) ++
          modal_update_call(c) ++
          roving_update_call(c) ++
          toggle_update_call(c) ++
          ["},"] ++
          if(
            lifecycle_call(c, :unmount) ++ active_call(c, "Unmount") ++ keep_call(c, "Unmount") !=
              [] or clock,
            do:
              ["destroyed() {"] ++
                lifecycle_call(c, :unmount) ++
                (active_call(c, "Unmount") ++ keep_call(c, "Unmount")) ++
                if(clock, do: ["  pyroClock.remove(this.el);"], else: []) ++ ["},"],
            else: []
          ) ++
          if(
            stateful? or focus_steps?(c) or update_call(c) != [] or
              modal_update_call(c) ++
                roving_update_call(c) ++ active_call(c, "Update") ++ toggle_update_call(c) != [] or
              property_lines(c) != [] or then_focus(c) != [] or zoned_sync(c) != [],
            do:
              ["updated() {"] ++
                if(resets?(c), do: ["  this.resets();"], else: []) ++
                if(stateful?, do: ["  this.apply();"], else: []) ++
                if(focus_steps?(c), do: ["  this.focusPending();"], else: []) ++
                property_lines(c) ++
                zoned_sync(c) ++
                update_call(c) ++
                active_call(c, "Update") ++
                modal_update_call(c) ++
                roving_update_call(c) ++
                toggle_update_call(c) ++
                if(then_focus(c) != [],
                  do: [
                    "  // The element that an emit named takes the focus once the server's render has it.",
                    "  const next = this.pending && this.part(this.pending);",
                    "  if (next) {",
                    "    this.pending = null;",
                    "    if (next !== document.activeElement) next.focus();",
                    "  }"
                  ],
                  else: []
                ) ++ ["},"],
            else: []
          ) ++
          List.flatten(actions) ++
          if(stateful?,
            do:
              ["apply() {", "  const p = this.props();", "  const s = this.state;"] ++
                if(Lower.find(targets, :id_of), do: ["  const id = this.el.id;"], else: []) ++
                if(Lower.find(targets, :msg), do: ["  const m = this.messages();"], else: []) ++
                indent(applies, 2) ++ ["},"],
            else: []
          ) ++
          focus_helper(c) ++
          reset_helper(c) ++
          helpers(c) ++
          messages_helper(c) ++
          restore_helper(c) ++
          context_helper(c) ++
          modal_helper(c) ++ roving_helper(c) ++ active_helper(c) ++ toggle_helper(c),
        4
      ) ++ ["  };", "</script>"]
  end

  defp focus_steps?(c),
    do:
      Enum.any?(c.actions, fn a ->
        Enum.any?(a.steps, &match?({k, _} when k in [:focus, :select], &1))
      end)

  defp resets?(c), do: Enum.any?(c.states, &(&1.reset_on != []))

  # The selector of a step's part, with its key (`data-key`) when it has one.
  defp keyed_selector(part, nil, _o), do: selector(part)

  defp keyed_selector(part, key, o),
    do:
      ~s|`[data-part~="#{Names.kebab(part)}"][data-key="${CSS.escape(String(#{Lower.js_source(key, o)}))}"]`|

  # The focus of the actions: the first of the parts that renders and is
  # not hidden takes it; when none is there yet, the server's next renders
  # (up to three) may show one.
  defp focus_helper(c) do
    if focus_steps?(c),
      do: [
        "focusTo(selectors, mode, wait) {",
        "  this.pendingFocus = null;",
        "  for (const selector of selectors) {",
        "    const el = this.part(selector);",
        ~s|    if (!el \|\| el.closest("[hidden]")) continue;|,
        ~s|    const target = mode === "first" ? el.querySelector("input:not([type=hidden]), select, textarea, button") : el;|,
        "    if (!target) continue;",
        "    target.focus();",
        ~s|    if (mode === "select" && target instanceof HTMLInputElement) target.select();|,
        "    if (wait) this.pendingFocus = { target: [selectors, mode], tries: 1, held: true };",
        "    return true;",
        "  }",
        "  if (wait) this.pendingFocus = { target: [selectors, mode], tries: 3 };",
        "  return false;",
        "},",
        "// After the server's render: a focus that waits for its element, or one",
        "// that the render lost (its element was replaced).",
        "focusPending() {",
        "  const pending = this.pendingFocus;",
        "  if (!pending) return;",
        "  this.pendingFocus = null;",
        "  const lost = !document.activeElement || document.activeElement === document.body;",
        "  if (pending.held && !lost) return;",
        "  if (!this.focusTo(pending.target[0], pending.target[1], false) && pending.tries > 1)",
        "    this.pendingFocus = { target: pending.target, tries: pending.tries - 1 };",
        "},"
      ],
      else: []
  end

  # The states with `reset_on` go back to their defaults when one of the
  # props changes (compared as JSON).
  defp reset_helper(c) do
    if resets?(c) do
      o = [props: "p"]

      checks =
        for st <- c.states, st.reset_on != [] do
          seen = Enum.map_join(st.reset_on, ", ", &"p.#{Names.camel(&1)}")
          key = Jason.encode!(Names.camel(st.name))

          [
            "  {",
            "    const seen = JSON.stringify([#{seen}]);",
            "    if (this.seen[#{key}] !== undefined && this.seen[#{key}] !== seen) s.#{Names.camel(st.name)} = #{Lower.js_source(Types.literal(st.default), o)};",
            "    this.seen[#{key}] = seen;",
            "  }"
          ]
        end

      [
        "resets() {",
        "  const p = this.props();",
        "  const s = this.state;",
        "  this.seen ??= {};"
      ] ++
        List.flatten(checks) ++ ["},"]
    else
      []
    end
  end

  # `each` and `part` find this component's own parts, not those of the
  # same component nested in it.
  defp helpers(c),
    do:
      [
        "props() {",
        "  // A nil prop is absent, as in Solid (`p.open === undefined`).",
        "  return JSON.parse(this.el.dataset.props ?? \"{}\", (_k, v) => (v === null ? undefined : v));",
        "},",
        "each(selector, f) {",
        "  this.el.querySelectorAll(selector).forEach((el) => { if (el.closest(#{Jason.encode!("." <> c.root_class)}) === this.el) f(el); });",
        "},"
      ] ++
        if(Enum.any?(c.actions, &part_steps?/1) or then_focus(c) != [],
          do: [
            "part(selector) {",
            "  return [...this.el.querySelectorAll(selector)].find((el) => el.closest(#{Jason.encode!("." <> c.root_class)}) === this.el) ?? null;",
            "},"
          ],
          else: []
        ) ++
        if(Enum.any?(Map.values(rates(c)), &match?({:debounce, _}, &1)),
          do: [
            "later(key, ms, f) {",
            "  this.timers ??= {};",
            "  clearTimeout(this.timers[key]);",
            "  this.timers[key] = setTimeout(f, ms);",
            "},"
          ],
          else: []
        ) ++
        if(Enum.any?(Map.values(rates(c)), &match?({:throttle, _}, &1)),
          do: [
            "ready(key, ms) {",
            "  this.last ??= {};",
            "  const now = Date.now();",
            "  if (now - (this.last[key] ?? -Infinity) < ms) return false;",
            "  this.last[key] = now;",
            "  return true;",
            "},"
          ],
          else: []
        ) ++
        [
          "attr(el, name, value) {",
          "  if (value === null) this.js().removeAttribute(el, name);",
          "  else this.js().setAttribute(el, name, value);",
          "},",
          "emit(name, detail, answered) {",
          "  const on = this.el.getAttribute(`data-on-${name}`);",
          "  if (!on) return;",
          "  if (on.startsWith(\"[\")) {",
          "    // A lone `JS.dispatch` takes the detail along, under `detail`.",
          "    const ops = JSON.parse(on);",
          "    const [op, args] = ops[0];",
          "    if (ops.length === 1 && op === \"dispatch\") {",
          "      const extra = { ...args.detail, detail: detail ?? {} };",
          "      this.el.dispatchEvent(new CustomEvent(args.event, { bubbles: args.bubbles ?? true, detail: extra }));",
          "    } else this.liveSocket.execJS(this.el, on);",
          "  } else {",
          "    // A root with `phx-target` (a LiveComponent's `@myself`) gets the event.",
          "    const target = this.el.getAttribute(\"phx-target\");",
          "    const reply = answered ?? (() => {});",
          "    if (target) this.pushEventTo(target, on, detail ?? {}, reply);",
          "    else this.pushEvent(on, detail ?? {}, reply);",
          "  }",
          "},"
        ]

  # The messages that the hook reads (a state-driven attribute, an action,
  # a detail): `IR.Message`s, in the component's order.
  defp hook_messages(c) do
    keys = for {:msg, _, {_, key, _, _}} <- Lower.find_all(hook_typed(c), :msg), do: key
    Enum.filter(c.messages, &(&1.key in keys))
  end

  @doc """
  The root's `data-messages`, the translations of the messages that the
  hook reads, which the server renders in the page's locale: a text by
  its camelCase key, its variables kept (`"Page %{page}"`), a plural's
  texts by exact count or CLDR category, and `$locale` for a plural's
  category. `backend` is the library's Gettext backend.
  """
  def messages_attr(c, backend) do
    case hook_messages(c) do
      [] ->
        []

      messages ->
        locale = ~s|"$locale" => Gettext.get_locale(#{inspect(backend)})|
        entries = Enum.map(messages, &message_entry(&1, Atom.to_string(c.name)))
        plural? = Enum.any?(messages, & &1.plural)
        entries = if plural?, do: entries ++ [locale], else: entries
        ["data-messages={JSON.encode!(%{#{Enum.join(entries, ", ")}})}"]
    end
  end

  # A message's translation in `data-messages`; each variable stays a
  # placeholder (`page: "%{page}"`), which the hook fills.
  defp message_entry(m, context) do
    keep = Enum.map_join(m.variables, "", fn {name, _} -> ~s|, #{name}: "%{#{name}}"| end)
    text = &~s|dpgettext("pyro", #{inspect(context)}, #{inspect(&1)}#{keep})|

    value =
      case m.plural do
        nil ->
          text.(m.text)

        {_count, texts} ->
          "%{#{Enum.map_join(texts, ", ", &~s|"#{elem(&1, 0)}" => #{text.(elem(&1, 1))}|)}}"
      end

    ~s|"#{Names.camel(m.key)}" => #{value}|
  end

  # `messages()`: the hook's messages, as `useMessages` gives Solid's: a
  # text, or a function of the variables that fills them; a plural takes
  # the text of the exact count, else of the count's category.
  defp messages_helper(c) do
    case hook_messages(c) do
      [] ->
        []

      messages ->
        fields = Enum.map(messages, &message_field/1)
        variables? = Enum.any?(messages, &(&1.variables != []))
        plural? = Enum.any?(messages, & &1.plural)

        ["messages() {", "  const t = JSON.parse(this.el.dataset.messages ?? \"{}\");"] ++
          if(variables?,
            do: [
              "  // A text with its variables: `%{name}` is the value of `name`.",
              "  const fill = (text, values) => text.replace(/%\\{(\\w+)\\}/g, (all, name) => (name in values ? String(values[name]) : all));"
            ],
            else: []
          ) ++
          if(plural?,
            do: [~S|  const rules = new Intl.PluralRules(t.$locale.replace("_", "-"));|],
            else: []
          ) ++
          ["  return {"] ++ fields ++ ["  };", "},"]
    end
  end

  # One message of `messages()`, from its translations in `t`.
  defp message_field(%IR.Message{plural: nil, variables: []} = m),
    do: "    #{Names.camel(m.key)}: t.#{Names.camel(m.key)},"

  defp message_field(%IR.Message{plural: nil} = m) do
    key = Names.camel(m.key)
    "    #{key}: ({ #{message_params(m)} }) => #{message_fill(m, "t.#{key}")},"
  end

  defp message_field(%IR.Message{plural: {count, texts}} = m) do
    key = Names.camel(m.key)
    count = Names.camel(count)
    {exact, categories} = Enum.split_with(texts, fn {k, _} -> Pyro.Message.exact?(k) end)

    exact =
      Enum.map_join(exact, fn {n, _} ->
        "if (#{count} === #{n}) return #{message_fill(m, ~s|t.#{key}["#{n}"]|)}; "
      end)

    cases =
      categories
      |> Enum.sort_by(&(elem(&1, 0) == "other"))
      |> Enum.map_join(" ", fn
        {"other", _} -> "default: return #{message_fill(m, "t.#{key}.other")};"
        {cat, _} -> "case #{Jason.encode!(cat)}: return #{message_fill(m, "t.#{key}.#{cat}")};"
      end)

    "    #{key}: ({ #{message_params(m)} }) => { #{exact}switch (rules.select(#{count})) { #{cases} } },"
  end

  defp message_params(m),
    do: Enum.map_join(m.variables, ", ", fn {name, _} -> Names.camel(name) end)

  # A translation names its variables in snake_case (`%{page_size}`).
  defp message_fill(m, text) do
    values =
      Enum.map_join(m.variables, ", ", fn {name, _} ->
        camel = Names.camel(name)
        if Atom.to_string(name) == camel, do: camel, else: "#{name}: #{camel}"
      end)

    "fill(#{text}, { #{values} })"
  end

  # An action with a step that finds a part: `focus`, `select`, `reset`,
  # or an expression that reads an input (`value_of/1`).
  defp part_steps?(a) do
    Enum.any?(a.steps, fn
      {kind, _} when kind in [:focus, :select, :reset, :set_value] -> true
      step -> Types.part_reads(step) != []
    end)
  end

  # A controlled control's value, as the server rendered it (its
  # attributes): the radios of its group, a select's options, or its own.
  defp restore_helper(c) do
    if Enum.any?(controlled_emits(c), fn {{native, _, _}, _} -> native == "change" end),
      do: [
        "restore(el) {",
        "  if (el instanceof HTMLSelectElement) for (const o of el.options) o.selected = o.defaultSelected;",
        "  else if (el.type === \"radio\") this.each(\"input[type=radio]\", (r) => { if (r.name === el.name) r.checked = r.defaultChecked; });",
        "  else if (el.type === \"checkbox\") el.checked = el.defaultChecked;",
        "  else el.value = el.defaultValue;",
        "},"
      ],
      else: []
  end

  # The controlled controls among the elements whose event detail reads
  # them: `%{{native, target, event} => {property, prop}}`.
  defp controlled_emits(c) do
    roots = root_elements(c.template)

    for el <- elements(c),
        controlled = Types.controlled(el),
        {native, %Expr{typed: {:emit, detail, name}}} <- el.on,
        Types.reads_target?(detail),
        into: %{},
        do: {{native, target(el, roots), name}, controlled}
  end

  # The controller's `update(root, context)`, after the first paint and
  # after each patch of the root, between the generated reorder's and
  # motion's.
  defp update_call(%IR.Component{controller: %{exports: exports}} = c) do
    arg = emit_arg(c, :update)

    if(c.reorder, do: ["  reorderUpdate(this.el#{arg});"], else: []) ++
      if(:update in exports, do: ["  update(this.el#{arg});"], else: []) ++
      if c.motion, do: ["  motionUpdate(this.el#{arg});"], else: []
  end

  defp update_call(_), do: []

  # The controller's `mount(root, context)` when the hook mounts, before
  # its first `update`, and `unmount(root)` when it is destroyed; the
  # generated reorder's and motion's around it.
  defp lifecycle_call(%IR.Component{controller: %{exports: exports}} = c, fun) do
    {name, arg} =
      if fun == :mount, do: {"Mount", emit_arg(c, :mount)}, else: {"Unmount", ""}

    if(c.reorder, do: ["  reorder#{name}(this.el#{arg});"], else: []) ++
      if(fun in exports, do: ["  #{fun}(this.el#{arg});"], else: []) ++
      if c.motion, do: ["  motion#{name}(this.el#{arg});"], else: []
  end

  defp lifecycle_call(_, _), do: []

  # A controller with `props:` or `emits:` gets the context, `{ props,
  # emit, js }`, as its last argument; so do the generated reorder and
  # motion.
  defp emit_arg(c, fun) when fun != :roving,
    do: if(context?(c), do: ", this.context()", else: "")

  defp emit_arg(_, _), do: ""

  defp context?(%IR.Component{controller: %{props: props, emits: emits} = controller} = c),
    do:
      props != [] or emits != [] or c.reorder != nil or c.motion != nil or
        Map.get(controller, :context?, false)

  defp context?(_), do: false

  defp context_helper(c) do
    if context?(c) do
      # The hook's `js()`: an attribute that it sets survives a patch.
      fields =
        if(c.controller.props != [], do: ["props: this.props()"], else: []) ++
          if(c.controller.emits != [],
            do: ["emit: (name, detail) => this.emit(name, detail)"],
            else: []
          ) ++
          ["js: this.js()"] ++
          if(Pyro.Format.controller_format?(c), do: ["format: this.format()"], else: [])

      ["context() {", "  return { #{Enum.join(fields, ", ")} };", "},"] ++ format_helper(c)
    else
      []
    end
  end

  # `format()`: the page's formats for a controller with `format: true`, in
  # the locale, the zone and the hour cycle of the root's `data-format`
  # (which the server renders), as Solid's `useFormat()` gives them.
  defp format_helper(c) do
    if Pyro.Format.controller_format?(c),
      do: [
        "format() {",
        "  return pyroFormat(JSON.parse(this.el.dataset.format ?? \"{}\"));",
        "},"
      ],
      else: []
  end

  # `pyroFormat(page)`, the run time of `format()` (`Pyro.Format`).
  defp format_js(c) do
    if Pyro.Format.controller_format?(c),
      do: js_lines(Pyro.Format.controller_js()),
      else: []
  end

  defp indent(lines, n), do: Enum.map(lines, &(String.duplicate(" ", n) <> &1))

  # What the hook computes in the browser: the steps of the actions, the
  # attributes that read a state, the details that it sends and the values
  # of the keys and calls.
  defp hook_typed(c) do
    [
      Enum.map(c.actions, & &1.steps),
      targets(c),
      target_emits(c),
      keyed(c),
      bindings_typed(c),
      relays(c)
    ]
  end

  defp bindings_typed(c),
    do: for(el <- elements(c), {_, args} <- element_actions(el), args != nil, do: args)

  # The component's helpers that the hook calls (and the helpers that they
  # call), as JavaScript functions, and the Expr functions that they use
  # (`fn`, from their TypeScript).
  defp expr_js(c) do
    typed = hook_typed(c)
    helpers = used_helpers(c, Lower.find_all(typed, :helper), [])
    sources = typed ++ Enum.map(helpers, & &1.typed)

    functions =
      sources
      |> Lower.find_all(:fun)
      |> Enum.map(fn {:fun, _, {_name, module}, _} -> module end)
      |> Enum.uniq()

    fn_lines =
      if functions == [] do
        []
      else
        specs = Enum.map(functions, &Pyro.Expr.Function.spec/1)

        body =
          Enum.flat_map(
            specs,
            &js_lines(
              "const #{Pyro.Expr.Function.ts_name(&1)} = #{Pyro.Expr.Function.typescript(&1)};"
            )
          )

        names = Enum.map_join(specs, ", ", &Pyro.Expr.Function.ts_name/1)

        ["// The Expr functions that the hook calls.", "const fn = (() => {"] ++
          indent(body, 2) ++ ["  return { #{names} };", "})();"]
      end

    helper_lines =
      for h <- helpers do
        args = Enum.map_join(h.args, ", ", &Names.camel/1)
        "function #{Names.camel(h.name)}(#{args}) { return #{Lower.js_source(h.typed)}; }"
      end

    fn_lines ++
      if(helper_lines == [], do: [], else: ["// The helpers that the hook calls." | helper_lines])
  end

  defp used_helpers(_c, [], acc), do: Enum.reverse(acc)

  defp used_helpers(c, [{:helper, _, name, _} | rest], acc) do
    if Enum.any?(acc, &(&1.name == name)) do
      used_helpers(c, rest, acc)
    else
      case Enum.find(c.helpers, &(&1.name == name)) do
        nil -> used_helpers(c, rest, acc)
        h -> used_helpers(c, rest ++ Lower.find_all(h.typed, :helper), [h | acc])
      end
    end
  end

  defp selector(part), do: Jason.encode!(~s([data-part~="#{Names.kebab(part)}"]))

  # The controller's functions, as JavaScript in the hook's module.
  # Reordering (`Pyro.Reorder`) and motion (`Pyro.Motion`) come first: the
  # controller calls them.
  defp controller_js(c),
    do:
      roving_js(c.dates) ++
        roving_js(c.reorder) ++
        roving_js(c.motion) ++
        roving_js(c.active_descendant) ++
        module_js(c.controller) ++
        roving_js(c.roving) ++
        roving_js(c.modal) ++
        roving_js(c.picker) ++
        roving_js(c.toggles) ++
        roving_js(c.keep_focus) ++
        roving_js(c.zoom_keys) ++
        roving_js(c.scroll_range) ++
        roving_js(c.zoned)

  # The page's one clock of `format(at, :relative, live: true)`
  # (`Pyro.Format`), shared by every hook through `window`: each 30 s, it
  # writes the relative times of the mounted roots with `Intl`, as the
  # server's `Format.relative/2` reckons them.
  defp clock_js(nil), do: []

  defp clock_js(:live),
    do:
      js_lines(~S"""
      const pyroClock = (window.pyroClock ??= (() => {
        const roots = new Set();
        const units = [[60, 1, "second"], [3600, 60, "minute"], [86400, 3600, "hour"], [604800, 86400, "day"], [2592000, 604800, "week"], [31536000, 2629800, "month"], [Infinity, 31557600, "year"]];
        const render = (root) => {
          for (const el of root.querySelectorAll('time[data-live="relative"]')) {
            const at = el.getAttribute("datetime") ?? "";
            const ms = Date.parse(/T/.test(at) && !/(Z|[+-]\d{2}:?\d{2})$/.test(at) ? at + "Z" : at);
            if (Number.isNaN(ms)) continue;
            const seconds = (ms - Date.now()) / 1000;
            const [, size, unit] = units.find(([limit]) => Math.abs(seconds) < limit);
            const n = seconds / size;
            const locale = (el.dataset.locale ?? "en").replace("_", "-");
            el.textContent = new Intl.RelativeTimeFormat(locale, { numeric: el.dataset.numeric, style: el.dataset.style }).format(Math.sign(n) * Math.round(Math.abs(n)), unit);
          }
        };
        let timer;
        return {
          add(root) {
            roots.add(root);
            timer ??= setInterval(() => roots.forEach(render), 30000);
          },
          remove(root) {
            roots.delete(root);
            if (roots.size === 0 && timer) {
              clearInterval(timer);
              timer = undefined;
            }
          },
        };
      })());
      """)

  # A modal dialog: the hook's `modal()` finds the `<dialog>` (the first
  # match, so not one of a nested component), and its listeners send the
  # reasons of `Pyro.Modal`.
  defp modal_listeners(%IR.Component{modal: nil}), do: []

  defp modal_listeners(%IR.Component{modal: m}) do
    dismiss = "(reason) => this.emit(#{Jason.encode!(Names.kebab(m.dismiss))}, { reason })"

    [
      "this.el.addEventListener(\"cancel\", (e) => {",
      "  if (e.target === this.modal()) modalCancel(e, #{dismiss});",
      "}, true);",
      "this.el.addEventListener(\"close\", (e) => {",
      "  if (e.target === this.modal()) modalClose(this.props().#{Names.camel(m.open)} === true, #{dismiss});",
      "}, true);",
      "this.el.addEventListener(\"click\", (e) => {",
      "  const panel = this.modal();",
      "  if (panel) modalClick(panel, e, #{dismiss});",
      "});",
      # `show/2` and `hide/2` of the component's module (`JS.dispatch`):
      # the client opens and closes the dialog without a round trip.
      "this.el.addEventListener(\"pyro:show\", () => {",
      "  const panel = this.modal();",
      "  if (panel) modalUpdate(panel, true);",
      "});",
      "this.el.addEventListener(\"pyro:hide\", () => {",
      "  const panel = this.modal();",
      "  if (panel) modalUpdate(panel, false);",
      "});"
    ]
  end

  defp modal_update_call(%IR.Component{modal: nil}), do: []

  # Only a change of the server's `open` shows or hides the dialog, so a
  # dialog that the client opened (`show/2`) stays open through a patch.
  defp modal_update_call(%IR.Component{modal: m}),
    do: [
      "  { const panel = this.modal(); const open = this.props().#{Names.camel(m.open)} === true;",
      "    if (panel && open !== this.modalOpen) { this.modalOpen = open; modalUpdate(panel, open); } }"
    ]

  defp modal_helper(%IR.Component{modal: nil}), do: []

  defp modal_helper(%IR.Component{modal: %{on: :root}}),
    do: ["modal() {", "  return this.el;", "},"]

  defp modal_helper(%IR.Component{modal: %{on: part}}),
    do: ["modal() {", "  return this.el.querySelector(#{selector(part)});", "},"]

  # Roving focus (`Pyro.Roving`): its functions get `{ emit, js }` when
  # they send events or keep a tab stop, and its update runs after each
  # render.
  defp roving_arg(c),
    do: if(Pyro.Roving.context?(c.roving.rovings), do: ", this.rovingContext()", else: "")

  defp roving_update_call(%IR.Component{roving: nil}), do: []

  defp roving_update_call(%IR.Component{roving: %{rovings: rovings}} = c),
    do:
      for(
        r <- rovings,
        Pyro.Roving.update?(r),
        do: "  #{r.fun}Update(this.el#{roving_arg(c)});"
      )

  defp roving_helper(%IR.Component{roving: %{rovings: rovings}}) do
    if Pyro.Roving.context?(rovings),
      do: [
        "rovingContext() {",
        "  return { emit: (name, detail) => this.emit(name, detail), js: this.js() };",
        "},"
      ],
      else: []
  end

  defp roving_helper(_), do: []

  # Active options (`Pyro.ActiveDescendant`): mounted before the
  # controller (which may set the active option), updated after it.
  defp active_call(%IR.Component{active_descendant: nil}, _), do: []

  defp active_call(%IR.Component{active_descendant: %{actives: actives}}, "Unmount"),
    do: for(a <- actives, do: "  #{a.fun}Unmount(this.el);")

  defp active_call(%IR.Component{active_descendant: %{actives: actives}}, fun),
    do: for(a <- actives, do: "  #{a.fun}#{fun}(this.el, this.activeContext());")

  # Popovers and disclosures (`Pyro.Toggle`): updated after each render,
  # after the controller.
  # Kept focus (`Pyro.KeepFocus`): its observers from mount to destroy.
  defp keep_call(%IR.Component{keep_focus: nil}, _), do: []

  defp keep_call(%IR.Component{keep_focus: %{keeps: keeps}}, fun),
    do: for(k <- keeps, do: "  #{k.fun}#{fun}(this.el);")

  defp toggle_update_call(%IR.Component{toggles: nil}), do: []

  defp toggle_update_call(%IR.Component{toggles: %{toggles: toggles}}),
    do:
      for(
        t <- toggles,
        Pyro.Toggle.update?(t),
        do: "  #{t.fun}Update(this.el, this.toggleContext());"
      )

  defp toggle_helper(%IR.Component{toggles: nil}), do: []

  defp toggle_helper(_),
    do: [
      "toggleContext() {",
      "  return { props: this.props(), emit: (name, detail) => this.emit(name, detail), js: this.js() };",
      "},"
    ]

  defp active_helper(%IR.Component{active_descendant: nil}), do: []

  defp active_helper(%IR.Component{active_descendant: %{actives: actives}}) do
    # `choose` that runs an action: the action gets the option's value.
    emit =
      case Pyro.ActiveDescendant.actions(actives) do
        [] ->
          "(name, detail) => this.emit(name, detail)"

        actions ->
          calls =
            Enum.map_join(actions, " ", fn a ->
              "if (name === #{Jason.encode!(Names.kebab(a))}) return this.#{Names.camel(a)}(detail.id);"
            end)

          "(name, detail) => { #{calls} this.emit(name, detail); }"
      end

    [
      "activeContext() {",
      "  return { emit: #{emit}, js: this.js() };",
      "},"
    ]
  end

  defp roving_js(nil), do: []
  defp roving_js(%{source: source}), do: js_lines(source)

  defp module_js(nil), do: []

  defp module_js(%{source: source, path: path}),
    do: ["// The controller #{path}."] ++ js_lines(source)

  # A controller's import of the generated reorder and motion modules goes
  # (and the motion's of the reorder): the hook inlines them. So does the
  # import of its `Context` type.
  defp js_lines(source) do
    source
    |> String.replace(
      ~r/^import [^;]* from "\.\/[\w-]+\.(reorder|motion|context|active|toggle|dates)";\n/m,
      ""
    )
    |> Pyro.Tools.strip_types!()
    |> String.replace(~r/^export\s+/m, "")
    |> String.split("\n")
    |> Enum.reject(&(String.trim(&1) == ""))
  end

  # The value of an attribute as the string to set, or null to remove it.
  # An `aria-*` attribute turns only a boolean into `"true"`/`"false"`; a
  # string (`aria-current={...}`) is set as it is, as on the server.
  defp attr_value(name, typed, o) do
    v = Lower.js_source(typed, o)
    type = Types.type_of(typed)
    optional? = match?({:optional, _}, type)
    bool? = Types.base(type) == :boolean

    case Attributes.kind(name) do
      :boolean ->
        "(#{v}) ? \"\" : null"

      :aria_bool when bool? and optional? ->
        "(#{v}) === undefined ? null : (#{v}) ? \"true\" : \"false\""

      :aria_bool when bool? ->
        "(#{v}) ? \"true\" : \"false\""

      :aria_true when bool? ->
        "(#{v}) ? \"true\" : null"

      # A string that is never nil is the value as it is.
      _ when type == :string ->
        v

      _ ->
        "(#{v}) == null || (#{v}) === false ? null : String(#{v})"
    end
  end

  # The attributes that read a state, by target (`:root` or a part).
  defp targets(c) do
    roots = root_elements(c.template)

    c
    |> elements()
    |> Enum.map(fn el -> {target(el, roots), el |> state_attrs() |> elem(0)} end)
    |> Enum.reject(fn {_, attrs} -> attrs == [] end)
  end

  # An element's attributes that read a state, with the parts that read a
  # loop variable or an arg lifted (`state_lifted/1`).
  defp state_attrs(%Element{attrs: attrs}) do
    attrs = for %Attr{name: name, value: %Expr{typed: t}} <- attrs, reads_state?(t), do: {name, t}

    Enum.map_reduce(attrs, [], fn {name, t}, acc ->
      {t, acc} = lift(t, [], acc)
      {{name, t}, acc}
    end)
  end

  # The element carries them in `data-state-args` (a JSON list).
  @doc "The values that the server renders for the hook on an element whose attributes read a state and a loop variable (`hidden={managed != preset.id}`)."
  def state_lifted(%Element{} = el), do: el |> state_attrs() |> elem(1)

  # The actions that the template binds: `{native_event, target, action}`.
  defp bindings(c) do
    roots = root_elements(c.template)

    # An action on `submit` takes the form's own submit.
    keys = for {target, entries} <- keyed(c), do: {"keydown", target, {:keys, entries}}

    bound =
      for el <- elements(c),
          actions = element_actions(el),
          {native, %Expr{typed: {kind, _, name}} = e} <- el.on,
          not keyed?(e),
          kind in [:action, :controller] do
        args = Map.get(actions, native)

        case {native, kind} do
          {"submit", :action} -> {"submit", target(el, roots), {:submit, name, args}}
          {_, :action} -> {native, target(el, roots), {:action, name, args}}
          _ -> {native, target(el, roots), {kind, name}}
        end
      end

    roving =
      if c.roving,
        do:
          for(
            r <- c.roving.rovings,
            {native, fun} <- Pyro.Roving.handlers(r),
            do: {native, r.on, {:roving, fun}}
          ),
        else: []

    roving =
      roving ++
        if c.active_descendant,
          do:
            for(
              a <- c.active_descendant.actives,
              {at, native, fun} <- Pyro.ActiveDescendant.handlers(a),
              do:
                {native,
                 case at do
                   :control -> a.control
                   :filter -> a.filter_part
                   :list -> a.name
                 end, {:active, fun}}
            ),
          else: []

    read_only =
      if c.read_only,
        do:
          Enum.flat_map(c.read_only.controls, fn
            %{part: part, select?: true} ->
              [
                {"keydown", part, {:read_only, c.read_only.prop}},
                {"mousedown", part, {:read_only, c.read_only.prop}}
              ]

            %{part: part} ->
              [{"click", part, {:read_only, c.read_only.prop}}]
          end),
        else: []

    picker = if c.picker, do: [{"click", c.picker.on, :picker}], else: []

    toggles =
      if c.toggles,
        do:
          for(
            t <- c.toggles.toggles,
            {on, native, fun} <- Pyro.Toggle.handlers(t),
            do: {native, on, {:toggle, fun}}
          ),
        else: []

    keeps =
      if c.keep_focus,
        do:
          for(
            k <- c.keep_focus.keeps,
            {on, native, fun} <- Pyro.KeepFocus.handlers(k),
            do: {native, on, {:keep, fun}}
          ),
        else: []

    zooms =
      if c.zoom_keys,
        do: for(z <- c.zoom_keys.zooms, do: {"keydown", :root, {:zoom, z}}),
        else: []

    ranges =
      if c.scroll_range,
        do: for(r <- c.scroll_range.ranges, do: {"scroll", r.on, {:range, r}}),
        else: []

    zoned =
      if c.zoned,
        do:
          for(
            native <- ~w(input change),
            do:
              {native, c.zoned.control,
               {:zoned, Enum.find(c.zoned.emits, &(&1.native == native))}}
          ),
        else: []

    keys ++
      bound ++
      roving ++
      read_only ++
      picker ++
      toggles ++ keeps ++ zooms ++ ranges ++ zoned ++ target_emits(c) ++ then_focus(c)
  end

  # The zone and the kind of `zoned`, as the hook reads them from the props.
  # Without a zone prop, the page's zone, which the root carries
  # (`data-page-zone`), as the server's first render used it.
  defp zoned_args(%{time_zone: zone, kind: kind}) do
    tz = if zone, do: "p.#{Names.camel(zone)}", else: "this.el.dataset.pageZone"
    naive = if kind, do: ~s(p.#{Names.camel(kind)} === "naive"), else: "false"
    "#{tz}, #{naive}"
  end

  # The control of `zoned` shows the wall time of the hidden input's value,
  # on mount and after each render, unless the user is in it.
  defp zoned_sync(%IR.Component{zoned: nil}), do: []

  defp zoned_sync(%IR.Component{zoned: z}),
    do: [
      "  { const p = this.props(); this.each(#{selector(z.name)}, (h) => this.each(#{selector(z.control)}, (el) => { if (el !== document.activeElement) el.value = zonedWall(h.value, #{zoned_args(z)}); })); }"
    ]

  # The events whose detail reads the bound element's value, which a
  # `%JS{}` cannot: `{native, target, {:emit, event, detail}}`.
  # The native events of the elements whose emit moves the focus after the
  # server's render (`then_focus`): `{native, :root, :then_focus}`, once
  # each; the element names its target in `data-then-focus`.
  defp then_focus(c) do
    Enum.uniq(
      for el <- elements(c),
          {native, %Expr{typed: {:emit, _, _}, modifiers: mods}} <- el.on,
          Enum.any?(mods, &match?({:then_focus, _, _}, &1)),
          do: {native, :root, :then_focus}
    )
  end

  # The rate limits of the emits that the hook sends: `{native, target,
  # event} => {:debounce | :throttle, ms}`.
  defp rates(c) do
    roots = root_elements(c.template)

    for el <- elements(c),
        {native, %Expr{typed: {:emit, detail, name}, modifiers: mods}} <- el.on,
        Types.browser_detail?(detail),
        {kind, ms} <- mods,
        kind in [:debounce, :throttle],
        into: %{},
        do: {{native, target(el, roots), name}, {kind, ms}}
  end

  defp target_emits(c) do
    roots = root_elements(c.template)

    for el <- elements(c),
        {details, _} = lift_details(target_details(el)),
        {{native, name}, detail} <- Enum.zip(target_names(el), details),
        do: {native, target(el, roots), {:emit, name, detail}}
  end

  defp target_details(%Element{on: on}),
    do:
      for(
        {_, %Expr{typed: {:emit, d, _}} = e} <- on,
        not keyed?(e),
        Types.browser_detail?(d),
        do: d
      )

  defp target_names(%Element{on: on}),
    do:
      for(
        {native, %Expr{typed: {:emit, d, name}} = e} <- on,
        not keyed?(e),
        Types.browser_detail?(d),
        do: {native, name}
      )

  @doc """
  True when a handler of an element is a binding of its widget keys
  (`:keys`, `Pyro.Keys.Extension`), which the hook runs.
  """
  def keyed?(%Expr{modifiers: mods}), do: Enum.any?(mods, &match?({:keys, _, _}, &1))
  def keyed?(_), do: false

  # The elements with widget keys, the innermost first (so a key goes to
  # the nearest element that binds it): `{target, [{keys, condition,
  # call}]}`, the condition and the call's detail with the values that
  # read a loop variable or an arg lifted (`keys_lifted/1`).
  defp keyed(c) do
    roots = root_elements(c.template)
    nodes = c.template ++ Enum.flat_map(Map.values(c.fragments), & &1.nodes)

    # The elements, and the nested components whose root takes the keys.
    nodes
    |> Template.reduce([], fn
      %Element{} = node, acc -> acc ++ [node]
      %Pyro.Template.Component{} = node, acc -> acc ++ [node]
      _, acc -> acc
    end)
    |> Enum.flat_map(fn el ->
      case lift_keys(el) do
        {[], _} -> []
        {entries, _} -> [{target(el, roots), entries}]
      end
    end)
    # The branches of an `:if` with one part and the same keys (Menu's
    # trigger, a Button or an IconButton) are one.
    |> Enum.uniq()
    |> Enum.reverse()
  end

  @doc """
  The values that the server renders for the hook on an element with
  widget keys (`:keys`): the parts of the conditions and details that
  read a loop variable or an arg. The element carries them in
  `data-keys-args` (a JSON list).
  """
  def keys_lifted(%{on: _} = node), do: node |> lift_keys() |> elem(1)

  defp lift_keys(%{on: on}) do
    entries =
      for {"keydown", %Expr{typed: typed, modifiers: mods}} <- on,
          {:keys, keys, condition} <- mods,
          do: {keys, condition && condition.typed, typed, :pass in mods}

    Enum.map_reduce(entries, [], fn {keys, condition, call, pass?}, acc ->
      {condition, acc} = lift(condition, [], acc)
      {call, acc} = lift_call(call, acc)
      {{keys, condition, call, pass?}, acc}
    end)
  end

  # An emit's detail, lifted field by field.
  defp lift_call({:emit, detail, name}, acc) when is_list(detail) do
    {detail, acc} =
      Enum.map_reduce(detail, acc, fn {k, v}, acc ->
        {v, acc} = lift(v, [], acc)
        {{k, v}, acc}
      end)

    {{:emit, detail, name}, acc}
  end

  defp lift_call({:action, args, name}, acc) when is_list(args) do
    {args, acc} = Enum.map_reduce(args, acc, &lift(&1, [], &2))
    {{:action, args, name}, acc}
  end

  defp lift_call(call, acc), do: {call, acc}

  # The test of one key on the bound element `el`; `Enter.self` only when
  # it was pressed on `el` itself.
  defp key_match(%{self: true} = combo),
    do: "(#{Pyro.Keys.ts_match(combo, "el")} && e.target === el)"

  defp key_match(combo), do: "(#{Pyro.Keys.ts_match(combo, "el")})"

  # What a key runs: an emit, an action of the hook or a function of the
  # controller.
  defp key_call(_c, {:emit, detail, name}, o) do
    arg =
      case detail do
        [_ | _] ->
          "{ " <>
            Enum.map_join(detail, ", ", fn {k, v} ->
              "#{Names.camel(k)}: #{Lower.js_source(v, o ++ [target: "el"])}"
            end) <> " }"

        _ ->
          "{}"
      end

    "this.emit(#{Jason.encode!(Names.kebab(name))}, #{arg})"
  end

  defp key_call(_c, {:action, args, name}, o) when is_list(args),
    do: "this.#{Names.camel(name)}(#{call_args(args, o ++ [target: "el"])})"

  defp key_call(_c, {:action, _, name}, _o), do: "this.#{Names.camel(name)}()"

  defp key_call(c, {:controller, _, name}, _o),
    do: "#{Names.camel(name)}(el, e#{emit_arg(c, name)})"

  # The values of a call of an action, in the hook's JavaScript.
  defp call_args(args, o),
    do: Enum.map_join(args, ", ", &Lower.js_source(&1, o ++ [target: "el"]))

  # What the values of a call read: the props, the state and the values
  # that the server rendered (`data-args`).
  defp reads(typed) do
    if(vars(typed, []) != [], do: " const p = this.props();", else: "") <>
      if(reads_state?(typed), do: " const s = this.state;", else: "") <>
      if(Lower.find(typed, :lifted),
        do: ~s| const args = JSON.parse(el.dataset.args ?? "[]");|,
        else: ""
      )
  end

  @doc """
  The values that the server renders for the hook on an element whose
  emits it sends (their detail reads `target_value()`): the parts of the
  details that read a loop variable or a fragment's arg, which the hook
  cannot evaluate. The element carries them in `data-args` (a JSON list);
  the hook's detail reads `args[i]` in their place.
  """
  def lifted(%Element{} = el) do
    {_, acc} = lift_details(target_details(el))
    {_, lifted} = lift_actions(el, acc)
    lifted
  end

  # The values of the calls of actions that an element binds (not by
  # `:keys`), lifted after its details' (`lifted/1`): `%{native => args}`,
  # `nil` for an action without values.
  defp element_actions(%Element{} = el) do
    {_, acc} = lift_details(target_details(el))
    {actions, _} = lift_actions(el, acc)
    Map.new(actions)
  end

  defp lift_actions(%Element{on: on}, acc) do
    calls =
      for {native, %Expr{typed: {:action, args, _}} = e} <- on, not keyed?(e), do: {native, args}

    Enum.map_reduce(calls, acc, fn
      {native, nil}, acc ->
        {{native, nil}, acc}

      {native, args}, acc ->
        {args, acc} = Enum.map_reduce(args, acc, &lift(&1, [], &2))
        {{native, args}, acc}
    end)
  end

  defp lift_details(details) do
    Enum.map_reduce(details, [], fn detail, acc ->
      Enum.map_reduce(detail, acc, fn {k, v}, acc ->
        {v, acc} = lift(v, [], acc)
        {{k, v}, acc}
      end)
    end)
  end

  # The largest parts that read a loop variable or an arg (and no value of
  # the browser, nor a parameter of a function around them) become
  # `{:lifted, type, index}`.
  defp lift({:list_fun, type, fun, list, param, body}, bound, acc) do
    t = {:list_fun, type, fun, list, param, body}

    if liftable?(t, bound) do
      {{:lifted, type, length(acc)}, acc ++ [t]}
    else
      {list, acc} = lift(list, bound, acc)
      {body, acc} = lift(body, [param | bound], acc)
      {{:list_fun, type, fun, list, param, body}, acc}
    end
  end

  # A field of a map literal, `{key, typed}`.
  defp lift({key, v}, bound, acc) when is_atom(key) do
    {v, acc} = lift(v, bound, acc)
    {{key, v}, acc}
  end

  defp lift(t, bound, acc) when is_tuple(t) and tuple_size(t) >= 3 and is_atom(elem(t, 0)) do
    if liftable?(t, bound) do
      {{:lifted, elem(t, 1), length(acc)}, acc ++ [t]}
    else
      [tag, type | rest] = Tuple.to_list(t)
      {rest, acc} = Enum.map_reduce(rest, acc, &lift(&1, bound, &2))
      {List.to_tuple([tag, type | rest]), acc}
    end
  end

  defp lift(l, bound, acc) when is_list(l), do: Enum.map_reduce(l, acc, &lift(&1, bound, &2))
  defp lift(other, _bound, acc), do: {other, acc}

  defp liftable?(t, bound) do
    free = free(t, [])

    free != [] and not Enum.any?(free, &(&1 in bound)) and
      not Enum.any?([:target_value, :state, :part_value, :detail], &Lower.find(t, &1))
  end

  # The loop variables, lambda parameters and args that a typed expression
  # reads and does not bind itself.
  defp free({:param, _, name}, local), do: if(name in local, do: [], else: [name])
  defp free({:arg, _, name}, _local), do: [{:arg, name}]

  defp free({:list_fun, _, _, list, param, body}, local),
    do: free(list, local) ++ free(body, [param | local])

  defp free(t, local) when is_tuple(t),
    do: t |> Tuple.to_list() |> Enum.flat_map(&free(&1, local))

  defp free(l, local) when is_list(l), do: Enum.flat_map(l, &free(&1, local))
  defp free(_, _local), do: []

  defp detail_ts(detail) do
    "{ " <>
      Enum.map_join(detail, ", ", fn {k, v} ->
        "#{Names.camel(k)}: #{Lower.js_source(v, props: "p", target: "el")}"
      end) <> " }"
  end

  defp target(el, roots), do: if(el in roots, do: :root, else: el.part)

  # A nested component's event bound to a function of the controller: the
  # child dispatches it (`dispatched/2`), with the child's detail in
  # `detail` and the values in `args`.
  defp nested_listeners(c) do
    nodes = c.template ++ Enum.flat_map(Map.values(c.fragments), & &1.nodes)

    nodes
    |> Template.reduce([], fn
      %Template.Component{on: on}, acc ->
        acc ++ for({_, %Expr{typed: {:controller, args, fun}}} <- on, do: {fun, args})

      _, acc ->
        acc
    end)
    |> Enum.uniq_by(&elem(&1, 0))
    |> Enum.flat_map(fn {fun, args} ->
      values = if args == [], do: "", else: ", ...e.detail.args"

      [
        "this.el.addEventListener(#{Jason.encode!(dispatched(c, fun))}, (e) => {",
        "  e.stopPropagation();",
        "  #{Names.camel(fun)}(this.el, e.detail.detail ?? {}#{emit_arg(c, fun)}#{values});",
        "});"
      ]
    end)
  end

  # An event fired with a nested component's detail: the child dispatches
  # it (`relayed/3`) with its detail in `detail` and the render's values in
  # `values`, and the hook sends the event with both.
  # An `if` or `cond` (`{:relay_cond, clauses}`) tests the child's detail
  # and sends the event of the branch that holds, with that branch's values
  # in `values[i]`.
  defp relay_listeners(c) do
    Enum.flat_map(relays(c), fn relay ->
      values? = relay |> relay_values() |> List.flatten() != []
      reads? = Types.reads_detail?(relay)

      given =
        [if(values?, do: "values"), if(reads?, do: "detail")]
        |> Enum.reject(&is_nil/1)
        |> Enum.join(", ")

      [
        "this.el.addEventListener(#{Jason.encode!(relayed(c, relay))}, (e) => {",
        "  e.stopPropagation();"
      ] ++
        if(given == "", do: [], else: ["  const { #{given} } = e.detail;"]) ++
        indent(relay_sends(relay), 2) ++ ["});"]
    end)
  end

  defp relay_sends({:relay, name, detail}), do: [relay_send(name, detail, "values")]

  # An action of this component: the values of the render, and the ones
  # that read the child's detail.
  defp relay_sends({:relay_action, action, args}) do
    values =
      Enum.map_join(args, ", ", fn {k, v} ->
        if Types.reads_detail?(v),
          do: Lower.js_source(v, detail: "detail"),
          else: "values.#{k}"
      end)

    ["this.#{Names.camel(action)}(#{values});"]
  end

  defp relay_sends({:relay_cond, [{nil, {:relay, name, detail}}]}),
    do: [relay_send(name, detail, "values[0]")]

  defp relay_sends({:relay_cond, clauses}) do
    count = length(clauses)

    clauses
    |> Enum.with_index()
    |> Enum.flat_map(fn {{condition, {:relay, name, detail}}, i} ->
      send = "  " <> relay_send(name, detail, "values[#{i}]")

      test =
        cond do
          i == 0 -> "if (#{Lower.js_source(condition, detail: "detail")}) {"
          condition == nil -> "} else {"
          true -> "} else if (#{Lower.js_source(condition, detail: "detail")}) {"
        end

      [test, send] ++ if(i == count - 1, do: ["}"], else: [])
    end)
  end

  defp relay_send(name, detail, values) do
    fields =
      Enum.map_join(detail, ", ", fn {k, v} ->
        value =
          if Types.reads_detail?(v),
            do: Lower.js_source(v, detail: "detail"),
            else: "#{values}.#{k}"

        "#{Names.camel(k)}: #{value}"
      end)

    if fields == "",
      do: "this.emit(#{Jason.encode!(Names.kebab(name))});",
      else: "this.emit(#{Jason.encode!(Names.kebab(name))}, { #{fields} });"
  end

  defp elements(c) do
    nodes = c.template ++ Enum.flat_map(Map.values(c.fragments), & &1.nodes)

    Template.reduce(nodes, [], fn node, acc ->
      if match?(%Element{}, node), do: acc ++ [node], else: acc
    end)
  end

  defp root_elements(nodes) do
    Enum.flat_map(nodes, fn
      %Element{} = el -> [el]
      %Template.If{then: t, else: e} -> root_elements(Enum.reject([t, e], &is_nil/1))
      _ -> []
    end)
  end

  # The props that the hook reads: in the attributes that read a state, and
  # in the actions.
  defp read_props(c) do
    typed =
      Enum.flat_map(targets(c), fn {_, attrs} -> Enum.map(attrs, &elem(&1, 1)) end) ++
        Enum.flat_map(c.actions, & &1.steps) ++
        for({_, _, {:emit, _, detail}} <- target_emits(c), do: detail) ++
        for({_, entries} <- keyed(c), {_, condition, call, _} <- entries, do: {condition, call})

    controller = if c.controller, do: c.controller.props, else: []
    modal = if c.modal, do: [c.modal.open], else: []
    modal = modal ++ if(c.read_only, do: [c.read_only.prop], else: [])
    modal = modal ++ if(c.toggles, do: Pyro.Toggle.props(c.toggles.toggles), else: [])
    modal = modal ++ if(c.zoom_keys, do: Enum.map(c.zoom_keys.zooms, & &1.prop), else: [])

    modal =
      modal ++
        if(c.zoned, do: Enum.reject([c.zoned.time_zone, c.zoned.kind], &is_nil/1), else: [])

    controlled =
      for {{"change", _, _}, {_, {:var, {:optional, _}, prop}}} <- controlled_emits(c), do: prop

    Enum.uniq(vars(typed, []) ++ controller ++ modal ++ controlled)
  end

  # The props that the hook reads whose typed maps have keys that are not
  # camelCase (`body_html`): `%{prop => members}`. The hook's code and the
  # controller read a member as Solid's props have it (`bodyHtml`), so the
  # JSON renames those keys (`functions/1`).
  defp renamed_props(c) do
    for name <- read_props(c),
        %IR.Prop{type: type} <- [Enum.find(c.props, &(&1.name == name))],
        members <- [members(type)],
        members != nil,
        into: %{},
        do: {name, members}
  end

  # The keys to rename in a value of the type, down its lists and maps:
  # `{:list, members}`, `{:map, [{key, {camel_key, members}}]}`, or nil
  # when it keeps its keys.
  defp members({:optional, t}), do: members(t)

  defp members({:list, t}) do
    case members(t) do
      nil -> nil
      m -> {:list, m}
    end
  end

  defp members({:map, fields}) when is_list(fields) do
    renames =
      Enum.flat_map(fields, fn {key, t} ->
        camel = Names.camel(key)
        m = members(t)
        if camel != Atom.to_string(key) or m != nil, do: [{key, {camel, m}}], else: []
      end)

    if renames == [], do: nil, else: {:map, renames}
  end

  defp members(_), do: nil

  @doc """
  The functions of the module that the hook's props need: `hook_members/1`, the
  keys of each prop that the JSON renames, and `camel_members/2`, which
  renames them.
  """
  def functions(c) do
    renamed = if hook?(c), do: renamed_props(c), else: %{}

    if renamed == %{} do
      ""
    else
      clauses =
        Enum.map_join(Enum.sort(renamed), "\n", fn {name, m} ->
          "  defp hook_members(#{inspect(name)}), do: #{members_source(m)}"
        end)

      """

        # The keys of the typed maps of the props that the hook reads, in
        # camelCase as the hook and the controller read them (`bodyHtml`).
      #{clauses}

        defp camel_members(items, {:list, item}) when is_list(items),
          do: Enum.map(items, &camel_members(&1, item))

        defp camel_members(map, {:map, keys}) when is_map(map) and not is_struct(map) do
          Map.new(map, fn {key, value} ->
            case keys do
              %{^key => {camel, members}} -> {camel, camel_members(value, members)}
              %{} -> {key, value}
            end
          end)
        end

        defp camel_members(value, _members), do: value
      """
    end
  end

  # The members as Elixir, with the keys in the order of the type, so that
  # each generation writes the same source (`inspect/1` orders a map's atom
  # keys by the atom table).
  defp members_source(nil), do: "nil"
  defp members_source({:list, m}), do: "{:list, #{members_source(m)}}"

  defp members_source({:map, keys}) do
    entries =
      Enum.map_join(keys, ", ", fn {key, {camel, m}} ->
        "#{inspect(key)} => {#{inspect(camel)}, #{members_source(m)}}"
      end)

    "{:map, %{#{entries}}}"
  end

  defp vars({:var, _, name}, acc), do: [name | acc]
  defp vars(t, acc) when is_tuple(t), do: t |> Tuple.to_list() |> vars(acc)
  defp vars(l, acc) when is_list(l), do: Enum.reduce(l, acc, &vars/2)
  defp vars(_, acc), do: acc

  defp reads_state?({:state, _, _, _}), do: true
  defp reads_state?(t) when is_tuple(t), do: t |> Tuple.to_list() |> Enum.any?(&reads_state?/1)
  defp reads_state?(l) when is_list(l), do: Enum.any?(l, &reads_state?/1)
  defp reads_state?(_), do: false
end
