defmodule Pyro.Template.CheatsheetTest do
  use ExUnit.Case, async: true

  test "documentation/template.cheatmd is up to date (mix pyro.gen.template_cheatsheet)" do
    assert File.read!("documentation/template.cheatmd") == Pyro.Template.cheatsheet(),
           "documentation/template.cheatmd is stale: run `mix pyro.gen.template_cheatsheet`."
  end

  test "every core directive the parser takes is listed" do
    names = Enum.map(Pyro.Template.directives(), & &1.name)

    for name <-
          ~w(:if :else :for :key :let :part :concept :tag :keep :sr-only :no-format :on-<event>),
        do: assert(name in names)
  end
end
