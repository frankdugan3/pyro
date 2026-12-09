defmodule Pyro.Components.SortMenu do
  @moduledoc "The sort menu of a list: the sort fields in order, each with a direction, and Manual order."
  use Pyro.Component, design: "design.json"

  @item {:map,
         [
           key: :string,
           direction: {:enum, [:asc, :desc]},
           nils: {:optional, {:enum, [:first, :last]}}
         ]}

  component :sort_menu do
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

    description "The sort menu of a list: the sort fields in order, each with a direction, and Manual order."

    guide """
    The Sort button shows the current sort, such as "Name, ascending, then
    1 more", and opens a native popover. Set `fields` to the fields that
    the list can sort by (`%{key, label}`), and `value` to the current
    sort, in order: each item has a `key` and a `direction`, `:asc` or
    `:desc`, and may have `nils`, `:first` or `:last`, for where the empty
    values go (as a data table's column has it); without it, they go where
    the direction puts them.

    In the panel, each sort field has its field select (the unused fields
    and its own), Ascending and Descending, a select of where its empty
    values go (Default, First, Last), Move up and Move down when
    there are two or more, and Remove. Then by adds the next unused field,
    ascending. Each edit sends `change` with the whole new sort; set
    `value` from it. The focus stays where the edit leaves it: on the
    moved field's button, on the new field's select, or on Then by after
    a Remove.

    When you handle `manual_select`, the list has a user-defined order:
    the panel shows Manual order, which sends `manual_select`. Set
    `manual_active` while the list is in that order.
    """

    collection :fields do
      doc "The fields that the list can sort by, each with its `key` and `label`."
      key :key
      shape {:map, [key: :string, label: :string]}
      whole true
    end

    prop :value, {:list, @item},
      default: [],
      doc: "The current sort, in order: each item has a `key` and a `direction`; the caller's."

    prop :manual_active, :boolean,
      default: false,
      doc: "When true, the list is in its manual order."

    event :change,
      detail: [value: {:list, @item}],
      doc: "The user changed the sort. The detail holds the whole new sort."

    event :manual_select, doc: "The user chose Manual order."

    helper :add_next do
      arg :items, {:list, @item}
      arg :keys, {:list, :string}
      returns {:list, @item}

      doc "The items and the first key that they do not use, ascending; the items when they use every key."

      examples [
        {[[%{key: "a", direction: :desc}], ["a", "b"]],
         [%{key: "a", direction: :desc}, %{key: "b", direction: :asc}]},
        {[[%{key: "a", direction: :asc}], ["a"]], [%{key: "a", direction: :asc}]}
      ]

      body do
        add_key(items, Enum.find(keys, fn k -> not Enum.any?(items, fn v -> v.key == k end) end))
      end
    end

    helper :add_key do
      arg :items, {:list, @item}
      arg :key, {:optional, :string}
      returns {:list, @item}
      private? true
      body do: if(key == nil, do: items, else: items ++ [%{key: key, direction: :asc}])
    end

    helper :nils_value do
      arg :text, :string
      returns {:optional, {:enum, [:first, :last]}}

      doc "Where the empty values go, from the value of their select: first, last, or nil for the default."

      examples [{["first"], :first}, {["last"], :last}, {[""], nil}]

      body do
        if text == "first", do: :first, else: if(text == "last", do: :last, else: nil)
      end
    end

    helper :label_of do
      arg :keys, {:list, :string}
      arg :labels, {:list, :string}
      arg :key, :string
      returns :string
      doc "The label of the field with the key; the key itself when no field has it."
      examples [{[["a", "b"], ["A", "B"], "b"], "B"}, {[["a"], ["A"], "z"], "z"}]
      body do: list_at(labels, list_index(keys, key)) || key
    end

    fragment :row,
             ~PYRO"""
             <li :part="item" data-key={item.key}>
               <span :part="position" aria-hidden="true">
                 {if index == 0, do: msg(:sort_by), else: msg(:then_by)}
               </span>
               <span :part="field_wrap">
                 <label :part="field_label" for={id_of(:field) <> "-" <> Integer.to_string(index)}>
                   {if index == 0, do: msg(:sort_by), else: msg(:then_by_n, number: index + 1)}
                 </label>
                 <select
                   :part="field"
                   :concept={field(:standard, nil, :sm)}
                   id={id_of(:field) <> "-" <> Integer.to_string(index)}
                   data-key={Integer.to_string(index)}
                   :on-change={emit(:change,
                     value:
                       Enum.map(value, fn v ->
                         if v.key == item.key,
                           do: %{key: target_value(), direction: v.direction, nils: v.nils},
                           else: v
                       end)
                   )
                   |> then_focus(:field, index)}
                 >
                   <option
                     :for={f <-
                       Enum.filter(fields, fn f ->
                         f.key == item.key or not Enum.any?(value, &(&1.key == f.key))
                       end)}
                     value={f.key}
                     selected={f.key == item.key}
                   >
                     {f.label}
                   </option>
                   <option :if={not Enum.any?(fields, &(&1.key == item.key))} value={item.key} selected>
                     {item.key}
                   </option>
                 </select>
                 <span :part="chevron" aria-hidden="true">
                   <Pyro.Components.Icon name="chevron-down" size={:sm} />
                 </span>
               </span>
               <span :part="direction" role="group" aria-label={msg(:direction_of, label: label)}>
                 <button
                   :part="ascending"
                   :concept={control(:ghost, nil, :sm)}
                   type="button"
                   data-key={Integer.to_string(index)}
                   aria-pressed={item.direction == :asc}
                   :on-click={emit(:change,
                     value:
                       Enum.map(value, fn v ->
                         if v.key == item.key,
                           do: %{key: v.key, direction: :asc, nils: v.nils},
                           else: v
                       end)
                   )
                   |> then_focus(:ascending, index)}
                 >
                   <Pyro.Components.Icon name="sort-asc" size={:sm} />
                   <span :part="ascending_text">{msg(:ascending)}</span>
                 </button>
                 <button
                   :part="descending"
                   :concept={control(:ghost, nil, :sm)}
                   type="button"
                   data-key={Integer.to_string(index)}
                   aria-pressed={item.direction == :desc}
                   :on-click={emit(:change,
                     value:
                       Enum.map(value, fn v ->
                         if v.key == item.key,
                           do: %{key: v.key, direction: :desc, nils: v.nils},
                           else: v
                       end)
                   )
                   |> then_focus(:descending, index)}
                 >
                   <Pyro.Components.Icon name="sort-desc" size={:sm} />
                   <span :part="descending_text">{msg(:descending)}</span>
                 </button>
               </span>
               <span :part="nils_wrap">
                 <label :part="nils_label" for={id_of(:nils) <> "-" <> Integer.to_string(index)}>
                   <span aria-hidden="true">{msg(:nils)}</span>
                   <span :sr-only>{msg(:nils_of, label: label)}</span>
                 </label>
                 <select
                   :part="nils"
                   :concept={field(:standard, nil, :sm)}
                   id={id_of(:nils) <> "-" <> Integer.to_string(index)}
                   data-key={Integer.to_string(index)}
                   :on-change={emit(:change,
                     value:
                       Enum.map(value, fn v ->
                         if v.key == item.key,
                           do: %{
                             key: v.key,
                             direction: v.direction,
                             nils: nils_value(target_value())
                           },
                           else: v
                       end)
                   )
                   |> then_focus(:nils, index)}
                 >
                   <option value="" selected={item.nils == nil}>{msg(:nils_default)}</option>
                   <option value="first" selected={item.nils == :first}>{msg(:nils_first)}</option>
                   <option value="last" selected={item.nils == :last}>{msg(:nils_last)}</option>
                 </select>
               </span>
               <span :part="buttons">
                 <button
                   :if={Enum.count(value) > 1}
                   :part="move move_up"
                   :concept={control(:ghost, nil, :sm)}
                   type="button"
                   title={msg(:move_up)}
                   data-key={"up-" <> Integer.to_string(index)}
                   disabled={index == 0}
                   :on-click={emit(:change, value: list_swap(value, index, index - 1))
                   |> then_focus(
                     :move,
                     if(index == 1, do: "down-0", else: "up-" <> Integer.to_string(index - 1))
                   )}
                 >
                   <Pyro.Components.Icon name="chevron-up" size={:sm} />
                   <span :sr-only>{msg(:move_label_up, label: label)}</span>
                 </button>
                 <button
                   :if={Enum.count(value) > 1}
                   :part="move move_down"
                   :concept={control(:ghost, nil, :sm)}
                   type="button"
                   title={msg(:move_down)}
                   data-key={"down-" <> Integer.to_string(index)}
                   disabled={index == Enum.count(value) - 1}
                   :on-click={emit(:change, value: list_swap(value, index, index + 1))
                   |> then_focus(
                     :move,
                     if(index + 2 == Enum.count(value),
                       do: "up-" <> Integer.to_string(index + 1),
                       else: "down-" <> Integer.to_string(index + 1)
                     )
                   )}
                 >
                   <Pyro.Components.Icon name="chevron-down" size={:sm} />
                   <span :sr-only>{msg(:move_label_down, label: label)}</span>
                 </button>
                 <button
                   :part="remove"
                   :concept={control(:ghost, :destroy, :sm)}
                   type="button"
                   title={msg(:remove)}
                   :on-click={emit(:change, value: Enum.filter(value, fn v -> v.key != item.key end))
                   |> then_focus(:add)}
                 >
                   <Pyro.Components.Icon name="x" size={:sm} />
                   <span :sr-only>{msg(:remove_label, label: label)}</span>
                 </button>
               </span>
             </li>
             """,
             args: [item: @item, index: :integer, label: :string]

    fragment :summary,
             ~PYRO"""
             <span :part="summary">
               <span :part="summary_label" aria-hidden="true">{label}</span>
               <span :part="summary_icon" aria-hidden="true">
                 <Pyro.Components.Icon :if={item.direction == :desc} name="sort-desc" size={:sm} />
                 <Pyro.Components.Icon :else name="sort-asc" size={:sm} />
               </span>
               <span :if={Enum.count(value) > 1} :part="more" aria-hidden="true">
                 {"+" <> Integer.to_string(Enum.count(value) - 1)}
               </span>
               <span :sr-only>
                 {" " <>
                   if(item.direction == :desc,
                     do: msg(:summary_desc, label: label, more: Enum.count(value) - 1),
                     else: msg(:summary_asc, label: label, more: Enum.count(value) - 1)
                   )}
               </span>
             </span>
             """,
             args: [item: @item, label: :string]

    list_value :sort, prop: :value, event: :change, doc: "The sort, field by field."

    template ~PYRO"""
    <span>
      <button
        :part="trigger"
        :concept={control(:outline, nil, :sm)}
        type="button"
        popovertarget={id_of(:panel)}
        aria-haspopup="dialog"
      >
        <Pyro.Components.Icon name="sort" size={:sm} />
        <span :part="trigger_label">{msg(:sort)}</span>
        <span :if={manual_active} :part="manual_summary">{" " <> msg(:manual)}</span>
        <.summary
          :for={first <-
            Enum.filter(value, fn v ->
              not manual_active and list_index(Enum.map(value, & &1.key), v.key) == 0
            end)}
          item={first}
          label={label_of(Enum.map(fields, & &1.key), Enum.map(fields, & &1.label), first.key)}
        />
        <Pyro.Components.Icon name="chevron-down" size={:sm} />
      </button>
      <div
        :part="panel"
        id={id_of(:panel)}
        popover="auto"
        role="dialog"
        aria-label={msg(:sort)}
      >
        <p :if={Enum.empty?(value)} :part="empty">
          {if manual_active, do: msg(:in_manual_order), else: msg(:not_sorted)}
        </p>
        <ol :if={not Enum.empty?(value)} :part="items">
          <.row
            :for={item <- value}
            item={item}
            index={list_index(Enum.map(value, & &1.key), item.key)}
            label={label_of(Enum.map(fields, & &1.key), Enum.map(fields, & &1.label), item.key)}
          />
        </ol>
        <div :part="footer">
          <button
            :part="add"
            :concept={control(:outline, nil, :sm)}
            type="button"
            disabled={Enum.all?(fields, fn f -> Enum.any?(value, &(&1.key == f.key)) end)}
            :on-click={emit(:change, value: add_next(value, Enum.map(fields, & &1.key)))
            |> then_focus(:field, Enum.count(value))}
          >
            <Pyro.Components.Icon name="plus" size={:sm} />
            {if Enum.empty?(value), do: msg(:sort_by), else: msg(:then_by)}
          </button>
          <button
            :if={handled?(:manual_select)}
            :part="manual"
            :concept={control(:outline, nil, :sm)}
            type="button"
            aria-pressed={manual_active}
            :on-click={emit(:manual_select)}
          >
            <Pyro.Components.Icon :if={manual_active} name="check" size={:sm} />
            <Pyro.Components.Icon :else name="grip" size={:sm} />
            {msg(:manual_order)}
          </button>
        </div>
      </div>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
    }

    [part~="summary"], [part~="manual-summary"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      max-inline-size: --size(track_term);
      padding-inline-start: --space(1);
      overflow: hidden;
      border-inline-start: solid --border-width(control) --color(neutral, muted);
      color: --color(primary, contrast);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="summary-icon"] {
      display: inline-flex;
    }

    [part~="more"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
    }

    /* The panel sits under the button, its implicit anchor. */
    [part~="panel"] {
      inset: auto;
      position-area: block-end span-inline-start;
      position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline;
      flex-direction: column;
      gap: --space(3);
      inline-size: min(--size(popover), calc(100vw - --space(4)));
      max-block-size: calc(100vh - --space(8));
      margin: --space(1) 0;
      padding: --space(3);
      overflow: auto;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
    }

    [part~="panel"]:popover-open {
      display: flex;
    }

    [part~="empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="items"] {
      display: flex;
      flex-direction: column;
      gap: --space(3);
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="item"] {
      display: grid;
      grid-template-areas: "position position" "field field" "direction buttons" "nils nils";
      grid-template-columns: minmax(0, 1fr) auto;
      gap: --space(1) --space(2);
      align-items: center;
    }

    [part~="position"] {
      grid-area: position;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      letter-spacing: 0.06em;
      text-transform: uppercase;
    }

    [part~="field-wrap"] {
      position: relative;
      display: flex;
      grid-area: field;
      align-items: center;
    }

    [part~="field-label"] {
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

    /* Room for the chevron at the end. */
    [part~="field"] {
      --_field-padding-inline: --inset(control_sm) calc(--inset(control_sm) + --size(icon_sm) + --space(2));
      inline-size: 100%;
      padding-block: 0;
      font-family: inherit;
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

    [part~="direction"] {
      display: inline-flex;
      grid-area: direction;
      gap: 1px;
      inline-size: max-content;
    }

    [part~="buttons"] {
      display: inline-flex;
      grid-area: buttons;
      gap: 1px;
    }

    /* Where the empty values go: a small select after its label. */
    [part~="nils-wrap"] {
      display: flex;
      grid-area: nils;
      gap: --space(2);
      align-items: center;
    }

    [part~="nils-label"] {
      flex: none;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="nils"] {
      flex: 1 1 auto;
      min-inline-size: 0;
      padding-block: 0;
      font-family: inherit;
    }

    [part~="footer"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      justify-content: space-between;
      padding-block-start: --space(3);
      border-block-start: solid --border-width(control) --color(neutral, muted);
    }
    """

    messages do
      message :sort, "Sort", doc: "The text of the button and the name of the panel."

      message :summary_asc,
              ".match {$more :integer}\n0 {{{$label}, ascending}}\n* {{{$label}, ascending, then {$more} more}}",
              doc:
                "The current sort, after Sort on the button: the first field, ascending, and the number of the other fields."

      message :summary_desc,
              ".match {$more :integer}\n0 {{{$label}, descending}}\n* {{{$label}, descending, then {$more} more}}",
              doc:
                "The current sort, after Sort on the button: the first field, descending, and the number of the other fields."

      message :manual, "Manual", doc: "The short summary of the manual order on the button."

      message :manual_order, "Manual order",
        doc: "The button that puts the list in its manual order."

      message :in_manual_order, "In the manual order.",
        doc: "The text of the panel without a sort, in the manual order."

      message :not_sorted, "Not sorted.", doc: "The text of the panel without a sort."

      message :sort_by, "Sort by",
        doc: "The label of the first field of the sort, and of the add button without a sort."

      message :then_by, "Then by", doc: "The label of a later field, and of the add button."

      message :then_by_n, "Then by (sort {$number :integer})",
        doc: "The hidden label of the select of a later field, with its position."

      message :direction_of, "Direction of {$label :string}",
        doc: "The name of the direction buttons of a field."

      message :nils, "Empty values", doc: "The label of the select of where the empty values go."

      message :nils_of, "Empty values of {$label :string}",
        doc: "The hidden label of the select of where a field's empty values go."

      message :nils_default, "Default",
        doc: "The option for the empty values where the direction puts them."

      message :nils_first, "First", doc: "The option for the empty values first."
      message :nils_last, "Last", doc: "The option for the empty values last."

      message :ascending, "Ascending", doc: "The direction up."
      message :descending, "Descending", doc: "The direction down."
      message :move_up, "Move up", doc: "The tooltip of the button that moves a field up."

      message :move_label_up, "Move {$label :string} up",
        doc: "The name of the button that moves a field up."

      message :move_down, "Move down", doc: "The tooltip of the button that moves a field down."

      message :move_label_down, "Move {$label :string} down",
        doc: "The name of the button that moves a field down."

      message :remove, "Remove", doc: "The tooltip of the button that removes a field."

      message :remove_label, "Remove sort by {$label :string}",
        doc: "The name of the button that removes a field."
    end

    stories do
      story :default do
        description "Two sort fields; one field is left for Then by."

        props fields: [
                %{key: "name", label: "Name"},
                %{key: "brewed_on", label: "Brewed on"},
                %{key: "abv", label: "ABV"}
              ],
              value: [%{key: "name", direction: :asc}, %{key: "abv", direction: :desc}]

        handles change: {:value, :value}
        part :trigger
        part :items
        no_part :empty
      end

      story :empty do
        description "No sort yet."

        props fields: [%{key: "name", label: "Name"}, %{key: "abv", label: "ABV"}], value: []
        handles change: {:value, :value}
        part :empty
        no_part :items
        no_part :summary
      end

      story :manual do
        description "The list in its manual order."

        props fields: [%{key: "name", label: "Name"}], manual_active: true
        handles [:manual_select, :change]
        part :manual
        text :manual_summary, "Manual"
      end

      story :german do
        locale "de"

        props fields: [%{key: "name", label: "Name"}, %{key: "abv", label: "Alkohol"}],
              value: [%{key: "name", direction: :desc}]

        handles [:change]
        text :trigger_label, "Sortieren"
      end

      story :nils do
        description "Empty values first on a descending field."

        props fields: [%{key: "name", label: "Name"}, %{key: "brewed_on", label: "Brewed on"}],
              value: [%{key: "brewed_on", direction: :desc, nils: :first}]

        handles change: {:value, :value}
        part :nils
      end
    end

    conformance do
      behavior "a direction button sends change" do
        story :default
        click part: :trigger
        click text: "Ascending"
        emitted :change
        attrs text: "Ascending", aria_pressed: "true"
      end

      behavior "Move up keeps the focus on the moved field" do
        story :default
        click part: :trigger
        click text: "Move ABV up"
        emitted :change
        focused text: "Move ABV down"
      end

      behavior "Then by adds the next field and focuses its select" do
        story :default
        click part: :trigger
        click part: :add
        emitted :change
        focused text: "Brewed on"
      end

      behavior "Remove focuses Then by" do
        story :default
        click part: :trigger
        click text: "Remove sort by ABV"
        emitted :change
        focused part: :add
      end
    end
  end
end
