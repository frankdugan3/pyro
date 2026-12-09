defmodule PyroManiac.Fixtures.ComponentsUI do
  @moduledoc false
  # The config of an app that uses pyro_components, which the generator
  # needs; pyro_maniac does not depend on them, so only the config.
  def __pyro_app__,
    do: %{Pyro.App.config(PyroManiac.Fixtures.UI) | libraries: [Pyro.Components]}
end

defmodule Mix.Tasks.PyroManiac.Gen.PageTest do
  # `mix pyro_maniac.gen.page`: the list and the record page of a resource,
  # in a virtual project (Igniter).
  use ExUnit.Case, async: false

  import Igniter.Test

  # A user project imports the DSL formatter config of Pyro; the virtual
  # project gets the same `locals_without_parens`.
  defp formatter do
    path = Path.join(Mix.Project.deps_paths()[:pyro], ".formatter.exs")
    {config, _} = Code.eval_file(path)
    locals = config |> Keyword.fetch!(:export) |> Keyword.fetch!(:locals_without_parens)

    inspect([inputs: ["{config,lib,test}/**/*.{ex,exs}"], locals_without_parens: locals],
      limit: :infinity
    )
  end

  defp run(args),
    do:
      Igniter.compose_task(
        test_project(files: %{".formatter.exs" => formatter()}),
        "pyro_maniac.gen.page",
        args
      )

  defp source(project, path),
    do: project.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)

  test "writes a list page with a filter bar and a table, and a record page with its fields" do
    project = run(["PyroManiac.Fixtures.Brew.Batch", "--app", "PyroManiac.Fixtures.ComponentsUI"])

    assert_creates(project, "lib/test_web/batches_page.ex")
    assert_creates(project, "lib/test_web/batch_page.ex")

    list = source(project, "lib/test_web/batches_page.ex")
    assert list =~ "defmodule TestWeb.BatchesPage do"
    assert list =~ "use PyroManiac.Fixtures.ComponentsUI, :component"
    assert list =~ "component :batches_page do"
    assert list =~ ~s(route "/batches")
    assert list =~ "authorize_with(Batch)"
    assert list =~ ~s(<FilterBar :pm-bind="f" />)

    assert list =~
             ~s(<DataTable label="Batches" :pm-read="batches <- Batch.read where {f} sort batch_number page 25">)

    assert list =~
             ~s(<:col :pm-column={:batch_number} :let={batch}><Link :pm-to="BatchPage\(id: {batch.id}\)" :pm-open-in="modal">{batch.batch_number}</Link></:col>)

    assert list =~ "<:col :pm-column={:stage} />"
    refute list =~ ":pm-column={:id}"
    refute list =~ ":pm-column={:tags}"
    refute list =~ ":pm-column={:recipe_id}"

    assert list =~
             ~s(<Button :pm-run={create\(Batch\)} :pm-open-in="modal" variant={:solid}>New batch</Button>)

    record = source(project, "lib/test_web/batch_page.ex")
    assert record =~ "defmodule TestWeb.BatchPage do"
    assert record =~ ~s(route "/batches/:id")
    assert record =~ ~s(<div :pm-get="batch <- Batch.read where id == {param\(:id\)}">)
    assert record =~ "<PageHeader title={batch.label}>"

    assert record =~
             ~s(<Button :pm-run={update\(batch\)} :pm-open-in="modal" variant={:solid}>Edit</Button>)

    assert record =~ ~s(<Button :pm-to="BatchesPage">All batches</Button>)
    assert record =~ ~s(<Value label="Batch number">{batch.batch_number}</Value>)
    assert record =~ ~s(<Value label="Stage">{pm_text\(batch.stage\)}</Value>)
  end

  # A capitalized `short_name` (`:Taster`) still names snake_case variables,
  # a label that is a calculation is the linked first column, and a resource
  # without a create or an update has no empty `:actions`.
  test "a capitalized short name, a calculated label and no create or update" do
    project =
      run(["PyroManiac.Fixtures.Brew.Taster", "--app", "PyroManiac.Fixtures.ComponentsUI"])

    list = source(project, "lib/test_web/tasters_page.ex")
    assert list =~ ~s(route "/tasters")
    assert list =~ ~s(:pm-read="tasters <- Taster.read where {f} sort full_name page 25")

    assert list =~
             ~s(<:col :pm-column={:full_name} :let={taster}><Link :pm-to="TasterPage\(id: {taster.id}\)" :pm-open-in="modal">{taster.full_name}</Link></:col>)

    assert list =~ ~s(<PageHeader title="Tasters" />)
    refute list =~ "New taster"

    record = source(project, "lib/test_web/taster_page.ex")
    assert record =~ ~s(<div :pm-get="taster <- Taster.read where id == {param\(:id\)}">)
    assert record =~ "<PageHeader title={taster.label}>"
    assert record =~ "A taster: its fields."
    refute record =~ "Edit"
  end

  test "--list, --record and --route name the pages" do
    project =
      run([
        "PyroManiac.Fixtures.Brew.Batch",
        "--app",
        "PyroManiac.Fixtures.ComponentsUI",
        "--list",
        "TestWeb.Brews",
        "--record",
        "TestWeb.Brew",
        "--route",
        "/brews"
      ])

    assert source(project, "lib/test_web/brews.ex") =~ ~s(route "/brews")
    assert source(project, "lib/test_web/brew.ex") =~ ~s(route "/brews/:id")
  end

  test "a resource without PyroManiac.Resource is an issue" do
    assert_has_issue(
      run(["PyroManiac.Fixtures.Brew.Blob"]),
      &(&1 =~ "is not an Ash resource with the extension PyroManiac.Resource")
    )
  end

  test "an app without pyro_components is an issue" do
    assert_has_issue(
      run(["PyroManiac.Fixtures.Brew.Batch", "--app", "PyroManiac.Fixtures.UI"]),
      &(&1 =~ "add Pyro.Components to its `libraries`")
    )
  end

  test "a module that is not an app is an issue" do
    assert_has_issue(
      run(["PyroManiac.Fixtures.Brew.Batch", "--app", "PyroManiac.Fixtures.Brew.Batch"]),
      &(&1 =~ "is not a PyroManiac.App: pass the app with --app")
    )
  end

  test "a resource without an exposed primary read is an issue" do
    assert_has_issue(
      run(["PyroManiac.Fixtures.Brew.FilterPreset"]),
      &(&1 =~ "exposes no primary read")
    )
  end
end
