defmodule PyroManiac.GettextTest do
  use ExUnit.Case, async: false

  alias Mix.Tasks.PyroManiac.Gettext.Extract

  doctest PyroManiac.Gettext

  describe "msgids/1" do
    setup do
      %{msgids: PyroManiac.Gettext.msgids(:pyro_maniac)}
    end

    test "has the literal strings of the DSL", %{msgids: msgids} do
      assert "Brewery" in msgids
      assert "Inventory" in msgids
    end

    test "has the labels that come from names, and the strings of the Presenter", %{
      msgids: msgids
    } do
      assert "Name" in msgids
      assert "Yes" in msgids
      assert "No" in msgids
    end

    test "has the texts that PyroManiac builds at run time: a group chip, the errors of an action",
         %{msgids: msgids} do
      assert "Custom filter" in msgids
      assert "You cannot do this." in msgids
      assert "The action failed." in msgids
    end

    test "has the texts of the templates of the app components, which Solid translates", %{
      msgids: msgids
    } do
      # `PyroManiac.Fixtures.AppBatchActions`: text content of buttons, a
      # text prop (`label`, `text?: true`) and a question (`:pm-confirm`).
      assert "Back" in msgids
      assert "Dump" in msgids
      assert "Brew date" in msgids
      assert "Move it on?" in msgids
      refute "recover" in msgids
    end

    test "is sorted, without duplicates or empty texts", %{msgids: msgids} do
      assert msgids == msgids |> Enum.uniq() |> Enum.sort()
      refute "" in msgids
      refute "—" in msgids
    end
  end

  describe "expression_texts/1" do
    require Ash.Expr

    test "the strings that an expression gives: each branch of if and cond, not its tests" do
      expression =
        Ash.Expr.expr(
          cond do
            stage == "done" -> "Finished"
            late? -> "Late"
            true -> "On time"
          end
        )

      assert PyroManiac.Gettext.expression_texts(expression) == ["Finished", "Late", "On time"]
      assert PyroManiac.Gettext.expression_texts(Ash.Expr.expr(name <> "!")) == []
      assert PyroManiac.Gettext.expression_texts("Plain") == ["Plain"]
    end
  end

  test "put_locale/1 puts nothing without a backend" do
    assert PyroManiac.Gettext.put_locale("de") == nil
    assert PyroManiac.Gettext.put_locale(nil) == nil
  end

  test "the POT file has one message for each msgid, escaped" do
    pot = Extract.pot(["Save", ~s(Say "hi")])

    assert pot =~ ~s(msgid "Save"\nmsgstr ""\n)
    assert pot =~ ~s(msgid "Say \\"hi\\""\nmsgstr ""\n)
    assert pot =~ ~s(charset=UTF-8)
  end
end
