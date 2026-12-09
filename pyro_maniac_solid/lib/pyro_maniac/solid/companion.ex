defmodule PyroManiac.Solid.Companion do
  require Ash.Expr
  require Logger

  @moduledoc """
  What only the server knows, for the Solid client: the functions behind the
  endpoints of `PyroManiac.Solid.Plug`.

  Each function takes the params of the request (string keys) and the scope
  of the request (`%{actor:, tenant:, context:}`), and gives JSON data or
  `{:error, status, message}`. Every read runs with the actor, never with
  `authorize?: false`; every check of what the client shows is
  `Ash.can?/3` with `maybe_is: true, run_queries?: false`.

  A resource is found by its module name among the resources of the
  application with `PyroManiac.Resource` (`PyroManiac.Solid.find_resource/2`),
  an action by its name among the exposed actions of the resource
  (`PyroManiac.Resource.Info.exposed/1`): the input of a client never makes
  an atom.
  """

  alias PyroManiac.{FilterChips, Surface}
  alias PyroManiac.Inputs.Markdown
  alias PyroManiac.Navigation.{Authorization, Page}
  alias PyroManiac.Solid.{Client, Json}

  @can_opts [maybe_is: true, run_queries?: false]

  # Lookup ---------------------------------------------------------------------

  @doc "The resource of the param `resource` (`PyroManiac.Solid.find_resource/2`)."

  def resource(otp_app, %{"resource" => name}) when is_binary(name) do
    case PyroManiac.Solid.find_resource(otp_app, name) do
      nil -> {:error, 404, "no resource #{inspect(name)}"}
      resource -> {:ok, resource}
    end
  end

  def resource(_otp_app, _params), do: {:error, 400, "resource is required"}

  @doc "The exposed action of `resource` with the name `name`."

  def exposed_action(resource, name) when is_binary(name) do
    case Enum.find(
           PyroManiac.Resource.Info.exposed(resource),
           &(Atom.to_string(&1.name) == name)
         ) do
      nil -> {:error, 404, "no exposed action #{inspect(name)}"}
      expose -> {:ok, Ash.Resource.Info.action(resource, expose.name)}
    end
  end

  def exposed_action(_resource, _name), do: {:error, 400, "action is required"}

  defp can_opts(scope), do: Keyword.merge(@can_opts, tenant: scope.tenant)

  defp read_opts(scope) do
    [actor: scope.actor, tenant: scope.tenant, context: scope.context || %{}]
  end

  defp can?(subject, scope) do
    Ash.can?(subject, scope.actor, can_opts(scope))
  rescue
    _ -> false
  end

  # Can -------------------------------------------------------------------------

  @doc """
  Whether the actor can run actions of a resource, on a record or not.

  Params: `resource`, `checks` (a list of `%{"action" => name, "id" => id |
  nil}`; the action is an exposed action of the resource). Gives
  `%{key => boolean}`, the key `"<action>"` without an id, else
  `"<action>:<id>"`. A check with an id reads the record with the actor
  (an update or a destroy is checked on it; a transition of a state
  machine is possible only from its `from` states); a record that the actor
  cannot read is `false`. An action that is not exposed is `false`.
  """

  def can(otp_app, params, scope) do
    with {:ok, resource} <- resource(otp_app, params),
         checks when is_list(checks) <- params["checks"] || [] do
      checks = Enum.flat_map(checks, &check/1)

      records =
        checks |> Enum.map(&elem(&1, 1)) |> Enum.reject(&is_nil/1) |> read(resource, scope)

      {:ok,
       Map.new(checks, fn {name, id} ->
         key = if is_nil(id), do: name, else: "#{name}:#{id}"
         {key, check_can(resource, name, id, records, scope)}
       end)}
    else
      {:error, _, _} = error -> error
      _ -> {:error, 400, "checks must be a list"}
    end
  end

  defp check(%{"action" => action} = check) when is_binary(action) do
    case Map.get(check, "id") do
      nil -> [{action, nil}]
      id -> [{action, to_string(id)}]
    end
  end

  defp check(_check), do: []

  defp check_can(resource, name, id, records, scope) do
    case exposed_action(resource, name) do
      {:ok, action} when is_nil(id) ->
        can?({resource, action.name}, scope)

      {:ok, %{type: type} = action} when type in [:update, :destroy] ->
        case Map.fetch(records, id) do
          {:ok, record} ->
            possible?(resource, record, action.name) and can?({record, action.name}, scope)

          :error ->
            false
        end

      {:ok, action} ->
        Map.has_key?(records, id) and can?({resource, action.name}, scope)

      _ ->
        false
    end
  end

  # The records of the ids, read with the actor by the primary read, by their
  # primary key (as a string).
  defp read([], _resource, _scope), do: %{}

  defp read(ids, resource, scope) do
    [pk] = Ash.Resource.Info.primary_key(resource)

    resource
    |> Ash.Query.for_read(
      Ash.Resource.Info.primary_action!(resource, :read).name,
      %{},
      read_opts(scope)
    )
    |> Ash.Query.filter_input(%{Atom.to_string(pk) => %{"in" => Enum.uniq(ids)}})
    |> Ash.read!(Keyword.put(read_opts(scope), :page, false))
    |> Map.new(&{to_string(Map.get(&1, pk)), &1})
  rescue
    error ->
      Logger.warning("PyroManiac.Solid: the read of `can` failed: " <> Exception.message(error))
      %{}
  end

  # A transition of a state machine (AshStateMachine, or AshWorkflow, which
  # builds on it) is possible only from its `from` states. Any other action is.
  defp possible?(resource, record, name) do
    with state when not is_nil(state) <- PyroManiac.Workflow.state_attribute(resource),
         [_ | _] = transitions <- state_transitions(resource, name) do
      current = Map.get(record, state)
      Enum.any?(transitions, &(:* in List.wrap(&1.from) or current in List.wrap(&1.from)))
    else
      _ -> true
    end
  end

  defp state_transitions(resource, name) do
    # AshStateMachine is optional: not a compile-time reference.
    info = Module.concat([AshStateMachine, "Info"])

    resource
    |> info.state_machine_transitions()
    |> Enum.filter(&(&1.action == name))
  rescue
    _ -> []
  end

  # Chips -----------------------------------------------------------------------

  @doc """
  The chips of a filter of a read action (`PyroManiac.FilterChips`), with
  the labels of the records of a relationship filter, read with the actor:
  `%{"chips" => [chip]}`. The predicates that the exposed `filter` of the
  action does not cover are dropped (`PyroManiac.Surface.restrict_filter/3`).

  Params: `resource`, `action` (an exposed read), `filter` (an Ash filter
  input).
  """

  def chips(otp_app, params, scope) do
    with {:ok, resource} <- resource(otp_app, params),
         {:ok, %{type: :read} = action} <- exposed_action(resource, params["action"]) do
      filter =
        case params["filter"] do
          %{} = filter -> Surface.restrict_filter(resource, action.name, filter)
          _ -> nil
        end

      chips =
        nil
        |> FilterChips.chips(resource, filter)
        |> FilterChips.load_labels(read_opts(scope))
        |> Enum.map(&chip/1)

      {:ok, %{"chips" => chips}}
    else
      {:ok, _action} -> {:error, 400, "not a read action"}
      error -> error
    end
  end

  defp chip(chip) do
    %{
      "id" => chip.id,
      "label" => chip.label,
      "kind" => Json.atom(chip.kind),
      "path" => Json.encode(chip.path),
      "operator" => Json.encode(chip.operator),
      "value" => Json.encode(chip.value),
      "valueLabel" => chip.value_label,
      "filter" => Json.encode(chip.filter)
    }
  end

  # Presets ---------------------------------------------------------------------

  @doc """
  What the actor can do on each filter preset: `%{id => %{"update" =>
  boolean, "destroy" => boolean}}`. Update covers Rename, Update, and Share.

  Params: `resource` (the storage of the presets: a resource with
  `PyroManiac.FilterPresets`), `ids`.
  """

  def presets(otp_app, params, scope) do
    with {:ok, storage} <- resource(otp_app, params),
         true <- PyroManiac.FilterPresets in Spark.extensions(storage) || :not_presets,
         ids when is_list(ids) <- params["ids"] || [] do
      {:ok,
       ids
       |> Enum.map(&to_string/1)
       |> read(storage, scope)
       |> Map.new(fn {id, record} ->
         {id,
          %{
            "update" => can?({record, :update}, scope),
            "destroy" => can?({record, :destroy}, scope)
          }}
       end)}
    else
      {:error, _, _} = error -> error
      :not_presets -> {:error, 400, "not a storage of filter presets"}
      _ -> {:error, 400, "ids must be a list"}
    end
  end

  @doc false
  # The message of an error for the client: the messages of an invalid
  # input (without the bread crumbs of Ash), or of a forbidden action.
  # Any other error (a bug, the database) is logged here: the client gets
  # no detail of the server. The texts are messages, in the locale of the
  # request (`PyroManiac.Solid.Plug`).

  def error_message(error) do
    case Ash.Error.to_error_class(error) do
      %Ash.Error.Invalid{errors: errors} ->
        errors |> Enum.map(&clean_message/1) |> Enum.uniq() |> Enum.join(" ")

      %Ash.Error.Forbidden{} ->
        PyroManiac.Gettext.t("You cannot do this.")

      other ->
        Logger.error("PyroManiac.Solid.Companion: " <> Exception.format(:error, other))
        PyroManiac.Gettext.t("The action failed.")
    end
  end

  defp clean_message(error) do
    error
    |> Exception.message()
    |> String.replace(~r/\A\s*Bread Crumbs:\n(?:[ \t]+>.*\n)*\s*/, "")
    |> String.trim()
  end

  # Navigation ------------------------------------------------------------------

  @doc """
  The items and the commands of a navigation module that the actor can see:
  `%{"items" => [names], "commands" => [names], "tree" => [entry],
  "orientation" => "vertical" | "horizontal", "palette" => palette}`.

  An entry of `"tree"` is an item, `%{"kind" => "item", "name", "label",
  "href", "external", "server", "icon", "image", "imageAlt", "decoration",
  "count"}` (`href` is the route of a `page` item, the `path` of a `module`
  item, which is `server` (a route of the server, which opens with a full
  navigation), or the URL of an `href` item, which is `external`; `count` is nil, or the
  item's count badge when the actor may run its read, `%{"resource",
  "label", "decoration"}`, whose number `nav_counts/3` gives), or a group, `%{"kind" =>
  "group", "name", "label", "icon", "image", "imageAlt", "decoration",
  "open", "items" => [entry]}`. `"palette"` is `nil` when the navigation
  has no command palette, else `%{"hotkey", "placeholder", "navigation",
  "commands" => [%{"name", "label", "description", "group", "keywords",
  "icon", "href", "external", "server"}]}` (a `module` command is `server`).

  Params: `navigation`.
  """

  def nav(otp_app, params, scope) do
    case PyroManiac.Solid.find_navigation(otp_app, params["navigation"]) do
      nil ->
        {:error, 404, "no navigation #{inspect(params["navigation"])}"}

      navigation ->
        tree =
          navigation
          |> PyroManiac.Navigation.Info.nav_tree()
          |> Authorization.filter_authorized(scope.actor)

        palette = PyroManiac.Navigation.Info.command_palette(navigation)

        commands =
          Enum.filter(palette.commands || [], &command_allowed?(&1, scope.actor))

        {:ok,
         %{
           "items" => item_names(tree),
           "commands" => Enum.map(commands, &Json.atom(&1.name)),
           "tree" => Enum.map(tree, &nav_entry(&1, scope)),
           "orientation" => Atom.to_string(PyroManiac.Navigation.Info.orientation(navigation)),
           "palette" => if(palette.enabled?, do: nav_palette(palette, commands))
         }}
    end
  end

  defp nav_entry(%PyroManiac.Navigation.Group{} = group, scope) do
    %{
      "kind" => "group",
      "name" => Json.atom(group.name),
      "label" => group.label,
      "icon" => Json.encode(group.icon),
      "image" => group.image,
      "imageAlt" => group.image_alt,
      "decoration" => Json.encode(group.decoration),
      "open" => group.default_open?,
      "items" => Enum.map(group.items || [], &nav_entry(&1, scope))
    }
  end

  defp nav_entry(%PyroManiac.Navigation.Item{} = item, scope) do
    %{
      "kind" => "item",
      "name" => Json.atom(item.name),
      "label" => item.label,
      "href" => item_href(item),
      "external" => item.href != nil,
      "server" => item.page == nil and item.href == nil,
      "icon" => Json.encode(item.icon),
      "image" => item.image,
      "imageAlt" => item.image_alt,
      "decoration" => Json.encode(item.decoration),
      "count" => nav_count(item, scope)
    }
  end

  # The count badge of an item, when the actor may run its read: the
  # resource (realtime reads the counts again), what it counts, its
  # decoration, and whether a zero shows. The number comes from
  # `nav_counts`.
  defp nav_count(%{count: %PyroManiac.Navigation.Count{} = count}, scope) do
    if can?({count.resource, count_action(count)}, scope) do
      %{
        "resource" => inspect(count.resource),
        "label" => count.label,
        "decoration" => Json.encode(count.decoration || :neutral),
        "showZero" => count.show_zero?
      }
    end
  end

  defp nav_count(_item, _scope), do: nil

  @doc """
  The numbers of the count badges of a navigation (an item's `count`, the
  records of a resource that match its filter,
  `PyroManiac.Navigation.Count`): `%{"counts" => %{item name => integer}}`,
  each counted with the actor (`Ash.count/2`, the policies apply). An item
  whose resource the actor may not read, or whose count fails, has no
  number.

  Params: `navigation`.
  """

  def nav_counts(otp_app, params, scope) do
    case PyroManiac.Solid.find_navigation(otp_app, params["navigation"]) do
      nil ->
        {:error, 404, "no navigation #{inspect(params["navigation"])}"}

      navigation ->
        counts =
          navigation
          |> PyroManiac.Navigation.Info.nav_tree()
          |> Authorization.filter_authorized(scope.actor)
          |> nav_items()
          |> Enum.flat_map(&item_count(&1, scope))
          |> Map.new()

        {:ok, %{"counts" => counts}}
    end
  end

  defp nav_items(entities) do
    Enum.flat_map(entities, fn
      %PyroManiac.Navigation.Group{items: items} -> nav_items(items || [])
      %PyroManiac.Navigation.Item{} = item -> [item]
    end)
  end

  defp item_count(%{count: %PyroManiac.Navigation.Count{} = count, name: name}, scope) do
    action = count_action(count)

    with true <- can?({count.resource, action}, scope),
         {:ok, n} <-
           count.resource
           |> Ash.Query.for_read(action, %{}, read_opts(scope))
           |> count_filter(count.filter)
           |> Ash.count(read_opts(scope)) do
      [{Json.atom(name), n}]
    else
      _ -> []
    end
  rescue
    _ -> []
  end

  defp item_count(_item, _scope), do: []

  defp count_action(count), do: PyroManiac.Navigation.Count.read_action(count)

  defp count_filter(query, nil), do: query
  defp count_filter(query, filter), do: Ash.Query.do_filter(query, filter)

  defp item_href(%{href: href}) when is_binary(href), do: href
  defp item_href(%{page: page}) when not is_nil(page), do: Page.route(page)
  defp item_href(%{path: path}), do: path

  defp nav_palette(palette, commands) do
    %{
      "hotkey" => palette.hotkey,
      "placeholder" => palette.placeholder,
      "navigation" => palette.navigation?,
      "commands" =>
        Enum.map(commands, fn command ->
          %{
            "name" => Json.atom(command.name),
            "label" => command.label,
            "description" => command.description,
            "group" => command.group,
            "keywords" => command.keywords || [],
            "icon" => Json.encode(command.icon),
            "href" => command.href || command.path,
            "external" => command.href != nil,
            "server" => command.module != nil
          }
        end)
    }
  end

  @doc """
  Whether the actor may open the page of a route (`"/batches/:id"`, the
  `path` of the app's page route): `%{"allowed" => boolean}`. The page's
  `authorize_with` (`PyroManiac.Navigation.Authorization.authorized?/2`)
  and the `authorizer` of each navigation item that opens it
  (`PyroManiac.Navigation.Authorization.page_allowed?/3`) decide, as they
  decide whether the navigation shows the item. A route of no page is
  allowed. The data stays protected by the policies in any case.

  Params: `route`.
  """

  def page(otp_app, %{"route" => route}, scope) when is_binary(route) do
    allowed =
      otp_app
      |> PyroManiac.Helpers.app_modules()
      |> Enum.filter(&(Page.page?(&1) and &1.route() == route))
      |> Enum.all?(fn page ->
        Authorization.authorized?(page, scope.actor) and
          Authorization.page_allowed?(otp_app, page, scope.actor)
      end)

    {:ok, %{"allowed" => allowed}}
  end

  def page(_otp_app, _params, _scope), do: {:error, 400, "route must be a string"}

  defp command_allowed?(command, actor) do
    cond do
      is_function(command.authorizer, 1) -> command.authorizer.(actor)
      command.page -> Authorization.authorized?(command.page, actor)
      true -> true
    end
  end

  defp item_names(entities) do
    Enum.flat_map(entities, fn
      %PyroManiac.Navigation.Group{items: items} -> item_names(items || [])
      %PyroManiac.Navigation.Item{name: name} -> [Json.atom(name)]
    end)
  end

  # Lanes -----------------------------------------------------------------------

  @doc """
  The lanes of the board of a resource with `PyroManiac.KanBan`
  (`PyroManiac.KanBan.Info.lanes/2`), with what the actor can do on each
  lane and its limit of cards (`limit`, nil for none), and the "No lane"
  lane: `%{"lanes" => [lane], "canCreate" => boolean}`.

  Params: `resource`, `scope` (optional: a filter input of the lane
  resource, the lanes of one scope).
  """

  def lanes(otp_app, params, scope) do
    with {:ok, resource} <- resource(otp_app, params),
         true <- PyroManiac.KanBan.Info.has_kanban?(resource) || {:error, 400, "not a board"} do
      lane_resource = PyroManiac.KanBan.Info.lane_resource(resource)
      opts = lane_opts(lane_resource, params["scope"], scope)

      case PyroManiac.KanBan.Info.lanes(resource, opts) do
        {:ok, lanes} ->
          {:ok,
           %{
             "lanes" => Enum.map(lanes, &lane(&1, resource, scope)),
             "canCreate" => lane_can(resource, :create, nil, scope)
           }}

        {:error, error} ->
          {:error, 422, error_message(error)}
      end
    end
  end

  defp lane_opts(lane_resource, %{} = filter, scope)
       when not is_nil(lane_resource) and map_size(filter) > 0,
       do: Keyword.put(read_opts(scope), :query, Ash.Query.filter_input(lane_resource, filter))

  defp lane_opts(_lane_resource, _filter, scope), do: read_opts(scope)

  defp lane(%{value: value, label: label, record: record} = lane, resource, scope) do
    %{
      "value" => Json.encode(value),
      "label" => label,
      "limit" => Map.get(lane, :limit),
      "decoration" => record && Json.encode(Map.get(record, :decoration)),
      "can" =>
        if record do
          %{
            "update" => lane_can(resource, :update, record, scope),
            "destroy" => lane_can(resource, :destroy, record, scope),
            "move" => lane_can(resource, :move, record, scope)
          }
        end
    }
  end

  defp lane_can(resource, kind, record, scope) do
    case {PyroManiac.KanBan.Info.lane_action(resource, kind),
          PyroManiac.KanBan.Info.lane_resource(resource)} do
      {nil, _} -> false
      {_, nil} -> false
      {action, lane_resource} -> can?({record || lane_resource, action}, scope)
    end
  end

  # Options ---------------------------------------------------------------------

  @doc """
  The options of a filter on a relationship to one record (a combobox of the
  destination): the records whose default label contains `text`, or with
  `values` the labels of these primary keys: `[%{"label", "value"}]`.

  Params: `resource`, `field` (the foreign key of a `belongs_to`, snake
  case), `text`, `values` (optional).
  """

  def options(otp_app, params, scope) do
    with {:ok, resource} <- resource(otp_app, params),
         {:ok, destination} <- filter_destination(resource, params["field"]) do
      label = Client.label_field(destination)
      [pk] = Ash.Resource.Info.primary_key(destination)

      query =
        destination
        |> Ash.Query.for_read(
          Ash.Resource.Info.primary_action!(destination, :read).name,
          %{},
          read_opts(scope)
        )
        |> Ash.Query.limit(20)

      query =
        case params["values"] do
          values when is_list(values) ->
            Ash.Query.filter_input(query, %{Atom.to_string(pk) => %{"in" => values}})

          _ ->
            search_options(query, destination, label, to_string(params["text"] || ""))
        end

      records = Ash.read!(query, read_opts(scope) |> Keyword.put(:page, false))

      {:ok,
       Enum.map(records, fn record ->
         %{
           "value" => Json.encode(Map.get(record, pk)),
           "label" => PyroManiac.Resource.Info.record_label(destination, record, scope.actor)
         }
       end)}
    end
  rescue
    error -> {:error, 422, error_message(error)}
  end

  # The records whose label contains the text, sorted by the label.
  defp search_options(query, destination, label, text) do
    query =
      if (text != "" and label) && string_field?(destination, label) do
        Ash.Query.do_filter(
          query,
          Ash.Expr.expr(contains(type(^Ash.Expr.ref(label), :ci_string), ^text))
        )
      else
        query
      end

    if label, do: Ash.Query.sort(query, [{label, :asc}]), else: query
  end

  defp filter_destination(resource, field) when is_binary(field) do
    Enum.find_value(
      Ash.Resource.Info.relationships(resource),
      {:error, 404, "no relationship of #{field}"},
      fn
        %Ash.Resource.Relationships.BelongsTo{
          source_attribute: attribute,
          destination: destination
        } ->
          if Atom.to_string(attribute) == field, do: {:ok, destination}

        _ ->
          nil
      end
    )
  end

  defp filter_destination(_resource, _field), do: {:error, 400, "field is required"}

  defp string_field?(resource, name) do
    case Ash.Resource.Info.field(resource, name) do
      %{type: type} -> Ash.Type.get_type(type) in [Ash.Type.String, Ash.Type.CiString]
      _ -> false
    end
  end

  # Preview -------------------------------------------------------------------

  @doc """
  The HTML of the preview of a Markdown input (`PyroManiac.Inputs.Markdown`):
  the function `preview` (`{Module, :function}`, the option
  `markdown_preview` of `PyroManiac.Solid.Plug`), called with the text and
  the scope: `%{"html" => html | nil}`. Without it, `nil`. The client
  sanitizes the HTML before it shows it.

  Params: `text`.
  """

  def preview(preview, params, scope) do
    case params["text"] do
      text when is_binary(text) ->
        {:ok, %{"html" => Markdown.preview([preview: preview], text, scope)}}

      _ ->
        {:error, 400, "text is required"}
    end
  rescue
    error ->
      Logger.error("PyroManiac.Solid: the preview failed: " <> Exception.message(error))
      {:error, 500, PyroManiac.Gettext.t("The preview failed.")}
  end
end
