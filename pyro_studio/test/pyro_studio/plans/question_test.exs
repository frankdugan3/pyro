defmodule Pyro.Studio.Plans.QuestionTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Plans.Question

  test "parse/1 splits the question from the answer" do
    assert Question.parse("Why?\n--- answer\nBecause.\n") == %{
             question: "Why?",
             answer: "Because."
           }

    assert Question.parse("Why?\n") == %{question: "Why?", answer: nil}
    assert Question.parse("Why?\n--- answer\n   \n") == %{question: "Why?", answer: nil}
  end

  test "title/1 is the leading bold text, else the first line, as plain text" do
    assert Question.title("**Sort rows.** Data, or `sort_rule` children?") == "Sort rows"
    assert Question.title("**The `~PYRO` slots.**\nWhich form?") == "The ~PYRO slots"
    assert Question.title("Which **one**?\nMore text.") == "Which one?"

    long = String.duplicate("word ", 20)
    assert String.length(Question.title(long)) == 60
    assert String.ends_with?(Question.title(long), "…")
  end

  test "source/2 writes a block that parses back, with a fence the text cannot close" do
    source = Question.source("Use ```fences```?", "Yes:\n\n```elixir\n1\n```")
    assert String.starts_with?(source, "````question\n")
    assert String.ends_with?(source, "\n````")

    {:ok, doc} = MDEx.parse_document(source)
    [%MDEx.CodeBlock{info: "question", literal: literal}] = doc.nodes

    assert Question.parse(literal) == %{
             question: "Use ```fences```?",
             answer: "Yes:\n\n```elixir\n1\n```"
           }

    assert Question.source("Why?", "  ") == "```question\nWhy?\n```"
  end

  test "the plugin renders questions and keeps the document's raw HTML escaped" do
    markdown = """
    <b>raw</b>

    ```question
    **Pick** one?
    ```

    ```question
    Done?
    --- answer
    Yes <i>really</i>.
    ```
    """

    html = MDEx.new(markdown: markdown) |> Question.attach() |> MDEx.to_html!()

    assert html =~ "&lt;b&gt;raw&lt;/b&gt;"
    assert html =~ ~s(<section class="plan-question" data-state="open">)
    assert html =~ "<strong>Pick</strong> one?"
    assert html =~ "No answer yet."
    assert html =~ ~s(<section class="plan-question" data-state="answered">)
    assert html =~ "Yes &lt;i&gt;really&lt;/i&gt;."
  end
end
