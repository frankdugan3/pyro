defmodule PyroManiac.Template.ShellTest do
  # What the shell of an app needs from a template: the user of the session
  # (`actor`, `actor:` of `PyroManiac.App`) and links to the routes of
  # the server (`:pm-to="/sign-out"`).
  use ExUnit.Case, async: true

  defmodule UI do
    @moduledoc false
    use PyroManiac.App,
      libraries: [PyroManiac.Fixtures.Library],
      design: "test/support/template/design.json",
      frameworks: [:solid],
      solid_output: "tmp/shell_test/solid",
      actor: PyroManiac.Fixtures.Brew.Staff
  end

  defp compile(app, template) do
    name = "PyroManiac.Template.ShellTest.C#{System.unique_integer([:positive])}"

    [{module, _} | _] =
      Code.compile_string(~s'''
      defmodule #{name} do
        use #{inspect(app)}, :component

        component :shell_probe do
          template ~PYRO"""
          <div>#{String.trim(template)}</div>
          """
        end
      end
      ''')
      |> Enum.reverse()

    files = Map.new(Pyro.App.files(app, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)
    tsx
  end

  defp error(app, template) do
    assert_raise Spark.Error.DslError, fn -> compile(app, template) end
  end

  describe "actor" do
    test "the app's actor: typed by its resource, nil when no one is signed in" do
      tsx =
        compile(UI, ~S"""
        <p :if={actor != nil}>{actor.name} {pm_text(actor.active)}</p>
        """)

      assert tsx =~ "<Show when={pyroManiacActor()}>"
      assert tsx =~ "actor().name"
      assert tsx =~ ~S|fn.pmText(actor().active, "boolean"|

      # A field that the resource does not have.
      assert error(UI, ~S|<p :if={actor != nil}>{actor.email}</p>|).message =~
               "email"

      # It may be nil.
      assert error(UI, ~S|<p>{actor.name}</p>|)
    end

    test "an app without `actor:` has none" do
      assert error(PyroManiac.Fixtures.UI, ~S|<p :if={actor != nil}>x</p>|).message =~
               "actor"
    end

    test "the actor as the client reads it: the public fields by their client names" do
      user = %PyroManiac.Fixtures.Brew.Staff{id: "u1", name: "Ada", active: true}

      assert PyroManiac.App.actor(UI, user) == %{
               "id" => "u1",
               "name" => "Ada",
               "active" => true
             }

      # A nil field is left out: the templates read nil as `undefined`.
      assert PyroManiac.App.actor(UI, %{user | name: nil}) == %{
               "id" => "u1",
               "active" => true
             }

      assert PyroManiac.App.actor(UI, nil) == nil
      assert PyroManiac.App.actor_resource(UI) == PyroManiac.Fixtures.Brew.Staff
      assert PyroManiac.App.actor_resource(PyroManiac.Fixtures.UI) == nil
    end
  end

  describe "a route of the server" do
    test "a link loads it in full, past the app's router" do
      tsx = compile(UI, ~S|<a :pm-to="/sign-out">Sign out</a>|)
      assert tsx =~ ~S|href={"/sign-out"}|
      assert tsx =~ ~S|pyroManiacServerRoute("/sign-out");|
      assert tsx =~ "import { pyroManiacServerRoute }"
    end

    test "a component that navigates by an event goes there by it" do
      tsx =
        compile(
          UI,
          ~S|<PyroManiac.Fixtures.Button :pm-to="/sign-out">Sign out</PyroManiac.Fixtures.Button>|
        )

      assert tsx =~ ~S|pyroManiacGoServer("/sign-out")|
    end

    test "a path with values or spaces, and `:pm-open-in`, are errors" do
      assert error(UI, ~S|<a :pm-to="/a b">x</a>|).message =~
               "A route of the server is a path without spaces or values"

      assert error(UI, ~S|<a :pm-to="/sign-out" :pm-open-in="modal">x</a>|).message =~
               "is a route of the server"
    end
  end
end
