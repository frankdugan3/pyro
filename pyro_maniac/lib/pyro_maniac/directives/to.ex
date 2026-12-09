defmodule PyroManiac.Directives.To do
  @moduledoc """
  `:pm-to` links to an app component with a route, or to a route of the
  server.

      :pm-to="Page(param: {value}) with name.key == {value}"
      :pm-to="/sign-out"

  The value names a component with `route/0` (or a route module of the
  server, `PyroManiac.ServerRoute`, loaded in full), its route params, and after
  `with` the values of the target's `:pm-bind` names
  (`PyroManiac.Template.Ash.To`). A path (`/sign-out`) is a route of the
  server, loaded in full. It fills the prop of the component's
  `navigation` declaration (`navigation prop: :href`), or an `<a>`'s
  `href`; on a component with `navigation event: ...` (a Button) it
  navigates on the event. On a chart beside `:pm-read`, it links each
  point (`PyroManiac.Template.Ash.Grouped`).

  **Where:** an `<a>`, or a component with `navigation`.

  **Companions:** `:pm-open-in`.

  **Example** (Brewery, `pages/recipes_page.ex` and `shell.ex`):

      <Link :pm-to="RecipePage(id: {r.id})">{r.name}</Link>
      <LinkButton icon="log-out" variant={:ghost} size={:sm} :pm-to="/sign-out">Sign out</LinkButton>

  **Errors:** a target without `route/0`; a param that the route does not
  have, or of the wrong type; a `with` name that the target does not
  bind; a node that does not navigate; a `href` that the template also
  sets; `:pm-open-in` with a route of the server.

  **Runtime:** `routes.ts`, `action.tsx` (`pyroManiacGo`), `layers.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :to,
    syntax: PyroManiac.Template.Ash.ToSyntax,
    on: [:element, :component],
    group: :pages,
    companions: [:"open-in"],
    runtime: ["routes.ts", "action.tsx", "layers.tsx"],
    doc: "Links to an app component: `:pm-to=\"BatchPage(id: {b.id})\"`."

  alias PyroManiac.Template.Ash.{Check, Commands, Grouped, Solid}
  alias PyroManiac.Template.Ash.To, as: Target

  import PyroManiac.Directive, only: [error: 2]

  # A chart's `:pm-to` (beside its `:pm-read`): its aggregate checks it and
  # links each point.
  @impl true
  def check(d, %Component{ext: ext} = node, env) do
    if Grouped.measure?(node, env) and Enum.any?(ext, &(&1.name in [:read, :grouped])),
      do: {:ok, node},
      else: check_to(d, node, env)
  end

  def check(d, node, env), do: check_to(d, node, env)

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)

  # A route of the server (`:pm-to="/sign-out"`): a full load of the path.
  defp check_to(%Directive{value: %Target{server: path}} = d, node, env) when is_binary(path) do
    if Enum.any?(node.ext, &(&1.name == :"open-in")) do
      {:error,
       [error(d, "`:pm-open-in` opens a page of the app; `#{path}` is a route of the server.")]}
    else
      with {:ok, node} <- fill_href(d, node, env), do: {:ok, Extension.put(node, d)}
    end
  end

  defp check_to(%Directive{value: %Target{} = to} = d, node, env) do
    with {:ok, to} <- Check.to(to, env),
         :ok <- server_open_in(d, to, node),
         {:ok, node} <- fill_href(d, node, env) do
      Commands.check({:ok, Extension.put(node, %{d | value: to})}, d, env)
    end
  end

  # A route module of the server (`use PyroManiac.ServerRoute`) loads in
  # full, so it opens in no layer.
  defp server_open_in(d, %Target{module: module, target: target}, node) do
    if Enum.any?(node.ext, &(&1.name == :"open-in")) and
         PyroManiac.ServerRoute.server_route?(module) do
      {:error,
       [
         error(
           d,
           "`:pm-open-in` opens a page of the app; `#{Enum.join(target, ".")}` is a route of the server."
         )
       ]}
    else
      :ok
    end
  end

  # `:pm-to` fills what the node declares for navigation: an `<a>`'s
  # `href`, or a component's `navigation prop: ...` (Link, LinkButton,
  # NavItem, MenuItem: `href`). A component's `navigation event: ...`
  # (Button's `click`): the lowering adds the event's handler.
  defp fill_href(d, node, env) do
    case navigation_prop(node, env) do
      {:event, _event} ->
        {:ok, node}

      {:ok, prop} ->
        if Enum.any?(node.attrs, &(&1.name == prop)) do
          {:error, [error(d, "`:pm-to` fills `#{prop}`; remove `#{prop}=...`.")]}
        else
          # A string types the attribute; Solid lowers it to the link's URL
          # with its values.
          attr = %Attr{
            name: prop,
            value: %Expr{quoted: "", source: ~s(""), line: d.line, column: d.column},
            line: d.line,
            column: d.column
          }

          {:ok, %{node | attrs: node.attrs ++ [attr]}}
        end

      {:error, message} ->
        {:error, [error(d, message)]}
    end
  end

  defp navigation_prop(%Element{tag: "a"}, _env), do: {:ok, "href"}

  defp navigation_prop(%Element{tag: tag}, _env),
    do:
      {:error,
       "`<#{tag}>` does not navigate, so `:pm-to` has nothing to fill. Put `:pm-to` on an `<a>`, or on a component that declares `navigation` (a Link)."}

  defp navigation_prop(%Component{module: module}, env) do
    name = inspect(module) |> String.split(".") |> List.last()

    case env[:component] && env.component.(module) do
      %{navigation: %{prop: prop}} when not is_nil(prop) ->
        {:ok, Atom.to_string(prop)}

      %{navigation: %{event: event}} when not is_nil(event) ->
        {:event, event}

      _ ->
        {:error,
         "#{name} declares no `navigation`, which `:pm-to` fills. Use a component that declares it (a Link, a LinkButton), or an `<a>`."}
    end
  end
end
