defmodule Pyro.Components.FilterBar do
  @moduledoc "The filter bar of a list: the chips of the filter, the quick chips and the filter actions."
  use Pyro.Component, design: "design.json"

  # A condition or a group of the filter, as in FilterBuilder's `value`.
  @node {:map,
         [
           id: :string,
           parent: {:optional, :string},
           kind: {:enum, [:group, :condition]},
           mode: {:optional, {:enum, [:all, :any, :none, :not_all]}},
           field: {:optional, :string},
           operator: {:optional, :string},
           value: {:optional, :string},
           values: {:list, :string},
           error: {:optional, :string}
         ]}

  # A value of a named input of a search.
  @input {:map, [name: :string, value: :string]}

  # An active search: the id of its quick chip, and its text, if it has one,
  # or the values of its named inputs.
  @search {:map, [id: :string, query: {:optional, :string}, inputs: {:optional, {:list, @input}}]}

  # A named input of a search entry: its name, its label and its input type.
  @entry_input {:map, [name: :string, label: :string, type: :string]}

  @value {:map, [conditions: {:list, @node}, searches: {:list, @search}]}

  component :filter_bar do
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

    description "The filter bar of a list: the chips of the filter, the quick chips and the filter actions."

    guide """
    The bar is a search landmark named "Filters". Put one FilterChip in it
    for each condition of the active filter, in order: slot entries in
    LiveView (`<:chip value="status" label="Status is Fermenting"
    editable />`), children in Solid. An editable chip sends `chip_edit`
    with its value as `id` and its own id as `anchor_id`: pass that to the
    editor Popover's `anchor`, so it opens next to the chip. A chip's
    Remove, and Backspace or Delete on its text, send `chip_remove`; remove
    the condition, and the focus moves to the next chip, else to the
    Filter button.

    The items of `quick` (`%{id, label, active}`) are the quick chips of
    the searches: toggle buttons that send `quick_select` with the `id`
    and their own id as `anchor_id`. The Filter button sends `add` with
    its id as `anchor_id`. Advanced shows when you handle `advanced`, and
    Clear all when you handle `clear_all`; Clear all moves the focus to
    the Filter button. Put the presets, the sort and other controls in the
    `presets`, `sort` and `extra` slots, at the end of the bar, and the
    editor of a condition (a Popover with a FilterEditor) in `editor`.

    The bar is the command `Pyro.Components.FilterBar:filter` (F, which
    the user can change or turn off in KeyboardHelp): it moves the focus
    to the bar's first search box, else to its first control.

    With `value`, the filter is the caller's: `%{conditions, searches}`.
    `conditions` are the conditions and groups, as in FilterBuilder's
    `value`: a condition has a `field`, an `operator` and its `value` or
    `values`. `searches` are the active searches (`%{id, query}`): the
    `id` of a quick chip, and its text if it has one.

    With `value`, a quick chip is pressed while its search is active. A
    press sends `change` with the whole new filter, not `quick_select`.
    Clear all shows when you handle `change` and the filter is not empty.
    It sends `change` with an empty filter, not `clear_all`. Set `value`
    from `change`. Put a chip for each condition or group at the top of
    the filter, its `id` as the chip's `value`.

    With `value`, the `search` entries are the searches of the list, after
    the quick chips: each has a `name` (its `id` in `searches`) and a
    `label`. A search with `input` is a search box, named by its label,
    with its `placeholder` (else its label, so an empty box shows what it
    searches): typing sends `change` with its text in
    `query` (an empty box turns the search off). A search without `input`
    is a quick chip that turns it on or off. A search with `inputs` (each
    `%{name, label, type}`, `type` an input type such as `date`) is a
    group of boxes, named by its label: typing sends `change` with the
    values in the search's `inputs` (`%{name, value}`); the search is off
    while every box is empty.
    """

    prop :quick, {:list, {:map, [id: :string, label: :string, active: {:optional, :boolean}]}},
      default: [],
      doc:
        "The quick chips of the searches, in order: `id`, `label` and `active` (without `value`)."

    prop :value, @value,
      doc:
        "The filter, the caller's: its `conditions` and its active `searches`. Without it, the chips and `active` show the filter."

    slot :search,
      texts: [:label, :placeholder],
      entry: [
        name: :string,
        label: :string,
        placeholder: {:optional, :string},
        input: {:optional, :boolean},
        inputs: {:optional, {:list, @entry_input}},
        count: {:optional, :float}
      ],
      doc:
        "A search of the list (with `value`): a search box when it has `input`, else a quick chip, whose text is the entry's content or its `label`, with `count` after it (the records that it finds, a facet count). `name` is its id in `searches`."

    slot :presets, doc: "The presets menu, at the end of the bar."
    slot :sort, doc: "The sort menu, at the end of the bar."
    slot :extra, doc: "Other controls at the end of the bar."

    slot :editor,
      doc:
        "The editor of a condition, such as a Popover with a FilterEditor, which Filter (`add`) and an editable chip (`chip_edit`) open."

    event :chip_edit,
      detail: [id: :string, anchor_id: :string],
      doc:
        "The user pressed an editable chip: its value is the `id`, and its id the `anchor_id`, the anchor of the editor."

    event :chip_remove,
      detail: [id: :string],
      doc: "The user removed a chip; its value is the `id`. Remove its condition."

    event :quick_select,
      detail: [id: :string, anchor_id: :string],
      doc: "The user pressed a quick chip: its `id`, and the id of the button as `anchor_id`."

    event :add,
      detail: [anchor_id: :string],
      doc: "The user pressed Filter. `anchor_id` is its id, the anchor of the editor."

    event :change,
      detail: [value: @value],
      doc:
        "With `value`: the user pressed a quick chip or Clear all. The detail holds the whole new filter."

    event :advanced, doc: "The user pressed Advanced."
    event :clear_all, doc: "The user pressed Clear all. The focus moves to the Filter button."

    family do
      member Pyro.Components.FilterChip, as: :chip
      provide :base, id_of(:chips)
    end

    controller "filter_bar.ts", emits: [:chip_remove, :clear_all, :change]

    keep_focus :chips do
      focus :body
      fallback :add
      previous false
    end

    helper :toggle_search do
      arg :filter, @value
      arg :id, :string
      returns @value
      doc "The filter with the search `id` turned on (at the end) or off."

      examples [
        {[%{conditions: [], searches: [%{id: "mine"}]}, "late"],
         %{conditions: [], searches: [%{id: "mine"}, %{id: "late"}]}},
        {[%{conditions: [], searches: [%{id: "mine"}, %{id: "late"}]}, "mine"],
         %{conditions: [], searches: [%{id: "late"}]}}
      ]

      body do
        if Enum.any?(filter.searches, fn x -> x.id == id end),
          do: %{
            conditions: filter.conditions,
            searches: Enum.filter(filter.searches, fn x -> x.id != id end)
          },
          else: %{conditions: filter.conditions, searches: filter.searches ++ [%{id: id}]}
      end
    end

    helper :set_search do
      arg :filter, @value
      arg :id, :string
      arg :query, :string
      returns @value

      doc "The filter with the text of the search `id` set (at the end), or the search off when the text is empty."

      examples [
        {[%{conditions: [], searches: [%{id: "late"}]}, "number", "B-1"],
         %{conditions: [], searches: [%{id: "late"}, %{id: "number", query: "B-1"}]}},
        {[
           %{conditions: [], searches: [%{id: "number", query: "B"}, %{id: "late"}]},
           "number",
           "B-1"
         ], %{conditions: [], searches: [%{id: "late"}, %{id: "number", query: "B-1"}]}},
        {[%{conditions: [], searches: [%{id: "number", query: "B"}]}, "number", ""],
         %{conditions: [], searches: []}}
      ]

      body do
        if query == "",
          do: %{
            conditions: filter.conditions,
            searches: Enum.filter(filter.searches, fn x -> x.id != id end)
          },
          else: %{
            conditions: filter.conditions,
            searches:
              Enum.filter(filter.searches, fn x -> x.id != id end) ++ [%{id: id, query: query}]
          }
      end
    end

    helper :set_input do
      arg :filter, @value
      arg :id, :string
      arg :name, :string
      arg :text, :string
      returns @value

      doc "The filter with the named input `name` of the search `id` set (the search at the end), or the search off when all its inputs are empty."

      examples [
        {[%{conditions: [], searches: []}, "brewed", "from", "2026-01-01"],
         %{
           conditions: [],
           searches: [%{id: "brewed", inputs: [%{name: "from", value: "2026-01-01"}]}]
         }},
        {[
           %{
             conditions: [],
             searches: [%{id: "brewed", inputs: [%{name: "from", value: "2026-01-01"}]}]
           },
           "brewed",
           "from",
           ""
         ], %{conditions: [], searches: []}}
      ]

      body do
        %{
          conditions: filter.conditions,
          searches:
            Enum.filter(filter.searches, fn x -> x.id != id end) ++
              with_inputs(
                id,
                Enum.filter(inputs_of(filter, id), fn i -> i.name != name end) ++
                  if(text == "", do: [], else: [%{name: name, value: text}])
              )
        }
      end
    end

    helper :with_inputs do
      arg :id, :string
      arg :inputs, {:list, @input}
      returns {:list, @search}
      private? true
      body do: if(Enum.empty?(inputs), do: [], else: [%{id: id, inputs: inputs}])
    end

    helper :inputs_of do
      arg :filter, @value
      arg :id, :string
      returns {:list, @input}
      private? true

      body do: search_inputs(Enum.find(filter.searches, fn x -> x.id == id end))
    end

    helper :search_inputs do
      arg :search, {:optional, @search}
      returns {:list, @input}
      private? true
      body do: if(search == nil, do: [], else: search.inputs || [])
    end

    helper :input_value do
      arg :filter, @value
      arg :id, :string
      arg :name, :string
      returns :string
      doc "The value of the named input `name` of the search `id`; empty when it has none."

      examples [
        {[
           %{
             conditions: [],
             searches: [%{id: "brewed", inputs: [%{name: "to", value: "2026-02-01"}]}]
           },
           "brewed",
           "to"
         ], "2026-02-01"},
        {[%{conditions: [], searches: []}, "brewed", "to"], ""}
      ]

      body do
        join(
          Enum.map(Enum.filter(inputs_of(filter, id), fn i -> i.name == name end), fn i ->
            i.value
          end),
          ""
        )
      end
    end

    helper :search_query do
      arg :filter, @value
      arg :id, :string
      returns :string
      doc "The text of the search `id`; empty when it is off or has none."

      examples [
        {[%{conditions: [], searches: [%{id: "number", query: "B-1"}]}, "number"], "B-1"},
        {[%{conditions: [], searches: [%{id: "late"}]}, "late"], ""},
        {[%{conditions: [], searches: []}, "number"], ""}
      ]

      body do
        join(
          Enum.map(Enum.filter(filter.searches, fn x -> x.id == id end), fn x -> x.query || "" end),
          ""
        )
      end
    end

    fragment :quick_content,
             ~PYRO"""
             <span :part="quick_mark" aria-hidden="true">
               <Pyro.Components.Icon name={if active, do: :check, else: :search} size={:sm} />
             </span>
             {label}
             """,
             args: [active: :boolean, label: :string]

    list_value :filter,
      prop: :value,
      event: :change,
      events: [:add, :chip_edit, :chip_remove, :clear_all, :quick_select],
      doc: "The filter: its conditions and groups, and the active searches."

    template ~PYRO"""
    <div
      role="search"
      aria-label={msg(:filters)}
      :shortcut="filter: F"
      data-controlled={value != nil and handled?(:change) and ""}
    >
      <div :part="main">
        <ul
          :if={slotted?(:chip)}
          :part="chips"
          id={id_of(:chips)}
          aria-label={msg(:active)}
          :keys="Backspace | Delete -> controller(:remove)  # Remove the chip"
        >
          <:slot name="chip" />
        </ul>
        <ul :if={not Enum.empty?(quick)} :part="quick" aria-label={msg(:searches)}>
          <li :for={item <- quick} :part="quick_item">
            <button
              :if={value != nil}
              :part="quick_chip"
              :concept={control(:outline, nil, :sm)}
              type="button"
              id={id_of(:quick) <> "-" <> item.id}
              aria-pressed={Enum.any?(value.searches, fn x -> x.id == item.id end)}
              :on-click={emit(:change, value: toggle_search(value, item.id))}
            >
              <.quick_content
                active={Enum.any?(value.searches, fn x -> x.id == item.id end)}
                label={item.label}
              />
            </button>
            <button
              :else
              :part="quick_chip"
              :concept={control(:outline, nil, :sm)}
              type="button"
              id={id_of(:quick) <> "-" <> item.id}
              aria-pressed={item.active == true}
              :on-click={emit(:quick_select, id: item.id, anchor_id: id_of(:quick) <> "-" <> item.id)}
            >
              <.quick_content active={item.active == true} label={item.label} />
            </button>
          </li>
        </ul>
        <div :if={value != nil and not Enum.empty?(search)} :part="searches">
          <span :for={s <- search} :part="search_item">
            <span
              :if={s.input != true and not Enum.empty?(s.inputs || [])}
              :part="search_group"
              role="group"
              aria-label={s.label}
            >
              <input
                :for={i <- s.inputs || []}
                :part="search_field"
                :concept={field(:standard, nil, :sm)}
                type={i.type}
                aria-label={s.label <> ": " <> i.label}
                placeholder={i.label}
                data-key={i.name}
                value={input_value(value, s.name, i.name)}
                :on-input={emit(:change, value: set_input(value, s.name, i.name, target_value()))}
              />
            </span>
            <input
              :if={s.input == true}
              :part="search_input"
              :concept={field(:standard, nil, :sm)}
              type="search"
              aria-label={s.label}
              placeholder={if s.placeholder != nil, do: s.placeholder, else: s.label}
              value={search_query(value, s.name)}
              :on-input={emit(:change, value: set_search(value, s.name, target_value()))}
            />
            <button
              :if={s.input != true and Enum.empty?(s.inputs || [])}
              :part="search_chip"
              :concept={control(:outline, nil, :sm)}
              type="button"
              aria-pressed={Enum.any?(value.searches, fn x -> x.id == s.name end)}
              :on-click={emit(:change, value: toggle_search(value, s.name))}
            >
              <span :part="search_mark" aria-hidden="true">
                <Pyro.Components.Icon
                  name={if Enum.any?(value.searches, fn x -> x.id == s.name end),
                    do: :check,
                    else: :search}
                  size={:sm}
                />
              </span>
              <:slot name="search" entry={s}>{s.label}</:slot>
              <span :if={s.count != nil} :part="search_count">{format(s.count, :number)}</span>
            </button>
          </span>
        </div>
        <div :part="actions">
          <button
            :part="add"
            :concept={control(:outline, nil, :sm)}
            type="button"
            id={id_of(:add)}
            aria-haspopup="dialog"
            :on-click={emit(:add, anchor_id: id_of(:add))}
          >
            <Pyro.Components.Icon name="plus" size={:sm} />
            {msg(:filter)}
          </button>
          <button
            :if={handled?(:advanced)}
            :part="advanced"
            :concept={control(:ghost, nil, :sm)}
            type="button"
            aria-haspopup="dialog"
            :on-click={emit(:advanced)}
          >
            <Pyro.Components.Icon name="filter" size={:sm} />
            {msg(:advanced)}
          </button>
          <button
            :if={if value != nil and handled?(:change),
              do: not (Enum.empty?(value.conditions) and Enum.empty?(value.searches)),
              else: handled?(:clear_all)}
            :part="clear"
            :concept={control(:ghost, nil, :sm)}
            type="button"
            :on-click={controller(:clear)}
          >
            {msg(:clear)}
          </button>
        </div>
      </div>
      <div :if={slotted?(:presets) or slotted?(:sort) or slotted?(:extra)} :part="end">
        <:slot name="presets" />
        <:slot name="sort" />
        <:slot name="extra" />
      </div>
      <:slot name="editor" />
    </div>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2) --space(4);
      align-items: flex-start;
      justify-content: space-between;
      inline-size: 100%;
    }

    [part~="main"] {
      display: flex;
      flex: 1 1 --width(phrase);
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
      min-inline-size: 0;
    }

    [part~="chips"], [part~="quick"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: flex-start;
      min-inline-size: 0;
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="chips"]:not(:has(> *)) {
      display: none;
    }

    [part~="quick-item"], [part~="search-item"] {
      display: inline-flex;
    }

    [part~="searches"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
      min-inline-size: 0;
    }

    [part~="search-input"] {
      inline-size: --size(track_term);
    }

    [part~="search-count"] {
      min-inline-size: --space(5);
      padding-inline: --space(1);
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
      text-align: center;
    }

    [part~="search-group"] {
      display: inline-flex;
      flex-wrap: wrap;
      gap: --space(1);
      align-items: center;
    }

    [part~="actions"] {
      display: inline-flex;
      flex-wrap: wrap;
      gap: --space(1);
      align-items: center;
    }

    [part~="end"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
      justify-content: flex-end;
      margin-inline-start: auto;
    }

    [part~="quick-mark"], [part~="search-mark"] {
      display: inline-flex;
      color: --color(neutral, contrast_muted);
    }

    [part~="quick-chip"]:is([aria-pressed="true"]) [part~="quick-mark"], [part~="search-chip"]:is([aria-pressed="true"]) [part~="search-mark"] {
      color: --color(success, contrast);
    }
    """

    messages do
      message :filters, "Filters", doc: "The name of the search landmark of the bar."
      message :active, "Active filters", doc: "The name of the list of chips."
      message :searches, "Searches", doc: "The name of the list of quick chips."
      message :filter, "Filter", doc: "The button that adds a filter."
      message :advanced, "Advanced", doc: "The button that opens the advanced filter."
      message :clear, "Clear all", doc: "The button that removes every filter."
    end

    stories do
      story :default do
        props quick: [
                %{id: "mine", label: "My batches", active: true},
                %{id: "late", label: "Late", active: false}
              ]

        handles [
          :chip_edit,
          :quick_select,
          :add,
          :advanced,
          :clear_all,
          chip_remove: {:drop, :chip, :id}
        ]

        slots chip: [
                {Pyro.Components.FilterChip,
                 [value: "status", label: "Status is Fermenting", editable: true], []},
                {Pyro.Components.FilterChip,
                 [
                   value: "style",
                   label: "Style is any of IPA, Stout",
                   editable: true,
                   href: "#styles"
                 ], []},
                {Pyro.Components.FilterChip,
                 [value: "group", label: "2 conditions", group: true, editable: true], []}
              ]

        root attrs: [role: "search", aria_label: "Filters"]
        part :chips
        part :quick
        part :clear
      end

      story :with_error do
        handles [:chip_remove, :clear_all]

        slots chip: [
                {Pyro.Components.FilterChip,
                 [
                   value: "abv",
                   label: "ABV is above ten",
                   editable: true,
                   error: "Enter a number."
                 ], []},
                {Pyro.Components.FilterChip, [value: "mine", label: "My batches"], []}
              ]

        part :chips
      end

      story :empty do
        handles [:add, :advanced]
        no_part :chips
        no_part :quick
        no_part :clear
      end

      story :controlled do
        description "The caller's filter: a condition and an active search."

        props quick: [%{id: "mine", label: "My batches"}, %{id: "late", label: "Late"}],
              value: %{
                conditions: [
                  %{id: "root", kind: :group, mode: :all, values: []},
                  %{
                    id: "status",
                    parent: "root",
                    kind: :condition,
                    field: "stage",
                    operator: "eq",
                    value: "fermenting",
                    values: []
                  }
                ],
                searches: [%{id: "mine"}]
              }

        handles [:chip_edit, :chip_remove, :add, change: {:value, :value}]

        slots chip: [
                {Pyro.Components.FilterChip,
                 [value: "status", label: "Stage is Fermenting", editable: true], []}
              ]

        part :chips
        part :quick
        part :clear
      end

      story :searches do
        description "The caller's filter with its searches: a search box and a quick chip."

        props value: %{conditions: [], searches: [%{id: "number", query: "B-1"}]}

        slots search: [
                {[name: "number", label: "Number", placeholder: "B-12", input: true], []},
                {[name: "late", label: "Late"], []}
              ]

        handles [:add, change: {:value, :value}]
        part :search_input
        part :search_chip
        part :clear
      end

      story :facet_counts do
        description "Quick chips of searches with the count of the records that each finds."

        props value: %{conditions: [], searches: []}

        slots search: [
                {[name: "late", label: "Late", count: 3.0], []},
                {[name: "mine", label: "My batches", count: 1250.0], []}
              ]

        handles [:add, change: {:value, :value}]
        part :search_count
        text :search_count, "3"
      end

      story :named_inputs do
        description "A search with named inputs: a box for each, in a group named by the search."

        props value: %{
                conditions: [],
                searches: [%{id: "brewed", inputs: [%{name: "from", value: "2026-01-01"}]}]
              }

        slots search: [
                {[
                   name: "brewed",
                   label: "Brewed between",
                   inputs: [
                     %{name: "from", label: "From", type: "date"},
                     %{name: "to", label: "To", type: "date"}
                   ]
                 ], []}
              ]

        handles [:add, change: {:value, :value}]
        part :search_group
        part :search_field
        no_part :search_chip
      end

      story :controlled_empty do
        description "The caller's filter, empty: no Clear all."
        props quick: [%{id: "mine", label: "My batches"}], value: %{conditions: [], searches: []}
        handles [:add, change: {:value, :value}]
        part :quick
        no_part :clear
        no_part :chips
      end

      story :german do
        locale "de"

        props quick: [%{id: "mine", label: "Meine Chargen", active: true}]

        handles [:chip_edit, :chip_remove, :advanced, :clear_all]

        slots chip: [
                {Pyro.Components.FilterChip,
                 [value: "status", label: "Status ist Gärung", editable: true, href: "#status"],
                 []}
              ]
      end
    end

    conformance do
      behavior "Remove sends chip_remove, and the focus moves to the next chip" do
        story :default
        focus part: :remove, in: {Pyro.Components.FilterChip, "status"}
        press "Enter"
        emitted :chip_remove, id: "status"
        focused part: :body, in: {Pyro.Components.FilterChip, "style"}
      end

      behavior "Backspace on a chip sends chip_remove" do
        story :default
        focus part: :body, in: {Pyro.Components.FilterChip, "style"}
        press "Backspace"
        emitted :chip_remove, id: "style"
        focused part: :body, in: {Pyro.Components.FilterChip, "group"}
      end

      behavior "the last chip's removal moves the focus to the Filter button" do
        story :default
        focus part: :remove, in: {Pyro.Components.FilterChip, "group"}
        press "Enter"
        emitted :chip_remove, id: "group"
        focused part: :add
      end

      behavior "an editable chip sends chip_edit" do
        story :default
        click part: :body, in: {Pyro.Components.FilterChip, "status"}
        emitted :chip_edit, id: "status"
      end

      behavior "a quick chip sends quick_select" do
        story :default
        click text: "Late"
        emitted :quick_select, id: "late"
      end

      behavior "with a value, a quick chip sends change" do
        story :controlled
        click text: "Late"
        emitted :change
        attrs text: "Late", aria_pressed: "true"
      end

      behavior "a search box sends change with its text; a search chip turns its search on" do
        story :searches
        property part: :search_input, value: "B-1"
        click text: "Late"
        emitted :change
        attrs text: "Late", aria_pressed: "true"
      end

      behavior "named inputs are boxes in a group named by the search" do
        story :named_inputs
        property part: :search_field, value: "2026-01-01"
        attrs part: :search_group, aria_label: "Brewed between"
      end

      behavior "with a value, Clear all sends change and focuses the Filter button" do
        story :controlled
        click part: :clear
        emitted :change
        focused part: :add
      end

      behavior "Clear all sends clear_all and focuses the Filter button" do
        story :default
        click part: :clear
        emitted :clear_all
        focused part: :add
      end
    end
  end
end
