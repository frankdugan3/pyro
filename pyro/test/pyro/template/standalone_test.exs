defmodule Pyro.Template.StandaloneTest do
  use ExUnit.Case, async: true

  alias Pyro.Emitter.LiveView
  alias Pyro.Template.{Parser, Types}

  @badge %Pyro.IR.Component{
    module: Acme.Components.Badge,
    name: :badge,
    native_root: true,
    root_class: "acme-badge",
    props: [
      %Pyro.IR.Prop{name: :variant, type: {:enum, [:neutral, :success]}, default: :neutral},
      %Pyro.IR.Prop{name: :label, type: :string, required: true}
    ],
    events: [%Pyro.IR.Event{name: :dismiss}],
    slots: [%Pyro.IR.Slot{name: :leading}]
  }

  defp resolve(Acme.Components.Badge), do: @badge
  defp resolve(Badge), do: @badge
  defp resolve(_), do: nil

  defp check(source, opts) do
    {:ok, nodes} = Parser.parse(source)
    env = Types.standalone_env([component: &resolve/1] ++ opts)
    Types.check(nodes, env)
  end

  @record {:map, [id: :id, name: :string, note: {:optional, :string}, tags: {:list, :string}]}

  test "a template outside a component takes a class of its own" do
    assert {_nodes, []} =
             check(~S|<span class="stage">{title}</span>|, props: [title: :string])

    {:ok, nodes} = Parser.parse(~S|<span class="stage">{title}</span>|)
    env = %{Types.standalone_env(props: [title: :string]) | standalone: false}
    assert {_nodes, [%{message: message}]} = Types.check(nodes, env)
    assert message =~ "set by Pyro"
  end

  test "an optional field narrows under a condition on it" do
    source = ~S|<p :if={record.note != nil}><Badge label={record.note} /></p>|
    assert {nodes, []} = check(source, props: [record: @record])

    heex = LiveView.template_heex(nodes, component: &resolve/1)
    assert heex =~ ~s|<p :if={@record[:note] != nil}>|
    assert heex =~ ~s|<Acme.Components.Live.Badge.badge label={@record.note} />|

    assert {_, [%{message: message}]} =
             check(~S|<Badge label={record.note} />|, props: [record: @record])

    assert message =~ "Render it under an `:if`"
  end

  test "the else branch of `== nil` narrows the field" do
    source = ~S|<p :if={record.note == nil}>none</p><p :else><Badge label={record.note} /></p>|
    assert {_nodes, []} = check(source, props: [record: @record])
  end

  test "events, loops, slots and the tag of a template" do
    source = ~S"""
    <ul :part="tags">
      <li :for={tag <- record.tags} :key={tag}><button :on-click={emit(:pick, tag: tag)}>{tag}</button></li>
    </ul>
    <Badge label={record.name} :on-dismiss={emit(:close)}><:leading><:slot name="icon" /></:leading></Badge>
    <span :tag={tag_name} :part="title">{record.name}</span>
    """

    assert {nodes, []} =
             check(source,
               props: [record: @record, tag_name: :string],
               events: [{:pick, [tag: :string]}, :close],
               slots: [:icon]
             )

    heex = LiveView.template_heex(nodes, component: &resolve/1)
    assert heex =~ ~s|<li :for={tag <- @record.tags} :key={tag}>|
    assert heex =~ ~s|phx-click={@on_pick && JS.push(@on_pick, value: %{tag: tag})}|
    assert heex =~ ~s|on_dismiss={@on_close}|
    assert heex =~ ~s|<:leading>{render_slot(@icon)}</:leading>|
    assert heex =~ ~s|<Phoenix.Component.dynamic_tag tag_name={@tag_name} data-part="title">|
    assert LiveView.template_aliases(nodes, library: Acme.Components) == [Phoenix.LiveView.JS]
  end

  test "a fragment of a template" do
    {:ok, frag} = Parser.parse(~S|<b>{label}</b>|)
    fragment = %Pyro.IR.Fragment{name: :strong, nodes: frag, args: [label: :string]}

    {:ok, nodes} = Parser.parse(~S|<p><.strong label={title} /></p>|)
    env = Types.standalone_env(props: [title: :string], fragments: %{strong: fragment})
    {nodes, []} = Types.check(nodes, env)
    {typed, []} = Types.check(frag, Map.put(env, :args, %{label: :string}))
    fragment = %{fragment | nodes: typed, reads: Pyro.IR.Fragment.reads(typed, %{})}

    assert LiveView.template_heex(nodes, fragments: %{strong: fragment}) =~
             ~s|<.strong label={@title} />|

    assert LiveView.fragment_heex(fragment, fragments: %{strong: fragment}) == "<b>{@label}</b>"
  end

  test "the manifest round-trips a component's contract" do
    lib = %Pyro.IR.Library{
      module: Acme.Components,
      prefix: "acme",
      design: nil,
      components: [%{@badge | pushed_events: []}]
    }

    manifest = lib |> Pyro.Manifest.json() |> IO.iodata_to_binary() |> Pyro.Manifest.decode!()
    resolve = Pyro.Manifest.resolver(manifest)
    badge = resolve.(Badge)

    assert badge.module == Acme.Components.Badge
    assert badge.props == Enum.map(@badge.props, &%{&1 | doc: nil})
    assert badge.events == @badge.events
    assert badge.slots == @badge.slots
    assert resolve.(Other) == nil
  end
end
