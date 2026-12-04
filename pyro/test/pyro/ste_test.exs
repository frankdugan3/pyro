defmodule Pyro.STETest do
  use ExUnit.Case, async: true

  @glossary [%{term: "Emitter", synonyms: ["generator", "writer"]}]

  defp rules(text), do: text |> Pyro.STE.check("t", @glossary) |> Enum.map(& &1.rule)

  test "a short active sentence passes" do
    assert rules("The emitter writes one file for each component.") == []
  end

  test "long descriptive sentences fail" do
    text = Enum.map_join(1..26, " ", fn _ -> "word" end) <> "."
    assert :sentence_length in rules(text)
  end

  test "procedural sentences have a lower limit" do
    text = "Add " <> Enum.map_join(1..20, " ", fn _ -> "word" end) <> "."
    assert :sentence_length in rules(text)
  end

  test "backticked code counts as one word" do
    assert rules("Set `a very long piece of code that has many words in it` on the host.") == []
  end

  test "two instructions in one sentence" do
    assert :one_instruction in rules("Add the prop and run the generator.")
  end

  test "glossary synonyms and words to avoid" do
    rules = rules("Utilize the generator.")
    assert :avoid_word in rules
    assert :glossary in rules
  end

  test "paragraphs have at most six sentences, but lists are exempt" do
    para = Enum.map_join(1..7, " ", fn _ -> "It works." end)
    assert :paragraph_length in rules(para)
    assert rules(Enum.map_join(1..7, "\n", fn _ -> "- It works." end)) == []
  end

  test "the glossary file parses" do
    entries = Pyro.STE.glossary(Path.expand("../../documentation/glossary.md", __DIR__))

    assert %{term: "Framework adapter", synonyms: synonyms} =
             Enum.find(entries, &(&1.term == "Framework adapter"))

    assert "wrapper package" in synonyms
  end

  test "the glossary file lists names apart from terms" do
    entries = Pyro.STE.glossary(Path.expand("../../documentation/glossary.md", __DIR__))
    assert %{term: "Brewery", name?: true} = Enum.find(entries, &(&1.term == "Brewery"))
    refute Enum.find(entries, &(&1.term == "Concept"))[:name?]
  end

  test "a capitalized word in a sentence must be a term or a name" do
    glossary = @glossary ++ [%{term: "Pyro", synonyms: [], name?: true}]

    issues =
      Pyro.STE.check("The emitter writes files for Pyro and the Flux Engine.", "t", glossary)

    assert [%{rule: :unknown_term, severity: :warning, message: message}] = issues
    assert message =~ ~s("Flux Engine")

    # Acronyms, code and the first word of a sentence are not checked.
    assert Pyro.STE.check("Emitters write HTML for `Pyro.Live` and IDs.", "t", glossary) == []
  end
end
