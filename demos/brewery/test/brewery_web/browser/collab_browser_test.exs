defmodule BreweryWeb.Browser.CollabBrowserTest do
  @moduledoc """
  Comments, activity, notifications and preferences in headless Chromium,
  over the demo data: a comment with a mention in the drawer of a batch
  (`:pm-comments`), a comment's files under its body, a file that the
  composer uploads and the post attaches, "… is typing…" while
  another user writes, its activity (`:pm-activity` on a Timeline: its versions and its comments), a
  recipe's activity (who attached which file), the notification of
  a brewer assigned to a batch (`:pm-notifications` on BreweryWeb.Shell), and
  the choices of Preferences kept on the server.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, Comment, Notification, Staff}

  require Ash.Query

  @moduletag :playwright

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)
    admin = seeded("admin@brewery.test")
    %{conn: sign_in(conn, admin), admin: admin, ana: seeded("brewer@brewery.test")}
  end

  defp seeded(email) do
    Brewery.Accounts.User
    |> Ash.Query.filter(email == ^email)
    |> Ash.read_one!(authorize?: false)
    |> Factory.signed_in()
  end

  defp sign_in(conn, user) do
    add_session_cookie(
      conn,
      [value: %{"user_token" => user.__metadata__.token}],
      BreweryWeb.Endpoint.session_options()
    )
  end

  defp batch(number, actor) do
    Batch
    |> Ash.Query.filter(batch_number == ^number)
    |> Ash.read_one!(actor: actor)
  end

  @drawer ".pyro-drawer dialog[open]"

  test "a comment with a mention in the drawer of a batch notifies the person",
       %{conn: conn, admin: admin, ana: ana} do
    b = batch("B-2026-040", admin)

    # The people of a mention are read on the server for the query: "Brew"
    # is inside the name, and the list shows no one before the `@`.
    conn
    |> visit("/batches/#{b.id}")
    |> assert_has("h1", text: "B-2026-040")
    |> click_button("Comments")
    |> assert_has("#{@drawer} h1", text: "Comments on B-2026-040")
    |> assert_has("#{@drawer} [data-part~=empty]", text: "No comments yet.")
    |> refute_has("#{@drawer} [role=option]")
    |> type("#{@drawer} textarea", "**Dry hop** tomorrow, @Brew")
    |> click("#{@drawer} [role=option]:not([hidden])", "Ana Brewer")
    |> click_button("#{@drawer} button", "Post")
    |> assert_has("#{@drawer} [data-part~=body-html] strong", text: "Dry hop")
    |> assert_has("#{@drawer} [data-part~=body-html]", text: "@Ana Brewer")
    |> refute_has("#{@drawer} [data-part~=body-html] a")
    |> assert_has("#{@drawer} [data-part~=author]", text: "Alex Admin")

    [comment] =
      Comment
      |> Ash.Query.filter(batch_id == ^b.id)
      |> Ash.read!(actor: admin)

    assert comment.mentions == [ana.id]
    assert comment.body == "**Dry hop** tomorrow, @Ana Brewer"

    assert Enum.any?(
             unread(ana),
             &(&1.text == "Alex Admin mentioned you: **Dry hop** tomorrow, @Ana Brewer")
           )
  end

  test "a raw tag in a comment is text, never markup", %{conn: conn, admin: admin} do
    b = batch("B-2026-040", admin)

    Ash.create!(Comment, %{batch_id: b.id, body: "<img src=x onerror=alert(1)> _ok_"},
      actor: admin
    )

    conn
    |> visit("/batches/#{b.id}/comments")
    |> assert_has("[data-part~=body-html] em", text: "ok")
    |> assert_has("[data-part~=body-html]", text: "<img src=x onerror=alert(1)>")
    |> refute_has("[data-part~=body-html] img")
  end

  test "a comment's files show under its body", %{conn: conn, admin: admin} do
    b = batch("B-2026-040", admin)
    comment = Ash.create!(Comment, %{batch_id: b.id, body: "The gravity log."}, actor: admin)

    # The fixture: a comment has no update for the actor, so the file goes
    # straight to the comment that exists.
    {:ok, _} =
      AshStorage.Operations.attach(comment, :files, "day,sg\n1,1.052\n",
        filename: "gravity.csv",
        content_type: "text/csv",
        authorize?: false
      )

    conn
    |> visit("/batches/#{b.id}/comments")
    |> assert_has("[data-comment='#{comment.id}'] [data-part~=attachment]", text: "gravity.csv")
  end

  test "the composer's file button uploads a file, and the post attaches it",
       %{conn: conn, admin: admin} do
    b = batch("B-2026-040", admin)
    path = Path.join(System.tmp_dir!(), "mash-log.csv")
    File.write!(path, "min,temp\n0,66\n")

    # The file input is hidden behind the file button ("Attach files"),
    # which opens it.
    conn
    |> visit("/batches/#{b.id}/comments")
    |> assert_has("h1", text: "Comments on B-2026-040")
    |> assert_has("button[data-part~=attach]", text: "Attach files")
    |> type("textarea", "The mash log.")
    |> unwrap(fn %{frame_id: frame} ->
      {:ok, _} =
        PlaywrightEx.Frame.set_input_files(frame,
          selector: "[data-part~=file-input]",
          local_paths: [path],
          timeout: 5_000
        )
    end)
    |> assert_has("[data-part~=pending-file]", text: "mash-log.csv")
    |> refute_has("[data-part~=file-status]", text: "Uploading…")
    |> click_button("Post")
    |> assert_has("[data-part~=attachment]", text: "mash-log.csv")
    |> refute_has("[data-part~=pending-file]")

    [comment] =
      Comment
      |> Ash.Query.filter(batch_id == ^b.id)
      |> Ash.read!(actor: admin, load: [files: :blob])

    assert comment.body == "The mash log."
    assert [%{blob: %{filename: "mash-log.csv"}}] = comment.files
  end

  test "someone writing a comment is typing for the others", %{conn: conn, admin: admin} = ctx do
    b = batch("B-2026-040", admin)

    conn =
      conn
      |> visit("/batches/#{b.id}/comments")
      |> assert_has("h1", text: "Comments on B-2026-040")
      |> refute_has("[data-part~=typing]", text: "typing")

    ctx
    |> Map.take(PhoenixTest.Playwright.Config.setup_keys())
    |> PhoenixTest.Playwright.Config.validate!()
    |> PhoenixTest.Playwright.Case.new_session(ctx)
    |> sign_in(ctx.ana)
    |> visit("/batches/#{b.id}/comments")
    |> assert_has("h1", text: "Comments on B-2026-040")
    |> type("textarea", "Dry hop at noon")

    assert_has(conn, "[data-part~=typing]", text: "Ana Brewer is typing…")
  end

  test "the activity of a batch: its changes, labelled, and its comments, by time",
       %{conn: conn, admin: admin} do
    b = Factory.batch(admin, %{batch_number: "B-2026-902"})
    b = Ash.update!(b, %{notes: "Smells of citrus."}, actor: admin)
    Ash.create!(Comment, %{batch_id: b.id, body: "Looks good."}, actor: admin)
    b |> Ash.Changeset.for_update(:advance, %{}, actor: admin) |> Ash.update!()

    conn
    |> visit("/batches/#{b.id}?tab=activity")
    |> assert_has("[role=tab][aria-selected=true]", text: "Activity")
    |> assert_has(".pyro-timeline", text: "Alex Admin created it")
    |> assert_has(".pyro-timeline", text: "Alex Admin changed Notes to Smells of citrus.")
    |> assert_has(".pyro-timeline", text: "Alex Admin commented: Looks good.")
    # The action and the enum value by their labels, not their names.
    |> assert_has(".pyro-timeline li", text: "Alex Admin ran Advance:")
    |> assert_has(".pyro-timeline li", text: "Stage to Brewing")
  end

  test "the activity of a recipe: its files, by who attached them", %{conn: conn, admin: admin} do
    recipe = Factory.recipe(admin, %{name: "Attached Pale"})
    path = Path.join(System.tmp_dir!(), "recipe.pdf")
    File.write!(path, "%PDF-1.4\n")

    # The route of the generated forms (`POST /attach`) marks the blob with
    # the actor, who the event names.
    {:ok, _} =
      PyroManiac.Storage.attach(
        :brewery,
        %{
          "resource" => "Brewery.Production.Recipe",
          "id" => recipe.id,
          "attachment" => "photos",
          "file" => %Plug.Upload{
            path: path,
            filename: "recipe.pdf",
            content_type: "application/pdf"
          }
        },
        %{actor: admin, tenant: nil, context: %{}}
      )

    # A file attached another way has no mark: the event names no one.
    {:ok, _} =
      AshStorage.Operations.attach(recipe, :photos, "png",
        filename: "label.png",
        content_type: "image/png",
        actor: admin
      )

    conn
    |> visit("/recipes/#{recipe.id}?tab=activity")
    |> assert_has("[role=tab][aria-selected=true]", text: "Activity")
    |> assert_has(".pyro-timeline li", text: "Alex Admin attached recipe.pdf")
    |> assert_has(".pyro-timeline li", text: "label.png attached")
  end

  test "a brewer assigned to a batch sees the notification, which opens the batch",
       %{conn: conn, admin: admin, ana: ana} do
    b = Factory.batch(admin, %{batch_number: "B-2026-901"})

    staff =
      Staff
      |> Ash.Query.filter(user_id == ^ana.id)
      |> Ash.read_one!(actor: admin)

    Ash.update!(b, %{brewer_id: staff.id}, actor: admin)

    conn
    |> sign_in(ana)
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> assert_has(".pyro-notifications [data-part~=count]")
    |> click(".pyro-notifications [data-part~=trigger]")
    |> click(".pyro-notifications [data-part~=open]", "You brew B-2026-901.")
    |> assert_path("/batches/#{b.id}")
    |> assert_has("h1", text: "B-2026-901")

    assert_eventually(fn ->
      ana |> unread() |> Enum.all?(&(&1.text != "You brew B-2026-901."))
    end)
  end

  test "the choices of Preferences are kept on the server", %{conn: conn, admin: admin} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> click_button("Account: Alex Admin")
    |> click("[role=dialog]:popover-open [data-preference=theme] [data-value=dark]")
    |> assert_has("html[data-pyro-theme=dark]")

    assert_eventually(fn ->
      PyroManiac.Preferences.values(Brewery.Accounts.UserPreferences, admin)
      |> Map.values()
      |> Enum.member?("dark")
    end)

    # Another browser: the saved choice applies.
    conn
    |> evaluate("localStorage.clear()")
    |> visit("/today")
    |> assert_has("html[data-pyro-theme=dark]")
  end

  defp unread(user) do
    Notification
    |> Ash.Query.for_read(:unread, %{}, actor: user)
    |> Ash.read!(actor: user, page: [limit: 250], load: [:text])
    |> Map.get(:results)
  end

  defp assert_eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the condition did not hold")
      true -> Process.sleep(100) && assert_eventually(fun, tries - 1)
    end
  end
end
