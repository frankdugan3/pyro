defmodule PyroManiac.Template.AshTest do
  # The Ash directives of `~PYRO` (`PyroManiac.Template.Ash`): the syntaxes
  # of `:pm-read`, `:pm-get`, `:pm-to` and `:pm-open-in`, their checks against the
  # fixture resources (`PyroManiac.Fixtures.Brew`), and their Solid
  # lowering.
  use ExUnit.Case, async: true

  alias Pyro.Template.{Component, Element, Parser, Types}
  alias PyroManiac.Fixtures.{BatchPage, Brew}
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.{Query, ReadSyntax}

  @ext [Ash]
  @table "PyroManiac.Fixtures.Table"

  # The template's module aliases `Brew` and `BatchPage`, so `Brew.Batch`
  # and `BatchPage` resolve by them, as in a component.
  defp parse(source), do: Parser.parse(source, extensions: @ext, env: __ENV__)

  test "a source and a link's target resolve by the module's aliases" do
    {:ok, [%Element{ext: [read]}, %Element{ext: [to]}]} =
      parse(~S|<div :pm-read="b <- Brew.Batch.read"></div><a :pm-to="BatchPage(id: {id})">x</a>|)

    assert read.value.source.module == Brew.Batch
    assert to.value.module == BatchPage

    # Without the module's environment (the formatter), as written.
    {:ok, [%Element{ext: [read]}]} =
      Parser.parse(~S|<div :pm-read="b <- Batch.read"></div>|, extensions: @ext)

    assert read.value.source.module == Batch
  end

  defp component(module),
    do: if(Pyro.Component.component?(module), do: Pyro.Component.Info.ir(module))

  defp check(source, props \\ []) do
    {:ok, nodes} = parse(source)

    Types.check(
      nodes,
      Types.standalone_env(props: props, extensions: @ext, component: &component/1)
    )
  end

  defp messages(source, props \\ []) do
    {_nodes, errors} = check(source, props)
    Enum.map(errors, & &1.message)
  end

  defp errors(source, props \\ []) do
    {_nodes, errors} = check(source, props)
    errors
  end

  defp tsx(source, props) do
    {nodes, []} = check(source, props)
    Pyro.Emitter.Solid.template_tsx(nodes, props: props, extensions: @ext)
  end

  describe "the syntax of `:pm-read`" do
    # An enum's values may be capitalized (`:Pending`), as Elixir's atoms.
    test "an atom may start with a capital letter" do
      {:ok, [%Element{ext: [d]}]} =
        parse(~S|<div :pm-read="bs <- Brew.Batch.read where stage == :Pending"></div>|)

      assert {:cmp, :==, %{names: [:stage]}, {:lit, :atom, :Pending, ":Pending", _}} =
               d.value.where
    end

    test "the clauses: source, where, sort and page" do
      {:ok, [%Element{ext: [d]} | _]} =
        parse(~S"""
        <div :pm-read="
          batches <- Brew.Batch.by_recipe({r.id})
            where stage != :dumped and (volume_l >= 10 or not is_nil(notes)) and {f}
            sort {s}, -batch_number nils last, brew_date
            page {pager}
        "></div>
        """)

      assert %Query{kind: :read, name: :batches, at: %{line: 2, column: 3}} = q = d.value

      assert %{
               type: :action,
               alias: ["Brew", "Batch"],
               action: :by_recipe,
               args: [{nil, {:hole, r, _}}]
             } = q.source

      assert {r.source, r.line, r.column} == {"r.id", 2, 36}

      assert {:and,
              [
                {:cmp, :!=, %{names: [:stage]}, {:lit, :atom, :dumped, ":dumped", _}},
                {:or,
                 [
                   {:cmp, :>=, %{names: [:volume_l]}, {:lit, :integer, 10, _, _}},
                   {:not, {:call, :is_nil, %{names: [:notes]}, nil, _}}
                 ]},
                {:filter, %{source: "f"}, %{line: 3, column: 74}}
              ]} = q.where

      assert [
               {:hole, %{source: "s"}, _},
               {:field, %{names: [:batch_number]}, :desc, :last},
               {:field, %{names: [:brew_date]}, :asc, nil}
             ] =
               q.sort

      assert {:hole, %{source: "pager"}, _} = q.page
    end

    test "a relationship source, literals and lists" do
      {:ok, [%Element{ext: [d]}]} =
        parse(
          ~S|<div :pm-read="t <- {b}.quality_tests where kind in ['ph', 'abv'] and brew_date > ~D[2026-12-01] and volume_l < -1.5 limit 5"></div>|
        )

      assert %{type: :relationship, relationship: :quality_tests, subject: %{source: "b"}} =
               d.value.source

      assert {:and,
              [
                {:in, _, {:list, [{:lit, :string, "ph", _, _}, {:lit, :string, "abv", _, _}], _},
                 false},
                {:cmp, :>, _, {:lit, :date, "2026-12-01", "~D[2026-12-01]", _}},
                {:cmp, :<, _, {:lit, :float, -1.5, "-1.5", _}}
              ]} = d.value.where

      assert {:limit, 5, _} = d.value.page
    end

    test "errors point at their character" do
      cases = [
        {~S|<b :pm-read="Batch.read">x</b>|, 1, 14,
         "A read starts with its name: `batches <- Batch.read`."},
        {~S|<b :pm-read="b <- Batch">x</b>|, 1, 19,
         "The source names a read action of the resource: `Batch.read`."},
        {~S|<b :pm-read="b <- Batch.read where like(name, 'x')">x</b>|, 1, 36,
         "`like` is not a function of `where`, which has `is_nil`, `contains`, `string_starts_with`, `string_ends_with`, `has`. A calculation on the resource computes anything else."},
        {~S|<b :pm-read="b <- Batch.read where a = 1">x</b>|, 1, 38,
         "`=` is not part of the query syntax."},
        {~S|<b :pm-read="b <- Batch.read sort a where b">x</b>|, 1, 37,
         "`where` comes before the clauses after it. A read takes `where`, `sort`, `page` or `limit`, and `load`, in that order, after its source."},
        {~S|<b :pm-read="b <- Batch.read load notes where a == 1">x</b>|, 1, 41,
         "`where` comes before the clauses after it. A read takes `where`, `sort`, `page` or `limit`, and `load`, in that order, after its source."},
        {~S|<b :pm-read="b <- Batch.read load">x</b>|, 1, 30,
         "`load` needs a field: `load recipe.name, notes`."},
        {~S|<b :pm-read="b <- Batch.read page 2 limit 3">x</b>|, 1, 37,
         "`limit` is given twice (with `page` or `limit`)."},
        {~S|<b :pm-read="b <- Batch.read limit 0">x</b>|, 1, 36,
         "A size is a whole number above 0."},
        {~S|<b :pm-read="b <- Batch.read where (a == 1">x</b>|, 1, 36,
         "This `(` has no matching `)`."},
        {~S|<b :pm-read="b <- Batch.read where name == 'x">x</b>|, 1, 44,
         "This string has no closing quote."},
        {~S|<b :pm-get="b <- Batch.read where id == {id} sort a">x</b>|, 1, 46,
         "`:pm-get` reads one record: it takes no `sort`."},
        {"<b :pm-read=\"\n  b <- Batch.read\n    where\n\">x</b>", 3, 5,
         "`where` needs a condition."}
      ]

      for {source, line, column, message} <- cases do
        assert {:error, [error]} = parse(source), source
        assert error == %{line: line, column: column, message: message}, source
      end
    end

    test "format: one short line, or a clause per line" do
      source = ~S"""
      <div :pm-read="b <- Batch.late()   limit 5" />
      <div :pm-read="batches <- Batch.read where stage != :dumped and ( volume_l >= 10 or brew_date == nil) and {f}   sort {s},-batch_number nils last page {pager}" />
      """

      formatted = ~S"""
      <div :pm-read="b <- Batch.late limit 5" />
      <div :pm-read="
        batches <- Batch.read
          where stage != :dumped and (volume_l >= 10 or brew_date == nil) and {f}
          sort {s}, -batch_number nils last
          page {pager}
      " />
      """

      assert Pyro.Formatter.Template.format(source, template_extensions: @ext) == formatted
      assert Pyro.Formatter.Template.format(formatted, template_extensions: @ext) == formatted
    end

    test "load: paths after the other clauses, in a read and a get" do
      {:ok, [%Element{ext: [read]}, _, %Element{ext: [get]} | _]} =
        parse(~S"""
        <div :pm-read="bs <- Brew.Batch.read where stage == :planned limit 3 load recipe.name, notes"></div>
        <div :pm-get="b <- Brew.Batch.read where id == {id} load brewer"></div>
        """)

      assert [%{names: [:recipe, :name]}, %{names: [:notes]}] = read.value.load
      assert [%{names: [:brewer]}] = get.value.load

      source = ~S|<div :pm-read="bs <- Batch.read   load recipe.name,notes" />|
      formatted = ~S|<div :pm-read="bs <- Batch.read load recipe.name, notes" />|

      assert Pyro.Formatter.Template.format(source, template_extensions: @ext) == formatted
      assert Pyro.Formatter.Template.format(formatted, template_extensions: @ext) == formatted
    end

    test "highlight: scopes by byte range, and it never fails" do
      text = "b <- Batch.late(r: {x}) where stage in [:a, 1] and is_nil(notes) sort -name"

      scoped =
        for {a, b, scope} <- ReadSyntax.highlight(text), do: {binary_part(text, a, b - a), scope}

      assert scoped == [
               {"b", "variable"},
               {"<-", "operator"},
               {"Batch", "type"},
               {".", "punctuation.delimiter"},
               {"late", "function"},
               {"(", "punctuation.delimiter"},
               {"r:", "property"},
               {")", "punctuation.delimiter"},
               {"where", "keyword"},
               {"stage", "property"},
               {"in", "keyword"},
               {"[", "punctuation.delimiter"},
               {":a", "constant"},
               {",", "punctuation.delimiter"},
               {"1", "number"},
               {"]", "punctuation.delimiter"},
               {"and", "keyword"},
               {"is_nil", "function"},
               {"(", "punctuation.delimiter"},
               {"notes", "property"},
               {")", "punctuation.delimiter"},
               {"sort", "keyword"},
               {"-", "operator"},
               {"name", "property"}
             ]

      for broken <- ["b <- 'open", "{unclosed", "~D[", "== = ! @ #", ""],
          do: assert(is_list(ReadSyntax.highlight(broken)))
    end
  end

  describe "the syntax of `:pm-to` and `:pm-open-in`" do
    test "parse, format and errors" do
      {:ok, [%Element{ext: [to, open]}]} =
        parse(
          ~S|<a :pm-to="BatchPage(id: {b.id}) with f.stage == :planned and f.recipe_id == {r}" :pm-open-in="modal">x</a>|
        )

      assert %Ash.To{target: ["BatchPage"], params: [id: {:hole, %{source: "b.id"}, _}]} =
               to.value

      assert {:and, [{:cmp, :==, %{names: [:f, :stage]}, _}, _]} = to.value.with
      assert open.value == :modal

      assert Pyro.Formatter.Template.format(
               ~S|<a :pm-to="Page( id: {b.id} )  with f.x == 1">x</a>|,
               template_extensions: @ext
             ) ==
               ~S|<a :pm-to="Page(id: {b.id}) with f.x == 1">x</a>|

      assert {:error,
              [
                %{
                  line: 1,
                  column: 30,
                  message: "`:pm-open-in` is `page`, `modal` or `drawer`, not `popup`."
                }
              ]} =
               parse(~S|<a :pm-to="P" :pm-open-in="  popup">x</a>|)

      assert {:error, [%{line: 1, column: 14, message: "A route param is named: `id: {b.id}`."}]} =
               parse(~S|<a :pm-to="P({b.id})">x</a>|)
    end
  end

  describe "checking" do
    test "a read on a component fills its collection, and its item slots get the records" do
      {[%Component{attrs: [rows], slots: [row]}], []} =
        check(
          ~s|<#{@table} :pm-read="b <- Brew.Batch.read"><:row :let={b}>{b.recipe.name}</:row></#{@table}>|
        )

      assert rows.name == "rows"
      assert {:field, {:list, {:map, _}}, {:param, _, :read_l1_c28}, :rows} = rows.value.typed
      assert [%{typed: {:field, :string, _, :name}}] = row.children
    end

    test "the read's name is its state in the whole template, unless another read takes it" do
      assert [] =
               messages(
                 ~s|<p>{batches.count}</p><#{@table} :pm-read="batches <- Brew.Batch.read page 25" />|
               )

      assert ["`b` is not a prop of the component."] =
               messages(
                 ~s|<p>{b.count}</p><#{@table} :pm-read="b <- Brew.Batch.read" /><#{@table} :pm-read="b <- Brew.Batch.late" />|
               )
    end

    test "a read on an element binds the list, a get the record, for the subtree" do
      assert [] =
               messages(
                 ~S"""
                 <div :pm-get="batch <- Brew.Batch.read where id == {id}">
                   <h1>{batch.batch_number}</h1>
                   <ul :pm-read="tests <- {batch}.quality_tests"><li :for={t <- tests}>{t.kind}</li></ul>
                 </div>
                 """,
                 id: :id
               )

      assert ["`batch` is not a prop of the component."] =
               messages(
                 ~S|<div :pm-get="batch <- Brew.Batch.read where id == {id}"></div><p>{batch.notes}</p>|,
                 id: :id
               )
    end

    # A many-to-many: the destination's read filters by the relationship
    # back to the record (`Recipe.tasters`).
    test "a read of a many-to-many relationship" do
      out =
        tsx(
          ~S|<div :pm-get="t <- PyroManiac.Fixtures.Brew.Taster.read where id == {id}"><PyroManiac.Fixtures.Box :pm-read="rs <- {t}.recipes"><p :for={r <- rs}>{r.name}</p></PyroManiac.Fixtures.Box></div>|,
          id: :id
        )

      assert Enum.any?(out.setup, &(&1 =~ ~s|action: "listRecipes"|))
      assert Enum.any?(out.setup, &(&1 =~ "filter: () => pyroAllOf([{ tasters: { id: { eq: "))
    end

    # The rows of a relationship read are records of its destination, which
    # the column edits with the destination's update.
    test "inline edit on the rows of a relationship read" do
      out =
        tsx(
          ~S|<div :pm-get="r <- Brew.Recipe.read where id == {id}"><PyroManiac.Fixtures.Grid :pm-read="bs <- {r}.batches"><:col :pm-column={:notes} :let={b} :pm-inline-edit={update(b)} /></PyroManiac.Fixtures.Grid></div>|,
          id: :id
        )

      assert Enum.any?(
               out.setup,
               &(&1 =~
                   ~s|"notes": { resource: "PyroManiac.Fixtures.Brew.Batch", action: "update", rpc: "updateBatch"|)
             )
    end

    # A list of enum values: the cell edits it with a multi-select (kind
    # `list`, the enum's options).
    test "inline edit of a list of enum values" do
      out =
        tsx(
          ~S|<PyroManiac.Fixtures.Grid :pm-read="ss <- Brew.Supplier.read"><:col :pm-column={:grades} :let={s} :pm-inline-edit={update(s)} /></PyroManiac.Fixtures.Grid>|,
          []
        )

      assert Enum.any?(
               out.setup,
               &(&1 =~
                   ~s|"grades": { resource: "PyroManiac.Fixtures.Brew.Supplier", action: "update"|)
             )

      assert Enum.any?(out.setup, &(&1 =~ ~s|"kind":"list"|))
      assert Enum.any?(out.setup, &(&1 =~ ~s|{"label":"Malt","value":"malt"}|))
    end

    # `Taster has_one :card`: a card's `taster_id` is unique through the
    # relationship, so a get may read by it.
    test "a get by the key of a has_one" do
      assert messages(
               ~S|<div :pm-get="c <- PyroManiac.Fixtures.Brew.TasterCard.read where taster_id == {id}" />|,
               id: :id
             ) == []
    end

    test "the source: resources, actions and the surface" do
      cases = [
        {~S|<div :pm-read="b <- Batch.read" />|,
         "`Batch` is not an Ash resource. Alias it in the module (`alias MyApp.Production.Batch`), or write its module."},
        {~S|<div :pm-read="b <- Brew.Nope.read" />|,
         "`Brew.Nope` is PyroManiac.Fixtures.Brew.Nope, which is not an Ash resource."},
        {~S|<div :pm-read="b <- Brew.Batch.nope" />|,
         "Batch has no action :nope; its read actions: :read, :late, :list, :by_recipe, :hidden."},
        {~S|<div :pm-read="b <- Brew.Batch.lat" />|,
         "Batch has no action :lat; did you mean :late?"},
        {~S|<div :pm-read="b <- Brew.Batch.hidden" />|,
         "`hidden` of Batch is not exposed to the browser. Add `expose :hidden` to its `pyro_maniac` section."},
        {~S|<div :pm-get="b <- Brew.Batch.read where batch_number == 'x'" />|,
         "A `:pm-get` reads one record: its `where` sets the primary key or an identity of Batch with `==` (`id`): `batch <- Batch.read where id == {...}`."},
        {~S|<div :pm-read="b <- Brew.Batch.by_recipe" />|,
         "`Batch.by_recipe` needs its argument `recipe_id`: `Batch.by_recipe(recipe_id: {...})`."},
        {~S|<div :pm-read="b <- Brew.Batch.by_recipe(recipe: {id})" />|,
         "`by_recipe` of Batch has no argument `recipe`."},
        {~S|<div :pm-read="b <- Brew.Batch.by_recipe({n})" />|,
         "`{n}` is integer, but the field is an id."},
        {~S|<div :pm-read="b <- {n}.tests" />|,
         "`{n}` is not a record of a resource, whose relationship a read can follow."},
        {~S|<div :pm-get="b <- {n}.tests" />|,
         "`:pm-get` reads one record of a read action: `batch <- Batch.read where id == {id}`. A record's to-one relationship is a field: `{b.recipe}`."}
      ]

      for {source, message} <- cases do
        assert messages(source, id: :id, n: :integer) == [message], source
      end
    end

    test "a relationship read follows a to-many relationship of a record" do
      source = fn rel ->
        ~s|<div :pm-get="b <- Brew.Batch.read where id == {id}"><p :pm-read="x <- {b}.#{rel}"></p></div>|
      end

      assert [] = messages(source.("quality_tests"), id: :id)
      assert ["Batch has no public relationship `nope`."] = messages(source.("nope"), id: :id)

      assert ["`recipe` is one record, not a list to read; read it as a field: `{b.recipe}`."] =
               messages(source.("recipe"), id: :id)
    end

    test "where: fields, the surface, operators and values" do
      read = fn where -> ~s|<div :pm-read="b <- Brew.Batch.read where #{where}" />| end

      props = [
        n: :integer,
        s: :string,
        st: {:enum, [:planned, :nope]},
        f: {:map, [x: :string]},
        ids: {:list, :id}
      ]

      cases = [
        {"stage == :planned and recipe.style in [:ipa] and has(tags, 'x') and contains(batch_number, {s})",
         nil},
        {"volume_l > {n} and test_count >= 1 and late? and {f} and recipe.id in {ids}", nil},
        {"stagee == :planned", "Batch has no public field `stagee`. Did you mean `stage`?"},
        {"notes == 'x'",
         "Batch does not expose `notes` to filter `read`. Add it to the resource: `expose :read, filter: [:batch_number, :stage, :brew_date, :volume_l, :late?, :tags, :test_count, :notes, recipe: [:id, :name, :style], brewer: [:id, :name, :active]]`."},
        {"recipe == 1",
         "`recipe` is a relationship of Batch; compare one of its fields: `recipe.id`."},
        {"stage < :planned",
         "`<` compares numbers, dates and text; `stage` is one of :planned, :brewing, :fermenting, :complete, :dumped. A calculation on the resource can compute what to compare."},
        {"stage == :nope",
         "`:nope` is not one of :planned, :brewing, :fermenting, :complete, :dumped."},
        {"stage == {st}",
         "`{st}` is one of :planned, :nope, but the field is one of :planned, :brewing, :fermenting, :complete, :dumped."},
        {"volume_l == 'x'", "`'x'` is not a number."},
        {"volume_l > nil", "`nil` compares with `==` or `!=` (or `is_nil(volume_l)`)."},
        {"contains(volume_l, 'x')", "`contains` takes a text field; `volume_l` is a number."},
        {"stage",
         "`stage` is one of :planned, :brewing, :fermenting, :complete, :dumped, not a boolean; compare it: `stage == ...`."},
        {"{n}",
         "`{n}` alone in `where` is a filter of Batch, such as a FilterBar's value; this is integer. Compare a field with it: `field == {n}`."},
        {"stage in {n}", "`in` takes a list; `{n}` is integer."}
      ]

      for {where, message} <- cases do
        assert messages(read.(where), props) == List.wrap(message), where
      end
    end

    test "sort and page follow the action" do
      cases = [
        {~S|b <- Brew.Batch.read sort {s}, -brew_date nils first page {pager}|, nil},
        {~S|b <- Brew.Batch.read sort notes|,
         "Batch does not expose `notes` to sort `read`. Add it to the resource: `expose :read, sort: [:batch_number, :brew_date, :stage, :volume_l, :notes]`."},
        {~S|b <- Brew.Batch.read sort recipe.name|,
         "A read sorts by the resource's own fields; `recipe.name` is a path. A calculation on the resource can bring it in."},
        {~S|b <- Brew.Batch.read sort {n}|,
         "A sort `{n}` is a sort text (`\"-brew_date\"`) or a list of them; this is integer."},
        {~S|b <- Brew.Batch.list page 25|,
         "`list` of Batch has no pagination, so it takes no `page`. Add `pagination offset?: true, required?: false` to the action."},
        {~S|b <- Brew.Batch.list page {pager}|,
         "`list` of Batch has no pagination, so it takes no `page {...}`. Add `pagination offset?: true, required?: false` to the action."},
        {~S|b <- Brew.Batch.list limit 5|,
         "`list` of Batch has no pagination, so it takes no `limit`. Add `pagination offset?: true, required?: false` to the action."},
        {~S|b <- Brew.Batch.read page {n}|,
         "A page `{n}` is a Pagination's value, a map with a `size` and a `page`; this is integer."}
      ]

      props = [
        s: {:optional, :string},
        n: :integer,
        pager: {:map, [page: :integer, size: :integer]}
      ]

      for {read, message} <- cases do
        assert messages(~s|<div :pm-read="#{read}" />|, props) == List.wrap(message), read
      end
    end

    test "a read on a component without a collection binds its records for the subtree; a collection is not filled twice" do
      assert [] =
               messages(
                 ~S|<PyroManiac.Fixtures.Box :pm-read="bs <- Brew.Batch.read"><p :for={b <- bs}>{b.batch_number}</p></PyroManiac.Fixtures.Box>|
               )

      assert messages(~s|<#{@table} rows={[]} :pm-read="b <- Brew.Batch.read" />|) == [
               "`:pm-read` fills `rows` of Table; remove `rows=...`."
             ]
    end

    test "errors are at the directive's character" do
      assert [%{line: 2, column: 30}] =
               errors(~S"""
               <div :pm-read="
                 b <- Brew.Batch.read where notes == 'x'
               " />
               """)
    end

    test "links: the target, its route params, and where `:pm-to` goes" do
      page = "PyroManiac.Fixtures.BatchPage"

      cases = [
        {~s|<a :pm-to="#{page}(id: {id}) with f.stage == :planned" :pm-open-in="drawer">x</a>|,
         nil},
        {~s|<PyroManiac.Fixtures.Link :pm-to="#{page}(id: {id})">x</PyroManiac.Fixtures.Link>|,
         nil},
        {~s|<a :pm-to="BatchPage(id: {id})">x</a>|, nil},
        {~s|<a :pm-to="Nope(id: {id})">x</a>|,
         "`Nope` is not a module. Alias it in the module (`alias MyAppWeb.Nope`), or write its module."},
        {~s|<PyroManiac.Fixtures.Box :pm-to="BatchPage(id: {id})">x</PyroManiac.Fixtures.Box>|,
         "Box declares no `navigation`, which `:pm-to` fills. Use a component that declares it (a Link, a LinkButton), or an `<a>`."},
        {~s|<a :pm-to="PyroManiac.Fixtures.Box">x</a>|,
         "PyroManiac.Fixtures.Box has no route (`route/0`), so a link cannot open it."},
        {~s|<a :pm-to="#{page}">x</a>|,
         "The route of #{page}, `/batches/:id`, needs `id`: `#{page}(id: {...})`."},
        {~s|<a :pm-to="#{page}(id: {id}, x: {id})">x</a>|,
         "The route of #{page}, `/batches/:id`, has no param `x`."},
        {~s|<a :pm-to="#{page}(id: {id}) with stage == :a">x</a>|,
         "A link's `with` sets the target's values: `f.field == {value}` or `f.field in [...]` (`f` the `:pm-bind` name of the target's component), joined by `and`."},
        {~s|<a :pm-to="#{page}(id: {id}) with f.stage != :a">x</a>|,
         "A link's `with` writes the target's values in its URL, which has only `f.field == {value}` or `f.field in [...]` (`f` the `:pm-bind` name of the target's component), joined by `and`; `f.stage != ...` is not one. Filter the target's read itself, or give the target a search for it."},
        {~s|<a :pm-to="#{page}(id: {id}) with f.stage not in [:a]">x</a>|,
         "A link's `with` writes the target's values in its URL, which has only `f.field == {value}` or `f.field in [...]` (`f` the `:pm-bind` name of the target's component), joined by `and`; `not in` is not one."},
        {~s|<a :pm-to="#{page}(id: {id}) with f.recipe.id == {id}">x</a>|,
         "A link's `with` sets one field of a value of the target, `f.field`; `f.recipe.id` is a path. Use the field of the key, such as `f.recipe_id`."},
        {~s|<a :pm-to="#{page}(id: {id}) with f.stage == nil">x</a>|,
         "A link's `with` cannot set `f.stage` to nil: a URL has no nil. Leave the condition out."},
        {~s|<div :pm-to="#{page}(id: {id})">x</div>|,
         "`<div>` does not navigate, so `:pm-to` has nothing to fill. Put `:pm-to` on an `<a>`, or on a component that declares `navigation` (a Link)."},
        {~s|<a href="/" :pm-to="#{page}(id: {id})">x</a>|,
         "`:pm-to` fills `href`; remove `href=...`."},
        {~s|<a :pm-open-in="modal">x</a>|,
         "`:pm-open-in` says where `:pm-to` or `:pm-run` opens its target; this node has neither."}
      ]

      for {source, message} <- cases do
        assert messages(source, id: :id) == List.wrap(message), source
      end
    end

    # A boolean calculation with arguments: Ash's `{ calc: { input: {...}, eq: true } }`.
    test "a condition calls a calculation with arguments" do
      read =
        &~s|<div :pm-read="ts <- PyroManiac.Fixtures.Brew.Taster.read where #{&1}"><p :for={t <- ts}>{t.first_name}</p></div>|

      assert ~s|  filter: () => pyroAllOf([{ isNamed: { input: { first: pyroProps.name }, eq: true } }]),| in tsx(
               read.("named?(first: {name})"),
               name: :string
             ).setup

      assert [
               "`named?` has no argument `last`; its arguments: `first`.",
               "`named?(...)` needs its argument `first`." | _
             ] = messages(read.("named?(last: 'x')"))

      assert [
               "`full_name(...)` calls a calculation of Taster with arguments, and `full_name` is not one."
               | _
             ] =
               messages(read.("full_name(x: 'y')"))
    end

    # A list field compares with `[]`: AshTypescript's `eq: []`.
    test "a list field compares with the empty list" do
      read =
        &~s|<div :pm-read="bs <- Brew.Batch.read where #{&1}"><p :for={b <- bs}>{b.batch_number}</p></div>|

      assert ~s|  filter: () => pyroAllOf([{ tags: { eq: [] } }]),| in tsx(
               read.("tags == []"),
               []
             ).setup

      assert ~s|  filter: () => pyroAllOf([{ tags: { notEq: [] } }]),| in tsx(
               read.("tags != []"),
               []
             ).setup

      assert [
               "A list field compares with `[]` only (`tags == []`); a calculation on the resource can test its items."
               | _
             ] = messages(read.("tags == ['a']"))
    end

    # A route module of the server (`use PyroManiac.ServerRoute`): the link
    # checks its params, fills its path, and loads it in full.
    test "a link to a route module of the server" do
      dash = "PyroManiac.Fixtures.BatchDashboard"

      assert messages(~s|<a :pm-to="#{dash}">x</a>|) ==
               [
                 "The route of #{dash}, `/batches/:id/dashboard`, needs `id`: `#{dash}(id: {...})`."
               ]

      assert messages(~s|<a :pm-to="#{dash}(id: {id})" :pm-open-in="modal">x</a>|, id: :id) ==
               ["`:pm-open-in` opens a page of the app; `#{dash}` is a route of the server."]

      link = tsx(~s|<a :pm-to="#{dash}(id: {id})">x</a>|, id: :id)
      assert ~s|pyroManiacServerRoute("/batches/:id/dashboard");| in link.setup

      assert link.jsx =~
               ~s|href={pyroManiacHref("{\\"open\\":\\"page\\",\\"params\\":{\\"id\\":{\\"$\\":0}},\\"route\\":\\"/batches/:id/dashboard\\",\\"with\\":[]}", pyroProps.id)}|

      button =
        tsx(
          ~s|<PyroManiac.Fixtures.Button :pm-to="#{dash}(id: {id})">Open</PyroManiac.Fixtures.Button>|,
          id: :id
        )

      assert button.jsx =~ "pyroManiacGoServerHref("
      assert Enum.any?(button.imports, &(&1 =~ "pyroManiacGoServerHref"))
    end

    test "a link's `with` names a FilterBar of the target, and fields that its reads filter by" do
      page = "PyroManiac.Fixtures.AppBatchList"

      cases = [
        {~s|<a :pm-to="#{page} with f.stage == :planned and f.batch_number in [{st}]">x</a>|,
         nil},
        {~s|<a :pm-to="#{page} with g.stage == :planned">x</a>|,
         "AppBatchList names its components' values with `:pm-bind`: `f`; `g` is not one."},
        {~s|<a :pm-to="#{page} with f.notes == {st}">x</a>|, :not_exposed},
        {~s|<a :pm-to="#{page} with f.stage == {id}">x</a>|, :error},
        {~s|<a :pm-to="#{page} with f.stage == :nope">x</a>|, :error}
      ]

      for {source, message} <- cases do
        case message do
          :error ->
            assert [_] = messages(source, id: :id, st: :string), source

          :not_exposed ->
            assert [m] = messages(source, id: :id, st: :string), source
            assert m =~ "Batch does not expose `notes` to filter `read`."

          _ ->
            assert messages(source, id: :id, st: :string) == List.wrap(message), source
        end
      end
    end
  end

  describe "lowering to Solid" do
    test "a read on a component: the hook, the fields that the template reads, filter, sort and page" do
      out =
        tsx(
          ~S"""
          <PyroManiac.Fixtures.Table :pm-read="
            batches <- Brew.Batch.read
              where stage != :dumped and recipe.style in [:ipa, :stout] and late? and {f}
              sort {s}, -batch_number nils last, brew_date nils first
              page {pager}
          ">
            <:row :let={b}>{b.batch_number} {b.recipe.name} <span :for={t <- b.quality_tests}>{t.kind}</span></:row>
          </PyroManiac.Fixtures.Table>
          <PyroManiac.Fixtures.Box total={batches.count} />
          """,
          f: {:optional, {:map, [stage: {:optional, :string}]}},
          s: {:optional, :string},
          pager: {:map, [page: :integer, size: :integer]}
        )

      assert out.imports == [
               ~s(import { For } from "solid-js";),
               ~s(import { FixtureBox, FixtureTable } from "@pyro/solid";),
               ~s(import { createRead as pyroCreateRead, allOf as pyroAllOf, sortInput as pyroSortInput, pageOf as pyroPageOf } from "pyro-maniac-solid";)
             ]

      assert out.setup == [
               "const readL1C28 = pyroCreateRead<{ id: string; batchNumber: string; version: number; recipe: { id: string; name: string }; qualityTests: { id: string; kind: string }[] }>({",
               ~s(  action: "listBatches",),
               ~s(  resource: "PyroManiac.Fixtures.Brew.Batch",),
               ~s(  fields: ["id", "batchNumber", { recipe: ["id", "name"] }, { qualityTests: ["id", "kind"] }, "version"],),
               ~s|  filter: () => pyroAllOf([pyroAllOf([{ stage: { notEq: "dumped" } }, { recipe: { style: { in: ["ipa", "stout"] } } }, { isLate: { eq: true } }, pyroProps.f])]),|,
               ~s|  sort: () => pyroSortInput([pyroProps.s, "--batchNumber", "++brewDate"]),|,
               "  page: () => pyroPageOf(pyroProps.pager, true),",
               "});",
               "const readL1C28State = () => readL1C28;"
             ]

      assert out.jsx =~ "rows={readL1C28.rows}"
      assert out.jsx =~ "total={readL1C28State().count}"
    end

    test "a get and a read of its relationship: the record waits, the read waits for it" do
      out =
        tsx(
          ~S"""
          <div :pm-get="batch <- Brew.Batch.read where id == {id}">
            <h1>{batch.batch_number}</h1>
            <ul :pm-read="tests <- {batch}.quality_tests where passed == false"><li :for={t <- tests}>{t.kind}</li></ul>
          </div>
          """,
          id: :id
        )

      assert out.setup == [
               "const getL1C6 = pyroCreateGet<{ id: string; batchNumber: string; version: number }>({",
               ~s(  action: "listBatches",),
               ~s(  resource: "PyroManiac.Fixtures.Brew.Batch",),
               ~s(  fields: ["id", "batchNumber", "version"],),
               "  filter: () => pyroAllOf([{ id: { eq: pyroProps.id } }]),",
               "  page: () => ({ limit: 1 }),",
               "});",
               "const batch = pyroRecordOf(getL1C6);",
               "const readL3C7 = pyroCreateRead<{ id: string; kind: string }>({",
               ~s(  action: "listQualityTests",),
               ~s(  resource: "PyroManiac.Fixtures.Brew.QualityTest",),
               ~s(  fields: ["id", "kind"],),
               "  filter: () => pyroAllOf([{ batchId: { eq: batch.id } }, { passed: { eq: false } }]),",
               "  enabled: () => batch.id !== undefined,",
               "});",
               "const tests = pyroRowsOf(readL3C7);"
             ]

      assert out.jsx =~ "<Show when={getL1C6.found}>"
      assert out.jsx =~ "<For each={tests}>"
    end

    test "arguments are the action's input; `limit` is a page" do
      out =
        tsx(
          ~S|<div :pm-read="b <- Brew.Batch.by_recipe(recipe_id: {r}) limit 3"></div>|,
          r: {:optional, :id}
        )

      assert "  input: () => ({ recipeId: pyroProps.r })," in out.setup
      assert "  enabled: () => pyroProps.r !== undefined," in out.setup
      assert "  page: () => ({ limit: 3 })," in out.setup
    end

    test "a link: the URL of its target, with its values" do
      out =
        tsx(
          ~S|<PyroManiac.Fixtures.Link :pm-to="PyroManiac.Fixtures.BatchPage(id: {id}) with f.stage in [:planned, {st}]" :pm-open-in="modal">x</PyroManiac.Fixtures.Link>|,
          id: :id,
          st: :string
        )

      assert out.imports == [
               ~s(import { FixtureLink } from "@pyro/solid";),
               ~s(import { pyroManiacHref } from "pyro-maniac-solid";)
             ]

      # `modal` stacks the target over the page (`layer=`).
      spec =
        Jason.encode!(%{
          "open" => "modal",
          "params" => %{"id" => %{"$" => 0}},
          "route" => "/batches/:id",
          "with" => [["f", "stage", "in", ["planned", %{"$" => 1}]]]
        })

      assert out.jsx =~
               "href={pyroManiacHref(#{Jason.encode!(spec)}, pyroProps.id, pyroProps.st)}"
    end

    test "a `:let` or a `:for` variable may not have the name of a read or a get" do
      e =
        assert_raise Spark.Error.DslError, fn ->
          tsx(
            ~s|<#{@table} :pm-read="b <- Brew.Batch.read"><:row :let={b}>{b.batch_number}</:row></#{@table}>|,
            []
          )
        end

      assert e.message =~ "`b` names a read and the `:let` of `<:row>`."
      assert e.message =~ "give each its own name."

      e =
        assert_raise Spark.Error.DslError, fn ->
          tsx(
            ~s|<div :pm-read="t <- Brew.Batch.read"><p :for={t <- [1, 2]}>{t}</p></div>|,
            []
          )
        end

      assert e.message =~ "`t` names a read and the variable of a `:for`."
    end

    test "a layer opened from a row names the read, for Previous and Next" do
      out =
        tsx(
          ~s|<#{@table} :pm-read="bs <- Brew.Batch.read limit 5"><:row :let={b}><PyroManiac.Fixtures.Link :pm-to="PyroManiac.Fixtures.BatchPage(id: {b.id})" :pm-open-in="drawer">{b.batch_number}</PyroManiac.Fixtures.Link></:row></#{@table}>|,
          []
        )

      assert ~s(  list: "template:bs",) in out.setup

      spec =
        Jason.encode!(%{
          "from" => %{"$" => 1},
          "open" => "drawer",
          "params" => %{"id" => %{"$" => 0}},
          "route" => "/batches/:id",
          "with" => []
        })

      assert out.jsx =~ "href={pyroManiacHref(#{Jason.encode!(spec)}, b.id, readL1C28)}"

      # A link to a page is not a list's layer.
      out =
        tsx(
          ~s|<#{@table} :pm-read="bs <- Brew.Batch.read limit 5"><:row :let={b}><PyroManiac.Fixtures.Link :pm-to="PyroManiac.Fixtures.BatchPage(id: {b.id})">{b.batch_number}</PyroManiac.Fixtures.Link></:row></#{@table}>|,
          []
        )

      refute Enum.any?(out.setup, &(&1 =~ "list:"))
      refute out.jsx =~ ~s(\\"from\\")
    end

    test "`:pm-bind` keeps a tab in the URL, and a read in a closed tab waits for it to open" do
      out =
        tsx(
          ~S"""
          <PyroManiac.Fixtures.Switch label="Views" :pm-bind="tab">
            <PyroManiac.Fixtures.Tab value="one">One</PyroManiac.Fixtures.Tab>
            <PyroManiac.Fixtures.Tab value="two">Two</PyroManiac.Fixtures.Tab>
          </PyroManiac.Fixtures.Switch>
          <div :if={tab == "two"} :pm-read="bs <- Brew.Batch.read limit 3"><p :for={b <- bs}>{b.batch_number}</p></div>
          <div :if={tab == "one"} :pm-preload :pm-read="cs <- Brew.Batch.read limit 2"><p :for={c <- cs}>{c.batch_number}</p></div>
          """,
          []
        )

      assert [
               "const tab = pyroCreateChoiceValue({",
               ~s(  key: "tab",),
               ~s(  initial: "one",),
               ~s(  values: ["one","two"],),
               "});" | _
             ] = out.setup

      assert out.jsx =~ "selected={tab.value()}"
      # Each tab carries Next view or Previous view when it is next to the chosen one.
      assert out.jsx =~ ~S|data-shortcut={tab.shortcut("one").id}|
      assert out.jsx =~ ~S|data-shortcut-keys={tab.shortcut("two").keys}|
      assert out.jsx =~ ~S|aria-keyshortcuts={tab.shortcut("two").aria}|
      assert out.jsx =~ ~S|data-shortcut-label={tab.shortcut("two").label}|
      assert out.jsx =~ ~s|onSelect={tab.from("id")}|
      assert ~s|  enabled: () => (tab.value() === "two"),| in out.setup
      assert Enum.count(out.setup, &(&1 =~ "enabled:")) == 1
    end

    test "a read in the content of a component that the caller opens waits for `open`" do
      out =
        tsx(
          ~S"""
          <PyroManiac.Fixtures.Fold open={shown}>
            <:actions><p :pm-read="as <- Brew.Batch.read limit 1"><span :for={x <- as}>{x.batch_number}</span></p></:actions>
            <p :pm-read="bs <- Brew.Batch.read limit 2"><span :for={b <- bs}>{b.batch_number}</span></p>
          </PyroManiac.Fixtures.Fold>
          <PyroManiac.Fixtures.Fold open={shown} :pm-preload>
            <p :pm-read="cs <- Brew.Batch.read limit 3"><span :for={c <- cs}>{c.batch_number}</span></p>
          </PyroManiac.Fixtures.Fold>
          """,
          shown: :boolean
        )

      assert ["  enabled: () => (pyroProps.shown)," = only] =
               Enum.filter(out.setup, &(&1 =~ "enabled:"))

      assert only in out.setup
    end

    test "a read in a popover that the browser opens waits for its first open" do
      out =
        tsx(
          ~S"""
          <PyroManiac.Fixtures.Pop id={id_of(:tests)}>
            <p :pm-read="bs <- Brew.Batch.read limit 2"><span :for={b <- bs}>{b.batch_number}</span></p>
          </PyroManiac.Fixtures.Pop>
          <PyroManiac.Fixtures.Pop id={id_of(:ahead)} :pm-preload>
            <p :pm-read="cs <- Brew.Batch.read limit 3"><span :for={c <- cs}>{c.batch_number}</span></p>
          </PyroManiac.Fixtures.Pop>
          """,
          []
        )

      assert [only] = Enum.filter(out.setup, &(&1 =~ "enabled:"))
      assert only =~ ~r|^  enabled: \(\) => pyroPopoverOpened\(.+tests.*\),$|

      assert Enum.any?(out.imports, &(&1 =~ "popoverOpened"))
    end

    test "a read of a row expansion runs when its row opens, or ahead with `:pm-preload`" do
      source = fn eager ->
        ~s"""
        <PyroManiac.Fixtures.ExpandTable :pm-bind="table" :pm-read="bs <- Brew.Batch.read limit 5">
          <:expansion :let={b}#{eager}>
            <p :pm-read="ts <- {b}.quality_tests limit 3"><span :for={t <- ts}>{t.id}</span></p>
          </:expansion>
        </PyroManiac.Fixtures.ExpandTable>
        """
      end

      out = tsx(source.(""), [])

      # The open rows are the table's value, in the URL (`table[open]=...`).
      assert "  expand: true," in out.setup
      assert "  expand: { eager: false, open: () => table.open.value() }," in out.setup
      assert out.jsx =~ "onExpand={table.on().expand}"
      refute Enum.any?(out.setup, &(&1 =~ "eachItem"))

      out = tsx(source.(" :pm-preload"), [])
      assert "  expand: { eager: true, open: () => table.open.value() }," in out.setup

      assert Enum.any?(
               out.setup,
               &(&1 =~ ~r/^pyroEachItem\(readL3C\d+, \(\) => readL1C51\.rows\);$/)
             )
    end

    test "row expansions need the table's `:pm-bind`, which keeps the open rows" do
      assert [message] =
               messages(~S"""
               <PyroManiac.Fixtures.ExpandTable :pm-read="bs <- Brew.Batch.read limit 5">
                 <:expansion :let={b}><p>{b.id}</p></:expansion>
               </PyroManiac.Fixtures.ExpandTable>
               """)

      assert message =~ "ExpandTable opens rows into their `<:expansion>`"
      assert message =~ ~s(Add `:pm-bind="table"`.)

      {_nodes, []} =
        check(~S"""
        <PyroManiac.Fixtures.ExpandTable :pm-bind="table" :pm-read="bs <- Brew.Batch.read limit 5">
          <:expansion :let={b}><p>{b.id}</p></:expansion>
        </PyroManiac.Fixtures.ExpandTable>
        <p>{Enum.count(table.open)}</p>
        """)
    end

    test "`:pm-bind` needs a component that declares `list_value :selected`" do
      assert [message] =
               messages(~S|<PyroManiac.Fixtures.Box :pm-bind="tab">x</PyroManiac.Fixtures.Box>|)

      assert message =~ "has nothing that `:pm-bind` binds"

      assert [message] =
               messages(
                 ~S|<PyroManiac.Fixtures.Switch label="x" selected="a" :pm-bind="tab"></PyroManiac.Fixtures.Switch>|
               )

      assert message =~ "remove `selected=...`"
    end

    test "a read loads what a nested component reads of a record passed to it" do
      out =
        tsx(
          ~s|<#{@table} :pm-read="bs <- Brew.Batch.read"><:row :let={b}><PyroManiac.Fixtures.StageBadge batch={b} /></:row></#{@table}>|,
          []
        )

      assert ~s(  fields: ["id", "batchNumber", { recipe: ["id", "name"] }, "stage", "version"],) in out.setup
    end

    # Sparse loading: the template's reads give the fields, and `load` adds
    # those that it does not read (for a value passed to code that Pyro
    # cannot see through).
    test "`load` adds its paths to the fields and to the row's type" do
      out =
        tsx(
          ~S|<div :pm-read="bs <- Brew.Batch.read limit 3 load recipe.name, notes"><p :for={b <- bs} :key={b.id}>{b.batch_number}</p></div>|,
          []
        )

      assert ~s(  fields: ["id", "batchNumber", { recipe: ["id", "name"] }, "notes", "version"],) in out.setup

      assert hd(out.setup) =~ "recipe: { id: string; name: string }"
      assert hd(out.setup) =~ "notes"
    end

    test "a read loads the fields that a directive's holes read" do
      out =
        tsx(
          ~S|<div :pm-read="bs <- Brew.Batch.read limit 3"><a :for={b <- bs} :key={b.id} :pm-to="BatchPage(id: {b.recipe_id})">x</a></div>|,
          []
        )

      assert ~s(  fields: ["id", "recipeId", "version"],) in out.setup
    end

    # An action call keeps its typed inputs in a `%Call{}`, not as holes.
    test "a read loads the fields that an action call's inputs read" do
      out =
        tsx(
          ~S|<div :pm-read="bs <- Brew.Batch.read limit 3"><button :for={b <- bs} :key={b.id} :pm-run={create(Brew.QualityTest, batch_id: b.recipe_id)}>x</button></div>|,
          []
        )

      assert ~s(  fields: ["id", "recipeId", "version"],) in out.setup
    end

    test "`load` takes the public fields that the action exposes" do
      read = &~s|<div :pm-read="bs <- Brew.Batch.read load #{&1}"></div>|

      assert messages(read.("recipe.name, brewer")) == []
      assert messages(read.("nope")) == ["Batch has no public field `nope` to load."]

      assert [message] = messages(read.("recipe.batches"))
      assert message =~ "Batch does not expose `recipe.batches` to load in `read`."
      assert message =~ "Add it to the resource: `expose :read, loads: ["
    end

    test "a record's `label` is its resource's `default_label`, as text" do
      out =
        tsx(
          ~S|<div :pm-read="bs <- Brew.Batch.read limit 3"><p :for={b <- bs} :key={b.id}>{b.label} {b.recipe.label}</p></div>|,
          []
        )

      assert [hook | _] = out.setup

      assert hook ==
               "const readL1C6 = pyroCreateRead<{ id: string; version: number; recipe: { id: string; label: string }; label: string }>({"

      assert ~s(  fields: ["id", "batchNumber", { recipe: ["id", "name"] }, "version"],) in out.setup
      assert ~s(  labels: {"$":"batchNumber","recipe":{"$":"name"}},) in out.setup
    end

    test "a read on a component without a collection binds the rows for its subtree" do
      out =
        tsx(
          ~S|<PyroManiac.Fixtures.Box :pm-read="bs <- Brew.Batch.read limit 3"><p :for={b <- bs}>{b.batch_number}</p></PyroManiac.Fixtures.Box>|,
          []
        )

      assert ~s(  fields: ["id", "batchNumber", "version"],) in out.setup
      assert "const bs = pyroRowsOf(readL1C26);" in out.setup
      assert out.jsx =~ "<For each={bs}>"
    end

    test "a read of a field that `expose` does not load is an error at the read" do
      e =
        assert_raise Spark.Error.DslError, fn ->
          tsx(
            ~S|<ul :pm-read="b <- Brew.Batch.by_recipe({r})"><li :for={x <- b}>{x.notes}</li></ul>|,
            r: :id
          )
        end

      assert e.message =~
               "the template reads `notes` of Batch, which `expose :by_recipe` does not load."

      assert e.message =~
               "add it to the resource: `expose :by_recipe, loads: [:batch_number, :notes]`."
    end

    test "a read of a loop's item runs for each item" do
      out =
        tsx(
          ~S|<div :for={r <- rs}><ul :pm-read="b <- Brew.Batch.by_recipe({r}) limit 3"><li :for={x <- b}>{x.batch_number}</li></ul></div>|,
          rs: {:list, :id}
        )

      assert out.setup == [
               "const readL1C25 = pyroCreateFamily((r: any) => pyroCreateRead<{ id: string; batchNumber: string; version: number }>({",
               ~s(  action: "batchByRecipe",),
               ~s(  resource: "PyroManiac.Fixtures.Brew.Batch",),
               ~s(  fields: ["id", "batchNumber", "version"],),
               "  input: () => ({ recipeId: r }),",
               "  page: () => ({ limit: 3 }),",
               "}));"
             ]

      assert out.jsx =~ "<For each={pyroRowsOf(readL1C25.at(r))}>"
      assert Enum.any?(out.imports, &(&1 =~ "createFamily" and &1 =~ "rowsOf"))
    end

    # The runtime's functions are imported under a `pyro` alias, so a
    # variable named like one (`rows_of`, `all_of`, `create_read`) hides
    # none of them: the loop's `rowsOf` is the item, the call is
    # `pyroRowsOf(...)`.
    test "a loop variable named like a function of the runtime does not hide it" do
      out =
        tsx(
          ~S|<div :for={rows_of <- rs}><ul :pm-read="b <- Brew.Batch.by_recipe({rows_of}) where batch_number != {rows_of} limit 3"><li :for={all_of <- b}><b :for={create_read <- [all_of]}>{create_read.batch_number}</b></li></ul></div>|,
          rs: {:list, :id}
        )

      setup = Enum.join(out.setup, "\n")
      assert setup =~ "const readL1C31 = pyroCreateFamily((rowsOf: any) => pyroCreateRead<"
      assert setup =~ "input: () => ({ recipeId: rowsOf }),"
      assert setup =~ "filter: () => pyroAllOf([{ batchNumber: { notEq: rowsOf } }]),"
      assert out.jsx =~ "{(rowsOf) => ("
      assert out.jsx =~ "<For each={pyroRowsOf(readL1C31.at(rowsOf))}>"
      assert out.jsx =~ "{(allOf) => ("
      assert out.jsx =~ "{createRead.batchNumber}"

      assert ~s|import { createRead as pyroCreateRead, allOf as pyroAllOf, createFamily as pyroCreateFamily, rowsOf as pyroRowsOf } from "pyro-maniac-solid";| in out.imports
    end

    test "a get and a collection in a slot's `:let` run for each row" do
      out =
        tsx(
          ~S"""
          <PyroManiac.Fixtures.Table :pm-read="recipes <- Brew.Recipe.read">
            <:row :let={r}>
              <div :pm-get="last <- Brew.Batch.read where id == {r.id}">{last.batch_number}</div>
              <PyroManiac.Fixtures.Table :pm-read="bs <- {r}.batches limit 2">
                <:row :let={b}>{b.batch_number}</:row>
              </PyroManiac.Fixtures.Table>
            </:row>
          </PyroManiac.Fixtures.Table>
          """,
          []
        )

      setup = Enum.join(out.setup, "\n")
      assert setup =~ "pyroCreateFamily((r: any) => pyroCreateGet<"
      assert setup =~ "pyroCreateFamily((r: any) => pyroCreateRead<"
      refute setup =~ "pyroRecordOf("
      assert out.jsx =~ ~r/when=\{getL3C\d+\.at\(r\)\.found\}/
      assert out.jsx =~ ~r/pyroRecordOf\(getL3C\d+\.at\(r\)\)\.batchNumber/
      assert out.jsx =~ ~r/rows=\{readL4C\d+\.at\(r\)\.rows\}/
    end

    test "a read for each item cannot be named in the whole template" do
      e =
        assert_raise Spark.Error.DslError, fn ->
          tsx(
            ~S"""
            <div :for={s <- ss}>
              <PyroManiac.Fixtures.Table :pm-read="bs <- Brew.Batch.read where batch_number == {s}"><:row :let={b}>{b.batch_number}</:row></PyroManiac.Fixtures.Table>
            </div>
            <p :if={bs.loading}>…</p>
            """,
            ss: {:list, :string}
          )
        end

      assert e.message =~ "so it runs once for each item"
    end

    test "LiveView is not lowered yet" do
      {nodes, []} = check(~S|<div :pm-read="b <- Brew.Batch.read"></div>|)

      assert_raise Spark.Error.DslError, ~r/cannot be lowered to LiveView/, fn ->
        Pyro.Emitter.LiveView.template_heex(nodes, [])
      end
    end
  end
end
