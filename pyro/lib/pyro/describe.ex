defmodule Pyro.Describe do
  @moduledoc """
  A part described by another (`describe` in the DSL), such as a control
  and its error:

      describe :field_select, by: :condition_error, key: node.id, invalid: true
      describe :body, by: :error, base: base <> "-" <> value

  It is a template-level expansion, before the template is typed, as
  `Pyro.Field` is. The part `by` (one element) gets an id, and each element
  of the part `on` gets `aria-describedby` with it while `by` renders: its
  `:if` (or the negation of the `:if` before its `:else`), else the
  negation of its `hidden={...}`, else always. With `invalid: true`, `on`
  also gets `aria-invalid="true"` while `by` renders.

  The id is `id_of(by)`; with `key:`, for an element in a loop or in a
  fragment that renders once for each item, `id_of(by) <> "-" <> key`;
  with `base:`, for a component whose ids start with a value that it is
  given (a family member's), `base <> "-" <> "<by>"`.
  """

  alias Pyro.Template
  alias Pyro.Template.{Attr, Element, Expr, If}

  @doc """
  The template and the fragments' nodes (a map of name to nodes) with the
  describes expanded. Each describe is a map with `on`, `by`, `key` and
  `base` (sources or nil), `invalid`, `line` and `column`. Returns `{:ok,
  template, fragments}` or `{:error, describe, why}`.
  """
  def expand(%Template{} = t, fragments, describes) do
    Enum.reduce_while(describes, {:ok, t, fragments}, fn d, {:ok, t, fragments} ->
      case expand_one(t, fragments, d) do
        {:ok, t, fragments} -> {:cont, {:ok, t, fragments}}
        {:error, why} -> {:halt, {:error, d, why}}
      end
    end)
  end

  defp expand_one(t, fragments, d) do
    all = t.nodes ++ Enum.flat_map(Map.values(fragments), & &1)
    label = "`describe #{inspect(d.on)}, by: #{inspect(d.by)}`"

    with {:ok, by} <- one(all, d.by, label),
         :ok <- some(all, d.on, label),
         {:ok, condition} <- condition(all, by, label),
         :ok <- free(all, d.by, ["id"], label),
         :ok <-
           free(
             all,
             d.on,
             ["aria-describedby"] ++ if(d.invalid, do: ["aria-invalid"], else: []),
             label
           ) do
      id = id_source(d)

      described =
        if condition,
          do: "if(#{condition}, do: #{id}, else: nil)",
          else: id

      on_attrs =
        [{"aria-describedby", described}] ++
          if d.invalid,
            do: [
              {"aria-invalid", if(condition, do: ~s[(#{condition}) and "true"], else: ~s["true"])}
            ],
            else: []

      map = fn
        %Element{part: part} = el when part == d.by -> add(el, [{"id", id}], d)
        %Element{part: part} = el when part == d.on -> add(el, on_attrs, d)
        other -> other
      end

      {:ok, %{t | nodes: Template.map(t.nodes, map)},
       Map.new(fragments, fn {k, nodes} -> {k, Template.map(nodes, map)} end)}
    end
  end

  defp id_source(%{base: base, by: by}) when base != nil,
    do: "(#{base}) <> #{inspect("-" <> Pyro.IR.Names.kebab(by))}"

  defp id_source(%{key: key, by: by}) when key != nil,
    do: "id_of(#{inspect(by)}) <> \"-\" <> (#{key})"

  defp id_source(%{by: by}), do: "id_of(#{inspect(by)})"

  defp one(all, part, label) do
    case elements(all, part) do
      [el] -> {:ok, el}
      [] -> {:error, "#{label} names #{inspect(part)}, which is not an element of the template."}
      _ -> {:error, "#{label} is by #{inspect(part)}, which more than one element has."}
    end
  end

  defp some(all, part, label) do
    if elements(all, part) == [],
      do: {:error, "#{label} names #{inspect(part)}, which is not an element of the template."},
      else: :ok
  end

  defp elements(all, part) do
    Template.reduce(all, [], fn
      %Element{part: ^part} = el, acc -> acc ++ [el]
      _, acc -> acc
    end)
  end

  # When the `by` element renders: its `:if`, else its `hidden={...}`.
  defp condition(all, by, label) do
    found =
      Template.reduce(all, nil, fn
        %If{then: ^by, condition: %Expr{source: s}}, nil -> {:then, s}
        %If{else: ^by, condition: %Expr{source: s}}, nil -> {:else, s}
        _, acc -> acc
      end)

    hidden = Enum.find(by.attrs, &(&1.name == "hidden"))

    case {found, hidden} do
      {{:then, s}, _} ->
        {:ok, "(#{s})"}

      {{:else, s}, _} ->
        {:ok, "not (#{s})"}

      {nil, %Attr{value: %Expr{source: s}}} ->
        {:ok, "not (#{s})"}

      {nil, %Attr{}} ->
        {:error,
         "#{label}: the part #{inspect(by.part)} is always hidden; hide it with `hidden={...}`, or render it with `:if`."}

      {nil, nil} ->
        {:ok, nil}
    end
  end

  defp free(all, part, names, label) do
    taken =
      Enum.find_value(elements(all, part), fn el ->
        Enum.find_value(el.attrs, &(&1.name in names and &1.name))
      end)

    if taken,
      do:
        {:error,
         "#{label} sets `#{taken}` of the part #{inspect(part)}, which sets it itself; remove it from the template."},
      else: :ok
  end

  defp add(%Element{} = el, attrs, d) do
    %{el | attrs: el.attrs ++ Enum.map(attrs, fn {name, source} -> attr(name, source, d) end)}
  end

  defp attr(name, source, d) do
    {:ok, [%Element{attrs: [%Attr{} = attr]}]} =
      Template.Parser.parse("<i #{name}={#{source}} />", line: d.line, column: d.column)

    %Attr{attr | line: d.line, column: d.column}
  end
end
