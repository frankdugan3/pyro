defmodule Pyro.Field do
  @moduledoc """
  The field of an input (`field` in the DSL): its frame (label, `required`
  mark, `hide_label`, the `description` slot and the errors) and the
  attributes that tie the control to it.

      field :control, frame: Pyro.Components.Field
      field :control, frame: Pyro.Components.Field, inline: true
      field :options, frame: Pyro.Components.Field, group: true
      field :control, frame: Pyro.Components.Field, describe: :browse
      field :control, frame: Pyro.Components.Field, also: [:suffix]

  It is a template-level expansion, before the template is typed: the
  children of the root go into the `frame` component, with `for={id_of(on)}`,
  the component's `label`, `errors`, and its `required` and `hide_label`
  when it declares them, and the `description` slot when it has one. The
  part `on` gets `id={id_of(on)}` and, unless the frame is a group (whose
  `<fieldset>` the frame describes itself), `aria-invalid` while there are
  errors and `aria-describedby` from the frame's `described_by/4` (on the
  part `describe`, when given, instead). The parts `also` (a unit after the
  value) describe the control too: each gets `id={id_of(part)}`, and
  `aria-describedby` names it while it renders (the `:if`s around it). A
  component's string prop `describedby` (ids of the caller's elements, such
  as an error that the caller shows) is added to them; a group's frame gets
  it as its own `describedby`. A
  part that a `<label for>` cannot name (a `<ul>` listbox) gets
  `aria-labelledby` the frame's label.

  With `view` (`field :control, frame: Pyro.Components.Field, view:
  Pyro.Components.Value`), the input has a boolean prop `view`, and the
  frame renders only while it is false; while it is true, the `view`
  component renders instead, with the input's `label`, `hide_label` and
  `width`, `value` the text of `display` (an expression, `value` by
  default), and `masked` the expression of `masked`. Its label sits where
  the frame's does, so a form in view mode and in edit mode line up.
  `display` and `masked` are written as a helper's `body` is:

      field :control do
        frame Pyro.Components.Field
        view Pyro.Components.Value

        display do
          if value == nil, do: nil, else: format(value, :date, style: :medium)
        end
      end

  The frame is a component with the props `for`, `label`, `errors`,
  `required`, `hide_label`, `inline` and `group`, a `description` slot and
  a helper `described_by(id, described, errors, also)`, which gives the
  ids of the description, the errors and the parts `also` (the ids of
  those that render), as `Pyro.Components.Field` has.
  """

  alias Pyro.Template
  alias Pyro.Template.{Attr, Component, Element}

  @frame_props [:for, :label, :errors, :required, :hide_label, :inline, :group]

  # The ids that the caller gives (`describedby`, one or more, space
  # separated), such as an error of its own, which describe the control too.
  @describedby_ids "(if describedby == nil, do: [], else: [describedby])"
  @labelable ~w(input select textarea button meter output progress)

  @doc """
  The template with its field expanded, and the fragments' nodes (a map
  of name to nodes), in which the parts may be too. `field` is a map with
  `on`, `frame`, `describe`, `inline`, `group`, `also`, `line` and `column`;
  `component` says what the component declares: `props` (name to type)
  and `slots`. Returns `{:ok, template, fragments}` or `{:error, why, fix}`.
  """
  def expand(%Template{} = t, fragments, field, component) do
    with :ok <- check_props(field, component),
         {:ok, _} <- root(t),
         {:ok, t, fragments} <- wire(t, fragments, field, component),
         {:ok, root} <- root(t),
         {:ok, frame} <- frame(field, component),
         {:ok, children} <- modes(frame, root.children, field, component) do
      root = %{root | children: children}
      {:ok, %{t | nodes: replace_root(t.nodes, root)}, fragments}
    end
  end

  # Without `view`, the frame around the children. With it, the frame
  # while `view` is false, else the view component with the value's text.
  defp modes(frame, children, field, component) do
    framed = %{frame | children: frame.children ++ children}

    case Map.get(field, :view) do
      nil ->
        {:ok, [framed]}

      view ->
        with {:ok, shown} <- view_node(view, field, component) do
          {:ok,
           [
             %Pyro.Template.If{
               condition: expr("not view", field),
               then: framed,
               else: shown
             }
           ]}
        end
    end
  end

  defp view_node(view, field, %{props: props}) do
    attrs =
      [
        "label={label}",
        "value={#{Map.get(field, :display) || "value"}}",
        Map.has_key?(props, :hide_label) && "hide_label={hide_label}",
        Map.has_key?(props, :width) && "width={width}",
        Map.get(field, :masked) && "masked={#{field.masked}}"
      ]
      |> Enum.filter(& &1)
      |> Enum.join(" ")

    case Template.Parser.parse("<#{inspect(view)} #{attrs} />",
           line: field.line,
           column: field.column
         ) do
      {:ok, [%Component{} = node]} -> {:ok, node}
      {:error, [e | _]} -> {:error, "`field view:` cannot build its value: #{e.message}", nil}
    end
  end

  defp expr(source, field) do
    {:ok, [%Element{attrs: [%Attr{value: value}]}]} =
      Template.Parser.parse("<i x={#{source}} />", line: field.line, column: field.column)

    value
  end

  @doc """
  The checks of the view component's IR (`field view:`): `:ok` or
  `{:error, why, fix}`. It takes the props `label` and `value` (strings),
  and `hide_label`, `width` and `masked` when the input has them.
  """
  def check_view(nil, view),
    do: {:error, "`field` shows the value with #{inspect(view)}, which is not a component.", nil}

  def check_view(ir, view) do
    props = Map.new(ir.props, &{&1.name, &1.type})

    case Enum.reject([:label, :value], &(props[&1] in [:string, {:optional, :string}])) do
      [] ->
        :ok

      missing ->
        {:error,
         "`field` shows the value with #{inspect(view)}, which has no string #{Enum.map_join(missing, ", ", &"`#{&1}`")} prop.",
         "show it with a component like `Pyro.Components.Value`."}
    end
  end

  @doc "The checks of the frame component's IR: `:ok` or `{:error, why, fix}`."
  def check_frame(nil, frame),
    do:
      {:error, "`field` frames the input with #{inspect(frame)}, which is not a component.", nil}

  def check_frame(ir, frame) do
    props = Enum.map(ir.props, & &1.name)
    missing = @frame_props -- props

    cond do
      missing != [] ->
        {:error,
         "`field` frames the input with #{inspect(frame)}, which has no #{Enum.map_join(missing, ", ", &"`#{&1}`")} prop.",
         "frame it with a component like `Pyro.Components.Field`."}

      not Enum.any?(ir.slots, &(&1.name == :description)) ->
        {:error,
         "`field` frames the input with #{inspect(frame)}, which has no `description` slot.", nil}

      not Enum.any?(ir.helpers, &(&1.name == :described_by and length(&1.params) == 4)) ->
        {:error,
         "`field` frames the input with #{inspect(frame)}, which has no helper `described_by(id, described, errors, also)`.",
         "give the frame a helper that takes the ids of the parts that also describe the control."}

      true ->
        :ok
    end
  end

  defp check_props(field, component) do
    with :ok <- check_types(field, component),
         :ok <- check_also(field),
         do: check_view_props(field, component)
  end

  defp check_view_props(field, %{props: props}) do
    view = Map.get(field, :view)

    cond do
      view == nil and (Map.get(field, :display) || Map.get(field, :masked)) ->
        {:error, "`field` takes `display` and `masked` only with `view`.",
         "add `view Pyro.Components.Value`, or remove them."}

      view != nil and Map.get(field, :display) == nil and
          props[:value] not in [:string, {:optional, :string}] ->
        {:error,
         "`field` with `view` shows the prop `value` in view mode, but the input has no string `value`.",
         "say what it shows with `display do ... end`, an expression of the template."}

      true ->
        :ok
    end
  end

  defp check_types(field, %{props: props}) do
    cond do
      Map.get(props, :label) != :string ->
        {:error, "`field` labels the input with the prop `label`, which is not a string prop.",
         "declare `prop :label, :string, required?: true`."}

      Map.get(props, :errors) != {:list, :string} ->
        {:error,
         "`field` shows the prop `errors` under the input, which is not a `{:list, :string}` prop.",
         "declare `prop :errors, {:list, :string}, default: []`."}

      Enum.any?([:required, :hide_label], &(Map.has_key?(props, &1) and props[&1] != :boolean)) ->
        {:error, "`field` reads `required` and `hide_label` as boolean props.", nil}

      Map.has_key?(props, :describedby) and
          props[:describedby] not in [:string, {:optional, :string}] ->
        {:error,
         "`field` adds the prop `describedby` to the control's `aria-describedby`, but it is not a string prop.",
         "declare `prop :describedby, :string`."}

      field.group and field.describe != nil ->
        {:error,
         "`field` with `group: true` describes the group's `<fieldset>`, so it takes no `describe:`.",
         "remove `describe:`."}

      field.group and field.inline ->
        {:error, "`field` is a group or inline, not both.", nil}

      true ->
        :ok
    end
  end

  defp check_also(field) do
    cond do
      field.group and Map.get(field, :also, []) != [] ->
        {:error,
         "`field` with `group: true` describes the group's `<fieldset>`, so it takes no `also:`.",
         "remove `also:`."}

      Enum.any?(Map.get(field, :also, []), &(&1 in [field.on, field.describe])) ->
        {:error, "`field also:` names the control, which the field describes.",
         "name only the parts that describe the control, such as a unit after the value."}

      true ->
        :ok
    end
  end

  defp root(%Template{nodes: nodes}) do
    case significant(nodes) do
      [%Element{} = root] ->
        {:ok, root}

      _ ->
        {:error,
         "`field` puts the root's children into the frame, but the root is not one element.",
         "give the template one root element, such as `<div>`."}
    end
  end

  defp replace_root(nodes, root),
    do: Enum.map(nodes, &if(match?(%Element{}, &1), do: root, else: &1))

  defp significant(nodes),
    do:
      Enum.reject(nodes, fn
        %Pyro.Template.Text{text: text} -> String.trim(text) == ""
        %Pyro.Template.Comment{} -> true
        _ -> false
      end)

  # The attributes of the parts `on`, `describe` and `also`. `describes` is
  # the part that gets `aria-describedby`, or nil (a group).
  defp wire(t, fragments, field, component) do
    describes = if field.group, do: nil, else: field.describe || field.on

    with {:ok, on_tag} <- find_one(t, fragments, field.on, "`field #{inspect(field.on)}`"),
         {:ok, _} <- describe_one(t, fragments, describes, field),
         {:ok, also} <- also(t, fragments, field) do
      field = Map.merge(field, %{also_ids: also, describes: describes, on_tag: on_tag})
      also_parts = Enum.map(also, &elem(&1, 0))
      parts = Enum.uniq(Enum.reject([field.on, describes | also_parts], &is_nil/1))
      Enum.reduce_while(parts, {:ok, t, fragments}, &wire_part(&1, &2, field, component))
    end
  end

  defp wire_part(part, {:ok, t, fragments}, field, component) do
    add = part_attrs(part, field, component)

    case taken(t, fragments, part, add) do
      nil ->
        map = &add_attrs(&1, part, add, field)

        {:cont,
         {:ok, %{t | nodes: Template.map(t.nodes, map)},
          Map.new(fragments, fn {k, nodes} -> {k, Template.map(nodes, map)} end)}}

      name ->
        {:halt,
         {:error,
          "`field` sets the attribute `#{name}` of the part #{inspect(part)}, which sets it itself.",
          "remove `#{name}` from the part: the field sets it."}}
    end
  end

  defp part_attrs(part, field, component) do
    id =
      if part == field.on or List.keymember?(field.also_ids, part, 0),
        do: [{"id", "id_of(#{inspect(part)})"}],
        else: []

    labelled =
      if part == field.on and not field.group and field.on_tag not in @labelable,
        do: [{"aria-labelledby", "id_of(#{inspect(field.on)}) <> \"-label\""}],
        else: []

    id ++ labelled ++ described(part, field, component)
  end

  defp described(part, field, component) do
    invalid = {"aria-invalid", ~s[not Enum.empty?(errors) and "true"]}

    cond do
      part == field.describe and part != field.on ->
        [{"aria-describedby", described_by(field, component)}]

      part == field.on and field.describes == field.on ->
        [invalid, {"aria-describedby", described_by(field, component)}]

      part == field.on and field.describes != nil ->
        [invalid]

      true ->
        []
    end
  end

  # The parts `also`, each with the conditions under which it renders.
  defp also(t, fragments, field) do
    Enum.reduce_while(Map.get(field, :also, []), {:ok, []}, fn part, {:ok, acc} ->
      case also_part(t, fragments, part) do
        {:ok, conditions} -> {:cont, {:ok, acc ++ [{part, conditions}]}}
        error -> {:halt, error}
      end
    end)
  end

  defp also_part(t, fragments, part) do
    label = "`field also: #{inspect(part)}`"

    with {:ok, _} <- find_one(t, fragments, part, label),
         do: conditions(t.nodes, part, label)
  end

  defp conditions(nodes, part, label) do
    case path(nodes, part, []) do
      nil ->
        {:error,
         "#{label} names a part in a fragment; `aria-describedby` cannot tell when it renders.",
         "put the part in the template."}

      conditions ->
        {:ok, conditions}
    end
  end

  # The sources of the `:if` conditions around the part, or nil when the
  # nodes do not have it.
  defp path(nodes, part, conditions) when is_list(nodes),
    do: Enum.find_value(nodes, &path(&1, part, conditions))

  defp path(%Element{part: part}, part, conditions), do: Enum.reverse(conditions)

  defp path(%Pyro.Template.If{condition: c, then: then, else: other}, part, conditions) do
    path(then, part, ["(#{c.source})" | conditions]) ||
      (other && path(other, part, ["not (#{c.source})" | conditions]))
  end

  defp path(node, part, conditions), do: path(Template.children(node), part, conditions)

  defp describe_one(_t, _fragments, nil, _field), do: {:ok, nil}
  defp describe_one(_t, _fragments, on, %{on: on}), do: {:ok, nil}

  defp describe_one(t, fragments, part, _field),
    do: find_one(t, fragments, part, "`field describe: #{inspect(part)}`")

  defp find_one(t, fragments, part, label) do
    found =
      Template.reduce(t.nodes ++ Enum.flat_map(Map.values(fragments), & &1), [], fn
        %Element{part: ^part} = el, acc -> [el | acc]
        _, acc -> acc
      end)

    case found do
      [%Element{tag: tag}] ->
        if in_loop?(t.nodes ++ Enum.flat_map(Map.values(fragments), & &1), part),
          do: {:error, "#{label} names a part inside a `:for`; a field has one control.", nil},
          else: {:ok, tag}

      [] ->
        {:error, "#{label} names #{inspect(part)}, which is not an element of the template.",
         "give the control `:part=\"#{part}\"`."}

      _ ->
        {:error, "#{label} names #{inspect(part)}, which more than one element has.", nil}
    end
  end

  defp in_loop?(nodes, part) do
    Template.reduce(nodes, false, fn
      %Pyro.Template.For{body: body}, acc ->
        acc or Template.reduce([body], false, &(&2 or match?(%Element{part: ^part}, &1)))

      _, acc ->
        acc
    end)
  end

  defp taken(t, fragments, part, add) do
    names = Enum.map(add, &elem(&1, 0))

    Template.reduce(t.nodes ++ Enum.flat_map(Map.values(fragments), & &1), nil, fn
      %Element{part: ^part, attrs: attrs}, nil ->
        Enum.find_value(attrs, &(&1.name in names and &1.name))

      _, acc ->
        acc
    end)
  end

  defp add_attrs(%Element{part: part} = el, part, add, field) do
    %{el | attrs: el.attrs ++ Enum.map(add, &attr(&1, field))}
  end

  defp add_attrs(node, _part, _add, _field), do: node

  defp attr({name, source}, field) do
    {:ok, [%Element{attrs: [%Attr{} = attr]}]} =
      Template.Parser.parse("<i #{name}={#{source}} />", line: field.line, column: field.column)

    %Attr{attr | line: field.line, column: field.column}
  end

  defp described_by(field, %{slots: slots} = component) do
    described = if :description in slots, do: "slotted?(:description)", else: "false"
    also = also_ids(Map.get(field, :also_ids, []))

    also =
      cond do
        not describedby?(component) -> also
        also == "[]" -> @describedby_ids
        true -> "#{also} ++ #{@describedby_ids}"
      end

    "#{inspect(field.frame)}.described_by(id_of(#{inspect(field.on)}), #{described}, errors, #{also})"
  end

  defp describedby?(%{props: props}), do: Map.has_key?(props, :describedby)

  # The ids of the parts `also` that render: `[]`, or a list for each part,
  # empty while its conditions are false, joined with `++`.
  defp also_ids([]), do: "[]"

  defp also_ids(parts) do
    Enum.map_join(parts, " ++ ", fn
      {part, []} ->
        "[id_of(#{inspect(part)})]"

      {part, conditions} ->
        "(if #{Enum.join(conditions, " and ")}, do: [id_of(#{inspect(part)})], else: [])"
    end)
  end

  # The frame, with its description entry, empty.
  defp frame(field, %{props: props, slots: slots}) do
    attrs =
      [
        ~s[for={id_of(#{inspect(field.on)})}],
        "label={label}",
        Map.has_key?(props, :required) && "required={required}",
        Map.has_key?(props, :hide_label) && "hide_label={hide_label}",
        "errors={errors}",
        field.inline && "inline",
        field.group && "group",
        field.group && Map.has_key?(props, :describedby) && "describedby={describedby}"
      ]
      |> Enum.filter(& &1)
      |> Enum.join(" ")

    description =
      if :description in slots,
        do:
          ~s[<:description :if={slotted?(:description)}><:slot name="description" /></:description>],
        else: ""

    source = "<#{inspect(field.frame)} #{attrs}>#{description}</#{inspect(field.frame)}>"

    case Template.Parser.parse(source, line: field.line, column: field.column) do
      {:ok, [%Component{} = frame]} -> {:ok, frame}
      {:error, [e | _]} -> {:error, "`field` cannot build its frame: #{e.message}", nil}
    end
  end
end
