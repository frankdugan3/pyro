defmodule Pyro.Studio.WatcherTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Watcher

  test "relevant?/1 skips editor temp files" do
    assert Watcher.relevant?("/x/lib/button.ex")
    refute Watcher.relevant?("/x/lib/.#button.ex")
    refute Watcher.relevant?("/x/lib/button.ex~")
    refute Watcher.relevant?("/x/lib/button.swp")
  end

  @tag :capture_log
  test "debounces bursts of events into one run" do
    test = self()

    {:ok, pid} =
      Watcher.start_link(
        name: nil,
        dir: "/nonexistent/lib",
        debounce: 50,
        on_change: fn -> send(test, :changed) end
      )

    for _ <- 1..5, do: send(pid, {:file_event, self(), {"/x/lib/a.ex", [:modified]}})
    send(pid, {:file_event, self(), {"/x/lib/.#a.ex", [:modified]}})

    assert_receive :changed, 500
    refute_receive :changed, 150

    send(pid, {:file_event, self(), {"/x/lib/b.ex", [:modified]}})
    assert_receive :changed, 500
  end
end
