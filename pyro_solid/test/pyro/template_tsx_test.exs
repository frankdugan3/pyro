defmodule Pyro.Emitter.Solid.TemplateTsxTest do
  use ExUnit.Case, async: true

  alias Pyro.Emitter.Solid
  alias Pyro.Template.{Parser, Types}

  @badge %Pyro.IR.Component{
    module: Acme.Components.Badge,
    name: :badge,
    native_root: true,
    props: [
      %Pyro.IR.Prop{name: :label, type: :string, required: true, text: true},
      %Pyro.IR.Prop{name: :tone, type: :string}
    ],
    events: [%Pyro.IR.Event{name: :dismiss}],
    slots: [%Pyro.IR.Slot{name: :leading}]
  }

  @record {:map, [name: :string, note: {:optional, :string}, tags: {:list, :string}]}

  defp resolve(Badge), do: @badge
  defp resolve(_), do: nil

  defp typed(source, opts) do
    {:ok, nodes} = Parser.parse(source)
    {nodes, []} = Types.check(nodes, Types.standalone_env([component: &resolve/1] ++ opts))
    nodes
  end

  test "a template with events, a loop, a slot, a narrowed field and format" do
    opts = [
      props: [record: @record, at: :string],
      events: [{:pick, [tag: :string]}, :close],
      slots: [:icon]
    ]

    nodes =
      typed(
        ~S"""
        <ul class="tags">
          <li :for={tag <- record.tags} :key={tag}><button :on-click={emit(:pick, tag: tag)}>{tag}</button></li>
        </ul>
        <p :if={record.note != nil}><Badge label={record.note} :on-dismiss={emit(:close)}><:leading><:slot name="icon" /></:leading></Badge></p>
        <time>{format(at, :date)}</time>
        """,
        opts
      )

    tsx = Solid.template_tsx(nodes, [component: &resolve/1] ++ opts)

    assert tsx.jsx =~ ~s|<ul class="tags">|
    assert tsx.jsx =~ ~s|<For each={pyroProps.record.tags} keyed={(tag) => tag}>|
    assert tsx.jsx =~ ~s|pyroProps.onPick?.(|
    # The narrowed field is a local, without a non-null assertion.
    assert tsx.jsx =~
             ~s|<Show when={pyroProps.record.note !== undefined && { note: pyroProps.record.note }}>|

    assert tsx.jsx =~ ~s|{(given) => (|
    assert tsx.jsx =~ ~s|label={given().note}|
    refute tsx.jsx =~ "!}"
    assert tsx.jsx =~ ~s|onDismiss={() => pyroProps.onClose?.()}|
    assert tsx.jsx =~ ~s|leading={<>{pyroProps.icon}</>}|
    assert tsx.jsx =~ ~s|{pyroFormat.date(pyroProps.at)}|
    assert tsx.setup == ["const pyroFormat = pyroUseFormat();"]

    assert tsx.imports == [
             ~s|import { For, Show } from "solid-js";|,
             ~s|import { Badge, useFormat as pyroUseFormat } from "@pyro/solid";|
           ]
  end

  # A narrowed field named as a reserved word of JavaScript (`private`)
  # binds another local: `(private) => ...` is a syntax error.
  test "a narrowed field with a reserved word as its name" do
    opts = [props: [record: {:map, [private: {:optional, {:map, [ssn: :string]}}]}]]

    nodes =
      typed(
        ~S|<p :if={record.private != nil}><Badge label={record.private.ssn} /></p>|,
        opts
      )

    tsx = Solid.template_tsx(nodes, [component: &resolve/1] ++ opts)

    assert tsx.jsx =~ ~s|<Show when={pyroProps.record.private}>|
    assert tsx.jsx =~ ~s|{(privateValue) => (|
    assert tsx.jsx =~ ~s|label={privateValue().ssn}|
  end

  # A `data-*` attribute keeps its name in every form of value; only a
  # prop's name is camelCase.
  test "data- attributes on a component pass through as written" do
    opts = [props: [record: @record]]

    nodes =
      typed(
        ~S|<Badge label="a" data-phone="x" data-name={record.name} data-on data-tone={:sm} />|,
        opts
      )

    tsx = Solid.template_tsx(nodes, [component: &resolve/1] ++ opts)

    for attr <- [
          ~s|data-phone="x"|,
          "data-name={pyroProps.record.name}",
          "data-on\n",
          ~s|data-tone="sm"|
        ],
        do: assert(tsx.jsx =~ attr)

    refute tsx.jsx =~ "dataOn"
  end

  # A string attribute names a prop as the others do: `moving_label` is
  # `movingLabel`; a kebab name passes through.
  test "a string attribute with a snake_case name is the camelCase prop" do
    component = %{
      @badge
      | props: @badge.props ++ [%Pyro.IR.Prop{name: :moving_label, type: :string}]
    }

    resolve = fn
      Badge -> component
      _ -> nil
    end

    {:ok, nodes} = Parser.parse(~S|<Badge label="x" moving_label="Moving" data-id="b" />|)
    {nodes, []} = Types.check(nodes, Types.standalone_env(component: resolve))
    tsx = Solid.template_tsx(nodes, component: resolve)

    assert tsx.jsx =~ ~s|movingLabel="Moving"|
    refute tsx.jsx =~ "moving_label"
    assert tsx.jsx =~ ~s|data-id="b"|
  end

  defmodule Texts do
    use Pyro.Template.Extension

    @impl true
    def prefix, do: "tr"

    @impl true
    def directives, do: []

    @impl true
    def text(:solid, text, _attr), do: "tr(#{Jason.encode!(text)})"
    def text(_target, _text, _attr), do: nil
  end

  # An extension's texts (`c:Pyro.Template.Extension.text/3`): text content,
  # an element's text attributes and a component's text props (`text?`)
  # are its expressions, the spaces kept; other strings stay.
  test "the literal texts of an extension" do
    source =
      ~S|<p title="Tip" class="note">Hello <b>{"x"}</b></p><Badge label="Moving  on" tone="calm" />|

    {:ok, nodes} = Parser.parse(source)

    {nodes, []} = Types.check(nodes, Types.standalone_env(component: &resolve/1))
    tsx = Solid.template_tsx(nodes, component: &resolve/1, extensions: [Texts])

    assert tsx.jsx =~ ~s|title={tr("Tip")}|
    assert tsx.jsx =~ ~s|class="note"|
    assert tsx.jsx =~ ~s|{tr("Hello")}{" "}|
    assert tsx.jsx =~ ~s|label={tr("Moving on")}|
    assert tsx.jsx =~ ~s|tone="calm"|

    plain = Solid.template_tsx(nodes, component: &resolve/1)
    assert plain.jsx =~ ~s|Hello|
    refute plain.jsx =~ "tr("
  end

  # The directives of a template extension (`Pyro.Test.Extension`, in
  # pyro's test support): the binding `count` is an accessor, read before
  # its declaration; `:t-as` and `:t-keymap` add setup lines and an import
  # (merged with Solid's), and `:t-keymap` an attribute.
  test "a template with the directives of an extension" do
    opts = [props: [noun: :string], extensions: [Pyro.Test.Extension]]

    {:ok, nodes} =
      Parser.parse(
        ~S"""
        <p :if={count > 0} :t-keymap="Enter -> count + 1  # Next {noun}">{count}</p>
        <Badge label="x" :t-as="count" />
        """,
        extensions: [Pyro.Test.Extension]
      )

    {nodes, []} = Types.check(nodes, Types.standalone_env([component: &resolve/1] ++ opts))
    tsx = Solid.template_tsx(nodes, [component: &resolve/1] ++ opts)

    assert tsx.jsx =~ ~s|<Show when={count() > 0}>|
    assert tsx.jsx =~ ~s|<p aria-keyshortcuts="Enter">{count()}</p>|

    assert tsx.setup == [
             "const keymap1 = [",
             ~s|  { keys: "Enter", run: () => count() + 1, help: "Next " + pyroProps.noun },|,
             "];",
             "void keymap1;",
             "const [count, setCount] = pyroCreateSignal(0);",
             "void setCount;"
           ]

    assert tsx.imports == [
             ~s|import { Show, createSignal as pyroCreateSignal } from "solid-js";|,
             ~s|import { Badge } from "@pyro/solid";|
           ]
  end

  # Pyro's own `:keys` (one keydown handler: the keys, the condition, the
  # emit, the help) and `:shortcut` (the command's attributes, and the
  # keys that a component with a `shortcut` prop shows).
  test "widget keys and a command" do
    button = %Pyro.IR.Component{
      module: Acme.Components.Button,
      name: :button,
      native_root: true,
      props: [%Pyro.IR.Prop{name: :shortcut, type: :string}],
      events: [%Pyro.IR.Event{name: :click}]
    }

    resolve = fn
      Button -> button
      _ -> nil
    end

    opts = [
      props: [days: {:list, :string}, editable: :boolean],
      events: [{:date_change, [date: :string]}, :create]
    ]

    {:ok, nodes} =
      Parser.parse(~S"""
      <ul>
        <li :for={day <- days} :keys="
          PageDown              -> emit(:date_change, date: day)  # Next month
          F2 | Enter when editable -> emit(:create)
          InlineStart           -> emit(:create)
        ">{day}</li>
      </ul>
      <Button :shortcut="new_batch: N  # New batch" :on-click={emit(:create)} />
      <Button :part="next" :keys="ArrowDown.self -> emit(:create) |> pass()" />
      <a href="/b" :shortcut="go: G B | Mod+K">Batches</a>
      """)

    {nodes, []} = Types.check(nodes, Types.standalone_env([component: resolve] ++ opts))
    tsx = Solid.template_tsx(nodes, [component: resolve] ++ opts)

    assert tsx.jsx =~
             "onKeyDown={(pyroEvent) => { if (!pyroEvent.defaultPrevented && !pyroEvent.isComposing) { "

    assert tsx.jsx =~
             ~s|if ((pyroEvent.key === "PageDown" && !pyroEvent.ctrlKey && !pyroEvent.metaKey && !pyroEvent.altKey && !pyroEvent.shiftKey)) { pyroEvent.preventDefault(); pyroProps.onDateChange?.({ date: day }); } else if |

    assert tsx.jsx =~
             ~s|&& (pyroProps.editable)) { pyroEvent.preventDefault(); pyroProps.onCreate?.(); }|

    assert tsx.jsx =~ ~s|direction === "rtl" ? "ArrowRight" : "ArrowLeft"|

    # `.self` matches on the element itself; `|> pass()` does not prevent
    # the default. Keys on a component go to its root, through its rest.
    assert tsx.jsx =~
             ~s|<Button\n    data-part="next"\n    onKeyDown={(pyroEvent) => { if (!pyroEvent.defaultPrevented && !pyroEvent.isComposing) { if ((pyroEvent.key === "ArrowDown" && !pyroEvent.ctrlKey && !pyroEvent.metaKey && !pyroEvent.altKey && !pyroEvent.shiftKey && pyroEvent.target === pyroEvent.currentTarget)) { pyroProps.onCreate?.(); } } }}|

    assert tsx.jsx =~
             ~s|data-keys-help={"[{\\"keys\\":\\"PageDown\\",\\"help\\":\\"Next month\\"}]"}|

    assert tsx.jsx =~ ~s|shortcut="N"|
    assert tsx.jsx =~ ~s|data-shortcut="new_batch"|
    assert tsx.jsx =~ ~s|data-shortcut-label="New batch"|
    assert tsx.jsx =~ ~s|aria-keyshortcuts="N"|
    assert tsx.jsx =~ ~s|data-shortcut-keys="G B \| Mod+K"|
    assert tsx.jsx =~ ~s|aria-keyshortcuts="Control+K"|
  end

  test "errors of keys and commands point at them" do
    errors = fn source ->
      {:ok, nodes} = Parser.parse(source)

      {_nodes, errors} =
        Types.check(
          nodes,
          Types.standalone_env(props: [n: :integer], events: [:create, :other])
        )

      Enum.map(errors, & &1.message)
    end

    assert [message] = errors.(~S|<p :keys="Enter -> emit(:create)  # A
      Enter -> emit(:other)">x</p>|)

    assert message =~ "`Enter` is bound twice"

    assert [message] = errors.(~S|<p :keys="Enter when n -> emit(:create)">x</p>|)
    assert message =~ "The condition of a key is a boolean"

    assert [message] =
             errors.(~S[<p :shortcut="a: N">x</p><p :shortcut="b: N | X">y</p>])

    assert message =~ "`N` is already the key of the command `a`"

    assert {:error, [error]} = Parser.parse(~S|<p :keys="PgDn -> emit(:create)">x</p>|)
    assert error.message =~ "`PgDn` is not a key name"
  end

  @table %Pyro.IR.Component{
    module: Acme.Components.Table,
    name: :table,
    open_map: {:map, [id: :string]},
    props: [%Pyro.IR.Prop{name: :rows, type: {:list, {:map, [id: :string]}}}],
    slots: [
      %Pyro.IR.Slot{
        name: :col,
        arg: {:map, [id: :string]},
        entry: [id: :string, label: :string, numeric: {:optional, :boolean}]
      }
    ]
  }

  # A slot's entries take attributes: each entry is an object of the list
  # that the slot's prop takes, its content `children`, and an entry with
  # `:if` is spread only when the condition holds. The `:let` of an entry
  # gets the caller's rows, with their own fields (`r.name`).
  test "slot entries with attributes" do
    resolve = fn
      Table -> @table
      _ -> nil
    end

    opts = [props: [rows: {:list, {:map, [id: :string, name: :string]}}, wide: :boolean]]

    {:ok, nodes} =
      Parser.parse(~S"""
      <Table rows={rows}>
        <:col :let={r} id="name" label="Name">{r.name}</:col>
        <:col :if={wide} id="id" label={"Id"} numeric />
      </Table>
      """)

    {nodes, []} = Types.check(nodes, Types.standalone_env([component: resolve] ++ opts))
    tsx = Solid.template_tsx(nodes, [component: resolve] ++ opts)

    assert tsx.jsx =~ ~s|{ id: "name", label: "Name", children: (r) => <>{r.name}</> }|
    assert tsx.jsx =~ ~s|...(pyroProps.wide ? [{ id: "id", label: "Id", numeric: true }] : [])|
  end

  # The Solid output names its own locals with a `pyro` prefix, so a
  # variable may take the short names (`props`, `p`, `e`, `format`): inside
  # the loop it is the item, and the props, the event and the formats are
  # still reachable.
  test "a variable named like a local of the Solid output does not hide it" do
    opts = [
      props: [items: {:list, {:map, [name: :string, at: :string]}}, title: :string],
      events: [{:pick, [name: :string]}]
    ]

    nodes =
      typed(
        ~S"""
        <ul>
          <li :for={props <- items}><button :on-click={emit(:pick, name: props.name)}>{props.name} {title}</button></li>
        </ul>
        <ol>
          <li :for={p <- items}>{p.name} {format(p.at, :date)}</li>
        </ol>
        <div :for={e <- items}>
          <input :part="name" value={e.name} :on-input={emit(:pick, name: target_value())} />
        </div>
        <span :for={format <- items}>{format.name}</span>
        """,
        opts
      )

    tsx = Solid.template_tsx(nodes, [component: &resolve/1] ++ opts)

    assert tsx.jsx =~ ~s|<For each={pyroProps.items}>\n      {(props) => (|
    assert tsx.jsx =~ ~s|onClick={() => pyroProps.onPick?.({ name: props.name })}|
    assert tsx.jsx =~ ~s|{props.name}|
    assert tsx.jsx =~ ~s|{pyroProps.title}|
    assert tsx.jsx =~ ~s|{(p) => (|
    assert tsx.jsx =~ ~s|{pyroFormat.date(p.at)}|
    assert tsx.jsx =~ ~s|{(e) => (|
    assert tsx.jsx =~ ~s|value={e.name}|

    # A controlled input: the handler's event and element are the output's,
    # the value that it writes back is the loop's `e`.
    assert tsx.jsx =~
             ~s|onInput={(pyroEvent) => { const pyroEl = pyroEvent.currentTarget; if (!pyroProps.onPick) return; pyroProps.onPick({ name: pyroEl.value }); pyroOnFlush(() => { const pyroWant = e.name; if (pyroEl.value !== pyroWant) pyroEl.value = pyroWant; }); }}|

    assert tsx.jsx =~ ~s|{(format) => (\n      <span>{format.name}</span>|
    assert tsx.setup == ["const pyroFormat = pyroUseFormat();"]
  end

  # The output imports the runtime's lower-case functions under a `pyro`
  # alias (`onFlush as pyroOnFlush`) and reads the browser's globals
  # through `globalThis`, so a variable named like one (`on_flush`,
  # `use_format`, `crypto`) hides none of them.
  test "a variable named like an imported function or a global does not hide it" do
    opts = [
      props: [items: {:list, {:map, [name: :string, at: :string]}}],
      events: [{:pick, [name: :string]}, {:add, [id: :string]}]
    ]

    nodes =
      typed(
        ~S"""
        <div :for={on_flush <- items}>
          <input :part="name" value={on_flush.name} :on-input={emit(:pick, name: target_value())} />
        </div>
        <p :for={use_format <- items}>{format(use_format.at, :date)}</p>
        <button :for={crypto <- items} :part="add" :on-click={emit(:add, id: uid())}>{crypto.name}</button>
        """,
        opts
      )

    tsx = Solid.template_tsx(nodes, [component: &resolve/1] ++ opts)

    assert tsx.jsx =~ ~s|{(onFlush) => (|
    assert tsx.jsx =~ ~s|pyroOnFlush(() => { const pyroWant = onFlush.name;|
    assert tsx.jsx =~ ~s|{(useFormat) => (|
    assert tsx.jsx =~ ~s|{pyroFormat.date(useFormat.at)}|
    assert tsx.jsx =~ ~s|{(crypto) => (|
    assert tsx.jsx =~ ~s|pyroProps.onAdd?.({ id: globalThis.crypto.randomUUID() })|
    assert tsx.setup == ["const pyroFormat = pyroUseFormat();"]

    assert tsx.imports == [
             ~s|import { For, onFlush as pyroOnFlush } from "solid-js";|,
             ~s|import { useFormat as pyroUseFormat } from "@pyro/solid";|
           ]
  end
end
