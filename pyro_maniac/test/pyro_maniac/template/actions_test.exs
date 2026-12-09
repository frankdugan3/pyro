defmodule PyroManiac.Template.ActionsTest do
  # The action directives of `~PYRO` (`PyroManiac.Template.Ash.Actions`):
  # `:pm-run`, `:pm-if-can`, `:pm-confirm`, `:pm-form`, `:pm-field`, `form_fragment`, `:pm-to`
  # on an event, their checks, their Solid lowering, and the version check
  # of `conflicts`.
  use ExUnit.Case, async: true

  alias Pyro.Template.{Parser, Types}
  alias PyroManiac.Fixtures.{AppBatchActions, AppBatchFields, AppRecipePlan, Brew, UI}
  alias PyroManiac.Template.Ash, as: AshExt

  @ext [AshExt]

  doctest PyroManiac.Resource.Input
  @button "PyroManiac.Fixtures.Button"

  defp component(module),
    do: if(Pyro.Component.component?(module), do: Pyro.Component.Info.ir(module))

  defp messages(source, props \\ [batch: Brew.Batch]) do
    case Parser.parse(source, extensions: @ext, env: __ENV__) do
      {:ok, nodes} -> check_messages(nodes, props)
      {:error, errors} -> Enum.map(errors, & &1.message)
    end
  end

  defp check_messages(nodes, props) do
    props =
      Enum.map(props, fn
        {k, r} when is_atom(r) and r not in [:id, :string] -> {k, AshExt.Schema.record_type(r)}
        other -> other
      end)

    {_nodes, errors} =
      Types.check(
        nodes,
        [props: props, extensions: @ext, component: &component/1]
        |> Types.standalone_env()
        |> Map.put(
          :functions,
          Map.merge(
            Pyro.Expr.Functions.builtins(),
            Map.new(
              AshExt.functions(),
              &{&1.__pyro_function__().name, Pyro.Expr.Function.spec(&1)}
            )
          )
        )
      )

    Enum.map(errors, & &1.message)
  end

  defp files do
    files = Map.new(Pyro.App.files(UI, [AppBatchActions, AppBatchFields]))

    {files["tmp/fixture_app/solid/app-batch-actions.tsx"],
     files["tmp/fixture_app/solid/app-batch-fields.tsx"]}
  end

  defp plan_file,
    do:
      Map.new(Pyro.App.files(UI, [AppRecipePlan, AppBatchFields]))[
        "tmp/fixture_app/solid/app-recipe-plan.tsx"
      ]

  describe "lowering to Solid" do
    test "`:pm-run`: the action, its handler, busy, and whether the actor may run it" do
      {page, _} = files()

      assert page =~ ~S|const runL106C15 = pyroCreateAction({|
      assert page =~ ~S|    rpc: "batchAdvance",|
      assert page =~ ~S|<Show when={runL106C15.allowed(batch)}>|

      assert page =~
               ~S|onClick={runL106C15.handler(batch, { confirm: pyroManiacT("Move it on?") })}|

      assert page =~ ~S|busy={runL106C15.busy(batch)}|

      # A conditional confirmation: nil asks nothing.
      assert page =~
               ~S|confirm: batch.stage === "planned" ? "Dump a planned batch?" : undefined|
    end

    test "an update is optimistic: what it sets, and for a conflict its version and the read of the record" do
      {page, _} = files()

      # `advance` sets nothing that Ash tells: it shows when it answers.
      [advance] = Regex.run(~r/const runL106C15 = pyroCreateAction\(\{.*?\}\);/s, page)
      refute advance =~ "prediction:"
      assert advance =~ ~S|    version: "version",|
      assert advance =~ ~S|    read: "listBatches",|

      # The form of `dump` predicts its accepted attribute; the form reads its record already.
      [dump] = Regex.run(~r/const runL108C15 = pyroCreateAction\(\{.*?\}\);/s, page)

      assert dump =~
               ~S|    prediction: { inputs: {"notes":"notes"}, values: {}, labels: { "notes": pyroManiacT("Notes") } },|

      assert length(Regex.scan(~r/read: "listBatches"/, dump)) == 1

      # A read of a resource with `conflicts` loads the version of its records.
      assert page =~ ~S|version: number; label: string }>({|
    end

    test "an action with inputs opens its form: the fields, the draft, the fragment" do
      {page, _} = files()

      assert page =~ ~S|"batchNumber": {"kind":"string","label":"Batch number"|
      assert page =~ ~S|"recipeId": {"kind":"id","label":"Recipe"|

      assert page =~
               ~S|"relation":{"label":"name","large":true,"rpc":"listRecipes","search":true}|

      assert page =~ ~S|draft: "recover",|
      assert page =~ ~S|render: (form) => <AppBatchFields form={form} />,|
      assert page =~ ~S|import { AppBatchFields } from "./app-batch-fields";|

      # The update of `dump` sends the version it read.
      assert page =~
               ~S|fields: { "notes": {"kind":"text","label":"Notes","name":"notes","required":true} },|

      assert page =~ ~S|    version: "version",|
    end

    test "`:pm-form`: the form's values, its submit, its notice, and its fragments" do
      {page, fields} = files()

      assert page =~ ~S|const form = pyroLazyForm(formL110C13, () => batch);|
      # Its ref: Mod+S saves the focused form.
      assert page =~
               ~S|<form onSubmit={pyroField(form, "onSubmit", "")} ref={pyroField(form, "shortcut", "")}>|

      assert page =~ ~S|{pyroField(form, "notice", "")}|
      assert page =~ ~S|<AppBatchFields form={form} />|
      assert page =~ ~S|label={pyroManiacT("Brew date")}|
      assert page =~ ~S|onInput={pyroField(form, "set", "brewDate")}|

      # The fragment's inputs read its `form` prop.
      assert fields =~ ~S|value={pyroField(pyroProps.form, "text", "batchNumber")}|
      assert fields =~ ~S|required={true}|
      assert fields =~ ~S|<Show when={pyroProps.form.stage !== "planned"}>|
    end

    test "`:pm-each-input`: the rows of a managed argument, add and remove, and the parent's values" do
      plan = plan_file()

      # The rows' spec: the destination's create, without the key the parent fills.
      assert plan =~ ~S|"batches": {"kind":"rows","label":"Batches","load":true,|
      assert plan =~ ~S|<For each={pyroField(f, "rows", "batches")}>|
      assert plan =~ ~S|value={pyroField(b, "text", "batchNumber")}|
      assert plan =~ ~S|<Show when={f.name !== "Pale"}>|
      assert plan =~ ~S|onClick={pyroField(b, "remove", "")}|
      assert plan =~ ~S|onClick={pyroField(f, "add", "batches")}|
    end

    test "a managed argument's rows go as an AshPhoenix form sends them, by the `manage_relationship` type" do
      alias PyroManiac.Fixtures.Brew.Recipe
      alias PyroManiac.Template.Ash.Actions

      # direct_control: the update reads the rows; a match is updated with the inputs of the
      # destination's update; a missing row is destroyed.
      assert Actions.manage(Recipe, :plan, :batches) ==
               %{load: true, match: ["batch_number", "stage", "brew_date", "notes", "brewer_id"]}

      # append, append_and_remove, remove: the rows are read; a match sends only its key.
      for action <- [:append_batches, :append_and_remove_batches, :remove_batches] do
        assert Actions.manage(Recipe, action, :batches) == %{load: true, match: nil},
               inspect(action)
      end

      # create: the form starts with no rows and sends only the new ones.
      assert Actions.manage(Recipe, :create_batches, :batches) == %{load: false, match: nil}

      [spec] =
        for s <- Actions.fields(Recipe, Ash.Resource.Info.action(Recipe, :plan)),
            s["kind"] == "rows",
            do: s

      assert spec["load"] == true
      assert "stage" in spec["match"]

      assert plan_file() =~
               ~S|"load":true,"match":["batch_number","stage","brew_date","notes","brewer_id"]|
    end

    test "a field's input in every generated form is the resource's (`input :stage, :select`)" do
      alias PyroManiac.Fixtures.Brew.Batch
      alias PyroManiac.Template.Ash.Actions

      specs = Actions.fields(Batch, Ash.Resource.Info.primary_action(Batch, :create))
      assert %{"kind" => "enum", "input" => "Select"} = Enum.find(specs, &(&1["name"] == "stage"))
      refute Map.has_key?(Enum.find(specs, &(&1["name"] == "batch_number")), "input")
      assert PyroManiac.Resource.Info.input(Batch, :stage) == :select
    end

    test "an enum's options are its labels and descriptions (`Ash.Type.Enum`)" do
      alias PyroManiac.Template.Ash.Actions

      specs =
        Actions.fields(
          Brewery.QualityTest,
          Ash.Resource.Info.primary_action(Brewery.QualityTest, :create)
        )

      %{"kind" => "enum", "options" => options} =
        Enum.find(specs, &(&1["name"] == "test_type"))

      assert %{"value" => "ph", "label" => "pH", "description" => "Acidity level measurement."} in options

      assert %{"value" => "microbiology", "label" => "Microbiology"} =
               Enum.find(options, &(&1["value"] == "microbiology"))
    end

    test "a form in a `:for` is the form of each item; `clone` opens the create with its values" do
      plan = plan_file()

      assert plan =~ ~r/onSubmit=\{pyroField\(formL\d+C\d+\.at\(b\), "onSubmit", ""\)\}/
      assert plan =~ ~r/onInput=\{pyroField\(formL\d+C\d+\.at\(b\), "set", "notes"\)\}/
      assert plan =~ ~S|    clone: true,|
      assert plan =~ ~S|    read: "listBatches",|
    end

    test "`:pm-run` and `:pm-confirm` on a menu item run on its `click`; `:pm-to` fills its `href`" do
      {page, _} = files()

      assert page =~
               ~r/<Show when=\{(runL\d+C\d+)\.allowed\(batch\)\}>\s*<FixtureMenuItem\s+value="advance"\s+onClick=\{\1\.handler\(batch, \{ confirm: pyroManiacT\("Move it on\?"\) \}\)\}/

      assert page =~ ~r/<FixtureMenuItem\s+value="back"\s+href=\{pyroManiacHref\(/
    end

    test "`:pm-if-can` and `:pm-to` on a button's navigation event" do
      {page, _} = files()

      assert page =~
               ~S|const ifCanL109C15 = pyroCreateCan({ resource: "PyroManiac.Fixtures.Brew.Batch", action: "destroy", kind: "destroy" });|

      assert page =~ ~S|onClick={pyroManiacGo(|
    end
  end

  describe "checking" do
    test "the call: the action, its resource, its record and the surface" do
      cases = [
        {~s|<#{@button} :pm-run={advanc(batch)}>x</#{@button}>|,
         "Batch has no action :advanc; did you mean :advance?"},
        {~s|<#{@button} :pm-run={read(batch)}>x</#{@button}>|,
         "`read` of Batch is a read; an action runs a create, an update, a destroy or a generic action."},
        {~s|<#{@button} :pm-run={create(batch)}>x</#{@button}>|,
         "`create` creates a record: name its resource, `create(Batch)`."},
        {~s|<#{@button} :pm-run={update(Brew.Batch)}>x</#{@button}>|,
         "`update` changes a record of Batch: give it the record, `update(record)`."},
        {~s|<#{@button} :pm-run={advance(1)}>x</#{@button}>|,
         "`1` is not a record of a resource. An action runs on a record (`advance(b)`) or on a resource (`create(Batch)`)."},
        {~s|<#{@button} :pm-run={create(Brew.Recipe)}>x</#{@button}>|,
         "`create` of Recipe is not exposed to the browser. Add `expose :create` to its `pyro_maniac` section."},
        {~s|<#{@button} :pm-run={create(Brew.Batch, nope: 1)}>x</#{@button}>|,
         "`create` of Batch takes no input `nope`."},
        {~s|<#{@button} :pm-run={create(Brew.Batch, volume_l: "x")}>x</#{@button}>|,
         ~s(`"x"` is string, but `volume_l` is a number.)},
        {~s|<#{@button} :pm-run="advance">x</#{@button}>|,
         "`:pm-run` takes an expression: `:pm-run={...}`."},
        {~s|<#{@button} :pm-confirm="Sure?">x</#{@button}>|,
         "`:pm-confirm` belongs beside `:pm-run`."},
        {~s|<#{@button} :pm-run={advance(batch)} :pm-confirm={1}>x</#{@button}>|,
         "`:pm-confirm` is the question to ask, a text or nil (no question); `1` is integer."},
        {~s|<#{@button} :pm-run={advance(batch)} :pm-draft="keep">x</#{@button}>|,
         "`:pm-draft` is `recover`, `guard` or `discard`, not `keep`."},
        {~s|<PyroManiac.Fixtures.Card :pm-form={update(batch)} :pm-edit-idle="half an hour"></PyroManiac.Fixtures.Card>|,
         "`:pm-edit-idle` is a duration: a whole number and `s`, `m` or `h` (`30m`), not `half an hour`."},
        {~s|<form :pm-form={update(batch)} :pm-edit-idle="30m"></form>|,
         "`:pm-edit-idle` goes on a nested component."},
        {~s|<#{@button} :pm-edit-idle="30m">x</#{@button}>|,
         "`:pm-edit-idle` belongs beside `:pm-form` on a Card."},
        {~s|<#{@button} :pm-run={advance(batch)} :pm-edit-idle="30m">x</#{@button}>|,
         "`:pm-edit-idle` belongs beside `:pm-form` on a Card."},
        {~s|<PyroManiac.Fixtures.Input :pm-field={:notes} />|,
         "`:pm-field` fills an input of a form: put it inside `<form :pm-form={update(record)}>`, or in a component with `form_fragment`."},
        {~s|<form :pm-form={update(batch)}><PyroManiac.Fixtures.Input :pm-field={:nope} /></form>|,
         "`:update` of Batch takes no input `nope`; its inputs: batch_number, stage, brew_date, notes, recipe_id, brewer_id."},
        {~s|<form :pm-form={destroy(batch)}></form>|,
         "`:pm-form` is a form of a create, an update or a generic action; this is a destroy."},
        {~s|<form :pm-form={update(batch)}><PyroManiac.Fixtures.Input :pm-field={:volume_l} /></form>|,
         "`:update` of Batch takes no input `volume_l`; its inputs: batch_number, stage, brew_date, notes, recipe_id, brewer_id."}
      ]

      for {source, message} <- cases do
        assert message in messages(source), source <> "\n" <> inspect(messages(source))
      end
    end

    test "a fragment of several actions shows an input of some under a condition on `pm_action_of(form)`" do
      props = [form: AshExt.Actions.form_type(Brew.Batch, [:create, :update])]
      input = ~s|<PyroManiac.Fixtures.Input :pm-field={:brewer_id} />|

      assert [message] = messages("<div>#{input}</div>", props)

      assert message =~
               "`brewer_id` is an input of :update, but not of :create of Batch. Show it only for that action: `<div :if={pm_action_of(form) == :update}>`"

      assert [] = messages(~s|<div :if={pm_action_of(form) == :update}>#{input}</div>|, props)

      # `form.action` is gone: an input named `action` cannot clash with it.
      assert [_] = messages(~s|<div :if={form.action == :update}>x</div>|, props)

      assert [] =
               messages(
                 ~s|<PyroManiac.Fixtures.Input :if={pm_action_of(form) != :create and form.stage != :planned} :pm-field={:brewer_id} />|,
                 props
               )
    end

    test "`form.<input>` of some actions is read under a condition on `pm_action_of(form)`" do
      props = [form: AshExt.Actions.form_type(Brew.Batch, [:create, :update])]

      assert [message] = messages(~s|<p>{form.brewer_id}</p>|, props)

      assert message ==
               "`form.brewer_id` is an input of :update, but not of :create of Batch. Read it only for that action: `:if={pm_action_of(form) == :update}`."

      assert [] = messages(~s|<p :if={pm_action_of(form) == :update}>{form.brewer_id}</p>|, props)
      assert [] = messages(~s|<p :if={pm_action_of(form) != :create}>{form.brewer_id}</p>|, props)

      assert [_] =
               messages(~s|<p :if={pm_action_of(form) == :create}>{form.brewer_id}</p>|, props)

      # Not an input of any of them: Pyro's own error.
      assert [m] = messages(~s|<p>{form.nope}</p>|, props)
      assert m =~ "The map has no field `nope`"
    end

    test "a checked template has no errors" do
      assert [] =
               messages(
                 ~s|<form :pm-form={update(batch)} :pm-draft="guard"><PyroManiac.Fixtures.Input :pm-field={:notes} /></form>|
               )

      assert [] =
               messages(~s|<#{@button} :pm-run={dump(batch)} :pm-open-in="modal">x</#{@button}>|)

      assert [] =
               messages(
                 ~s|<PyroManiac.Fixtures.Card :pm-form={update(batch)} :pm-edit-idle="30m"><PyroManiac.Fixtures.Input :pm-field={:notes} /></PyroManiac.Fixtures.Card>|
               )
    end
  end

  describe "the value of `:pm-form`" do
    defp form_value(source) do
      {:ok, nodes} = Parser.parse(source, extensions: @ext, env: __ENV__)

      {[%{ext: ext}], _errors} =
        Types.check(
          nodes,
          Types.standalone_env(
            props: [batch: AshExt.Schema.record_type(Brew.Batch)],
            extensions: @ext,
            component: &component/1
          )
        )

      Enum.find_value(ext, &(&1.name == :form && &1.value))
    end

    test "an action call, named `form`, or a name before `<-`" do
      assert %{name: :form, call: %{fun: :update}} =
               form_value(~S|<form :pm-form={update(batch)}></form>|)

      assert %{name: :f, call: %{fun: :update}} =
               form_value(~S|<form :pm-form={f <- update(batch)}></form>|)
    end

    test "anything else is an error" do
      assert messages(~S|<form :pm-form={batch}></form>|) == [
               "`:pm-form` is a call of an action, optionally named: `:pm-form={update(batch)}` or `:pm-form={f <- update(batch)}`."
             ]
    end
  end

  describe "conflicts" do
    setup do
      recipe = Ash.Seed.seed!(Brew.Recipe, %{name: "Pale"})

      batch =
        Ash.create!(Brew.Batch, %{batch_number: "B-1", recipe_id: recipe.id}, authorize?: false)

      %{batch: batch}
    end

    test "each update increases the version", %{batch: batch} do
      assert batch.version == 1
      batch = Ash.update!(batch, %{notes: "a"}, authorize?: false)
      assert batch.version == 2
      batch = Ash.update!(batch, %{}, action: :advance, authorize?: false)
      assert batch.version == 3
    end

    test "an update with an old version fails on `expected_version`", %{batch: batch} do
      assert {:ok, %{version: 2}} =
               Ash.update(batch, %{notes: "a", expected_version: 1}, authorize?: false)

      assert {:error, %Ash.Error.Invalid{errors: [%{field: :expected_version}]}} =
               Ash.update(batch, %{notes: "b", expected_version: 1}, authorize?: false)
    end
  end

  test "a bulk selection's filter, in the client's names, takes the server's" do
    filter = %{
      "batchNumber" => %{"notEq" => "x"},
      "isLate" => %{"eq" => true},
      "and" => [%{"recipe" => %{"name" => %{"eq" => "Pale"}}}]
    }

    assert PyroManiac.Bulk.Rpc.server_names(filter, Brew.Batch) == %{
             "batch_number" => %{"not_eq" => "x"},
             "late?" => %{"eq" => true},
             "and" => [%{"recipe" => %{"name" => %{"eq" => "Pale"}}}]
           }
  end
end

defmodule PyroManiac.Template.OptionsReadTest do
  # `:pm-read` on an input with `:pm-field`: the options of a `belongs_to` key
  # are the records of that read (`PyroManiac.Template.Ash.Actions`).
  use ExUnit.Case, async: true

  defp compile(input) do
    name = "PyroManiac.Template.OptionsReadTest.C#{System.unique_integer([:positive])}"

    Code.compile_string(~s'''
    defmodule #{name} do
      use PyroManiac.Fixtures.UI, :component
      alias PyroManiac.Fixtures.Brew.{Batch, Recipe}

      component :options_read_probe do
        prop :batch, Batch, required?: true

        template ~PYRO"""
        <form :pm-form={update(batch)}>
          #{input}
        </form>
        """
      end
    end
    ''')
    |> Enum.reverse()
    |> hd()
    |> elem(0)
  end

  defp tsx(module) do
    files = Map.new(Pyro.App.files(PyroManiac.Fixtures.UI, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)
    tsx
  end

  test "the read's filter and sort go with the input's calls" do
    tsx =
      tsx(
        compile(
          ~S|<PyroManiac.Fixtures.Input :pm-field={:recipe_id} :pm-options="rs <- Recipe.read where name != 'Old' sort name" />|
        )
      )

    assert tsx =~
             ~r/const optionsL\d+C\d+ = \{\s+rpc: "listRecipes",\s+filter: \(\) => pyroAllOf\(\[\{ name: \{ notEq: "Old" \} \}\]\),\s+sort: \(\) => pyroSortInput\(\["name"\]\),\s+\};/

    assert tsx =~ ~r/pyroField\(form, "name", "recipeId", optionsL\d+C\d+\)/
    refute tsx =~ "createRead"
  end

  test "the read is of the key's destination, without pages" do
    e =
      assert_raise Spark.Error.DslError, fn ->
        compile(
          ~S|<PyroManiac.Fixtures.Input :pm-field={:recipe_id} :pm-options="bs <- Batch.read" />|
        )
      end

    assert e.message =~ "The options of this input are records of Recipe; this read is of Batch."

    e =
      assert_raise Spark.Error.DslError, fn ->
        compile(
          ~S|<PyroManiac.Fixtures.Input :pm-field={:notes} :pm-options="rs <- Recipe.read" />|
        )
      end

    assert e.message =~ "`:pm-options` gives the options of a `belongs_to` key"
  end
end

defmodule PyroManiac.Template.RowFragmentTest do
  # A form fragment in the rows of `:pm-each-input`: it takes the row's values as
  # its form (`PyroManiac.Template.Ash.Actions`).
  use ExUnit.Case, async: true

  defp compile(rows) do
    name = "PyroManiac.Template.RowFragmentTest.C#{System.unique_integer([:positive])}"

    Code.compile_string(~s'''
    defmodule #{name} do
      use PyroManiac.Fixtures.UI, :component
      alias PyroManiac.Fixtures.AppBatchFields
      alias PyroManiac.Fixtures.Brew.Recipe

      component :row_fragment_probe do
        prop :recipe, Recipe, required?: true

        template ~PYRO"""
        <form :pm-form={f <- plan(recipe)}>
          <PyroManiac.Fixtures.Input :pm-field={:name} />
          #{rows}
        </form>
        """
      end
    end
    ''')
    |> Enum.reverse()
    |> hd()
    |> elem(0)
  end

  defp tsx(module) do
    files = Map.new(Pyro.App.files(PyroManiac.Fixtures.UI, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)
    tsx
  end

  test "a fragment in a row takes the row's values" do
    tsx = tsx(compile(~S|<div :pm-each-input={b <- :batches}><AppBatchFields /></div>|))
    assert tsx =~ "<AppBatchFields form={b} />"
  end

  test "a fragment with `:pm-each-input` repeats for each row, with the row's values" do
    tsx = tsx(compile(~S|<AppBatchFields :pm-each-input={b <- :batches} />|))
    assert tsx =~ "<AppBatchFields form={b} />"
    assert tsx =~ ~S|pyroField(f, "rows", "batches")|
  end
end

defmodule PyroManiac.Template.FormAttachmentsTest do
  # The files of a generated form (`:pm-run` of a create or an update without
  # a fragment) of a resource with AshStorage attachments.
  use ExUnit.Case, async: true

  defp tsx(template) do
    name = "PyroManiac.Template.FormAttachmentsTest.C#{System.unique_integer([:positive])}"

    [{module, _} | _] =
      Code.compile_string(~s'''
      defmodule #{name} do
        use PyroManiac.Fixtures.UI, :component
        alias PyroManiac.Fixtures.Brew.QualityTest

        component :attachments_probe do
          prop :test, QualityTest, required?: true

          template ~PYRO"""
          <div>#{template}</div>
          """
        end
      end
      ''')
      |> Enum.reverse()

    files = Map.new(Pyro.App.files(PyroManiac.Fixtures.UI, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)
    tsx
  end

  test "a create's form gets a FileInput for each attachment" do
    tsx = tsx(~S|<button :pm-run={create(QualityTest)}>New test</button>|)

    assert tsx =~
             ~S|attachments: [{ name: "reports", label: pyroManiacT("Reports"), multiple: true }]|
  end

  test "an update's form also reads the current files, when its read loads them" do
    tsx = tsx(~S|<button :pm-run={update(test)}>Edit</button>|)

    assert tsx =~
             ~S|attachments: [{ name: "reports", label: pyroManiacT("Reports"), multiple: true, files: {"field":"reports","url":"url","blob":"blob","id":"id","filename":"filename","size":"byteSize","type":"contentType"} }]|
  end
end

defmodule PyroManiac.Template.NestedInputTest do
  # `:pm-input`: the one nested record of a managed map argument (a
  # supplier's address), a field of kind `rows` with `one`.
  use ExUnit.Case, async: true

  defp compile(inner) do
    name = "PyroManiac.Template.NestedInputTest.C#{System.unique_integer([:positive])}"

    Code.compile_string(~s'''
    defmodule #{name} do
      use PyroManiac.Fixtures.UI, :component
      alias PyroManiac.Fixtures.Brew.Supplier

      component :nested_input_probe do
        prop :supplier, Supplier, required?: true

        template ~PYRO"""
        <form :pm-form={f <- update(supplier)}>
          <PyroManiac.Fixtures.Input :pm-field={:name} />
          #{inner}
        </form>
        """
      end
    end
    ''')
    |> Enum.reverse()
    |> hd()
    |> elem(0)
  end

  defp tsx(module) do
    files = Map.new(Pyro.App.files(PyroManiac.Fixtures.UI, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)
    tsx
  end

  test "binds the nested record, whose fields are inputs" do
    tsx =
      tsx(
        compile(
          ~S|<div :pm-input={a <- :address}><PyroManiac.Fixtures.Input :pm-field={a[:street]} /></div>|
        )
      )

    assert tsx =~ ~S|"address": {"kind":"rows","label":"Address","load":true,|
    assert tsx =~ ~S|"one":true|
    assert tsx =~ ~S|<For each={pyroField(f, "rows", "address")}>|
    assert tsx =~ ~S|value={pyroField(a, "text", "street")}|
  end

  test "a map argument is not rows, and a list is not one record" do
    e =
      assert_raise Spark.Error.DslError, fn ->
        compile(~S|<div :pm-each-input={a <- :address}></div>|)
      end

    assert e.message =~ "`address` is one map, not a list: `:pm-input={x <- :address}`"
  end
end

defmodule PyroManiac.Template.ListInputTest do
  # A list of texts (a tag input) and a list of enum values (a multi-select)
  # on a Combobox with `:pm-field`.
  use ExUnit.Case, async: true

  test "a list field is a Combobox of several values; a list of texts takes free text" do
    name = "PyroManiac.Template.ListInputTest.C#{System.unique_integer([:positive])}"

    [{module, _} | _] =
      Code.compile_string(~s'''
      defmodule #{name} do
        use PyroManiac.Fixtures.UI, :component
        alias PyroManiac.Fixtures.Brew.Supplier

        component :list_input_probe do
          prop :supplier, Supplier, required?: true

          template ~PYRO"""
          <form :pm-form={f <- update(supplier)}>
            <PyroManiac.Fixtures.Choice :pm-field={:tags} />
            <PyroManiac.Fixtures.Choice :pm-field={:grades} />
          </form>
          """
        end
      end
      ''')
      |> Enum.reverse()

    files = Map.new(Pyro.App.files(PyroManiac.Fixtures.ChoiceUI, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)

    assert tsx =~ ~S|"tags": {"kind":"list","label":"Tags"|
    assert tsx =~ ~S|"grades": {"kind":"list","label":"Grades"|
    assert tsx =~ ~S|{"label":"Hops","value":"hops"}|

    [tags, grades] =
      tsx |> String.split("<FixtureChoice", trim: true) |> Enum.drop(1)

    assert tags =~ ~S|selected={pyroField(f, "selected", "tags")}|
    assert tags =~ "multiple={true}"
    assert tags =~ "freeText={true}"
    assert grades =~ ~S|options={pyroField(f, "searchOptions", "grades")}|
    assert grades =~ "multiple={true}"
    refute grades =~ "freeText"
  end
end
