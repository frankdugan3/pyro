defmodule PyroManiac.PresenterTest do
  use ExUnit.Case, async: false

  alias PyroManiac.Presenter
  alias PyroManiac.Scope

  doctest PyroManiac.Scope
  doctest PyroManiac.Presenter.Helpers

  # A module with the functions of a generated `<Lib>.Live.Format`.
  defmodule Format do
    def date(value, options), do: "date #{value} #{inspect(options)}"
    def datetime(value, options), do: "datetime #{inspect(value)} #{inspect(options)}"
    def number(value, options), do: "number #{value} #{inspect(options)}"
  end

  # A Gettext backend: the messages of the domain `pyro_maniac`.
  defmodule Backend do
    def lgettext(_locale, "pyro_maniac", _context, "Yes", _bindings), do: {:ok, "Ja"}

    def lgettext(_locale, "pyro_maniac", _context, "head brewer", _bindings),
      do: {:ok, "Braumeister"}

    def lgettext(_locale, _domain, _context, msgid, _bindings), do: {:default, msgid}
    def __gettext__(:default_locale), do: "en"
    def __gettext__(:interpolation), do: Gettext.Interpolation.Default
    def __gettext__(:known_locales), do: ["en", "de"]
    def __gettext__(_), do: nil
  end

  describe "the Pyro scope" do
    test "comes from the scope or its actor, with the defaults" do
      assert Scope.pyro_scope(%{locale: "de-AT", time_zone: "Europe/Vienna"}) ==
               %{locale: "de-AT", time_zone: "Europe/Vienna"}

      assert Scope.pyro_scope(%{actor: %{locale: :de}, tz: "Europe/Berlin"}) ==
               %{locale: "de", time_zone: "Europe/Berlin"}

      assert Scope.pyro_scope(nil) == %{locale: "en", time_zone: "Etc/UTC"}
    end
  end

  describe "with the Format module of the library" do
    setup do
      Application.put_env(:pyro_maniac, :format, Format)
      on_exit(fn -> Application.delete_env(:pyro_maniac, :format) end)
      %{scope: %{locale: "de", time_zone: "Europe/Berlin"}}
    end

    test "dates, datetimes and numbers go through it", %{scope: scope} do
      assert Presenter.present(~D[2026-11-28], scope) == "date 2026-11-28 [style: :medium]"

      assert Presenter.present(~U[2026-11-28 15:00:00Z], scope) ==
               ~s(datetime ~U[2026-11-28 15:00:00Z] [zone: "Europe/Berlin"])

      assert Presenter.present(~N[2026-11-28 15:00:00], scope) ==
               "datetime ~N[2026-11-28 15:00:00] []"

      assert Presenter.present(1234, scope) == "number 1234 []"

      assert Presenter.present(Decimal.new("12.50"), scope) ==
               "number 12.5 [min_fraction: 1, max_fraction: 1]"
    end

    test "a localized date-time keeps its own offset", %{scope: scope} do
      assert Presenter.Helpers.localized(~U[2026-11-28 15:00:00Z], scope) ==
               "datetime ~U[2026-11-28 15:00:00Z] [zone: :keep]"

      assert Presenter.Helpers.localized("vor 3 Tagen", scope) == "vor 3 Tagen"
    end
  end

  test "without it, values have their plain form" do
    assert Presenter.present(~D[2026-11-28], %{}) == "2026-11-28"
    assert Presenter.present(1234, %{}) == "1234"
    assert Presenter.present(~U[2026-11-28 15:00:00Z], %{tz: "Etc/UTC"}) == "2026-11-28 15:00 UTC"
    assert Presenter.present(Decimal.new("1.5")) == "1.5"
  end

  describe "messages" do
    test "Yes, No and the names of enum values are English without a backend" do
      assert Presenter.present(true) == "Yes"
      assert Presenter.present(false) == "No"
      assert Presenter.present(:head_brewer) == "head brewer"
    end

    test "they are messages of the backend's domain pyro_maniac" do
      Application.put_env(:pyro_maniac, :gettext, Backend)
      on_exit(fn -> Application.delete_env(:pyro_maniac, :gettext) end)

      assert Presenter.present(true) == "Ja"
      assert Presenter.present(false) == "No"
      assert Presenter.present(:head_brewer) == "Braumeister"
    end
  end
end
