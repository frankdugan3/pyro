defmodule Brewery.Production.Notification do
  @moduledoc false
  use Ash.Resource,
    otp_app: :brewery,
    domain: Brewery.Production,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [PyroManiac.Resource, PyroManiac.Notifications, AshTypescript.Resource],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "notifications"
    repo Brewery.Repo

    references do
      reference :recipient, on_delete: :delete
      reference :batch, on_delete: :delete
      reference :shipment, on_delete: :delete
    end
  end

  resource do
    description "What a user should see: a mention in a comment, a batch assigned to them."
    plural_name :notifications
  end

  pyro_maniac do
    default_label :text

    realtime do
      mode :auto
      prefix "notification"
    end

    expose :unread do
      loads [:*]
      filter [:*]
      sort [:*]
    end

    expose [:mark_read, :mark_all_read]
  end

  notifications do
    recipient(Brewery.Accounts.User)
    on batch: Brewery.Production.Batch, shipment: Brewery.Production.Shipment
    kinds(assigned: "You brew %{label}.")
  end

  typescript do
    type_name "Notification"
  end

  policies do
    policy actor_absent() do
      access_type :strict
      forbid_if always()
    end
  end
end
