defmodule Pyro.Components.FilterEditor do
  @moduledoc "The editor of one filter condition: the field, the operator and the value."
  use Pyro.Component, design: "design.json"

  @option {:map,
           [
             value: :string,
             label: :string,
             description: {:optional, :string},
             count: {:optional, :integer}
           ]}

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

  component :filter_editor do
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

    description "The editor of one filter condition: the field, the operator and the value."

    guide """
    Put the editor in a popover. The condition is the caller's draft:
    `field`, `operator`, and `value` (or `values` for an operator that is
    `multiple`), as text. Each choice sends `change` with the whole new
    draft; set the props from it.

    Without a field, the editor shows a searchable list of the `fields`
    (Up, Down, Ctrl+Home, Ctrl+End, and Enter to pick; Escape clears the
    search, then goes back to the chosen field). A new field sends
    `change` with its first operator and no value. Then the chosen field
    shows with a Change button, the operator select and a value input for
    the type of the field (`Pyro.Components.ValueInput`). A new operator
    keeps the value when it fits: one value becomes a list of it, a list
    its first value, and a valueless operator has none.

    Each item of `fields` has a `key`, a `label`, a `type`, its `options`
    (`%{value, label}`, for an enum or the found records of a relationship)
    and its `operators` (`%{id, label}`, with `valueless` or `multiple`).
    An option's `count` (the records that it finds, a facet count) shows
    after its label; a boolean field's options "true" and "false" carry
    the counts of Yes and No. New options or counts for the chosen field
    keep its operator and value rows, and the focus in them.
    For a relationship field, typing in its combobox sends `search` with
    the field and the text; put the found records into the options of the
    field.

    Apply (and Enter in the value) sends `apply` with the draft once it is
    complete; else it shows what is missing ("Choose a field.", "Choose
    an operator." or "Enter a value.") and moves the focus there. Cancel
    sends `cancel`. Set `error` to show an error of the server.
    """

    prop :fields, {:list, @field},
      default: [],
      doc: "The fields that a condition can use, each with its type, options and operators."

    prop :field, :string, doc: "The key of the chosen field; the caller's."
    prop :operator, :string, doc: "The id of the chosen operator; the caller's."
    prop :value, :string, doc: "The value, as text; the caller's."

    prop :values, {:list, :string},
      default: [],
      doc: "The values, for an operator that is `multiple`; the caller's."

    prop :error, :string, text?: true, doc: "An error of the server, under the inputs."

    event :change,
      detail: [
        field: :string,
        operator: {:optional, :string},
        value: {:optional, :string},
        values: {:list, :string}
      ],
      doc: "The user changed the draft: the whole new draft."

    event :apply,
      detail: [
        field: :string,
        operator: :string,
        value: {:optional, :string},
        values: {:list, :string}
      ],
      doc: "The user applied a complete condition."

    event :cancel, doc: "The user pressed Cancel."

    event :search,
      detail: [field: :string, query: :string],
      doc:
        "The user typed in the combobox of a relationship field. Search the text and set the options of the field."

    # What is the user's while they work: whether the list of fields shows
    # over a chosen field (after Change), and the problem that Apply found.
    state :choosing, :boolean,
      default: false,
      reset_on: [:field],
      doc: "Whether the list of fields shows over the chosen field."

    state :problem, {:enum, [:none, :field, :operator, :value]},
      default: :none,
      reset_on: [:field, :operator, :value, :values],
      doc: "What Apply found missing."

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
               type: "text",
               operators: [%{id: "e", label: "is empty", valueless: true}]
             }
           ],
           "a",
           "e"
         ], true},
        {[
           [%{key: "a", label: "A", type: "text", operators: [%{id: "eq", label: "is"}]}],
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
               operators: [%{id: "in", label: "is any of", multiple: true}]
             }
           ],
           "a",
           "in"
         ], true},
        {[
           [%{key: "a", label: "A", type: "enum", operators: [%{id: "eq", label: "is"}]}],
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

    helper :known do
      arg :fields, {:list, @field}
      arg :field, {:optional, :string}
      arg :operator, {:optional, :string}
      returns :boolean
      doc "Whether the field has the operator."

      examples [
        {[
           [%{key: "a", label: "A", type: "text", operators: [%{id: "eq", label: "is"}]}],
           "a",
           "eq"
         ], true},
        {[
           [%{key: "a", label: "A", type: "text", operators: [%{id: "eq", label: "is"}]}],
           "a",
           "gt"
         ], false}
      ]

      body do
        Enum.any?(fields, fn f ->
          f.key == field and Enum.any?(f.operators, &(&1.id == operator))
        end)
      end
    end

    helper :draft_values do
      arg :fields, {:list, @field}
      arg :field, {:optional, :string}
      arg :operator, {:optional, :string}
      arg :value, {:optional, :string}
      arg :values, {:list, :string}
      returns {:list, :string}
      doc "The chosen values, as a list: none for an unknown or a valueless operator."

      examples [
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "enum",
               operators: [%{id: "in", label: "is any of", multiple: true}]
             }
           ],
           "a",
           "in",
           "x",
           ["x", "y"]
         ], ["x", "y"]},
        {[
           [%{key: "a", label: "A", type: "text", operators: [%{id: "eq", label: "is"}]}],
           "a",
           "eq",
           "x",
           []
         ], ["x"]},
        {[
           [%{key: "a", label: "A", type: "text", operators: [%{id: "eq", label: "is"}]}],
           "a",
           "eq",
           "",
           []
         ], []},
        {[
           [%{key: "a", label: "A", type: "text", operators: [%{id: "eq", label: "is"}]}],
           "a",
           "gt",
           "x",
           []
         ], []}
      ]

      body do
        if not known(fields, field, operator) or valueless(fields, field, operator),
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
                 %{id: "in", label: "is any of", multiple: true}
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
                 %{id: "in", label: "is any of", multiple: true}
               ]
             }
           ],
           "a",
           "eq",
           "in",
           "x",
           []
         ], ["x"]}
      ]

      body do
        if valueless(fields, field, to),
          do: [],
          else:
            if(multiple(fields, field, to),
              do: draft_values(fields, field, from, value, values),
              else:
                Enum.filter(
                  draft_values(fields, field, from, value, values),
                  &(list_index(draft_values(fields, field, from, value, values), &1) == 0)
                )
            )
      end
    end

    helper :first_operator do
      arg :fields, {:list, @field}
      arg :key, :string
      returns :string
      doc "The id of the first operator of the field, or \"\" without one."

      examples [
        {[
           [
             %{
               key: "a",
               label: "A",
               type: "text",
               operators: [%{id: "eq", label: "is"}, %{id: "gt", label: "is above"}]
             }
           ],
           "a"
         ], "eq"},
        {[[%{key: "a", label: "A", type: "text", operators: []}], "a"], ""}
      ]

      body do
        join(
          Enum.map(Enum.filter(fields, &(&1.key == key)), fn f ->
            list_at(Enum.map(f.operators, & &1.id), 0) || ""
          end),
          ""
        )
      end
    end

    # A field from the list: a new one starts with its first operator and
    # no value; the chosen one shows again.
    action :pick do
      arg :key, :string
      set_value(:search, "")
      set :choosing, false
      set :problem, :none
      focus :change, when: key == field
      guard key != field

      emit :change,
        field: key,
        operator:
          if(first_operator(fields, key) == "", do: nil, else: first_operator(fields, key)),
        value: nil,
        values: []

      focus :operator
    end

    action :change_field do
      set :choosing, true
      set_value(:search, "")
      focus :search
    end

    action :clear_search do
      set_value(:search, "")
    end

    action :stop_choosing do
      set :choosing, false
      focus :change
    end

    # A new operator keeps the value when it fits.
    action :set_operator do
      arg :key, :string
      arg :to, :string
      guard to != ""

      emit :change,
        field: key,
        operator: to,
        value: list_at(kept(fields, key, operator, to, value, values), 0),
        values: kept(fields, key, operator, to, value, values)
    end

    # Apply sends a complete draft; else it shows what is missing and
    # moves the focus there.
    action :apply_draft do
      set :problem,
          if(Enum.any?(fields, &(&1.key == field)),
            do:
              if(known(fields, field, operator),
                do:
                  if(
                    valueless(fields, field, operator) or
                      not Enum.empty?(draft_values(fields, field, operator, value, values)),
                    do: :none,
                    else: :value
                  ),
                else: :operator
              ),
            else: :field
          )

      set :choosing, choosing or problem == :field
      focus :search, when: problem == :field
      focus :operator, when: problem == :operator
      focus :value_input, first: true, when: problem == :value
      guard problem == :none

      emit :apply,
        field: field || "",
        operator: operator || "",
        value: list_at(draft_values(fields, field, operator, value, values), 0),
        values: draft_values(fields, field, operator, value, values)
    end

    active_descendant :list do
      control :search
      reset :selected
      filter :search
      empty(:no_match)
      choose :pick
    end

    announce :server_error, politeness: :assertive

    # A new condition starts at the search of the fields, one with its
    # field at the operator.
    focus_on_mount(:search, when: field == nil)
    focus_on_mount(:operator, when: field != nil)

    # The value's control always names `missing_value` in its
    # `aria-describedby` (a nested component's attribute cannot read a
    # state), so the problem has that id only while it shows: a hidden
    # element would still describe the control.

    template ~PYRO"""
    <div>
      <div :part="picker" hidden={field != nil and not choosing}>
        <label :part="search_label" for={id_of(:search)}>{msg(:field)}</label>
        <div :part="search_wrap">
          <span :part="search_icon" aria-hidden="true">
            <Pyro.Components.Icon name="search" size={:sm} />
          </span>
          <input
            :part="search"
            :concept={field(:standard, nil, :sm)}
            id={id_of(:search)}
            type="text"
            role="combobox"
            autocomplete="off"
            aria-autocomplete="list"
            aria-expanded="true"
            aria-controls={id_of(:list)}
            placeholder={msg(:search_fields)}
            aria-describedby={problem == :field and id_of(:missing_field)}
            :keys='
              Escape when target_value() != ""      -> clear_search()   # Clear the search
              Escape when field != nil and choosing -> stop_choosing()  # Back to the chosen field
            '
          />
        </div>
        <ul
          :part="list"
          id={id_of(:list)}
          role="listbox"
          aria-label={msg(:fields)}
        >
          <li
            :for={item <- fields}
            :part="option"
            id={id_of(:list) <> "-" <> item.key}
            role="option"
            data-value={item.key}
            data-label={item.label}
            aria-selected={item.key == field}
          >
            <span :part="option_label">{item.label}</span>
            <span :if={item.key == field} :part="option_check" aria-hidden="true">
              <Pyro.Components.Icon name="check" size={:sm} />
            </span>
          </li>
        </ul>
        <p :part="no_match" hidden>{msg(:no_match)}</p>
      </div>
      <div
        :for={chosen <- Enum.filter(fields, &(&1.key == field))}
        :key={chosen.key}
        :part="predicate"
        hidden={choosing}
      >
        <div :part="field_row">
          <span :part="field_caption">{msg(:field)}</span>
          <span :part="field_name">{chosen.label}</span>
          <button
            :part="change"
            type="button"
            aria-label={msg(:change_field, label: chosen.label)}
            :on-click={change_field()}
          >
            {msg(:change)}
          </button>
        </div>
        <div :part="operator_field">
          <label :part="operator_label" for={id_of(:operator)}>{msg(:operator)}</label>
          <div :part="operator_wrap">
            <select
              :part="operator"
              :concept={field(:standard, nil, :sm)}
              id={id_of(:operator)}
              aria-describedby={problem == :operator and id_of(:missing_operator)}
              :on-change={set_operator(chosen.key, target_value())}
            >
              <option
                :if={not Enum.any?(chosen.operators, &(&1.id == operator))}
                value=""
                selected
              >
                {msg(:choose_operator)}
              </option>
              <option :for={op <- chosen.operators} value={op.id} selected={op.id == operator}>
                {op.label}
              </option>
            </select>
            <span :part="chevron" aria-hidden="true">
              <Pyro.Components.Icon name="chevron-down" size={:sm} />
            </span>
          </div>
        </div>
        <div
          :for={op <- Enum.filter(chosen.operators, &(&1.id == operator and &1.valueless != true))}
          :part="value"
          :keys="Enter -> apply_draft()  # Apply the condition"
        >
          <span :part="value_caption" aria-hidden="true">{msg(:value)}</span>
          <Pyro.Components.ValueInput
            :part="value_input"
            id={id_of(:value_input) <> "-" <> op.id}
            label={msg(:value_of, label: chosen.label)}
            describedby={id_of(:missing_value)}
            type={chosen.type}
            options={chosen.options || []}
            multiple={op.multiple == true}
            value={value}
            values={values}
            :on-change={emit(:change,
              field: chosen.key,
              operator: operator,
              value: detail(:value),
              values: detail(:values)
            )}
            :on-search={emit(:search, field: chosen.key, query: detail(:query))}
          />
        </div>
      </div>
      <p :part="missing_field" id={id_of(:missing_field)} hidden={problem != :field}>
        <Pyro.Components.Icon name="alert" size={:sm} />
        {msg(:missing_field)}
      </p>
      <p :part="missing_operator" id={id_of(:missing_operator)} hidden={problem != :operator}>
        <Pyro.Components.Icon name="alert" size={:sm} />
        {msg(:missing_operator)}
      </p>
      <p
        :part="missing_value"
        id={if problem == :value, do: id_of(:missing_value), else: nil}
        hidden={problem != :value}
      >
        <Pyro.Components.Icon name="alert" size={:sm} />
        {msg(:missing_value)}
      </p>
      <p :if={error != nil} :part="server_error">
        <Pyro.Components.Icon name="alert" size={:sm} />
        {error}
      </p>
      <div :part="actions">
        <button
          :part="cancel"
          :concept={control(:ghost, nil, :sm)}
          type="button"
          :on-click={emit(:cancel)}
        >
          {msg(:cancel)}
        </button>
        <button
          :part="apply"
          :concept={control(:solid, :confirm, :sm)}
          type="button"
          :on-click={apply_draft()}
        >
          {msg(:apply)}
        </button>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(3);
      /* The content box of a popover: its width less its padding. */
      inline-size: min(calc(--size(popover) - --space(8)), calc(100vw - --space(8)));
    }

    [part~="picker"], [part~="predicate"], [part~="operator-field"], [part~="value"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
    }

    [part~="picker"]:is([hidden]), [part~="predicate"]:is([hidden]) {
      display: none;
    }

    [part~="search-label"], [part~="field-caption"], [part~="operator-label"], [part~="value-caption"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      font-weight: --font-weight(medium);
    }

    [part~="search-wrap"], [part~="operator-wrap"] {
      position: relative;
      display: flex;
      align-items: center;
    }

    [part~="search-icon"] {
      position: absolute;
      inset-inline-start: --inset(control_sm);
      display: flex;
      color: --color(neutral, contrast_muted);
      pointer-events: none;
    }

    [part~="search"], [part~="operator"] {
      inline-size: 100%;
      padding-block: 0;
      font-family: inherit;
    }

    /* Room for the icon at the start, and for the chevron at the end. */
    [part~="search"] {
      --_field-padding-inline: calc(--inset(control_sm) + --size(icon_sm) + --space(2)) --inset(control_sm);
    }

    [part~="operator"] {
      --_field-padding-inline: --inset(control_sm) calc(--inset(control_sm) + --size(icon_sm) + --space(2));
      cursor: pointer;
      appearance: none;
    }

    [part~="chevron"] {
      position: absolute;
      inset-inline-end: --inset(control_sm);
      display: flex;
      color: --color(neutral, contrast_muted);
      pointer-events: none;
    }

    [part~="list"] {
      display: flex;
      flex-direction: column;
      max-block-size: 16rem;
      margin: 0;
      padding: --space(1);
      overflow-y: auto;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(control);
      list-style: none;
    }

    [part~="option"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      justify-content: space-between;
      min-block-size: --size(control_sm);
      padding-inline: --space(2);
      border-radius: --radius(small);
      color: --color(neutral, contrast);
      font-size: --font-size(control);
      cursor: pointer;
    }

    [part~="option"]:is([hidden]) {
      display: none;
    }

    [part~="option"]:is([data-active]) {
      background-color: --color(neutral, hover);
    }

    [part~="option"]:is([aria-selected="true"]) {
      color: --color(primary, contrast);
      font-weight: --font-weight(medium);
    }

    [part~="option-label"] {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="option-check"] {
      display: inline-flex;
    }

    [part~="no-match"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="field-row"] {
      display: flex;
      gap: --space(2);
      align-items: baseline;
    }

    [part~="field-name"] {
      flex: 1;
      min-inline-size: 0;
      overflow: hidden;
      color: --color(neutral, contrast);
      font-weight: --font-weight(strong);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="change"] {
      padding: 0;
      border: 0;
      background-color: transparent;
      color: --color(primary, contrast);
      font: inherit;
      font-size: --font-size(small);
      text-decoration: underline;
      cursor: pointer;

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: 1px;
      }
    }

    [part~="missing-field"], [part~="missing-operator"], [part~="missing-value"], [part~="server-error"] {
      display: flex;
      gap: --space(1);
      align-items: center;
      margin: 0;
      color: --color(danger, contrast);
      font-size: --font-size(small);
    }

    [part~="missing-field"]:is([hidden]), [part~="missing-operator"]:is([hidden]), [part~="missing-value"]:is([hidden]) {
      display: none;
    }

    [part~="actions"] {
      display: flex;
      gap: --space(2);
      justify-content: flex-end;
    }
    """

    messages do
      message :field, "Field", doc: "The label of the field of the condition."

      message :search_fields, "Search the fields",
        doc: "The placeholder of the search of the fields."

      message :fields, "Fields", doc: "The name of the list of fields."
      message :no_match, "No fields match.", doc: "The text when the search finds no field."

      message :change_field, "Change the field ({$label :string})",
        doc: "The name of the button that changes the field, with the label of the field."

      message :change, "Change", doc: "The button that changes the field."
      message :operator, "Operator", doc: "The label of the operator select."

      message :choose_operator, "Choose an operator…",
        doc: "The empty option of the operator select."

      message :value, "Value", doc: "The caption over the value input."

      message :value_of, "Value of {$label :string}",
        doc: "The hidden name of the value input, with the label of the field."

      message :cancel, "Cancel", doc: "The button that closes the editor without a change."
      message :apply, "Apply", doc: "The button that applies the condition."
      message :missing_field, "Choose a field.", doc: "The problem when Apply finds no field."

      message :missing_operator, "Choose an operator.",
        doc: "The problem when Apply finds no operator."

      message :missing_value, "Enter a value.", doc: "The problem when Apply finds no value."
    end

    stories do
      story :default do
        description "A new condition: the list of the fields."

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
                },
                %{
                  key: "brewer",
                  label: "Brewer",
                  type: "relationship",
                  operators: [%{id: "eq", label: "is"}]
                }
              ]

        handles [:apply, :cancel, :search, change: {:field, :field}]
        part :picker
        part :list
        no_part :predicate
      end

      story :missing_value do
        description "A condition without its value."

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
                    %{id: "empty", label: "is empty", valueless: true}
                  ]
                }
              ],
              field: "status",
              operator: "eq"

        handles [:change, :apply, :cancel]
        part :predicate
        part :value_input
        text :field_name, "Status"
      end

      story :complete do
        description "A complete condition."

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
                    %{id: "in", label: "is any of", multiple: true}
                  ]
                }
              ],
              field: "status",
              operator: "in",
              value: "fermenting",
              values: ["fermenting"]

        handles [:change, :apply, :cancel]
        part :value_input
      end

      story :valueless do
        description "An operator without a value."

        props fields: [
                %{
                  key: "status",
                  label: "Status",
                  type: "enum",
                  options: [%{value: "brewing", label: "Brewing"}],
                  operators: [
                    %{id: "eq", label: "is"},
                    %{id: "empty", label: "is empty", valueless: true}
                  ]
                }
              ],
              field: "status",
              operator: "empty"

        handles [:change, :apply, :cancel]
        no_part :value
      end

      story :with_error do
        description "An error of the server."

        props fields: [
                %{
                  key: "abv",
                  label: "ABV",
                  type: "decimal",
                  operators: [%{id: "gt", label: "is above"}]
                }
              ],
              field: "abv",
              operator: "gt",
              value: "120",
              error: "ABV is at most 100."

        handles [:change, :apply, :cancel]
        text :server_error, "ABV is at most 100."
      end

      story :german do
        locale "de"

        props fields: [
                %{
                  key: "status",
                  label: "Status",
                  type: "enum",
                  options: [%{value: "brewing", label: "Brauen"}],
                  operators: [%{id: "eq", label: "ist"}]
                }
              ],
              field: "status",
              operator: "eq"

        handles [:change, :apply, :cancel]
        text :change, "Ändern"
      end
    end

    conformance do
      behavior "picking a field by keyboard sends change with it and its first operator" do
        story :default
        focus part: :search
        press "ArrowDown"
        press "Enter"
        emitted :change, field: "abv", operator: "gt"
        focused part: :operator
      end

      behavior "a new condition starts at the search of the fields" do
        story :default
        focused part: :search
      end

      behavior "a condition with its field starts at the operator" do
        story :missing_value
        focused part: :operator
      end

      behavior "the search hides the fields that do not match, and Escape clears it" do
        story :default
        focus part: :search
        press "z"
        attrs part: :no_match, hidden: nil
        press "Escape"
        property part: :search, value: ""
        attrs part: :no_match, hidden: ""
      end

      behavior "Apply with a missing value shows the problem and sends no apply" do
        story :missing_value
        click part: :apply
        attrs part: :missing_value, hidden: nil
        not_emitted :apply
      end

      behavior "a complete draft's Apply sends apply" do
        story :complete
        click part: :apply
        emitted :apply, field: "status", operator: "in", values: ["fermenting"]
      end

      behavior "Cancel sends cancel" do
        story :complete
        click part: :cancel
        emitted :cancel
      end
    end
  end
end
