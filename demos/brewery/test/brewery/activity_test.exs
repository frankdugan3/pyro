defmodule Brewery.ActivityTest do
  @moduledoc """
  The comments, the activity and the notifications of a batch
  (`PyroManiac.Comments`, AshPaperTrail, `PyroManiac.Notifications`) and
  the settings of a user (`PyroManiac.Preferences`), on the server.
  """
  use Brewery.DataCase, async: true

  alias Brewery.Accounts.UserPreferences
  alias Brewery.Factory
  alias Brewery.Production.{Batch, Comment, Notification}

  require Ash.Query

  setup do
    admin = Factory.user(:admin)
    brewer = Factory.user(:brewer, %{name: "Ana Brewer"})
    staff = Factory.staff(admin, %{name: "Ana Brewer", user_id: brewer.id})
    batch = Factory.batch(admin)
    %{admin: admin, brewer: brewer, staff: staff, batch: batch}
  end

  test "a brewer assigned to a batch gets a notification", ctx do
    ctx.batch
    |> Ash.Changeset.for_update(:update, %{brewer_id: ctx.staff.id}, actor: ctx.admin)
    |> Ash.update!()

    assert [%{kind: "assigned", values: values, text: text, batch_id: batch_id}] =
             Ash.read!(Notification, action: :unread, actor: ctx.brewer, load: [:text])

    assert values == %{"label" => ctx.batch.batch_number}
    assert text == "You brew #{ctx.batch.batch_number}."
    assert batch_id == ctx.batch.id
    assert Ash.read!(Notification, action: :unread, actor: ctx.admin) == []

    # The text is built when it is read, in the reader's locale.
    Gettext.with_locale(BreweryWeb.Gettext, "de", fn ->
      assert [%{text: german}] =
               Ash.read!(Notification, action: :unread, actor: ctx.brewer, load: [:text])

      assert german == "Du braust #{ctx.batch.batch_number}."
    end)

    assert "You brew %{label}." in PyroManiac.Gettext.msgids(:brewery)
  end

  test "a comment's body is Markdown, sanitized, its mentions links", ctx do
    comment =
      Ash.create!(
        Comment,
        %{
          body: "**Dry hop** tomorrow, @Ana Brewer? <img src=x onerror=alert(1)>",
          batch_id: ctx.batch.id,
          mentions: [ctx.brewer.id]
        },
        actor: ctx.admin
      )

    assert %{body_html: html, mentioned_people: [%{"name" => "Ana Brewer"}]} =
             Ash.load!(comment, [:body_html, :mentioned_people], actor: ctx.admin)

    assert html =~ "<strong>Dry hop</strong>"

    # Brewery has no page of a person (no `mention_href`): a mention is text.
    assert html =~ "@Ana Brewer"
    refute html =~ "<a "

    refute html =~ "<img"
  end

  test "a mention notifies the mentioned user; the thread follows the batch", ctx do
    Ash.create!(
      Comment,
      %{body: "@Ana Brewer dry hop tomorrow?", batch_id: ctx.batch.id, mentions: [ctx.brewer.id]},
      actor: ctx.admin
    )

    assert [%{kind: "mentioned"}] = Ash.read!(Notification, action: :unread, actor: ctx.brewer)

    assert [%{body: "@Ana Brewer dry hop tomorrow?", author_name: "Admin Tester"}] =
             Comment
             |> Ash.Query.filter(batch_id == ^ctx.batch.id)
             |> Ash.Query.load(:author_name)
             |> Ash.read!(action: :thread, actor: ctx.brewer)

    assert %{comment_count: 1} = Ash.load!(ctx.batch, :comment_count, actor: ctx.admin)
  end

  test "a new notification and Mark all read go out over PubSub", ctx do
    topic = PyroManiac.Realtime.topic(Notification, "*")
    Ash.Notifier.PubSub.Info.module(Notification).subscribe(topic)

    Ash.create!(
      Comment,
      %{body: "@Ana Brewer taste it", batch_id: ctx.batch.id, mentions: [ctx.brewer.id]},
      actor: ctx.admin
    )

    assert_receive %{topic: ^topic, event: "notify"}

    assert {:ok, 1} =
             Notification
             |> Ash.ActionInput.for_action(:mark_all_read, %{}, actor: ctx.brewer)
             |> Ash.run_action()

    assert_receive %{topic: ^topic, event: "mark_read"}
  end

  test "a viewer reads the thread but does not comment", ctx do
    viewer = Factory.user(:viewer)

    assert {:error, %Ash.Error.Forbidden{}} =
             Ash.create(Comment, %{body: "Hi", batch_id: ctx.batch.id}, actor: viewer)
  end

  test "each change of a batch is a version, with its actor and its changes", ctx do
    ctx.batch
    |> Ash.Changeset.for_update(:advance, %{}, actor: ctx.admin)
    |> Ash.update!()

    versions =
      Batch.Version
      |> Ash.Query.filter(version_source_id == ^ctx.batch.id)
      |> Ash.Query.sort(version_inserted_at: :asc)
      |> Ash.read!(actor: ctx.brewer)

    assert [%{version_action_name: :create}, %{version_action_name: :advance} = advance] =
             versions

    assert advance.user_id == ctx.admin.id
    assert advance.changes["stage"] == "brewing"
  end

  test "the preferences of a user are theirs", ctx do
    Ash.create!(UserPreferences, %{values: %{"pyro-locale" => "de"}},
      action: :save,
      actor: ctx.brewer
    )

    assert PyroManiac.Preferences.values(UserPreferences, ctx.brewer) == %{"pyro-locale" => "de"}
    assert PyroManiac.Preferences.values(UserPreferences, ctx.admin) == %{}
  end
end
