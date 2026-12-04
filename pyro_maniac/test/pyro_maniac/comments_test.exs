defmodule PyroManiac.CommentsTest.User do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.CommentsTest.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer]

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
  end

  actions do
    defaults [:read, create: [:name]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule PyroManiac.CommentsTest.Post do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.CommentsTest.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource]

  pyro_maniac do
    default_label :title
  end

  attributes do
    uuid_primary_key :id
    attribute :title, :string, public?: true
    attribute :secret, :boolean, default: false, public?: true
  end

  relationships do
    belongs_to :owner, PyroManiac.CommentsTest.User, public?: true
  end

  changes do
    change {PyroManiac.Notifications.Notify,
            in: PyroManiac.CommentsTest.Notification,
            kind: "assigned",
            to: [:owner],
            changing: :owner_id},
           on: [:create, :update]
  end

  actions do
    defaults [:read, create: [:title, :secret, :owner_id], update: [:title, :owner_id]]
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(secret == false)
    end

    policy action_type([:create, :update]) do
      authorize_if always()
    end
  end
end

defmodule PyroManiac.CommentsTest.Comment do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.CommentsTest.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Comments]

  comments do
    on post: PyroManiac.CommentsTest.Post
    author(PyroManiac.CommentsTest.User)
    notifications(PyroManiac.CommentsTest.Notification)
  end
end

defmodule PyroManiac.CommentsTest.Notification do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.CommentsTest.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Notifications]

  notifications do
    recipient(PyroManiac.CommentsTest.User)
    on post: PyroManiac.CommentsTest.Post
    kinds(assigned: "You own %{label}.")
  end
end

defmodule PyroManiac.CommentsTest.Prefs do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.CommentsTest.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Preferences]

  preferences do
    owner PyroManiac.CommentsTest.User
  end

  identities do
    identity :unique_owner, [:owner_id], pre_check_with: PyroManiac.CommentsTest.Domain
  end
end

defmodule PyroManiac.CommentsTest.Domain do
  @moduledoc false
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource PyroManiac.CommentsTest.User
    resource PyroManiac.CommentsTest.Post
    resource PyroManiac.CommentsTest.Comment
    resource PyroManiac.CommentsTest.Notification
    resource PyroManiac.CommentsTest.Prefs
  end
end

