defmodule Brewery.Production.Comment do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, PyroManiac.Comments, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "comments"
    repo Brewery.Repo

    check_constraints do
      check_constraint :batch_id, "comments_on_one_record", check: "num_nonnulls(batch_id) = 1"
    end

    references do
      reference :batch, on_delete: :delete
      reference :parent, on_delete: :nilify
    end
  end

  resource do
    description "A comment on a batch: the thread next to the batch, with mentions."
    plural_name :comments
  end

  pyro_maniac do
    default_label :body

    realtime do
      mode :auto
      prefix "comment"
    end

    expose [:read, :thread] do
      loads [:*]
      filter [:*]
      sort [:*]
    end

    expose [:create, :edit, :delete, :people]
  end

  comments do
    on batch: Brewery.Production.Batch
    author(Brewery.Accounts.User)
    notifications(Brewery.Production.Notification)
  end

  typescript do
    type_name "Comment"
  end

  policies do
    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end

    # Viewers read the threads; the other roles comment.
    policy action_type(:create) do
      forbid_if {Brewery.Checks.ActorRole, roles: [:viewer]}
      authorize_if always()
    end
  end
end
