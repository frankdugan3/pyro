if Code.ensure_loaded?(Igniter) do
  defmodule PyroManiac.Navigation.Editor do
    @moduledoc """
    Changes the source of the `nav` section of a `PyroManiac.Navigation`
    module with Igniter: moves an `item` or a `group`, or puts an item or a
    group into a new group. It is a tool for development (Igniter is an
    optional dependency): the navigation editor of a renderer calls it with
    the moves of the user, for example `PyroManiac.Solid.NavigationEditor`.

    A node is identified by its path: the names of its groups and then its
    own name, for example `[:vendors, :vendor_types]`. The names are unique
    only in one group. A node that a macro makes (for example a function call
    in a group that returns groups) is not in the source, and cannot move.
    The other code in a group, for example such a call, stays in its
    position. The comments before a node move with it.

    A group that has no `item` or `group` after the move, and only the
    options of a group, is removed.

    ## Examples

        Igniter.new()
        |> PyroManiac.Navigation.Editor.move(
          MyAppWeb.Navigation,
          [:vendors, :vendor_types],
          [:customers, :customer_types],
          :after
        )
        |> PyroManiac.Navigation.Editor.write()
    """

    @type path :: [atom()]
    @type position :: :before | :after | :into

    @entities [:item, :group]

    @doc """
    Moves the node at `from` to the `position` of the node at `to`:
    `:before` or `:after` it, or `:into` it (at the end of the group).

    An error is an issue of the igniter.
    """
    @spec move(Igniter.t(), module(), path(), path(), position()) :: Igniter.t()
    def move(igniter, nav_module, from, to, position)
        when position in [:before, :after, :into] do
      update_nav(igniter, nav_module, &move_in_children(&1, from, to, position))
    end

    @doc """
    Puts the node at `from` into a new group at the end of the group at
    `parent` (`[]` is the top level). The name of the group comes from
    `label`, for example `"Shop Floor"` gives `group :shop_floor`.

    An error is an issue of the igniter.
    """
    @spec new_group(Igniter.t(), module(), path(), path(), String.t()) :: Igniter.t()
    def new_group(igniter, nav_module, from, parent, label) when is_binary(label) do
      update_nav(
        igniter,
        nav_module,
        &new_group_in_children(&1, from, parent, String.trim(label))
      )
    end

    @doc """
    `move/5` on the sources of the project (the current directory), and
    `write/1`: the move of a navigation editor.
    """
    @spec rewrite(module(), path(), path(), position()) ::
            {:ok, [Path.t()]} | {:error, [String.t()]}
    def rewrite(nav_module, from, to, position) do
      Igniter.new()
      |> move(nav_module, from, to, position)
      |> write()
    end

    @doc """
    Writes the changed sources of the igniter to their files, without a
    prompt. Returns `{:ok, paths}`, or `{:error, issues}` (nothing is
    written) when the igniter has an issue.
    """
    @spec write(Igniter.t()) :: {:ok, [Path.t()]} | {:error, [String.t()]}
    def write(%Igniter{issues: [_ | _] = issues}), do: {:error, Enum.map(issues, &to_string/1)}

    def write(%Igniter{rewrite: rewrite}) do
      paths =
        for source <- Rewrite.sources(rewrite), Rewrite.Source.updated?(source) do
          path = Rewrite.Source.get(source, :path)
          File.write!(path, Rewrite.Source.get(source, :content))
          path
        end

      {:ok, paths}
    end

    @doc """
    The name of a new group from its label: the lowercase words, joined with
    `_`. Returns `nil` if the label has no letter or digit.

    ## Examples

        iex> PyroManiac.Navigation.Editor.group_name("Shop Floor")
        "shop_floor"

        iex> PyroManiac.Navigation.Editor.group_name("E2 (Legacy)")
        "e2_legacy"

        iex> PyroManiac.Navigation.Editor.group_name(" - ")
        nil
    """
    @spec group_name(String.t()) :: String.t() | nil
    def group_name(label) do
      name =
        label
        |> String.downcase()
        |> String.replace(~r/[^a-z0-9]+/, "_")
        |> String.trim("_")

      cond do
        name == "" -> nil
        name =~ ~r/^[0-9]/ -> "group_" <> name
        true -> name
      end
    end

    # The `nav` call of the module. `fun` gets the nodes of its `do` block and
    # returns `{:ok, nodes}` or `{:error, message}`.
    defp update_nav(igniter, nav_module, fun) do
      result =
        Igniter.Project.Module.find_and_update_module(igniter, nav_module, fn zipper ->
          with {:ok, zipper} <-
                 Igniter.Code.Function.move_to_function_call_in_current_scope(zipper, :nav, 1),
               {:ok, children} <- fun.(body_nodes(Sourceror.Zipper.node(zipper))) do
            {:ok,
             Sourceror.Zipper.replace(zipper, put_body(Sourceror.Zipper.node(zipper), children))}
          else
            :error -> {:error, "#{inspect(nav_module)} has no `nav` section"}
            {:error, message} -> {:error, message}
          end
        end)

      case result do
        {:ok, igniter} -> igniter
        {:error, igniter} -> ensure_issue(igniter, "#{inspect(nav_module)} was not found")
      end
    end

    defp ensure_issue(%{issues: []} = igniter, message), do: Igniter.add_issue(igniter, message)
    defp ensure_issue(igniter, _message), do: igniter

    defp move_in_children(children, from, to, position) do
      with :ok <- check_not_inside(from, to),
           {:ok, target} <- fetch(children, to),
           :ok <- check_into(target, to, position),
           {:ok, node, children} <- take(children, from),
           children = remove_old_group(children, from, to),
           :ok <- check_name_free(children, container(to, position), entity_name(node)) do
        insert(children, to, position, node)
      end
    end

    defp new_group_in_children(children, from, parent, label) do
      with name when is_binary(name) <- group_name(label),
           :ok <- check_not_inside(from, parent),
           {:ok, node, children} <- take(children, from),
           children = remove_old_group(children, from, parent),
           :ok <- check_name_free(children, parent, String.to_atom(name)) do
        append(children, parent, new_group_node(name, label, node))
      else
        nil -> {:error, "the label of the new group must have a letter or a digit"}
        {:error, message} -> {:error, message}
      end
    end

    # The group that had the node is removed if it is empty, before the name
    # check. Thus the item `:vendors`, the last of the group `:vendors`, can
    # go to the level of the group. The group stays if the target is in it.
    defp remove_old_group(children, from, to) do
      old_group = Enum.drop(from, -1)

      if old_group != [] and List.starts_with?(to, old_group) do
        children
      else
        remove_if_empty(children, old_group)
      end
    end

    defp new_group_node(name, label, node) do
      group =
        Sourceror.parse_string!("""
        group :#{name} do
          label #{inspect(label)}
        end
        """)

      put_body(group, body_nodes(group) ++ [node])
    end

    defp check_not_inside(from, to) do
      if List.starts_with?(to, from) do
        {:error, "#{format(from)} cannot move into itself"}
      else
        :ok
      end
    end

    defp check_into({:group, _, _}, _to, :into), do: :ok
    defp check_into(_node, to, :into), do: {:error, "#{format(to)} is not a group"}
    defp check_into(_node, _to, _position), do: :ok

    # The path of the group that gets the node.
    defp container(to, :into), do: to
    defp container(to, _position), do: Enum.drop(to, -1)

    defp check_name_free(children, parent, name) do
      siblings = if parent == [], do: {:ok, children}, else: fetch_children(children, parent)

      case siblings do
        {:ok, siblings} ->
          if Enum.any?(siblings, &(entity_name(&1) == name)) do
            {:error, "#{format(parent)} already has a node named #{inspect(name)}"}
          else
            :ok
          end

        error ->
          error
      end
    end

    defp fetch(children, [name]) do
      case Enum.find(children, &(entity_name(&1) == name)) do
        nil -> {:error, "#{inspect(name)} is not in the source of the navigation"}
        node -> {:ok, node}
      end
    end

    defp fetch(children, [name | rest]) do
      with {:ok, {:group, _, _} = group} <- fetch_group(children, name) do
        fetch(body_nodes(group), rest)
      end
    end

    defp fetch(_children, []), do: {:error, "the path is empty"}

    defp fetch_group(children, name) do
      case fetch(children, [name]) do
        {:ok, {:group, _, _} = group} -> {:ok, group}
        {:ok, _item} -> {:error, "#{inspect(name)} is not a group"}
        error -> error
      end
    end

    defp fetch_children(children, path) do
      case fetch(children, path) do
        {:ok, {:group, _, _} = group} -> {:ok, body_nodes(group)}
        {:ok, _item} -> {:error, "#{format(path)} is not a group"}
        error -> error
      end
    end

    # Removes the node at the path. Returns `{:ok, node, children}`.
    defp take(children, [name]) do
      case Enum.find_index(children, &(entity_name(&1) == name)) do
        nil ->
          {:error, "#{inspect(name)} is not in the source of the navigation"}

        index ->
          {node, children} = List.pop_at(children, index)
          {:ok, node, children}
      end
    end

    defp take(children, [name | rest]) do
      update_group(children, name, fn group_children ->
        with {:ok, node, group_children} <- take(group_children, rest) do
          {:ok, group_children, node}
        end
      end)
      |> case do
        {:ok, children, node} -> {:ok, node, children}
        error -> error
      end
    end

    defp insert(children, [name], :into, node) do
      update_group(children, name, &{:ok, &1 ++ [node], nil}) |> drop_extra()
    end

    defp insert(children, [name], position, node) do
      index = Enum.find_index(children, &(entity_name(&1) == name))
      {:ok, List.insert_at(children, if(position == :before, do: index, else: index + 1), node)}
    end

    defp insert(children, [name | rest], position, node) do
      update_group(children, name, fn group_children ->
        with {:ok, group_children} <- insert(group_children, rest, position, node) do
          {:ok, group_children, nil}
        end
      end)
      |> drop_extra()
    end

    defp append(children, [], node), do: {:ok, children ++ [node]}
    defp append(children, parent, node), do: insert(children, parent, :into, node)

    # Calls `fun` with the nodes of the group `name`. `fun` returns
    # `{:ok, nodes, extra}`.
    defp update_group(children, name, fun) do
      index = Enum.find_index(children, &(entity_name(&1) == name))

      case index && Enum.at(children, index) do
        {:group, _, _} = group ->
          with {:ok, group_children, extra} <- fun.(body_nodes(group)) do
            {:ok, List.replace_at(children, index, put_body(group, group_children)), extra}
          end

        nil ->
          {:error, "#{inspect(name)} is not in the source of the navigation"}

        _item ->
          {:error, "#{inspect(name)} is not a group"}
      end
    end

    defp drop_extra({:ok, children, _extra}), do: {:ok, children}
    defp drop_extra(error), do: error

    defp remove_if_empty(children, []), do: children

    defp remove_if_empty(children, [name]) do
      case Enum.find_index(children, &(entity_name(&1) == name)) do
        nil ->
          children

        index ->
          if empty_group?(Enum.at(children, index)),
            do: List.delete_at(children, index),
            else: children
      end
    end

    defp remove_if_empty(children, [name | rest]) do
      case update_group(children, name, &{:ok, remove_if_empty(&1, rest), nil}) do
        {:ok, children, _} -> children
        _error -> children
      end
    end

    # A group with only its options: no node, and no other code.
    defp empty_group?({:group, _, _} = group) do
      options = Keyword.keys(PyroManiac.Navigation.Group.__entity__().schema)

      Enum.all?(body_nodes(group), fn
        {option, _, args} when is_atom(option) and is_list(args) -> option in options
        _other -> false
      end)
    end

    defp empty_group?(_item), do: false

    defp entity_name({kind, _, [name | _]}) when kind in @entities, do: literal(name)
    defp entity_name(_node), do: nil

    defp literal({:__block__, _, [value]}), do: value
    defp literal(value), do: value

    # The nodes of the `do` block of a call.
    defp body_nodes({_name, _meta, args}) when is_list(args) do
      case List.last(args) do
        [{{:__block__, _, [:do]}, body} | _] -> block_nodes(body)
        _ -> []
      end
    end

    defp block_nodes({:__block__, _, nodes}) when is_list(nodes) and length(nodes) != 1,
      do: nodes

    defp block_nodes({:__block__, _, [{_, _, _} = node]}), do: [node]
    defp block_nodes(node), do: [node]

    defp put_body({name, meta, args}, nodes) do
      [[{do_key, body} | rest] | reversed] = Enum.reverse(args)

      body =
        case {nodes, body} do
          {[node], _} -> node
          {nodes, {:__block__, block_meta, _}} -> {:__block__, block_meta, nodes}
          {nodes, _} -> {:__block__, [], nodes}
        end

      {name, meta, Enum.reverse([[{do_key, body} | rest] | reversed])}
    end

    defp format([]), do: "the top level"
    defp format(path), do: Enum.map_join(path, " › ", &inspect/1)
  end
end
