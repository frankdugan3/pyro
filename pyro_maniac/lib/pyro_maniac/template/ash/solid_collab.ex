defmodule PyroManiac.Template.Ash.SolidCollab do
  @moduledoc """
  The Solid lowering of `:pm-comments`, `:pm-activity` and `:pm-notifications`
  (`PyroManiac.Template.Ash.Collab`), through the runtime of
  `pyro-maniac-solid` (`collab.ts`):

      const commentsL4C9 = pyroCreateComments({
        resource: "MyApp.Comment", parent: "batchId", rpc: {...},
        channel: "MyAppWeb.BatchComments", record: () => batch.id,
      });

      <Comments comments={commentsL4C9.items()} people={commentsL4C9.people()}
        busy={commentsL4C9.busy()} onPost={commentsL4C9.onPost()}
        onSearch={commentsL4C9.onSearch()} ... />

  With files, also `pendingFiles`, `onAttach` and `onRemoveFile`.

  `:pm-comments` on a component without a composer (Timeline) is
  `createCommentEvents({resource, parent, rpc: "batchThread", channel,
  record})` with `items` and `busy`; `:pm-activity` is
  `createActivity({resource, versions: {resource, rpc, source, named, mode,
  actor, fields, actions}, files: {rpc, id, files: [{field, action, id, at,
  blob, name}]}, comments: {resource, parent, rpc}, channel, record})` (each
  of versions, files and comments may be null) with `items` and `busy`;
  `:pm-notifications` is `createNotifications({...,
  subjects: [{field: "batchId", route: "/batches/:id"}]})` with `items`,
  `busy`, `onRead` and `onReadAll`.
  """

  alias Pyro.Template.{Attr, Directive, Expr}
  alias PyroManiac.Template.Ash.{Solid, SolidLive}

  @events %{
    comments: [
      {"post", "onPost"},
      {"edit", "onEdit"},
      {"delete", "onDelete"},
      {"search", "onSearch"},
      {"attach", "onAttach"},
      {"remove_file", "onRemoveFile"}
    ],
    comment_events: [],
    activity: [],
    notifications: [{"read", "onRead"}, {"read_all", "onReadAll"}]
  }

  @doc "Lowers `:pm-comments` and `:pm-notifications`."
  def lower(%Directive{value: %Expr{typed: typed}} = d, node, ctx) when is_tuple(typed) do
    const = Solid.const(d)
    kind = elem(typed, 0)
    {fun, options} = options(kind, typed, ctx)

    lines =
      ["const #{const} = #{Pyro.IR.Names.pyro(fun)}({"] ++
        Enum.map(options, &"  #{&1},") ++ ["});"]

    events = events(kind, typed) ++ typing(kind, node)

    attrs =
      Enum.map(node.attrs, fn
        %Attr{value: %Expr{source: source} = e} = a
        when a.line == d.line and a.column == d.column ->
          key = source |> String.split(".") |> List.last()
          %{a | value: %{e | typed: helper("#{const}.#{key}")}}

        a ->
          a
      end) ++
        for {event, method} <- events do
          %Attr{
            name: "on_#{event}",
            value: %Expr{
              typed: helper("#{const}.#{method}"),
              source: "",
              line: d.line,
              column: d.column
            },
            line: d.line,
            column: d.column
          }
        end

    %{
      node: %{node | attrs: attrs},
      setup: lines,
      imports: [~s(import { #{fun} } from "#{Solid.package()}";)]
    }
  end

  def lower(_d, node, _ctx), do: %{node: node}

  defp options(:comments, {:comments, info, typed}, ctx),
    do:
      {"createComments",
       [
         "resource: #{json(info.resource)}",
         "parent: #{json(info.parent)}",
         "rpc: #{json(info.rpc)}",
         "attachments: #{json(Map.get(info, :attachments))}",
         "channel: #{json(SolidLive.channel(ctx))}",
         "record: () => #{ctx.ts.({:field, :string, typed, :id})}"
       ]}

  defp options(:comment_events, {:comment_events, info, typed}, ctx),
    do:
      {"createCommentEvents",
       [
         "resource: #{json(info.resource)}",
         "parent: #{json(info.parent)}",
         "rpc: #{json(info.rpc)}",
         "channel: #{json(SolidLive.channel(ctx))}",
         "record: () => #{ctx.ts.({:field, :string, typed, :id})}"
       ]}

  defp options(:activity, {:activity, info, typed}, ctx),
    do:
      {"createActivity",
       [
         "resource: #{json(info.resource)}",
         "versions: #{json(info.versions)}",
         "files: #{json(info.files)}",
         "comments: #{json(info.comments)}",
         "channel: #{json(SolidLive.channel(ctx))}",
         "record: () => #{ctx.ts.({:field, :string, typed, :id})}"
       ]}

  defp options(:notifications, {:notifications, info}, ctx) do
    subjects =
      for {field, page} <- info.subjects,
          do: %{field: field, route: route(page)}

    {"createNotifications",
     [
       "resource: #{json(info.resource)}",
       "rpc: #{json(info.rpc)}",
       "subjects: #{json(subjects)}",
       "channel: #{json(SolidLive.channel(ctx))}"
     ]}
  end

  # The page of a subject is compiled by now (the lowering runs after every
  # module of the app compiled).
  defp route(page) do
    Code.ensure_compiled!(page)
    page.route()
  end

  # The events that the component declares (`Collab` keeps them).
  defp events(kind, typed) do
    declared =
      case typed do
        {_kind, %{events: events}} -> events
        {_kind, %{events: events}, _record} -> events
        _ -> []
      end

    for {event, method} <- @events[kind], event in declared, do: {event, method}
  end

  # A Comments with `typing`: the input in its composer (the DOM's `input`,
  # which bubbles to its root) tells the others that the user writes.
  defp typing(:comments, node) do
    ir = Pyro.Component.Info.ir(node.module)
    if Enum.any?(ir.props, &(&1.name == :typing)), do: [{"input", "onInput"}], else: []
  end

  defp typing(_kind, _node), do: []

  defp json(value), do: Jason.encode!(value)

  defp helper(name), do: {:helper, :any, String.to_atom(name), []}
end
