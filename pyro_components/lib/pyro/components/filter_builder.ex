defmodule Pyro.Components.FilterBuilder do
  @moduledoc "The advanced view of a filter: conditions and nested groups of conditions."
  use Pyro.Component, design: "design.json"

  @option {:map, [value: :string, label: :string, description: {:optional, :string}]}

  @operator {:map,
             [
               id: :string,
               label: :string,
               valueless: {:optional, :boolean},
               multiple: {:optional, :boolean}
             ]}

  @field {:map,
          [
            key: :string,
            label: :string,
            type: :string,
            options: {:optional, {:list, @option}},
            operators: {:list, @operator}
          ]}

  @mode {:enum, [:all, :any, :none, :not_all]}

  @node {:map,
         [
           id: :string,
           parent: {:optional, :string},
           kind: {:enum, [:group, :condition]},
           mode: {:optional, @mode},
           field: {:optional, :string},
           operator: {:optional, :string},
           value: {:optional, :string},
           values: {:list, :string},
           error: {:optional, :string}
         ]}

  component :filter_builder do
    composite? true

    propagate [
      :color,
      :cursor,
      :font,
      :font_size,
      :font_weight,
      :line_height,
      :list_style,
      :text_align,
      :white_space
    ]

    description "The advanced view of a filter: conditions and nested groups of conditions."

    guide """
    `value` is the filter, the caller's: a flat list of nodes, each with
    its parent's `id`, in order within its parent. A node is a group or a
    condition: `%{id, parent, kind, mode, field, operator, value, values,
    error}`. The root group has no `parent`. A group's `mode` is `:all`,
    `:any`, `:none` or `:not_all` (All of, Any of, None of, Not all of);
    a condition has a `field`, an `operator` and its `value` (or `values`
    for an operator that is `multiple`), as text, and an `error` of the
    server. Leave a missing field out of the map (in Solid, `undefined`,
    not `null`).

    Each edit sends `change` with the whole new list; set `value` from it.
    The root group and the nested groups (three levels under the root)
    each have their mode, their conditions and groups, + Condition and
    + Group; each condition and nested group has Remove. After + Condition
    or + Group the focus moves to the field of the new condition, after a
    Remove to + Condition of the group. Each input has a name such as
    "Field of condition 2.1".

    Each item of `fields` has its type, its options and its operators, as
    for a filter editor. The value of each condition is a value input for
    the type of its field (`Pyro.Components.ValueInput`). For a
    relationship field, typing in its combobox sends `search` with the
    field and the text; put the found records into the options of that
    field.

    Enter in a value input and Apply send `apply`; Cancel sends `cancel`.
    Set `error` to show the error of the filter at the top. Put the
    presets controls in the `presets` slot, in the footer.
    """

    prop :fields, {:list, @field},
      default: [],
      doc: "The fields that a condition can use, each with its type, options and operators."

    prop :value, {:list, @node},
      default: [],
      doc: "The filter: the groups and conditions, each with its parent's id; the caller's."

    prop :error, :string, text?: true, doc: "The error of the filter, at the top."

    slot :presets, doc: "The presets controls, such as Save and Delete, in the footer."

    event :change,
      detail: [value: {:list, @node}],
      doc: "The user edited the filter: the whole new list of nodes."

    event :apply, doc: "The user pressed Apply, or Enter in a value input."
    event :cancel, doc: "The user pressed Cancel."

    event :search,
      detail: [field: :string, query: :string],
      doc:
        "The user typed in the combobox of a relationship field. Search the text and set the options of the field."

    helper :valueless do
      arg :fields, {:list, @field}
      arg :field, {:optional, :string}
      arg :operator, {:optional, :string}
      returns :boolean
      doc "Whether the operator of the field takes no value."

      examples [
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "e"
         ], true},
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "eq"
         ], false}
      ]

      body do
        Enum.any?(fields, fn f ->
          f.key == field and Enum.any?(f.operators, &(&1.id == operator and &1.valueless == true))
        end)
      end
    end

    helper :multiple do
      arg :fields, {:list, @field}
      arg :field, {:optional, :string}
      arg :operator, {:optional, :string}
      returns :boolean
      doc "Whether the operator of the field takes a list of values."

      examples [
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "in"
         ], true},
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "eq"
         ], false}
      ]

      body do
        Enum.any?(fields, fn f ->
          f.key == field and Enum.any?(f.operators, &(&1.id == operator and &1.multiple == true))
        end)
      end
    end

    helper :current_values do
      arg :fields, {:list, @field}
      arg :field, {:optional, :string}
      arg :operator, {:optional, :string}
      arg :value, {:optional, :string}
      arg :values, {:list, :string}
      returns {:list, :string}
      doc "The values of a condition, as a list: none for an unknown or a valueless operator."

      examples [
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "in",
           "x",
           ["x", "y"]
         ], ["x", "y"]},
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "eq",
           "x",
           []
         ], ["x"]},
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "eq",
           "",
           []
         ], []},
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "gt",
           "x",
           []
         ], []}
      ]

      body do
        if not Enum.any?(fields, fn f ->
             f.key == field and Enum.any?(f.operators, &(&1.id == operator))
           end) or
             valueless(fields, field, operator),
           do: [],
           else:
             if(multiple(fields, field, operator),
               do: values,
               else: Enum.filter([value || ""], &(&1 != ""))
             )
      end
    end

    helper :kept do
      arg :fields, {:list, @field}
      arg :field, {:optional, :string}
      arg :from, {:optional, :string}
      arg :to, :string
      arg :value, {:optional, :string}
      arg :values, {:list, :string}
      returns {:list, :string}

      doc "The values that a new operator keeps: one value becomes a list of it, a list its first value."

      examples [
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "in",
           "eq",
           nil,
           ["x", "y"]
         ], ["x"]},
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "eq",
           "in",
           "x",
           []
         ], ["x"]},
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a",
           "eq",
           "e",
           "x",
           []
         ], []}
      ]

      body do
        if valueless(fields, field, to),
          do: [],
          else:
            if(multiple(fields, field, to),
              do: current_values(fields, field, from, value, values),
              else:
                Enum.filter(
                  current_values(fields, field, from, value, values),
                  &(list_index(current_values(fields, field, from, value, values), &1) == 0)
                )
            )
      end
    end

    helper :first_operator do
      arg :fields, {:list, @field}
      arg :key, :string
      returns {:optional, :string}
      doc "The id of the first operator of the field; nil without one."

      examples [
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "a"
         ], "eq"},
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [
                 %{id: "eq", label: "is"},
                 %{id: "in", label: "is any of", multiple: true},
                 %{id: "e", label: "is empty", valueless: true}
               ]
             }
           ],
           "b"
         ], nil}
      ]

      body do
        list_at(
          Enum.map(
            Enum.filter(
              Enum.map(Enum.filter(fields, &(&1.key == key)), fn f ->
                list_at(Enum.map(f.operators, & &1.id), 0) || ""
              end),
              &(&1 != "")
            ),
            & &1
          ),
          0
        )
      end
    end

    helper :mode_named do
      arg :name, :string
      returns @mode
      doc "The mode of a group from the value of its select; All of for another."
      examples [{["any"], :any}, {["none"], :none}, {["not_all"], :not_all}, {["x"], :all}]

      body do
        if name == "any",
          do: :any,
          else:
            if(name == "none",
              do: :none,
              else: if(name == "not_all", do: :not_all, else: :all)
            )
      end
    end

    helper :edited do
      arg :n, @node
      arg :mode, {:optional, @mode}
      arg :field, {:optional, :string}
      arg :operator, {:optional, :string}
      arg :value, {:optional, :string}
      arg :values, {:list, :string}
      arg :error, {:optional, :string}
      returns @node
      doc "The node with its mode, field, operator, value, values and error."

      examples [
        {[%{id: "g", parent: "r", kind: :group, values: []}, :any, "a", "eq", "x", ["x"], "e"],
         %{
           id: "g",
           parent: "r",
           kind: :group,
           mode: :any,
           field: "a",
           operator: "eq",
           value: "x",
           values: ["x"],
           error: "e"
         }}
      ]

      body do
        %{
          id: n.id,
          parent: n.parent,
          kind: n.kind,
          mode: mode,
          field: field,
          operator: operator,
          value: value,
          values: values,
          error: error
        }
      end
    end

    helper :new_condition do
      arg :id, :string
      arg :parent, :string
      returns @node
      doc "A new condition in the group."
      examples [{["c", "g"], %{id: "c", parent: "g", kind: :condition, values: []}}]
      body do: %{id: id, parent: parent, kind: :condition, values: []}
    end

    helper :new_group do
      arg :id, :string
      arg :parent, :string
      returns @node
      doc "A new group of All of in the group."
      examples [{["g", "r"], %{id: "g", parent: "r", kind: :group, mode: :all, values: []}}]
      body do: %{id: id, parent: parent, kind: :group, mode: :all, values: []}
    end

    helper :new_root do
      arg :id, :string
      returns @node
      doc "A new root group of All of."
      examples [{["r"], %{id: "r", kind: :group, mode: :all, values: []}}]
      body do: %{id: id, kind: :group, mode: :all, values: []}
    end

    helper :inside do
      arg :nodes, {:list, @node}
      arg :id, {:optional, :string}
      arg :ancestor, :string
      returns :boolean
      doc "Whether the node is the ancestor or under it."

      examples [
        {[
           [
             %{id: "g", kind: :group, values: []},
             %{id: "c", parent: "g", kind: :condition, values: []}
           ],
           "c",
           "g"
         ], true},
        {[
           [
             %{id: "g", kind: :group, values: []},
             %{id: "c", parent: "g", kind: :condition, values: []}
           ],
           "g",
           "c"
         ], false}
      ]

      body do
        id != nil and
          (id == ancestor or
             Enum.any?(nodes, fn n -> n.id == id and inside(nodes, n.parent, ancestor) end))
      end
    end

    action :set_mode do
      arg :key, :string
      arg :to, :string

      emit :change,
        value:
          Enum.map(value, fn n ->
            if n.id == key,
              do: edited(n, mode_named(to), n.field, n.operator, n.value, n.values, n.error),
              else: n
          end)
    end

    # A new field starts with its first operator and no value.
    action :set_field do
      arg :key, :string
      arg :to, :string

      emit :change,
        value:
          Enum.map(value, fn n ->
            if n.id == key,
              do:
                edited(
                  n,
                  n.mode,
                  if(to == "", do: nil, else: to),
                  first_operator(fields, to),
                  nil,
                  [],
                  nil
                ),
              else: n
          end)
    end

    # A new operator keeps the value when it fits.
    action :set_operator do
      arg :key, :string
      arg :to, :string
      guard to != ""

      emit :change,
        value:
          Enum.map(value, fn n ->
            if n.id == key,
              do:
                edited(
                  n,
                  n.mode,
                  n.field,
                  to,
                  list_at(kept(fields, n.field, n.operator, to, n.value, n.values), 0),
                  kept(fields, n.field, n.operator, to, n.value, n.values),
                  nil
                ),
              else: n
          end)
    end

    action :set_value do
      arg :key, :string
      arg :to, {:optional, :string}
      arg :list, {:list, :string}

      emit :change,
        value:
          Enum.map(value, fn n ->
            if n.id == key,
              do: edited(n, n.mode, n.field, n.operator, to, list, nil),
              else: n
          end)
    end

    # + Condition: the focus moves to its field once the caller renders it.
    action :add_condition do
      arg :group, :string
      arg :condition, :string
      emit :change, value: value ++ [new_condition(condition, group)]
      focus :field_select, condition
    end

    action :add_group do
      arg :group, :string
      arg :added, :string
      arg :condition, :string

      emit :change,
        value: value ++ [new_group(added, group), new_condition(condition, added)]

      focus :field_select, condition
    end

    # In an empty filter, + Condition and + Group add the root group first.
    action :start_condition do
      arg :root, :string
      arg :condition, :string
      emit :change, value: value ++ [new_root(root), new_condition(condition, root)]
      focus :field_select, condition
    end

    action :start_group do
      arg :root, :string
      arg :added, :string
      arg :condition, :string

      emit :change,
        value:
          value ++
            [
              new_root(root),
              new_group(added, root),
              new_condition(condition, added)
            ]

      focus :field_select, condition
    end

    # Remove takes the node with all under it; the focus moves to
    # + Condition of its group.
    action :remove do
      arg :key, :string
      arg :group, :string
      focus :add_condition, group
      emit :change, value: Enum.filter(value, &(not inside(value, &1.id, key)))
    end

    action :apply_filter do
      emit :apply
    end

    helper :position do
      arg :ids, {:list, :string}
      arg :id, :string
      returns :integer

      doc "The position of the id in the list, from 1; the length of the list when it is not in it."

      examples [{[["a", "b", "c"], "b"], 2}, {[["a"], "a"], 1}, {[["a", "b"], "z"], 2}]

      body do
        if list_index(ids, id) < 0, do: Enum.count(ids), else: list_index(ids, id) + 1
      end
    end

    helper :path_of do
      arg :path, :string
      arg :ids, {:list, :string}
      arg :id, :string
      returns :string
      doc "The path of a child, such as \"2.1\": the path of its group and its position in it."
      examples [{["", ["a", "b"], "b"], "2"}, {["2", ["c"], "c"], "2.1"}]

      body do
        if path == "",
          do: Integer.to_string(position(ids, id)),
          else: path <> "." <> Integer.to_string(position(ids, id))
      end
    end

    helper :joiner do
      arg :mode, {:optional, {:enum, [:all, :any, :none, :not_all]}}
      arg :first, :boolean
      returns :string
      doc "The message of the word before a child of a group: where, and, or, or not."

      examples [
        {[:all, true], "joiner-where"},
        {[:none, true], "joiner-not"},
        {[:any, false], "joiner-or"},
        {[nil, false], "joiner-and"}
      ]

      body do
        if first,
          do: if(mode in [:none, :not_all], do: "joiner-not", else: "joiner-where"),
          else: if(mode in [:any, :none], do: "joiner-or", else: "joiner-and")
      end
    end

    helper :mode_message do
      arg :mode, {:optional, {:enum, [:all, :any, :none, :not_all]}}
      returns :string
      doc "The message of the mode of a group; All of without one."
      examples [{[:any], "any-of"}, {[nil], "all-of"}, {[:not_all], "not-all-of"}]

      body do
        if mode == :any,
          do: "any-of",
          else:
            if(mode == :none,
              do: "none-of",
              else: if(mode == :not_all, do: "not-all-of", else: "all-of")
            )
      end
    end

    fragment :group,
             ~PYRO"""
             <div
               :part="group"
               role="group"
               aria-labelledby={id_of(:summary) <> "-" <> node.id}
               data-node={node.id}
               data-depth={Integer.to_string(depth)}
               data-mode={node.mode || :all}
             >
               <div :part="group_header">
                 <span :part="summary" id={id_of(:summary) <> "-" <> node.id}>
                   {if depth == 0,
                     do: msg(:summary, mode: msg(mode_message(node.mode))),
                     else: msg(:group_summary, path: path, mode: msg(mode_message(node.mode)))}
                 </span>
                 <label :part="mode_label" for={id_of(:mode) <> "-" <> node.id}>
                   {msg(:mode_of,
                     name: if(depth == 0, do: msg(:the_filter), else: msg(:group_name, path: path))
                   )}
                 </label>
                 <span :part="mode_wrap">
                   <select
                     :part="mode"
                     :concept={field(:standard, nil, :sm)}
                     id={id_of(:mode) <> "-" <> node.id}
                     :on-change={set_mode(node.id, target_value())}
                   >
                     <option
                       value="all"
                       selected={node.mode != :any and node.mode != :none and node.mode != :not_all}
                     >
                       {msg(:all_of)}
                     </option>
                     <option value="any" selected={node.mode == :any}>{msg(:any_of)}</option>
                     <option value="none" selected={node.mode == :none}>{msg(:none_of)}</option>
                     <option :if={node.mode == :not_all} value="not_all" selected>
                       {msg(:not_all_of)}
                     </option>
                   </select>
                   <span :part="mode_chevron" aria-hidden="true">
                     <Pyro.Components.Icon name="chevron-down" size={:sm} />
                   </span>
                 </span>
                 <span :part="group_text" aria-hidden="true">{msg(:below)}</span>
                 <button
                   :if={depth > 0}
                   :part="remove_group"
                   :concept={control(:ghost, :destroy, :sm)}
                   type="button"
                   aria-label={msg(:remove_group, path: path)}
                   title={msg(:remove_group, path: path)}
                   :on-click={remove(node.id, node.parent || "")}
                 >
                   <Pyro.Components.Icon name="trash" size={:sm} />
                 </button>
               </div>
               <ol :if={Enum.any?(value, &(&1.parent == node.id))} :part="children">
                 <li :for={child <- Enum.filter(value, &(&1.parent == node.id))} :key={child.id} :part="child">
                   <span :part="joiner" aria-hidden="true">
                     {msg(
                       joiner(
                         node.mode,
                         position(
                           Enum.map(Enum.filter(value, &(&1.parent == node.id)), & &1.id),
                           child.id
                         ) == 1
                       )
                     )}
                   </span>
                   <.group
                     :if={child.kind == :group}
                     node={child}
                     path={path_of(
                       path,
                       Enum.map(Enum.filter(value, &(&1.parent == node.id)), & &1.id),
                       child.id
                     )}
                     depth={depth + 1}
                   />
                   <.condition
                     :if={child.kind == :condition}
                     node={child}
                     path={path_of(
                       path,
                       Enum.map(Enum.filter(value, &(&1.parent == node.id)), & &1.id),
                       child.id
                     )}
                   />
                 </li>
               </ol>
               <p :if={not Enum.any?(value, &(&1.parent == node.id))} :part="group_empty">
                 {if depth == 0, do: msg(:empty), else: msg(:group_empty)}
               </p>
               <div :part="group_add">
                 <button
                   :part="add_condition"
                   :concept={control(:outline, nil, :sm)}
                   type="button"
                   data-key={node.id}
                   aria-label={msg(:condition_in,
                     name: if(depth == 0, do: msg(:the_filter), else: msg(:group_name, path: path))
                   )}
                   :on-click={add_condition(node.id, uid())}
                 >
                   <Pyro.Components.Icon name="plus" size={:sm} />
                   {msg(:condition)}
                 </button>
                 <button
                   :if={depth < 3}
                   :part="add_group"
                   :concept={control(:outline, nil, :sm)}
                   type="button"
                   aria-label={msg(:group_in,
                     name: if(depth == 0, do: msg(:the_filter), else: msg(:group_name, path: path))
                   )}
                   :on-click={add_group(node.id, uid(), uid())}
                 >
                   <Pyro.Components.Icon name="plus" size={:sm} />
                   {msg(:group)}
                 </button>
               </div>
             </div>
             """,
             args: [node: @node, path: :string, depth: :integer]

    fragment :condition,
             ~PYRO"""
             <div
               :part="condition"
               data-node={node.id}
               data-invalid={if node.error != nil, do: "true", else: nil}
             >
               <div :part="condition_inputs">
                 <span :part="field_wrap">
                   <label :part="field_label" for={id_of(:field_select) <> "-" <> node.id}>
                     {msg(:field_of, path: path)}
                   </label>
                   <select
                     :part="field_select"
                     :concept={field(:standard, nil, :sm)}
                     id={id_of(:field_select) <> "-" <> node.id}
                     data-key={node.id}
                     :on-change={set_field(node.id, target_value())}
                   >
                     <option value="" selected={node.field == nil}>{msg(:choose_field)}</option>
                     <option
                       :if={node.field != nil and not Enum.any?(fields, &(&1.key == node.field))}
                       value={node.field}
                       selected
                     >
                       {node.field}
                     </option>
                     <option :for={f <- fields} value={f.key} selected={f.key == node.field}>
                       {f.label}
                     </option>
                   </select>
                   <span :part="field_chevron" aria-hidden="true">
                     <Pyro.Components.Icon name="chevron-down" size={:sm} />
                   </span>
                 </span>
                 <span :part="operator_wrap">
                   <label :part="operator_label" for={id_of(:operator_select) <> "-" <> node.id}>
                     {msg(:operator_of, path: path)}
                   </label>
                   <select
                     :part="operator_select"
                     :concept={field(:standard, nil, :sm)}
                     id={id_of(:operator_select) <> "-" <> node.id}
                     disabled={not Enum.any?(fields, &(&1.key == node.field))}
                     :on-change={set_operator(node.id, target_value())}
                   >
                     <option
                       :if={not Enum.any?(fields, fn f ->
                         f.key == node.field and Enum.any?(f.operators, &(&1.id == node.operator))
                       end)}
                       value=""
                       selected
                     >
                       {msg(:operator)}
                     </option>
                     <.operators
                       :for={source <- Enum.filter(fields, &(&1.key == node.field))}
                       source={source}
                       selected={node.operator}
                     />
                   </select>
                   <span :part="operator_chevron" aria-hidden="true">
                     <Pyro.Components.Icon name="chevron-down" size={:sm} />
                   </span>
                 </span>
                 <.condition_value
                   :for={source <- Enum.filter(fields, &(&1.key == node.field))}
                   node={node}
                   source={source}
                   path={path}
                 />
                 <button
                   :part="remove_condition"
                   :concept={control(:ghost, :destroy, :sm)}
                   type="button"
                   aria-label={msg(:remove_condition, path: path)}
                   title={msg(:remove_condition, path: path)}
                   :on-click={remove(node.id, node.parent || "")}
                 >
                   <Pyro.Components.Icon name="x" size={:sm} />
                 </button>
               </div>
               <p :if={node.error != nil} :part="condition_error">
                 <Pyro.Components.Icon name="alert" size={:sm} />
                 {node.error}
               </p>
             </div>
             """,
             args: [node: @node, path: :string]

    fragment :operators,
             ~PYRO"""
             <option :for={op <- source.operators} value={op.id} selected={op.id == selected}>
               {op.label}
             </option>
             """,
             args: [source: @field, selected: {:optional, :string}]

    fragment :condition_value,
             ~PYRO"""
             <div
               :for={op <- Enum.filter(source.operators, &(&1.id == node.operator and &1.valueless != true))}
               :part="value"
               data-node={node.id}
               :keys="Enter -> apply_filter()  # Apply the filter"
             >
               <Pyro.Components.ValueInput
                 :part="value_input"
                 id={id_of(:value_input) <> "-" <> node.id <> "-" <> op.id}
                 label={msg(:value_of, path: path)}
                 type={source.type}
                 options={source.options || []}
                 multiple={op.multiple == true}
                 value={node.value}
                 values={node.values}
                 :on-change={set_value(node.id, detail(:value), detail(:values))}
                 :on-search={emit(:search, field: source.key, query: detail(:query))}
               />
             </div>
             """,
             args: [node: @node, source: @field, path: :string]

    announce :filter_error, politeness: :assertive

    # A condition's error describes its field while it shows.
    describe :field_select, by: :condition_error, key: node.id, invalid: true

    template ~PYRO"""
    <div>
      <p :if={error != nil} :part="filter_error">
        <Pyro.Components.Icon name="alert" size={:sm} />
        {error}
      </p>
      <.group
        :for={root <- Enum.filter(value, &(&1.parent == nil and &1.kind == :group))}
        :key={root.id}
        node={root}
        path=""
        depth={0}
      />
      <div :if={not Enum.any?(value, &(&1.parent == nil and &1.kind == :group))} :part="start">
        <p :part="start_empty">{msg(:empty)}</p>
        <div :part="start_add">
          <button
            :part="start_condition"
            :concept={control(:outline, nil, :sm)}
            type="button"
            aria-label={msg(:condition_in, name: msg(:the_filter))}
            :on-click={start_condition(uid(), uid())}
          >
            <Pyro.Components.Icon name="plus" size={:sm} />
            {msg(:condition)}
          </button>
          <button
            :part="start_group"
            :concept={control(:outline, nil, :sm)}
            type="button"
            aria-label={msg(:group_in, name: msg(:the_filter))}
            :on-click={start_group(uid(), uid(), uid())}
          >
            <Pyro.Components.Icon name="plus" size={:sm} />
            {msg(:group)}
          </button>
        </div>
      </div>
      <div :part="footer">
        <div :if={slotted?(:presets)} :part="presets"><:slot name="presets" /></div>
        <div :part="actions">
          <button
            :part="cancel"
            :concept={control(:ghost, nil, :md)}
            type="button"
            :on-click={emit(:cancel)}
          >
            {msg(:cancel)}
          </button>
          <button
            :part="apply"
            :concept={control(:solid, :confirm, :md)}
            type="button"
            :on-click={emit(:apply)}
          >
            {msg(:apply)}
          </button>
        </div>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(3);
    }

    [part~="filter-error"], [part~="condition-error"] {
      display: flex;
      gap: --space(1);
      align-items: center;
      margin: 0;
      color: --color(danger, contrast);
      font-size: --font-size(small);
    }

    [part~="filter-error"] {
      padding: --space(2) --space(3);
      border: solid --border-width(control) --color(danger, accent);
      border-radius: --radius(control);
      background-color: --color(danger, subtle);
    }

    [part~="group"], [part~="start"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      min-inline-size: 0;
      padding: --space(3);
      border: solid --border-width(control) --color(neutral, muted);
      border-inline-start-width: --border-width(strong);
      border-inline-start-color: --color(primary, accent);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
    }

    [part~="group"]:is([data-depth="1"], [data-depth="3"]) {
      background-color: --color(neutral, zebra);
    }

    [part~="group"]:is([data-mode="any"]) {
      border-inline-start-color: --color(info, accent);
    }

    [part~="group"]:is([data-mode="none"], [data-mode="not_all"]) {
      border-inline-start-color: --color(danger, accent);
    }

    [part~="group-header"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
    }

    [part~="summary"], [part~="mode-label"], [part~="field-label"], [part~="operator-label"] {
      position: absolute;
      inline-size: 1px;
      block-size: 1px;
      margin: -1px;
      padding: 0;
      overflow: hidden;
      border: 0;
      clip-path: inset(50%);
      white-space: nowrap;
    }

    [part~="group-text"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="mode-wrap"], [part~="field-wrap"], [part~="operator-wrap"] {
      position: relative;
      display: inline-flex;
      align-items: center;
    }

    /* Room for the chevron at the end. */
    [part~="mode"], [part~="field-select"], [part~="operator-select"] {
      --_field-padding-inline: --inset(control_sm) calc(--inset(control_sm) + --size(icon_sm) + --space(2));
      inline-size: 100%;
      padding-block: 0;
      font-family: inherit;
      cursor: pointer;
      appearance: none;

      &:disabled {
        cursor: not-allowed;
      }
    }

    [part~="mode"] {
      font-weight: --font-weight(strong);
    }

    [part~="mode-chevron"], [part~="field-chevron"], [part~="operator-chevron"] {
      position: absolute;
      inset-inline-end: --inset(control_sm);
      display: flex;
      color: --color(neutral, contrast_muted);
      pointer-events: none;
    }

    [part~="group-empty"], [part~="start-empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="children"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="child"] {
      display: grid;
      grid-template-columns: 3rem minmax(0, 1fr);
      gap: --space(2);
      align-items: start;
    }

    [part~="joiner"] {
      padding-block-start: --space(2);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      text-align: end;
      text-transform: uppercase;
    }

    [part~="condition"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
      min-inline-size: 0;
    }

    [part~="condition"]:is([data-invalid]) {
      padding: --space(1);
      border-radius: --radius(control);
      background-color: --color(danger, subtle);
    }

    [part~="condition-inputs"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: flex-start;
    }

    [part~="field-wrap"] {
      flex: 1 1 10rem;
    }

    [part~="operator-wrap"] {
      flex: 0 1 9rem;
    }

    [part~="value"] {
      display: flex;
      flex: 2 1 12rem;
      flex-direction: column;
      min-inline-size: 0;
    }

    [part~="field-select"]:is([aria-invalid="true"]) {
      box-shadow: inset 0 0 0 --border-width(control) --color(danger, accent);
    }

    [part~="remove-condition"], [part~="remove-group"] {
      flex: none;
    }

    [part~="remove-group"] {
      margin-inline-start: auto;
    }

    [part~="group-add"], [part~="start-add"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
    }

    [part~="footer"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(3);
      align-items: center;
      justify-content: space-between;
      padding-block-start: --space(3);
      border-block-start: solid --border-width(control) --color(neutral, muted);
    }

    [part~="presets"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
    }

    [part~="actions"] {
      display: flex;
      gap: --space(2);
      margin-inline-start: auto;
    }
    """

    messages do
      message :all_of, "All of", doc: "A mode of a group, in its select."
      message :any_of, "Any of", doc: "A mode of a group, in its select."
      message :none_of, "None of", doc: "A mode of a group, in its select."
      message :not_all_of, "Not all of", doc: "A mode of a group, in its select."

      message :summary, "{$mode :string} the conditions below",
        doc: "The name of the root group: its mode (All of, Any of, ...) and the text after it."

      message :group_summary, "Group {$path :string}: {$mode :string} the conditions below",
        doc: "The name of a nested group, with its path such as 2.1 and its mode (All of, ...)."

      message :below, "the conditions below", doc: "The text after the mode select of a group."
      message :the_filter, "the filter", doc: "The name of the root group, inside a sentence."

      message :group_name, "group {$path :string}",
        doc: "The name of a nested group inside a sentence, with its path such as 2.1."

      message :mode_of, "Match of {$name :string}",
        doc: "The hidden label of the mode select of a group (the filter, or group 2)."

      message :remove_group, "Remove group {$path :string}",
        doc: "The name of the button that removes a group, with its path."

      message :empty, "No conditions yet: the list is not filtered.",
        doc: "The text of an empty filter."

      message :group_empty, "This group has no conditions.",
        doc: "The text of an empty nested group."

      message :condition, "Condition", doc: "The button that adds a condition, after a plus."

      message :condition_in, "Condition in {$name :string}",
        doc: "The name of the button that adds a condition (to the filter, or to group 2)."

      message :group, "Group", doc: "The button that adds a group, after a plus."

      message :group_in, "Group in {$name :string}",
        doc: "The name of the button that adds a group (to the filter, or to group 2)."

      message :field_of, "Field of condition {$path :string}",
        doc: "The hidden label of the field select of a condition, with its path."

      message :choose_field, "Choose a field…", doc: "The empty option of the field select."

      message :operator_of, "Operator of condition {$path :string}",
        doc: "The hidden label of the operator select of a condition, with its path."

      message :operator, "Operator", doc: "The empty option of the operator select."

      message :value_of, "Value of condition {$path :string}",
        doc: "The hidden name of the value input of a condition, with its path."

      message :remove_condition, "Remove condition {$path :string}",
        doc: "The name of the button that removes a condition, with its path."

      message :joiner_where, "where", doc: "The word before the first condition of a group."

      message :joiner_and, "and",
        doc: "The word before a later condition of a group of All of or Not all of."

      message :joiner_or, "or",
        doc: "The word before a later condition of a group of Any of or None of."

      message :joiner_not, "not",
        doc: "The word before the first condition of a group of None of or Not all of."

      message :cancel, "Cancel", doc: "The button that closes the builder without a change."
      message :apply, "Apply", doc: "The button that applies the filter."
    end

    stories do
      story :default do
        description "A condition and a nested group."

        props fields: [
                %{
                  key: "status",
                  label: "Status",
                  type: "enum",
                  options: [
                    %{value: "brewing", label: "Brewing"},
                    %{value: "fermenting", label: "Fermenting"}
                  ],
                  operators: [
                    %{id: "eq", label: "is"},
                    %{id: "in", label: "is any of", multiple: true},
                    %{id: "empty", label: "is empty", valueless: true}
                  ]
                },
                %{
                  key: "abv",
                  label: "ABV",
                  type: "decimal",
                  operators: [%{id: "gt", label: "is above"}, %{id: "lt", label: "is below"}]
                }
              ],
              value: [
                %{id: "root", kind: :group, mode: :all, values: []},
                %{
                  id: "c1",
                  parent: "root",
                  kind: :condition,
                  field: "abv",
                  operator: "gt",
                  value: "6",
                  values: ["6"]
                },
                %{id: "g1", parent: "root", kind: :group, mode: :any, values: []},
                %{
                  id: "c2",
                  parent: "g1",
                  kind: :condition,
                  field: "status",
                  operator: "eq",
                  value: "fermenting",
                  values: ["fermenting"]
                },
                %{id: "c3", parent: "g1", kind: :condition, values: []}
              ]

        handles [:apply, :cancel, :search, change: {:value, :value}]
        part :group
        part :children
        part :remove_group
        text :summary, "All of the conditions below"
      end

      story :empty do
        description "A filter without conditions."

        props fields: [
                %{
                  key: "abv",
                  label: "ABV",
                  type: "decimal",
                  operators: [%{id: "gt", label: "is above"}]
                }
              ],
              value: [%{id: "root", kind: :group, mode: :all, values: []}]

        handles [:apply, :cancel, change: {:value, :value}]
        part :group_empty
        no_part :children
      end

      story :with_errors do
        description "An error of the filter and of a condition."

        props fields: [
                %{
                  key: "abv",
                  label: "ABV",
                  type: "decimal",
                  operators: [%{id: "gt", label: "is above"}]
                }
              ],
              value: [
                %{id: "root", kind: :group, mode: :not_all, values: []},
                %{
                  id: "c1",
                  parent: "root",
                  kind: :condition,
                  field: "abv",
                  operator: "gt",
                  value: "abc",
                  values: ["abc"],
                  error: "Enter a number."
                }
              ],
              error: "The filter has an error."

        handles [:apply, :cancel, :change]
        text :filter_error, "The filter has an error."
        text :condition_error, "Enter a number."
      end

      story :with_presets do
        description "The presets controls in the footer."

        props value: [%{id: "root", kind: :group, mode: :all, values: []}]
        slots presets: "Save as preset"
        handles [:apply, :cancel, :change]
        part :presets
      end

      story :german do
        locale "de"

        props fields: [
                %{
                  key: "abv",
                  label: "Alkohol",
                  type: "decimal",
                  operators: [%{id: "gt", label: "über"}]
                }
              ],
              value: [
                %{id: "root", kind: :group, mode: :any, values: []},
                %{id: "c1", parent: "root", kind: :condition, values: []}
              ]

        handles [:apply, :cancel, :change]
        text :summary, "Eine der folgenden Bedingungen"
      end
    end

    conformance do
      behavior "+ Condition sends change with a new condition and focuses its field" do
        story :empty
        click part: :add_condition
        emitted :change
        focused part: :field_select
      end

      behavior "changing a group's mode sends change" do
        story :default
        focus part: :mode
        press "ArrowDown"
        emitted :change
        attrs part: :group, data_mode: "any"
      end

      behavior "Remove focuses + Condition of the group" do
        story :default
        click part: :remove_group
        emitted :change
        focused part: :add_condition
      end

      behavior "Apply sends apply" do
        story :default
        click part: :apply
        emitted :apply
      end
    end
  end
end
