defmodule PyroManiac.Solid.Channel do
  @moduledoc """
  The channel of a page: the realtime notifications of its resources and
  its presence.

  Add it to a socket of the application whose `connect/3` assigns the actor
  (`:actor`, and `:tenant` when there is one):

      defmodule MyAppWeb.PyroManiacSocket do
        use Phoenix.Socket

        channel "pyro_maniac:page:*", PyroManiac.Solid.Channel

        @impl true
        def connect(_params, socket, connect_info) do
          {:ok, assign(socket, :actor, MyAppWeb.Auth.actor(connect_info))}
        end

        @impl true
        def id(_socket), do: nil
      end

  The topic is `"pyro_maniac:page:<key>"`; the key names the page (its
  presence). The join payload is `%{"resources" => [name], "presence" =>
  boolean}`: the module names of the resources whose changes the page gets.
  Each is a resource of the application (`config :pyro_maniac_solid,
  :otp_app`) with `PyroManiac.Resource` whose primary read the actor can run
  (`Ash.can?/3` with `maybe_is: true, run_queries?: false`); the others
  are left out. The reply of the join is `%{"resources" => [name]}`, the
  resources that the channel follows.

  ## Realtime

  The channel subscribes to the topics of the resources
  (`PyroManiac.SubscriptionManager.subscribe/1`). For each notification it
  pushes `"change"`: `%{"resource" => name, "type" => type, "id" => id}`.
  The change of a resource with a board (`PyroManiac.KanBan`) also has the
  position of the record (`kanban_fields/2`): `"actionName"`, `"lane"`,
  `"rank"`, and for an update `"previousLane"`; the board places the card
  without a read of its lanes. A bulk message (`PyroManiac.Realtime.Bulk`)
  is `"bulk"`: `%{"resource" => name, "event" => name, "type" => type}`.
  The channel never pushes a record: the client reads it again through RPC,
  so the policies of the read apply.

  ## Presence

  With `"presence" => true` and `config :pyro_maniac_solid, presence:
  MyAppWeb.Presence` (a `Phoenix.Presence`), the channel tracks the actor on
  the view topic of the page
  (`PyroManiac.SubscriptionManager.view_presence_topic/1` of the key), and on
  the edit topic of a resource and an action while the client edits
  (`"edit:start"` with `resource`, `action`, `ids`, for a Card's edit
  `"lock" => true` (the reply gives `"since"`, when the edit started in the
  server's time; the presence carries it), and for a move `drop`,
  its drop target: for a card of a board `%{"lane", "target", "position",
  "row"}` (`row` with swimlanes), for a lane `%{"target", "position"}`,
  for an item of a calendar or a Gantt chart `%{"start", "end"}`:
  the channel keeps only these keys, and `position` is `"before"`,
  `"after"`, or `"last"`; the client sends it again only when the target
  changes; `"edit:stop"` with `resource` and `action`, and the presence
  drops the entries of a closed socket). It pushes `"presence"`:
  `%{"topic" => topic, "users" => [%{"id", "name", "initials", "ids",
  "drop"}]}`, for the view topic and for the edit topics of the resources.
  The view topic holds the users on the page (`:pm-presence={:page}`): when
  the key names a page whose read the actor may not run
  (`PyroManiac.Navigation.Authorization.authorized?/2`), the channel
  neither tracks the actor there nor shows who is.

  The record topic of each resource
  (`PyroManiac.SubscriptionManager.record_presence_topic/1`) holds the
  users who are on records of it (a record view open, `:pm-presence` in a
  template): `"view:start"` with `resource` and `ids` (every record of the
  resource that the client is on now; each start replaces the last) and
  `"view:stop"` with `resource`. A list of the resource shows who is on
  each of its rows.

  The name and the initials of an actor come from `config
  :pyro_maniac_solid, identity: {Module, :function}` (a function of the
  actor that gives `%{name:, initials:}`), else from its `name` or `email`.
  """
  use Phoenix.Channel

  alias PyroManiac.Navigation.Authorization
  alias PyroManiac.Solid.Json
  alias PyroManiac.SubscriptionManager

  @impl true
  def join("pyro_maniac:page:" <> key, payload, socket) when key != "" do
    otp_app = PyroManiac.Solid.otp_app()

    resources =
      payload
      |> Map.get("resources", [])
      |> List.wrap()
      |> Enum.map(&PyroManiac.Solid.find_resource(otp_app, &1))
      |> Enum.filter(&(&1 && readable?(&1, socket)))
      |> Enum.uniq()

    Enum.each(resources, &SubscriptionManager.subscribe/1)

    if payload["presence"] == true and presence() do
      send(self(), :after_join)
    end

    {:ok, %{"resources" => Enum.map(resources, &Json.atom/1)},
     assign(socket, key: key, resources: resources, since: %{})}
  end

  def join(_topic, _payload, _socket), do: {:error, %{reason: "unknown topic"}}

  defp readable?(resource, socket) do
    read = Ash.Resource.Info.primary_action!(resource, :read)

    Ash.can?({resource, read.name}, socket.assigns[:actor],
      tenant: socket.assigns[:tenant],
      maybe_is: true,
      run_queries?: false
    )
  rescue
    _ -> false
  end

  @impl true
  def handle_info(:after_join, socket) do
    view_topics =
      if page_visible?(socket),
        do: [SubscriptionManager.view_presence_topic(socket.assigns.key)],
        else: []

    edit_topics =
      Enum.flat_map(socket.assigns.resources, fn resource ->
        [
          SubscriptionManager.record_presence_topic(resource)
          | SubscriptionManager.edit_presence_topics(resource)
        ]
      end)

    endpoint = socket.endpoint
    Enum.each(view_topics ++ edit_topics, &endpoint.subscribe/1)

    if key = actor_key(socket) do
      Enum.each(view_topics, &presence().track(self(), &1, key, identity(socket.assigns[:actor])))
    end

    Enum.each(view_topics ++ edit_topics, &push_presence(socket, &1))
    {:noreply, socket}
  end

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff", topic: topic}, socket) do
    push_presence(socket, topic)
    {:noreply, socket}
  end

  def handle_info(message, socket) do
    case SubscriptionManager.extract_bulk(message) do
      %PyroManiac.Realtime.Bulk{} = bulk ->
        if bulk.resource in socket.assigns.resources do
          push(socket, "bulk", %{
            "resource" => Json.encode(bulk.resource),
            "event" => Json.encode(bulk.event),
            "type" => Json.encode(bulk.type)
          })
        end

      nil ->
        push_change(socket, SubscriptionManager.extract_notification(message))
    end

    {:noreply, socket}
  end

  defp push_change(socket, %Ash.Notifier.Notification{resource: resource} = notification) do
    if resource in socket.assigns.resources do
      push(socket, "change", change(notification))
    end
  end

  defp push_change(_socket, _other), do: :ok

  @doc """
  The `"change"` payload of a notification: the resource, the type of the
  action, the id of the record, who made the change (`"actor"`: its id,
  name and initials, as `identity/1` gives them, or nil), and the fields
  of a board (`kanban_fields/2`).
  """

  def change(
        %Ash.Notifier.Notification{resource: resource, data: data, action: action} = notification
      ) do
    Map.merge(
      %{
        "resource" => Json.atom(resource),
        "type" => action && Atom.to_string(action.type),
        "id" => if(is_struct(data), do: id(data)),
        "actor" => actor(notification.actor)
      },
      kanban_fields(resource, notification)
    )
  end

  # Who made a change, for the notice of a Card that edits the record.
  defp actor(%{id: id} = actor) when not is_nil(id) do
    %{name: name, initials: initials} = identity(actor)
    %{"id" => to_string(id), "name" => name, "initials" => initials}
  rescue
    _ -> nil
  end

  defp actor(_actor), do: nil

  @doc """
  The position of the record of a notification on the board of a resource
  (`PyroManiac.KanBan`): the name of the action, the lane and the rank
  after the change, and for an update the lane before it. A client places
  the card without a read of its lanes, and knows its own move (the same
  lane and rank as its result). A resource without a board: `%{}`.
  """

  def kanban_fields(resource, %Ash.Notifier.Notification{
        data: data,
        action: action,
        changeset: changeset
      })
      when is_struct(data) do
    if PyroManiac.KanBan.Info.has_kanban?(resource) do
      lane = PyroManiac.KanBan.Info.lane_attribute!(resource)
      priority = PyroManiac.KanBan.Info.priority!(resource)

      previous =
        case {action, changeset} do
          {%{type: :update}, %{data: %{} = old}} ->
            %{"previousLane" => Json.encode(Map.get(old, lane))}

          _ ->
            %{}
        end

      Map.merge(previous, %{
        "actionName" => action && Atom.to_string(action.name),
        "lane" => Json.encode(Map.get(data, lane)),
        "rank" => Map.get(data, priority)
      })
    else
      %{}
    end
  end

  def kanban_fields(_resource, _notification), do: %{}

  defp id(%resource{} = record) do
    resource
    |> Ash.Resource.Info.primary_key()
    |> Enum.map_join(",", &to_string(Map.get(record, &1)))
  end

  @impl true
  def handle_in("edit:start", %{"resource" => resource, "action" => action} = payload, socket) do
    with {:ok, topic} <- edit_topic(socket, resource, action),
         key when not is_nil(key) <- actor_key(socket),
         true <- presence() != nil do
      ids = payload |> Map.get("ids", []) |> List.wrap() |> Enum.map(&to_string/1)

      since = since(socket, topic, payload["lock"])

      meta =
        socket.assigns[:actor]
        |> identity()
        |> Map.put(:ids, ids)
        |> Map.put(:drop, drop(payload["drop"]))
        |> Map.put(:since, since)

      case presence().update(self(), topic, key, meta) do
        {:ok, _} -> :ok
        {:error, _} -> presence().track(self(), topic, key, meta)
      end

      socket = if since, do: assign(socket, :since, Map.put(socket.assigns.since, topic, since)), else: socket
      {:reply, {:ok, %{"since" => since}}, socket}
    else
      _ -> {:reply, {:error, %{reason: "unknown resource or action"}}, socket}
    end
  end

  def handle_in("view:start", %{"resource" => resource} = payload, socket) do
    with {:ok, topic} <- record_topic(socket, resource),
         key when not is_nil(key) <- actor_key(socket),
         true <- presence() != nil do
      ids = payload |> Map.get("ids", []) |> List.wrap() |> Enum.map(&to_string/1)
      meta = socket.assigns[:actor] |> identity() |> Map.put(:ids, ids)

      case presence().update(self(), topic, key, meta) do
        {:ok, _} -> :ok
        {:error, _} -> presence().track(self(), topic, key, meta)
      end

      {:reply, :ok, socket}
    else
      _ -> {:reply, {:error, %{reason: "unknown resource"}}, socket}
    end
  end

  def handle_in("view:stop", %{"resource" => resource}, socket) do
    with {:ok, topic} <- record_topic(socket, resource),
         key when not is_nil(key) <- actor_key(socket),
         true <- presence() != nil do
      presence().untrack(self(), topic, key)
    end

    {:reply, :ok, socket}
  end

  def handle_in("edit:stop", %{"resource" => resource, "action" => action}, socket) do
    with {:ok, topic} <- edit_topic(socket, resource, action),
         key when not is_nil(key) <- actor_key(socket),
         true <- presence() != nil do
      presence().untrack(self(), topic, key)
    end

    socket =
      case edit_topic(socket, resource, action) do
        {:ok, topic} -> assign(socket, :since, Map.delete(socket.assigns.since, topic))
        :error -> socket
      end

    {:reply, :ok, socket}
  end

  def handle_in(_event, _payload, socket),
    do: {:reply, {:error, %{reason: "unknown event"}}, socket}

  # The edit topic of a resource of the page and one of its actions. The names
  # come from the client: they are found among the topics of the page.
  defp edit_topic(socket, resource_name, action) do
    socket.assigns.resources
    |> Enum.find(&(Json.atom(&1) == resource_name))
    |> case do
      nil ->
        :error

      resource ->
        topic = "pyro_maniac:presence:edit:#{resource_name}:#{action}"

        if topic in SubscriptionManager.edit_presence_topics(resource),
          do: {:ok, topic},
          else: :error
    end
  end

  defp record_topic(socket, resource_name) do
    case Enum.find(socket.assigns.resources, &(Json.atom(&1) == resource_name)) do
      nil -> :error
      resource -> {:ok, SubscriptionManager.record_presence_topic(resource)}
    end
  end

  defp push_presence(socket, topic) do
    users =
      topic
      |> presence().list()
      |> Enum.map(fn {key, %{metas: metas}} ->
        meta = List.first(metas) || %{}

        %{
          "id" => key,
          "name" => Map.get(meta, :name),
          "initials" => Map.get(meta, :initials),
          "ids" => metas |> Enum.flat_map(&Map.get(&1, :ids, [])) |> Enum.uniq(),
          "drop" => Enum.find_value(metas, &Map.get(&1, :drop)),
          "since" => Enum.find_value(metas, &Map.get(&1, :since))
        }
      end)

    push(socket, "presence", %{"topic" => topic, "users" => users})
  end

  defp presence, do: Application.get_env(:pyro_maniac_solid, :presence)

  # When a Card's edit started (`"lock" => true`), in the server's time
  # (milliseconds): of two who overlap, the first keeps editing, whatever the
  # clocks of their browsers say. A soft lock; another start of the same edit
  # keeps its time. nil for a board's moves.
  defp since(socket, topic, true) do
    Map.get(socket.assigns.since, topic) || System.system_time(:millisecond)
  end

  defp since(_socket, _topic, _lock), do: nil

  # The users on a page are shown to whoever may open it: a key that names a
  # page (a loaded module) asks its read; another key is not a page.
  defp page_visible?(socket) do
    case page_module(socket.assigns.key) do
      nil -> true
      page -> Authorization.authorized?(page, socket.assigns[:actor])
    end
  end

  defp page_module(key) do
    module = String.to_existing_atom("Elixir." <> key)
    if Code.ensure_loaded?(module), do: module
  rescue
    ArgumentError -> nil
  end

  # The drop target of what a user moves: a card of a board (its lane, the
  # target card, the position and the row), a lane (the target lane and the
  # position), or an item of a time axis (its new start and end). Only these
  # keys, as strings.
  defp drop(%{"position" => position} = drop) when position in ["before", "after", "last"] do
    %{
      "lane" => text(drop["lane"]),
      "target" => text(drop["target"]),
      "position" => position,
      "row" => text(drop["row"])
    }
  end

  defp drop(%{"start" => start, "end" => end_})
       when is_binary(start) and is_binary(end_) and byte_size(start) <= 40 and
              byte_size(end_) <= 40,
       do: %{"start" => start, "end" => end_}

  defp drop(_), do: nil

  defp text(nil), do: nil
  defp text(value) when is_binary(value) or is_number(value), do: to_string(value)
  defp text(_value), do: nil

  defp actor_key(socket) do
    case socket.assigns[:actor] do
      %{id: id} -> to_string(id)
      _ -> nil
    end
  end

  @doc "The name and the initials of an actor for the presence."

  def identity(actor) do
    case Application.get_env(:pyro_maniac_solid, :identity) do
      {module, function} -> apply(module, function, [actor])
      _ -> default_identity(actor)
    end
  end

  defp default_identity(actor) do
    name =
      actor
      |> Map.take([:name, :full_name, :email])
      |> Map.values()
      |> Enum.find(&(&1 not in [nil, ""]))
      |> to_string()

    initials =
      name
      |> String.split(~r/[\s@._-]+/, trim: true)
      |> Enum.take(2)
      |> Enum.map_join(&String.first/1)
      |> String.upcase()

    %{name: name, initials: initials}
  end
end
