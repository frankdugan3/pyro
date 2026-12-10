defmodule PyroManiac.Template.ListsTest do
  # The list values of the Ash directives (`PyroManiac.Template.Ash.Lists`):
  # `:pm-bind`, searches, `:pm-field` and `:pm-visibility` columns, `:pm-selectable`, and their
  # Solid lowering.
  use ExUnit.Case, async: true

  alias Pyro.Template.{Parser, Types}
  alias PyroManiac.Template.Ash
  # The templates name `Brew.Batch`: `parse/1` takes this module's aliases.
  alias PyroManiac.Fixtures.Brew, warn: false

  @ext [Ash]

  defp parse(source), do: Parser.parse(source, extensions: @ext, env: __ENV__)

  defp component(module),
    do: if(Pyro.Component.component?(module), do: Pyro.Component.Info.ir(module))

  defp check(source) do
    {:ok, nodes} = parse(source)

    Types.check(
      nodes,
      Types.standalone_env(extensions: @ext, component: &component/1)
    )
  end

  defp messages(source) do
    {_nodes, errors} = check(source)
    Enum.map(errors, & &1.message)
  end

  defp tsx(source) do
    {nodes, errors} = check(source)
    assert Enum.map(errors, & &1.message) == []
    out = Pyro.Emitter.Solid.template_tsx(nodes, extensions: @ext)
    Enum.join(out.imports ++ out.setup ++ [out.jsx], "\n")
  end

  @page ~S"""
  <PyroManiac.Fixtures.Filter :pm-bind="f" :pm-saved-filters="client">
    <:search name="by_number" label="Number" placeholder="B-12" :pm-where="contains(batch_number, {input})" />
    <:search name="late" label="Late" :pm-where="late? == true" />
    <:search name="big" label="Big" :pm-where="volume_l >= {input}" />
  </PyroManiac.Fixtures.Filter>
  <PyroManiac.Fixtures.Grid :pm-bind="table" :pm-selectable :pm-read="
    batches <- Brew.Batch.read
      where {f}
      sort {table.sort}, -batch_number
      page {pager}
  ">
    <:col :pm-column={:batch_number} label="Batch" :pm-visibility="always" />
    <:col :pm-column={:stage} />
    <:col :pm-column={:brewer} />
    <:col :pm-column={:brew_date} :let={b}>{b.brew_date}</:col>
    <:col :pm-column={:notes} :pm-visibility="optional" />
  </PyroManiac.Fixtures.Grid>
  <PyroManiac.Fixtures.Pager :pm-bind="pager" page_size={50} />
  <p :if={table.selection.count > 0}>{table.selection.count}</p>
  """

  describe "the Solid lowering" do
    setup do: %{tsx: tsx(@page)}

    test "creates every list value once, before the reads", %{tsx: tsx} do
      [values, reads] = String.split(tsx, "const readL6C59 =", parts: 2)

      assert values =~ ~S|const f = pyroCreateFilterValue({|
      assert values =~ ~S|const table = pyroCreateTableValue({|
      assert values =~ ~S|const pager = pyroCreatePageValue({|
      assert values =~ ~S|const pyroPresenter = pyroUsePresenter();|
      refute reads =~ "createFilterValue"
    end

    test "a FilterBar learns the fields of its read and types its searches", %{tsx: tsx} do
      assert tsx =~ ~S|store: "template:f"|
      assert tsx =~ ~S|"volume_l": { client: "volumeL", kind: "number", |
      assert tsx =~ ~S|"late?": { client: "isLate", kind: "boolean", |

      assert tsx =~
               ~S|"by_number": (input: string) => ({ batchNumber: { contains: input } })|

      assert tsx =~ ~S|"late": () => ({ isLate: { eq: true } })|

      assert tsx =~
               ~S|"big": (input: string) => ({ volumeL: { greaterThanOrEqual: Number(input) } })|

      assert tsx =~ ~S|presets: "client"|

      assert tsx =~
               ~S|search={[{ name: "by_number", label: pyroManiacT("Number"), placeholder: pyroManiacT("B-12"), input: true }, { name: "late", label: pyroManiacT("Late") }, { name: "big", label: pyroManiacT("Big"), input: true }]}|

      assert tsx =~ ~S|value={f.value()}|
      assert tsx =~ ~S|onChange={f.on().change}|
    end

    test "the read takes the filter, the sort and the page", %{tsx: tsx} do
      assert tsx =~ ~S|filter: () => pyroAllOf([f.filter()])|
      assert tsx =~ ~S|sort: () => pyroSortInput([table.sortInput(), "-batchNumber"])|
      assert tsx =~ ~S|page: () => pyroPageOf(pager.value(), true)|

      assert tsx =~
               ~S|pyroFollowRead(readL6C59, { page: pager, resets: [f, table.sort], selection: table });|
    end

    test "a Pagination with :pm-bind turns the pages", %{tsx: tsx} do
      assert tsx =~ ~S|size: 50,|
      assert tsx =~ ~S|page={pager.value().page}|
      assert tsx =~ ~S|pageCount={pager.pageCount()}|
      assert tsx =~ ~S|onNext={pager.on().next}|
      assert tsx =~ ~S|pageHref={pager.href()}|
    end

    test ":pm-column columns: label, sort, value by type, loaded field", %{tsx: tsx} do
      assert tsx =~
               ~S|fields: ["id", "brewDate", "batchNumber", "stage", { brewer: ["id", "name"] }, "notes", "version"]|

      assert tsx =~
               ~S|{ label: pyroManiacT("Batch"), show: "always", id: "batch_number", sortable: true|

      assert tsx =~ ~S|sort: table.col("batch_number").sort|

      assert tsx =~
               ~S|{ id: "brewer", label: pyroManiacT("Brewer"), children: (pyroRow) => <>{pyroPresenter.present(pyroRow.brewer, { labelKey: "label" })}</> }|

      assert tsx =~ ~S|children: (b) => <>{b.brewDate}</>|
      assert tsx =~ ~S|{ show: "optional", id: "notes", label: pyroManiacT("Notes")|

      assert tsx =~
               ~S|sort: { "batch_number": "batchNumber", "stage": "stage", "brew_date": "brewDate" }|

      assert tsx =~ ~S|optional: ["notes"]|
    end

    test "the user's order of the columns: every id, the order and its moves", %{tsx: tsx} do
      assert tsx =~ ~S|columns: ["batch_number", "stage", "brewer", "brew_date", "notes"]|
      assert tsx =~ ~S|columnOrder={table.order()}|
      assert tsx =~ ~S|onColumnMove={table.on().order}|
    end

    test ":pm-selectable exposes the selection", %{tsx: tsx} do
      assert tsx =~ ~S|select: true|
      assert tsx =~ ~S|rows={table.rows(readL6C59.rows)}|
      assert tsx =~ ~S|onSelectionToggle={table.on().toggle}|
      assert tsx =~ ~S|<Show when={table.value().selection.count > 0}>|
      assert tsx =~ ~S|hiddenColumns={table.hidden()}|
    end
  end

  test "a search with `or` imports anyOf, though no read calls it" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Filter :pm-bind="f">
        <:search name="text" label="Text" :pm-where="contains(batch_number, {input}) or late? == true" />
      </PyroManiac.Fixtures.Filter>
      <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}">
        <:col :pm-column={:batch_number} />
      </PyroManiac.Fixtures.Grid>
      """)

    assert tsx =~ "pyroAnyOf([{ batchNumber: { contains: input } }, { isLate: { eq: true } }])"
    assert [imports] = Regex.run(~r/import \{[^}]*createFilterValue[^}]*\}/, tsx)
    assert imports =~ "anyOf"
  end

  # The row type of a read has every field that its columns load: an
  # aggregate typed by its field (`first`), and a field that a template
  # cannot read (a map) as `unknown`.
  test "the row type of a read has the aggregates and the unreadable fields" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read">
        <:col :pm-column={:recipe_name} />
        <:col :pm-column={:extras} />
      </PyroManiac.Fixtures.Grid>
      """)

    assert tsx =~ ~S|fields: ["id", "recipeName", "extras", "version"]|
    assert tsx =~ "recipeName?: string"
    assert tsx =~ "extras?: unknown"
  end

  # A read's records with embedded records (lists of them, nested) and a
  # map with `fields`: the template reads their fields as a relationship's,
  # and the read selects what it reads of each. A list that may be nil goes
  # through `|| []`.
  test "a template reads the embedded records and the typed maps of a read" do
    tsx =
      tsx(~S"""
      <ul :pm-read="ferms <- Brew.Fermentation.read">
        <li :for={f <- ferms}>
          {f.name}
          <i :if={f.summary != nil}>{f.summary.readings}</i>
          <i :if={f.totals != nil}>{f.totals.days}</i>
          <span :for={r <- f.readings || []}>
            {r.taken_on}<i :if={r.temperature != nil}>!</i>
            <b :for={c <- r.checks || []}><i :if={c.passed}>{c.note}</i></b>
          </span>
        </li>
      </ul>
      """)

    assert tsx =~
             ~S|fields: ["id", "name", { summary: ["readings"] }, { totals: ["days", "abv"] }, { readings: ["takenOn", "temperature", { checks: ["passed", "note"] }] }]|

    assert tsx =~
             "readings?: { takenOn: string; temperature?: string; checks?: { passed: boolean; note?: string }[] }[]"
  end

  test "an unknown field of an embedded record is an error" do
    assert [message] =
             messages(~S"""
             <ul :pm-read="ferms <- Brew.Fermentation.read">
               <li :for={f <- ferms}><span :for={r <- f.readings || []}>{r.nope}</span></li>
             </ul>
             """)

    assert message =~ "no field `nope`"
  end

  # What a read loads of the rows that a component hands to a slot: the
  # `:let` reads them.
  describe "the loads of rows passed to a component" do
    test "the read's own list: what the `:let` reads" do
      tsx =
        tsx(~S"""
        <div :pm-read="ferms <- Brew.Fermentation.read">
          <PyroManiac.Fixtures.OpenTable rows={ferms}><:col :let={f} label="Name">{f.name}</:col></PyroManiac.Fixtures.OpenTable>
        </div>
        """)

      assert tsx =~ ~S|fields: ["id", "name"],|
    end

    test "an embedded list with a default: what the `:let` and a loop read, no more" do
      tsx =
        tsx(~S"""
        <div :pm-read="ferms <- Brew.Fermentation.read">
          <div :for={f <- ferms}>
            <PyroManiac.Fixtures.OpenTable rows={f.readings || []}><:col :let={r} label="On">{r.taken_on}</:col></PyroManiac.Fixtures.OpenTable>
            <p :for={r <- f.readings || []}><i :if={r.temperature != nil}>!</i></p>
          </div>
        </div>
        """)

      assert tsx =~ ~S|fields: ["id", { readings: ["takenOn", "temperature"] }],|
    end
  end

  # A read with keyset pagination only (Task): the pager turns to the page
  # before or after by the read's keysets; no page links.
  test "a pager of a keyset read turns the pages by keyset" do
    tsx =
      tsx(~S"""
      <ul :pm-read="tasks <- Brew.Task.read page {pager}"><li :for={t <- tasks}>{t.title}</li></ul>
      <PyroManiac.Fixtures.Pager :pm-bind="pager" />
      """)

    assert tsx =~ ~S|keyset: true,|
    assert tsx =~ ~S|page: () => pyroPageOf(pager.value(), true)|
    assert tsx =~ ~S|hasPrevious={pager.hasPrevious()}|
    assert tsx =~ ~S|hasNext={pager.hasNext()}|
    refute tsx =~ "pageHref="
  end

  # `sortable={false}` / `filterable={false}` on a column narrow what the
  # resource exposes: the column does not sort, the FilterBar does not offer it.
  test "a column turns off its sort and its filter" do
    tsx =
      @page
      |> String.replace(
        ~S|<:col :pm-column={:batch_number} label="Batch" :pm-visibility="always" />|,
        ~S|<:col :pm-column={:batch_number} label="Batch" :pm-visibility="always" sortable={false} />|
      )
      |> String.replace(
        ~S|<:col :pm-column={:brew_date} :let={b}>|,
        ~S|<:col :pm-column={:volume_l} filterable={false} /><:col :pm-column={:brew_date} :let={b}>|
      )
      |> tsx()

    refute tsx =~ ~S|"batch_number": "batchNumber"|
    assert tsx =~ ~S|"stage": "stage"|
    refute tsx =~ ~S|"volume_l": { client: "volumeL"|
    assert tsx =~ ~S|"late?": { client: "isLate"|
    refute tsx =~ "filterable"
  end

  test "a column flag other than false is an error" do
    assert [message] =
             messages(batches(~S|<:col :pm-column={:batch_number} sortable={true} />|))

    assert message =~ "only turns off what the resource exposes: `sortable={false}`"
  end

  test "the template checks without errors, and types the values" do
    assert {_nodes, []} = check(@page)

    assert messages(
             ~S|<PyroManiac.Fixtures.Pager :pm-bind="pager" /><p>{pager.page + pager.nope}</p>|
           ) ==
             ["The map has no field `nope`. Its fields are: `page`, `size`, `total`."]
  end

  defp batches(cols),
    do:
      ~s|<PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read">#{cols}</PyroManiac.Fixtures.Grid>|

  # A `:let` that only names the row for `:pm-inline-edit` is not content:
  # the cell still shows the field (Attendance Records showed empty In/Out).
  test "an entry with a :let and no content shows the field" do
    tsx =
      tsx(batches(~S|<:col :pm-column={:notes} :let={b} :pm-inline-edit={update(b)} />|))

    assert tsx =~ ~S|id: "notes"|
    assert tsx =~ ~S|pyroPresenter.present(pyroRow.notes, { type: "string" })|
  end

  # A number column aligns to the end; another column, or one that sets
  # `align`, keeps its own.
  test "a number column is aligned to the end" do
    tsx =
      tsx(
        batches(
          ~S|<:col :pm-column={:volume_l} /><:col :pm-column={:test_count} align={:center} /><:col :pm-column={:notes} />|
        )
      )

    assert tsx =~ ~S|id: "volume_l", label: pyroManiacT("Volume l"), align: "end"|
    assert tsx =~ ~S|align: "center"|
    refute tsx =~ ~r/id: "notes"[^}]*align/
  end

  # The number options of `format/3` on a number column go to its presenter.
  test "a number column takes the digits after the point" do
    tsx =
      tsx(batches(~S|<:col :pm-column={:volume_l} min_fraction={2} max_fraction={2} />|))

    assert tsx =~
             ~S|pyroPresenter.present(pyroRow.volumeL, { type: "integer", maxFraction: 2, minFraction: 2 })|

    refute tsx =~ "min_fraction"

    assert [msg | _] = messages(batches(~S|<:col :pm-column={:notes} min_fraction={2} />|))
    assert msg =~ "`min_fraction` formats a number column; this column is not a number."

    assert [msg | _] =
             messages(
               batches(~S|<:col :pm-column={:volume_l} min_fraction={3} max_fraction={1} />|)
             )

    assert msg =~ "`min_fraction` (3) is more than `max_fraction` (1)."
  end

  describe "errors" do
    test "a FilterBar takes the reads of one resource" do
      assert messages(~S"""
             <PyroManiac.Fixtures.Filter :pm-bind="f" />
             <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
             <PyroManiac.Fixtures.Grid :pm-read="recipes <- Brew.Recipe.read where {f}"><:col :pm-column={:name} /></PyroManiac.Fixtures.Grid>
             """) == [
               "`{f}` filters Batch, but this read is of Recipe. A FilterBar filters the reads of one resource; give this read a FilterBar of its own."
             ]
    end

    test "a search needs a FilterBar with :as, a typed :where, and its own name" do
      assert [msg] =
               messages(
                 ~S|<PyroManiac.Fixtures.Filter><:search name="x" label="X" :pm-where="late? == true" /></PyroManiac.Fixtures.Filter>|
               )

      assert msg =~ "belongs to an entry of a FilterBar with `:pm-bind`"

      bar = fn searches ->
        messages(~s"""
        <PyroManiac.Fixtures.Filter :pm-bind="f">#{searches}</PyroManiac.Fixtures.Filter>
        <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
        """)
      end

      assert bar.(~S|<:search name="x" label="X" :pm-where="contains(nope, {input})" />|) ==
               ["Batch has no public field `nope`."]

      assert bar.(
               ~S|<:search name="x" label="X" :pm-where="brew_date >= {input.from} and contains(batch_number, {input})" />|
             ) ==
               [
                 "A search takes one text (`{input}`) or named inputs (`{input.from}`, `{input.to}`), not both."
               ]

      assert bar.(
               ~S|<:search name="x" label="X" input :pm-where="contains(batch_number, {input})" />|
             ) ==
               ["`:pm-where` with `{input}` sets `input`; remove `input=...`."]

      assert bar.(
               ~S|<:search name="x" label="X" :pm-where="late? == true" /><:search name="x" label="Y" :pm-where="late? == true" />|
             ) == ["Two searches are named `x`; give each its own `name`."]
    end

    test ":pm-column, :pm-selectable and :pm-visibility" do
      assert messages(batches(~S|<:col :pm-column={:nope} />|)) == [
               "Batch has no public field `nope`."
             ]

      assert [msg | _] =
               messages(
                 ~S|<PyroManiac.Fixtures.Grid rows={[]}><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>|
               )

      assert msg =~ "takes its field from the `:pm-read` of its component"

      assert messages(
               ~S|<PyroManiac.Fixtures.Grid :pm-selectable :pm-read="batches <- Brew.Batch.read"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>|
             ) == [
               "`:pm-selectable` binds the selection to the component's `:pm-bind` name; add `:pm-bind=\"table\"`."
             ]

      assert messages(batches(~S|<:col :pm-column={:stage} :pm-visibility="optional" />|)) ==
               [
                 "`:pm-visibility` belongs to a column of a DataTable with `:pm-bind`, which keeps the hidden columns."
               ]
    end

    test "the values that :pm-bind keeps, and server presets" do
      assert messages(~S|<PyroManiac.Fixtures.Pager :pm-bind="pager" page={2} />|) ==
               ["`:pm-bind` keeps the page in `page`; remove `page=...`."]

      assert [msg] =
               messages(
                 ~S|<PyroManiac.Fixtures.Filter :pm-bind="f" :pm-saved-filters="server" />|
               )

      assert msg =~
               "`:pm-saved-filters` is `\"client\"`, or `{:server, Resource}` with the preset resource"

      assert [msg] =
               messages(
                 ~S|<PyroManiac.Fixtures.Filter :pm-bind="f" :pm-saved-filters={{:server, Brew.Batch}} />|
               )

      assert msg =~ "is not a resource with `PyroManiac.FilterPresets`"

      assert [msg] =
               messages(
                 ~S|<PyroManiac.Fixtures.Filter :pm-bind="f" :pm-saved-filters={{:server, Brew.Unsaved}} />|
               )

      assert msg =~ "Unsaved has no RPC action for `for_page`, `create`, `update`, `destroy`"

      assert messages(~S|<PyroManiac.Fixtures.Sorter :pm-bind="s" value={[]} />|) ==
               ["`:pm-bind` keeps the sort and its fields in `value`; remove `value=...`."]
    end
  end

  describe "named inputs ({input.from})" do
    @named ~S"""
    <PyroManiac.Fixtures.Filter :pm-bind="f">
      <:search name="brewed" label="Brewed between" :pm-where="brew_date >= {input.from} and brew_date <= {input.to}" />
      <:search name="bigger" label="Bigger" :pm-where="volume_l >= {input.min}" />
    </PyroManiac.Fixtures.Filter>
    <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
    """

    test "each is a box of the search, typed by its field; the search takes them by name" do
      tsx = tsx(@named)

      assert tsx =~
               ~S|"brewed": (input: Record<string, string>) => (pyroAllOf([{ brewDate: { greaterThanOrEqual: input["from"] } }, { brewDate: { lessThanOrEqual: input["to"] } }]))|

      assert tsx =~
               ~S|"bigger": (input: Record<string, string>) => ({ volumeL: { greaterThanOrEqual: Number(input["min"]) } })|

      assert tsx =~ ~S|inputs: { "brewed": ["from","to"], "bigger": ["min"] },|

      assert tsx =~
               ~S|inputs: [{ name: "from", label: "From", type: "date" }, { name: "to", label: "To", type: "date" }]|

      assert tsx =~ ~S|inputs: [{ name: "min", label: "Min", type: "number" }]|
    end
  end

  describe "conditions (the chips and the condition editor)" do
    @chips ~S"""
    <PyroManiac.Fixtures.ChipFilter :pm-bind="f" />
    <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
    """

    test "the fields of the editor come from the read's expose, labelled and typed" do
      assert {_nodes, []} = check(@chips)
      tsx = tsx(@chips)

      assert tsx =~ ~S|editor: true,|

      assert tsx =~
               ~S|"stage": { client: "stage", kind: "enum", label: pyroManiacT("Stage"), type: "enum", options: [{ value: "planned", label: pyroManiacT("planned") }|

      assert tsx =~
               ~S|"volume_l": { client: "volumeL", kind: "number", label: pyroManiacT("Volume L"), type: "integer", nullable: true }|

      assert tsx =~
               ~S|"late?": { client: "isLate", kind: "boolean", label: pyroManiacT("Late?"), type: "boolean"|

      # A list is no field of the editor; the URL still names it.
      assert tsx =~ ~S|"tags": { client: "tags", kind: "array" }|
    end

    test "the bar opens the editor, and shows a chip of each condition" do
      tsx = tsx(@chips)

      assert tsx =~ ~S|onAdd={f.on().add}|
      assert tsx =~ ~S|onChipEdit={f.on().chipEdit}|
      assert tsx =~ ~S|onChipRemove={f.on().chipRemove}|
      assert tsx =~ ~S|<For each={f.chips()} keyed={(pyroChip) => pyroChip.id}>|

      assert tsx =~
               ~S|<FixtureChip value={pyroChip().id} label={pyroChip().label} editable={pyroChip().editable} />|

      assert tsx =~ ~S|editor={<><PyroManiacFilterEditor editor={f.editor()} /></>}|
      refute tsx =~ "extra="
      assert tsx =~ ~r/import \{[^}]*PyroManiacFilterEditor[^}]*\} from "pyro-maniac-solid";/
    end

    test "with `:pm-search-counts`, the editor counts the values of an enum or a belongs_to field" do
      tsx =
        tsx(~S"""
        <PyroManiac.Fixtures.ChipFilter :pm-bind="f" :pm-search-counts />
        <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
        """)

      assert tsx =~ ~r/facets: \{ action: "\w+", resource: "PyroManiac.Fixtures.Brew.Batch" \}/
      assert tsx =~ ~r/"stage": \{ client: "stage", kind: "enum", [^\n]*group: "stage" \}/
      refute tsx =~ ~r/"volume_l": \{[^\n]*group:/
      refute tsx =~ ~r/"late\?": \{[^\n]*group:/
      refute tsx(@chips) =~ "facets:"
    end

    test "with `:pm-search-counts`, the editor counts the values of a boolean attribute" do
      tsx =
        tsx(~S"""
        <PyroManiac.Fixtures.ChipFilter :pm-bind="f" :pm-search-counts />
        <PyroManiac.Fixtures.Grid :pm-read="tests <- Brew.QualityTest.read where {f}"><:col :pm-column={:kind} /></PyroManiac.Fixtures.Grid>
        """)

      assert tsx =~
               ~r/"passed": \{ client: "passed", kind: "boolean", [^\n]*type: "boolean"[^\n]*group: "passed" \}/
    end

    test "a FilterBar without chips or an editor gets neither" do
      tsx =
        tsx(~S"""
        <PyroManiac.Fixtures.Filter :pm-bind="f" />
        <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
        """)

      refute tsx =~ "editor: true"
      refute tsx =~ "f.chips()"
      refute tsx =~ "PyroManiacFilterEditor"
    end
  end

  describe "a sort menu with :as" do
    @sorted ~S"""
    <PyroManiac.Fixtures.Sorter :pm-bind="s" />
    <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read sort {s}, -batch_number page 25"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
    """

    test "binds the sort text, gives the menu the read's sort fields, and sorts the read" do
      assert {_nodes, []} = check(@sorted)
      assert messages(~S|<PyroManiac.Fixtures.Sorter :pm-bind="s" /><p>{s.nope}</p>|) != []

      tsx = tsx(@sorted)
      assert tsx =~ ~S|const s = pyroCreateSortValue({|

      assert tsx =~
               ~S|{ key: "batch_number", client: "batchNumber", label: pyroManiacT("Batch Number") }|

      refute tsx =~ ~S|key: "id"|
      refute tsx =~ ~S|key: "recipe_id"|
      assert tsx =~ ~S|sort: () => pyroSortInput([s.sortInput(), "-batchNumber"])|
      assert tsx =~ ~S|pyroFollowRead(readL2C27, { resets: [s] });|
      assert tsx =~ ~S|value={s.items()}|
      assert tsx =~ ~S|fields={s.fields()}|
      assert tsx =~ ~S|onChange={s.on().change}|
    end
  end

  describe "a preset menu in the bar" do
    test ":pm-saved-filters wires a component with `list_value :presets` in a slot of the bar" do
      template = ~S"""
      <PyroManiac.Fixtures.ChipFilter :pm-bind="f" :pm-saved-filters="client">
        <:presets><PyroManiac.Fixtures.PresetPicker /></:presets>
      </PyroManiac.Fixtures.ChipFilter>
      <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
      """

      assert {_nodes, []} = check(template)
      tsx = tsx(template)

      assert tsx =~ ~S|presets={f.presets.items()}|
      assert tsx =~ ~S|active={f.presets.active()}|
      assert tsx =~ ~S|changed={f.presets.changed()}|
      assert tsx =~ ~S|canShare={f.presets.canShare()}|

      for event <- ~w(Apply Save Update Rename Share Delete) do
        assert tsx =~ "on#{event}={f.presets.on().#{String.downcase(event)}}"
      end
    end

    test "without :presets, the menu is left alone" do
      tsx =
        tsx(~S"""
        <PyroManiac.Fixtures.ChipFilter :pm-bind="f">
          <:presets><PyroManiac.Fixtures.PresetPicker /></:presets>
        </PyroManiac.Fixtures.ChipFilter>
        <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
        """)

      refute tsx =~ "f.presets"
    end
  end

  describe "server presets" do
    test "name the preset resource; the filter gets the RPC functions of its actions" do
      tsx =
        tsx(~S"""
        <PyroManiac.Fixtures.Filter :pm-bind="f" :pm-saved-filters={{:server, Brew.FilterPreset}} />
        <PyroManiac.Fixtures.Grid :pm-read="batches <- Brew.Batch.read where {f}"><:col :pm-column={:stage} /></PyroManiac.Fixtures.Grid>
        """)

      assert tsx =~ ~S|presets: "server",|
      assert tsx =~ ~S|presetsResource: "PyroManiac.Fixtures.Brew.FilterPreset",|
      assert tsx =~ ~S|read: "filterPresetForPage"|
      assert tsx =~ ~S|create: "createFilterPreset"|
      assert tsx =~ ~S|destroy: "destroyFilterPreset"|
    end

    test "the value: \"client\", or {:server, Resource}" do
      assert messages(~S|<PyroManiac.Fixtures.Filter :pm-bind="f" :pm-saved-filters="client" />|) ==
               []

      assert [msg] =
               messages(
                 ~S|<PyroManiac.Fixtures.Filter :pm-bind="f" :pm-saved-filters={:server} />|
               )

      assert msg =~ "`{:server, Resource}`"
    end
  end
end