defmodule PyroManiac.CommentsTest do
  use ExUnit.Case, async: false

  alias PyroManiac.CommentsTest.{Comment, Notification, Post, Prefs, User}

  doctest PyroManiac.Comments.Markdown
  doctest PyroManiac.Notifications

  setup do
    for r <- [User, Post, Comment, Notification, Prefs], do: Ash.DataLayer.Ets.stop(r)
    ana = Ash.create!(User, %{name: "Ana"}, authorize?: false)
    ben = Ash.create!(User, %{name: "Ben"}, authorize?: false)
    post = Ash.create!(Post, %{title: "IPA"}, actor: ana)
    secret = Ash.create!(Post, %{title: "Secret", secret: true}, actor: ana)
    %{ana: ana, ben: ben, post: post, secret: secret}
  end

  describe "PyroManiac.Comments" do
    test "adds the fields, the relationships and the actions" do
      for name <- [
            :id,
            :body,
            :mentions,
            :edited_at,
            :deleted_at,
            :inserted_at,
            :post_id,
            :author_id,
            :parent_id
          ] do
        assert Ash.Resource.Info.attribute(Comment, name), "no #{name}"
      end

      for name <- [:read, :thread, :create, :edit, :delete, :people] do
        assert Ash.Resource.Info.action(Comment, name), "no #{name}"
      end

      assert PyroManiac.Comments.comments?(Comment)
      assert PyroManiac.Comments.relationship_to(Comment, Post) == :post
    end

    test "the author is the actor; a comment is on exactly one record", %{ana: ana, post: post} do
      comment = Ash.create!(Comment, %{body: "Smells of citrus.", post_id: post.id}, actor: ana)
      assert comment.author_id == ana.id

      assert {:error, _} = Ash.create(Comment, %{body: "Nowhere."}, actor: ana)
      assert {:error, _} = Ash.create(Comment, %{body: " ", post_id: post.id}, actor: ana)
    end

    test "a comment is read by who may read its record", %{ana: ana, post: post, secret: secret} do
      Ash.create!(Comment, %{body: "Open.", post_id: post.id}, actor: ana)
      Ash.create!(Comment, %{body: "Hidden.", post_id: secret.id}, actor: ana)

      bodies =
        Comment
        |> Ash.read!(action: :thread, actor: ana, load: [:author_name])
        |> Enum.map(&{&1.body, &1.author_name})

      assert bodies == [{"Open.", "Ana"}]
    end

    test "authors edit and delete their own", %{ana: ana, ben: ben, post: post} do
      comment = Ash.create!(Comment, %{body: "First.", post_id: post.id}, actor: ana)

      assert {:error, %Ash.Error.Forbidden{}} =
               comment
               |> Ash.Changeset.for_update(:edit, %{body: "Mine now."}, actor: ben)
               |> Ash.update()

      edited =
        comment |> Ash.Changeset.for_update(:edit, %{body: "First!"}, actor: ana) |> Ash.update!()

      assert edited.body == "First!"
      assert edited.edited_at

      deleted = edited |> Ash.Changeset.for_update(:delete, %{}, actor: ana) |> Ash.update!()
      assert deleted.body == nil
      assert deleted.deleted_at
    end

    test "the people to mention: the name contains the query, ignoring case", %{ana: ana} do
      Ash.create!(User, %{name: "Anabel"}, authorize?: false)

      people = fn query, actor ->
        Comment
        |> Ash.ActionInput.for_action(:people, %{query: query}, actor: actor)
        |> Ash.run_action()
      end

      assert {:ok, [%{id: id, name: "Ana"}, %{name: "Anabel"}]} = people.("aNA", ana)
      assert id == ana.id
      assert {:ok, [%{name: "Ben"}]} = people.("EN", ana)
      assert {:error, %Ash.Error.Forbidden{}} = people.("an", nil)
    end

    test "a mention notifies the mentioned user", %{ana: ana, ben: ben, post: post} do
      Ash.create!(Comment, %{body: "@Ben look", post_id: post.id, mentions: [ben.id, ana.id]},
        actor: ana
      )

      assert [
               %{
                 kind: "mentioned",
                 values: %{"author" => "Ana", "excerpt" => "@Ben look"},
                 text: "Ana mentioned you: @Ben look",
                 post_id: post_id
               }
             ] = Ash.read!(Notification, action: :unread, actor: ben, load: [:text])

      assert post_id == post.id
      assert Ash.read!(Notification, action: :unread, actor: ana) == []
    end

    test "a body is Markdown as sanitized HTML; a mention without `mention_href` is text",
         %{ana: ana, ben: ben, post: post} do
      comment =
        Ash.create!(
          Comment,
          %{
            body: "**Dry hop** @Ben <script>alert(1)</script>",
            post_id: post.id,
            mentions: [ben.id]
          },
          actor: ana
        )

      %{body_html: html} = Ash.load!(comment, :body_html, actor: ana)

      assert html ==
               ~s|<p><strong>Dry hop</strong> @Ben &lt;script&gt;alert(1)&lt;/script&gt;</p>|
    end

    test "a notification's text is its kind's message in the reader's locale" do
      assert PyroManiac.Notifications.text(Notification, "assigned", %{"label" => "IPA"}) ==
               "You own IPA."

      assert PyroManiac.Notifications.text(Notification, "unknown", %{}) == "unknown"
    end
  end

  describe "PyroManiac.Notifications" do
    test "a rule notifies the user at the path, not the actor", %{ana: ana, ben: ben, post: post} do
      post |> Ash.Changeset.for_update(:update, %{owner_id: ben.id}, actor: ana) |> Ash.update!()

      assert [%{text: "You own IPA.", kind: "assigned", values: %{"label" => "IPA"}} = n] =
               Ash.read!(Notification, action: :unread, actor: ben, load: [:text])

      # Another user cannot read or mark it.
      assert Ash.read!(Notification, actor: ana) == []

      assert {:error, %Ash.Error.Forbidden{}} =
               n |> Ash.Changeset.for_update(:mark_read, %{}, actor: ana) |> Ash.update()

      post |> Ash.Changeset.for_update(:update, %{title: "IPA 2"}, actor: ana) |> Ash.update!()
      assert length(Ash.read!(Notification, action: :unread, actor: ben)) == 1

      Ash.create!(Post, %{title: "Mine", owner_id: ben.id}, actor: ben)
      assert length(Ash.read!(Notification, action: :unread, actor: ben)) == 1
    end

    test "mark_all_read marks the actor's own", %{ana: ana, ben: ben, post: post} do
      post |> Ash.Changeset.for_update(:update, %{owner_id: ben.id}, actor: ana) |> Ash.update!()
      post |> Ash.Changeset.for_update(:update, %{owner_id: ana.id}, actor: ben) |> Ash.update!()

      assert {:ok, 1} =
               Notification
               |> Ash.ActionInput.for_action(:mark_all_read, %{}, actor: ben)
               |> Ash.run_action()

      assert Ash.read!(Notification, action: :unread, actor: ben) == []
      assert length(Ash.read!(Notification, action: :unread, actor: ana)) == 1
    end
  end

  describe "PyroManiac.Preferences" do
    test "save merges the actor's values; users read their own", %{ana: ana, ben: ben} do
      Ash.create!(Prefs, %{values: %{"data-theme" => "dark", "pyro-locale" => "de"}},
        action: :save,
        actor: ana
      )

      Ash.create!(Prefs, %{values: %{"pyro-locale" => "", "data-density" => "compact"}},
        action: :save,
        actor: ana
      )

      assert PyroManiac.Preferences.values(Prefs, ana) == %{
               "data-theme" => "dark",
               "data-density" => "compact"
             }

      assert PyroManiac.Preferences.values(Prefs, ben) == %{}
      assert PyroManiac.Preferences.values(Prefs, nil) == %{}
      assert Ash.read!(Prefs, actor: ben) == []
    end

    test "save keeps the user's keys of KeyboardHelp (`pyro-shortcuts`)", %{ana: ana} do
      keys = Jason.encode!(%{"PyroManiac:record_next" => "N", "PyroManiac:filter" => ""})
      Ash.create!(Prefs, %{values: %{"pyro-shortcuts" => keys}}, action: :save, actor: ana)

      Ash.create!(Prefs, %{values: %{"data-theme" => "dark"}}, action: :save, actor: ana)

      assert PyroManiac.Preferences.values(Prefs, ana) == %{
               "pyro-shortcuts" => keys,
               "data-theme" => "dark"
             }

      # Reset all: KeyboardHelp sends an empty value.
      Ash.create!(Prefs, %{values: %{"pyro-shortcuts" => ""}}, action: :save, actor: ana)
      assert PyroManiac.Preferences.values(Prefs, ana) == %{"data-theme" => "dark"}
    end
  end
end
