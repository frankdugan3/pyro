defmodule Pyro.Studio.Edit do
  @moduledoc """
  Structured edits of a component's `component :name do ... end` block, using Sourceror.
  Each edit patches only the lines it changes, so formatting and comments survive.
  """

  @identifier ~r/^[a-z_][a-zA-Z0-9_]*[?!]?$/

  @doc """
  Adds `prop name, type, opts` after the last prop of the component block.
  `type` is an atom name such as `"string"` or Elixir code such as `"{:list, :string}"`.
  `opts` is a map or keyword list; string values that start with `:` become atoms.
  """
  def add_prop(source, name, type, opts \\ []) do
    with {:ok, name} <- identifier(name),
         {:ok, type} <- type_code(type),
         {:ok, opts} <- opts_code(opts),
         {:ok, exprs, block} <- component_block(source) do
      if Enum.any?(exprs, &match?({:prop, _, [{:__block__, _, [^name]} | _]}, &1)) do
        {:error, {:prop_exists, name}}
      else
        insert_prop(source, exprs, block, Enum.join(["prop :#{name}", type | opts], ", "))
      end
    end
  end

  defp insert_prop(source, exprs, block, line) do
    case prop_anchor(exprs) do
      nil -> insert_before(source, List.first(exprs), block, line)
      anchor -> insert_after(source, anchor, block, line)
    end
  end

  # After the last prop; else after the last of description and guide; else nil (first in the block).
  defp prop_anchor(exprs) do
    last = fn names ->
      exprs
      |> Enum.filter(fn expr -> match?({_, _, _}, expr) and elem(expr, 0) in names end)
      |> List.last()
    end

    last.([:prop]) || last.([:description, :guide])
  end

  @doc """
  Sets `key value` in the component block, replacing an existing call of that key.
  `value` is any JSON value; pass `code: "..."` for raw Elixir instead.
  """
  def set_component_option(source, key, value, opts \\ []) do
    with {:ok, key} <- identifier(key),
         {:ok, value} <- value_code(value, opts[:code]),
         {:ok, exprs, block} <- component_block(source) do
      line = "#{key} #{value}"

      case Enum.find(exprs, &match?({^key, _, [_]}, &1)) do
        nil ->
          insert_option(source, exprs, block, line)

        {^key, _, [[{{:__block__, _, [:do]}, _}]]} ->
          {:error, {:block_option, key}}

        node ->
          replace(source, node, line)
      end
    end
  end

  defp insert_option(source, exprs, block, line),
    do: insert_before(source, List.first(exprs), block, line)

  @doc "Finds the top-level expressions of the `component :name do ... end` block."
  def component_block(source) do
    with {:ok, ast} <- parse(source),
         {:ok, body} <- module_body(ast),
         %{} = block <- find_component(body) || {:error, :component_block_not_found} do
      {:ok, block.exprs, block.node}
    end
  end

  defp parse(source) do
    case Sourceror.parse_string(source) do
      {:ok, ast} -> {:ok, ast}
      {:error, error} -> {:error, {:parse_error, error}}
    end
  end

  defp module_body({:defmodule, _, [_name, [{{:__block__, _, [:do]}, body}]]}),
    do: {:ok, exprs(body)}

  defp module_body({:__block__, _, exprs}) do
    Enum.find_value(exprs, {:error, :module_not_found}, fn
      {:defmodule, _, _} = mod -> module_body(mod)
      _ -> nil
    end)
  end

  defp module_body(_), do: {:error, :module_not_found}

  defp find_component(exprs) do
    Enum.find_value(exprs, fn
      {:component, _, [[{{:__block__, _, [:do]}, body}]]} = node ->
        %{node: node, exprs: exprs(body)}

      {:component, _, [_name, [{{:__block__, _, [:do]}, body}]]} = node ->
        %{node: node, exprs: exprs(body)}

      _ ->
        nil
    end)
  end

  defp exprs({:__block__, _, exprs}) when is_list(exprs) and length(exprs) != 1, do: exprs
  defp exprs({:__block__, _, [single]} = node) when not is_tuple(single), do: [node]
  defp exprs({:__block__, _, [single]}), do: [single]
  defp exprs(nil), do: []
  defp exprs(expr), do: [expr]

  defp insert_after(source, node, _block, line) do
    range = Sourceror.get_range(node)
    indent = String.duplicate(" ", range.start[:column] - 1)

    patch = %Sourceror.Patch{range: range, change: fn text -> text <> "\n" <> indent <> line end}
    finish(source, [patch])
  end

  defp insert_before(source, nil, block, line), do: insert_into_empty(source, block, line)

  defp insert_before(source, node, _block, line) do
    range = Sourceror.get_range(node)
    indent = String.duplicate(" ", range.start[:column] - 1)

    patch = %Sourceror.Patch{range: range, change: fn text -> line <> "\n" <> indent <> text end}
    finish(source, [patch])
  end

  defp insert_into_empty(source, block, line) do
    range = Sourceror.get_range(block)
    indent = String.duplicate(" ", range.start[:column] - 1)
    change = "#{header(block)} do\n#{indent}  #{line}\n#{indent}end"
    finish(source, [%Sourceror.Patch{range: range, change: change, preserve_indentation: false}])
  end

  defp header({:component, _, [name, _]}), do: "component " <> Macro.to_string(name)
  defp header(_), do: "component"

  defp replace(source, node, line) do
    patch = %Sourceror.Patch{range: Sourceror.get_range(node), change: line}
    finish(source, [patch])
  end

  defp finish(source, patches) do
    result = Sourceror.patch_string(source, patches)

    case Code.string_to_quoted(result) do
      {:ok, _} -> {:ok, result}
      {:error, error} -> {:error, {:edit_produced_invalid_code, error}}
    end
  end

  defp identifier(name) when is_atom(name), do: identifier(Atom.to_string(name))

  defp identifier(name) when is_binary(name) do
    name = String.trim_leading(name, ":")

    if Regex.match?(@identifier, name),
      do: {:ok, String.to_atom(name)},
      else: {:error, {:invalid_name, name}}
  end

  defp identifier(other), do: {:error, {:invalid_name, other}}

  defp type_code(type) when is_atom(type), do: type_code(Atom.to_string(type))

  defp type_code(type) when is_binary(type) do
    bare = String.trim_leading(type, ":")

    if Regex.match?(@identifier, bare) do
      {:ok, ":" <> bare}
    else
      code(type)
    end
  end

  defp type_code(other), do: {:error, {:invalid_type, other}}

  defp opts_code(nil), do: {:ok, []}
  defp opts_code(opts) when is_map(opts), do: opts |> Enum.sort() |> opts_code()

  defp opts_code(opts) when is_list(opts) do
    Enum.reduce_while(opts, {:ok, []}, fn {key, value}, {:ok, acc} ->
      with {:ok, key} <- identifier(key),
           {:ok, value} <- value_code(value, nil) do
        {:cont, {:ok, acc ++ ["#{key}: #{value}"]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp opts_code(other), do: {:error, {:invalid_opts, other}}

  defp value_code(_value, code) when is_binary(code), do: code(code)

  defp value_code(":" <> atom = value, nil),
    do: if(Regex.match?(@identifier, atom), do: {:ok, value}, else: {:ok, inspect(value)})

  defp value_code(value, nil)
       when is_binary(value) or is_number(value) or is_boolean(value) or is_nil(value),
       do: {:ok, inspect(value)}

  defp value_code(value, nil) when is_atom(value), do: {:ok, inspect(value)}

  defp value_code(list, nil) when is_list(list) do
    Enum.reduce_while(list, {:ok, []}, fn item, {:ok, acc} ->
      case value_code(item, nil) do
        {:ok, code} -> {:cont, {:ok, acc ++ [code]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, items} -> {:ok, "[" <> Enum.join(items, ", ") <> "]"}
      error -> error
    end
  end

  defp value_code(other, nil), do: {:error, {:unsupported_value, other}}

  defp code(code) do
    case Code.string_to_quoted(code) do
      {:ok, _} -> {:ok, String.trim(code)}
      {:error, error} -> {:error, {:invalid_code, code, error}}
    end
  end
end
