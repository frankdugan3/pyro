defmodule PyroManiac.Template.Ash.SolidLive do
  @moduledoc """
  The Solid lowering of `:pm-realtime`, `:pm-presence` and `:pm-navigation`
  (`PyroManiac.Template.Ash.Live`), through the runtime of
  `pyro-maniac-solid` (`live.ts`, `navigation.tsx`).

  The channel of a component is its module (`pyro_maniac:page:<module>`):
  it follows the resources of the component's realtime reads and of its
  presence.

    * A read with `:pm-realtime="create prepend, update replace"` gets
      `realtime: { create: "prepend", update: "replace" }` and `channel:
      "MyAppWeb.BatchesPage"` (`createRead`); `reload` is `realtime: {
      reload: true }`, `notify` is `realtime: { notify: true }`.
    * `<AvatarStack :pm-presence={b} />` is `<Show when={pyroManiacPresent(channel,
      resource, b.id)}><AvatarStack users={pyroManiacPresence(...).users}
      label={pyroManiacPresence(...).label} /></Show>`, with
      `followPresence(channel, resource)` in the setup, or
      `trackPresence(channel, resource, () => batch.id)` for the record of
      a `:pm-get` (the user is on it).
    * `<AvatarStack :pm-presence={:page} />` is the same with
      `pyroManiacPagePresent(channel)` and `pyroManiacPagePresence(channel)`,
      and `followPage(channel)` in the setup: the user is on the page, and
      the stack shows the others.
    * `<AppShell :pm-navigation={MyAppWeb.Navigation}>` gets `nav={<PyroManiacNavigation
      navigation="MyAppWeb.Navigation" />}`.
    * `<IconButton :pm-palette-toggle={MyAppWeb.Navigation} ... />` renders when the
      navigation's palette is there (`pyroManiacPaletteReady`), toggles it on
      `click` (`pyroManiacPaletteToggle`), and shows its hotkey as the
      `shortcut` (`pyroManiacPaletteKeys`, "Ctrl K" or "⌘ K").
  """

  alias Pyro.Template.{Attr, Directive, Element, Expr, Extension, If, SlotEntry}
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.{Query, Realtime, Solid}

  @doc "The options of `createRead` for the `:pm-realtime` beside a read on `node`."
  def read_options(node, ctx) do
    case Enum.find(node.ext, &match?(%Directive{name: :realtime, value: %Realtime{}}, &1)) do
      nil ->
        []

      %Directive{value: %Realtime{} = r} ->
        ["realtime: #{modes(r)}", "channel: #{Jason.encode!(channel(ctx))}"]
    end
  end

  defp modes(%Realtime{reload: true}), do: "{ reload: true }"
  defp modes(%Realtime{notify: true}), do: "{ notify: true }"

  defp modes(%Realtime{on: on}),
    do: "{ " <> Enum.map_join(on, ", ", fn {kind, mode} -> ~s(#{kind}: "#{mode}") end) <> " }"

  @doc "The channel of the component: its module."
  def channel(ctx), do: if(ctx[:module], do: inspect(ctx.module), else: "template")

  @doc "Lowers `:pm-realtime` (the read's options carry it), `:pm-presence` and `:pm-navigation`."
  def lower(%Directive{name: :realtime}, node, _ctx), do: %{node: node}

  def lower(%Directive{name: :presence, value: %Expr{typed: {:presence_page}}} = d, node, ctx) do
    channel = {:lit, :string, channel(ctx)}
    call = {:helper, :any, :pyro_maniac_page_presence, [channel]}
    present = {:helper, :boolean, :pyro_maniac_page_present, [channel]}

    %{
      node: %If{
        condition: %Expr{typed: present},
        then: %{node | attrs: presence_attrs(node, d, call)}
      },
      setup: ["pyroFollowPage(#{Jason.encode!(channel(ctx))});"],
      imports: [
        ~s(import { followPage, pyroManiacPagePresence, pyroManiacPagePresent } from "#{Solid.package()}";)
      ]
    }
  end

  def lower(
        %Directive{name: :presence, value: %Expr{typed: {:presence, resource, typed}}} = d,
        node,
        ctx
      ) do
    channel = {:lit, :string, channel(ctx)}
    name = {:lit, :string, inspect(resource)}
    id = {:field, :string, typed, :id}
    call = {:helper, :any, :pyro_maniac_presence, [channel, name, id]}
    present = {:helper, :boolean, :pyro_maniac_present, [channel, name, id]}

    attrs = presence_attrs(node, d, call)

    {setup, hook} =
      if get_record?(typed, ctx) do
        {"pyroTrackPresence(#{Jason.encode!(channel(ctx))}, #{Jason.encode!(inspect(resource))}, () => #{ctx.ts.(id)});",
         "trackPresence"}
      else
        {"pyroFollowPresence(#{Jason.encode!(channel(ctx))}, #{Jason.encode!(inspect(resource))});",
         "followPresence"}
      end

    %{
      node: %If{condition: %Expr{typed: present}, then: %{node | attrs: attrs}},
      setup: [setup],
      imports: [
        ~s(import { #{hook}, pyroManiacPresence, pyroManiacPresent } from "#{Solid.package()}";)
      ]
    }
  end

  def lower(%Directive{name: :navigation, value: %Expr{quoted: module}} = d, node, _ctx) do
    nav = %Element{
      tag: "PyroManiacNavigation",
      attrs: [
        %Attr{
          name: "navigation",
          value: {:string, inspect(module)},
          line: d.line,
          column: d.column
        }
      ],
      line: d.line,
      column: d.column,
      self_closing: true
    }

    entry = %SlotEntry{name: :nav, children: [nav], line: d.line, column: d.column}
    node = %{node | slots: node.slots ++ [entry]}

    if menu?(node) do
      const = "pyroManiacMenuL#{d.line}C#{d.column}"
      on = fn key -> {:field, :any, {:helper, :map, :"#{const}.on", []}, key} end

      attrs = [
        menu_attr("menu_open", {:helper, :boolean, :"#{const}.open", []}, d),
        menu_attr("on_open_menu", on.(:open), d),
        menu_attr("on_close_menu", on.(:close), d)
      ]

      %{
        node: %{node | attrs: node.attrs ++ attrs},
        setup: ["const #{const} = pyroCreateShellMenu();"],
        imports: [~s(import { PyroManiacNavigation, createShellMenu } from "#{Solid.package()}";)]
      }
    else
      %{
        node: node,
        imports: [~s(import { PyroManiacNavigation } from "#{Solid.package()}";)]
      }
    end
  end

  def lower(%Directive{name: :"palette-toggle", value: %Expr{quoted: module}} = d, node, _ctx) do
    name = {:lit, :string, inspect(module)}
    ir = Pyro.Component.Info.ir(node.module)

    shortcut =
      if Enum.any?(ir.props, &(&1.name == :shortcut)) and
           not Enum.any?(node.attrs, &(&1.name == "shortcut")),
         do: [menu_attr("shortcut", {:helper, :string, :pyro_maniac_palette_keys, [name]}, d)],
         else: []

    click = menu_attr("on_click", {:helper, :any, :pyro_maniac_palette_toggle, [name]}, d)

    %{
      node: %If{
        condition: %Expr{typed: {:helper, :boolean, :pyro_maniac_palette_ready, [name]}},
        then: %{node | attrs: node.attrs ++ [click | shortcut]}
      },
      imports: [
        ~s(import { pyroManiacPaletteKeys, pyroManiacPaletteReady, pyroManiacPaletteToggle } from "#{Solid.package()}";)
      ]
    }
  end

  def lower(_d, node, _ctx), do: %{node: node}

  # The attributes that `:pm-presence` added (`users`, `label`) read the call.
  defp presence_attrs(node, d, call) do
    Enum.map(node.attrs, fn
      %Attr{value: %Expr{} = e} = a when a.line == d.line and a.column == d.column ->
        key = if a.name == "label", do: :label, else: :users
        type = if key == :label, do: :string, else: {:list, :any}
        %{a | value: %{e | typed: {:field, type, call, key}}}

      a ->
        a
    end)
  end

  # A shell with a phone menu (an AppShell: `menu_open`, `open_menu` and
  # `close_menu`) that the template leaves to `:pm-navigation`.
  defp menu?(node) do
    ir = Pyro.Component.component?(node.module) && Pyro.Component.Info.ir(node.module)

    ir != false and Enum.any?(ir.props, &(&1.name == :menu_open)) and
      Enum.all?([:open_menu, :close_menu], fn e -> Enum.any?(ir.events, &(&1.name == e)) end) and
      not Enum.any?(node.attrs, &(&1.name == "menu_open")) and
      not Enum.any?(node.on, fn {event, _} -> event in ["open_menu", "close_menu"] end)
  end

  defp menu_attr(name, typed, d),
    do: %Attr{
      name: name,
      value: %Expr{typed: typed, source: "", line: d.line, column: d.column},
      line: d.line,
      column: d.column
    }

  # The record of a `:pm-get` of the template (`batch` of `:pm-get="batch <- ..."`).
  defp get_record?({:param, _, name}, ctx) do
    nodes =
      ctx.component.template ++
        Enum.flat_map(Map.values(ctx.component.fragments || %{}), & &1.nodes)

    Enum.any?(Extension.occurrences(nodes), fn
      {%Directive{extension: Ash, name: :get, value: %Query{name: ^name}}, _node} -> true
      _ -> false
    end)
  end

  defp get_record?(_typed, _ctx), do: false
end
