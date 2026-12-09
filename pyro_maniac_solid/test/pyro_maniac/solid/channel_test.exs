defmodule PyroManiac.Solid.ChannelTest do
  use ExUnit.Case, async: true

  alias PyroManiac.Solid.Channel
  alias PyroManiac.Solid.Test.Widget

  # The `"change"` payload names who made the change, so a Card that edits
  # the record can say who changed it.

  defp notification(actor) do
    %Ash.Notifier.Notification{
      resource: Widget,
      data: struct(Widget, id: "w1"),
      action: %{type: :update},
      actor: actor
    }
  end

  test "a change names its actor by id, name and initials" do
    change = Channel.change(notification(%{id: "u1", name: "Ada Lovelace"}))

    assert change["id"] == "w1"
    assert change["type"] == "update"
    assert change["actor"] == %{"id" => "u1", "name" => "Ada Lovelace", "initials" => "AL"}
  end

  test "a change without an actor has none" do
    assert Channel.change(notification(nil))["actor"] == nil
  end
end
