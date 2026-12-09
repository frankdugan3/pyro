defmodule PyroManiac.Template.CollabTest do
  # The checks of `:pm-comments` and `:pm-notifications`
  # (`PyroManiac.Template.Ash.Collab`): the directive names its resource,
  # which has the extension.
  use ExUnit.Case, async: true

  alias Pyro.Template.{Parser, Types}
  alias PyroManiac.Template.Ash

  @ext [Ash]

  defp component(module),
    do: if(Pyro.Component.component?(module), do: Pyro.Component.Info.ir(module))

  defp messages(source) do
    {:ok, nodes} = Parser.parse(source, extensions: @ext, env: __ENV__)

    {_nodes, errors} =
      Types.check(
        nodes,
        Types.standalone_env(props: [id: :id], extensions: @ext, component: &component/1)
      )

    Enum.map(errors, & &1.message)
  end

  defp on_batch(directive),
    do: """
    <div :pm-get="batch <- PyroManiac.Fixtures.Brew.Batch.read where id == {id}">
      <PyroManiac.Fixtures.Stack #{directive} />
    </div>
    """

  test "`:pm-comments` finds the comment resource by a `has_many`, or takes it named" do
    assert [message] = messages(on_batch(":pm-comments={batch}"))
    assert message =~ "Batch has no `has_many` to a comment resource"
    assert message =~ ":pm-comments={{batch, MyApp.Production.Comment}}"

    assert [message] = messages(~S|<PyroManiac.Fixtures.Stack :pm-comments={1} />|)
    assert message =~ "takes a record of a resource"

    assert [message] = messages(on_batch(":pm-comments={{batch, nope}}"))
    assert message =~ "names the comment resource second, written whole"

    assert [message] =
             messages(on_batch(":pm-comments={{batch, PyroManiac.Fixtures.Brew.Recipe}}"))

    assert message =~ "Recipe is not a comment resource: add `PyroManiac.Comments`"

    assert [message] = messages(on_batch(":pm-comments={{batch, PyroManiac.Nope}}"))
    assert message =~ "`PyroManiac.Nope` is not an Ash resource"
  end

  test "`:pm-activity` needs versions or comments, and takes a named comment resource" do
    assert [message] = messages(on_batch(":pm-activity={batch}"))

    assert message =~
             "Batch has no versions (AshPaperTrail), no files (AshStorage) and no comments"

    assert [message] =
             messages(on_batch(":pm-activity={{batch, PyroManiac.Fixtures.Brew.Recipe}}"))

    assert message =~ "Recipe is not a comment resource"

    assert [message] = messages(~S|<PyroManiac.Fixtures.Stack :pm-activity={1} />|)
    assert message =~ "takes a record of a resource"
  end

  test "`:pm-activity` on a record with files needs the time they were attached" do
    source = """
    <div :pm-get="test <- PyroManiac.Fixtures.Brew.QualityTest.read where id == {id}">
      <PyroManiac.Fixtures.Stack :pm-activity={test} />
    </div>
    """

    assert [message] = messages(source)
    assert message =~ "The files of QualityTest (`reports`) show in its activity"

    assert message =~
             "add `create_timestamp :inserted_at, public?: true` to the attributes of PyroManiac.Fixtures.Brew.Attachment"
  end

  defmodule UI do
    @moduledoc false
    # An app whose actor is the staff: a file's mark names one of them.
    use PyroManiac.App,
      libraries: [PyroManiac.Fixtures.Library],
      design: "test/support/template/design.json",
      frameworks: [:solid],
      solid_output: "tmp/collab_test/solid",
      actor: PyroManiac.Fixtures.Brew.Staff
  end

  defp activity_files(env) do
    source = """
    <div :pm-get="tasting <- PyroManiac.Fixtures.Brew.Tasting.read where id == {id}">
      <PyroManiac.Fixtures.Table :pm-activity={tasting} />
    </div>
    """

    {:ok, nodes} = Parser.parse(source, extensions: @ext, env: __ENV__)

    {nodes, []} =
      Types.check(
        nodes,
        Map.merge(
          Types.standalone_env(props: [id: :id], extensions: @ext, component: &component/1),
          env
        )
      )

    out = Pyro.Emitter.Solid.template_tsx(nodes, props: [id: :id], extensions: @ext)
    tsx = Enum.join(out.imports ++ out.setup ++ [out.jsx], "\n")

    assert tsx =~ "pyroCreateActivity({"
    assert tsx =~ ~s(versions: null,)
    assert tsx =~ ~s(comments: null,)

    [files] = Regex.run(~r/^  files: (.*),$/m, tsx, capture: :all_but_first)
    Jason.decode!(files)
  end

  test "`:pm-activity` shows the files of a record: which file, when, and the blob's mark" do
    assert activity_files(%{}) == %{
             "rpc" => "listTastings",
             "id" => "id",
             "files" => [
               %{
                 "field" => "photos",
                 "id" => "id",
                 "at" => "insertedAt",
                 "blob" => "blob",
                 "name" => "filename",
                 "metadata" => "metadata"
               }
             ],
             "uploader" => nil
           }
  end

  test "`:pm-activity` names who attached a file by the app's actor resource" do
    assert %{"uploader" => uploader} = activity_files(%{app: UI})

    assert uploader == %{
             "keys" => ["pyro_maniac_uploader", "pyroManiacUploader"],
             "rpc" => "listStaff",
             "id" => "id",
             "label" => "name"
           }
  end

  test "`:pm-notifications` takes the pages and the notification resource" do
    assert [message] =
             messages(~S|<PyroManiac.Fixtures.Stack :pm-notifications={[batch: SomePage]} />|)

    assert message =~ "{{[batch: BatchPage], MyApp.Production.Notification}}"

    assert [message] =
             messages(
               ~S|<PyroManiac.Fixtures.Stack :pm-notifications={{[batch: SomePage], PyroManiac.Fixtures.Brew.Batch}} />|
             )

    assert message =~ "Batch is not a notification resource"
  end
end
