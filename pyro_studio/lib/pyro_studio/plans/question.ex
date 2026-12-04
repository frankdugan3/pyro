defmodule Pyro.Studio.Plans.Question do
  @moduledoc """
  Questions with stored answers in plans: an MDEx plugin and its parser.

  A question is a fenced code block whose info string is `question`. The
  text before a `--- answer` line is the question (Markdown); the text
  after it is the answer. Without the line, the question is open:

      ```question
      **Sort rows.** Keep them as data, or make them `sort_rule`
      children?
      --- answer
      Keep them as data.
      ```

  The block stays readable Markdown everywhere (a code block), and a plan's
  author (a person or an agent) finds the answers in the file. Studio's
  plans reader renders each question with a text area and Save and Cancel
  buttons that write the answer back into the block (`Pyro.Studio.Plans`).

  `attach/2` is the plugin for a static render with MDEx:

      MDEx.new(markdown: markdown) |> Question.attach() |> MDEx.to_html!()

  It renders each question as a `<section class="plan-question">` with the
  question and the answer (or "No answer yet."). It turns on MDEx's unsafe
  rendering for its own markup, so it first turns raw HTML of the document
  into text: the document's raw HTML stays escaped.
  """

  alias MDEx.Document

  @separator "--- answer"

  @doc "True for the code block of a question."
  def question?(%MDEx.CodeBlock{info: info}), do: info_name(info) == "question"
  def question?(_node), do: false

  defp info_name(info), do: info |> to_string() |> String.split(~r/\s+/, parts: 2) |> hd()

  @doc """
  Splits the literal of a question block into `%{question:, answer:}`.
  `answer` is `nil` for an open question.
  """
  def parse(literal) when is_binary(literal) do
    lines = String.split(String.trim_trailing(literal, "\n"), "\n")

    case Enum.find_index(lines, &(String.trim(&1) == @separator)) do
      nil ->
        %{question: Enum.join(lines, "\n") |> String.trim(), answer: nil}

      i ->
        {question, [_ | answer]} = Enum.split(lines, i)
        answer = answer |> Enum.join("\n") |> String.trim()

        %{
          question: Enum.join(question, "\n") |> String.trim(),
          answer: if(answer == "", do: nil, else: answer)
        }
    end
  end

  @doc """
  A short plain-text title for a question, for the reader's contents: its
  leading bold text (`**Sort rows.** ...` gives "Sort rows"), else its
  first line, cut at 60 characters. Code and bold markers are dropped.
  """
  def title(question) when is_binary(question) do
    text =
      case Regex.run(~r/\A\s*\*\*(.+?)\*\*/s, question, capture: :all_but_first) do
        [bold] -> bold |> String.trim() |> String.trim_trailing(".")
        nil -> question |> String.trim() |> String.split("\n", parts: 2) |> hd()
      end

    text =
      text |> String.replace(~r/`|\*\*|__/, "") |> String.replace(~r/\s+/, " ") |> String.trim()

    if String.length(text) > 60, do: String.slice(text, 0, 59) <> "…", else: text
  end

  @doc """
  The Markdown source of a question block. The fence is longer than any run
  of backticks in the text, so the text cannot close it.
  """
  def source(question, answer) do
    body =
      case answer && String.trim(answer) do
        nil -> question
        "" -> question
        answer -> question <> "\n" <> @separator <> "\n" <> answer
      end

    fence = String.duplicate("`", max(3, longest_backticks(body) + 1))
    fence <> "question\n" <> body <> "\n" <> fence
  end

  defp longest_backticks(text) do
    ~r/`+/
    |> Regex.scan(text)
    |> Enum.map(fn [run] -> String.length(run) end)
    |> Enum.max(fn -> 0 end)
  end

  @doc "Attaches the plugin to an MDEx document. See the module documentation."
  def attach(%Document{} = document, options \\ []) do
    document
    |> Document.register_options([:question_markdown_options])
    |> Document.put_options(options)
    |> Document.append_steps(question_escape_html: &escape_html/1)
    |> Document.append_steps(question_render: &render_questions/1)
  end

  # The plugin renders its markup as HTML blocks, which needs `unsafe`. The
  # document's own raw HTML becomes text first, so it stays escaped.
  defp escape_html(document) do
    document
    |> MDEx.traverse_and_update(fn
      %MDEx.HtmlBlock{literal: html} -> %MDEx.Paragraph{nodes: [%MDEx.Text{literal: html}]}
      %MDEx.HtmlInline{literal: html} -> %MDEx.Text{literal: html}
      node -> node
    end)
    |> Document.put_render_options(unsafe: true)
  end

  defp render_questions(document) do
    opts = Document.get_option(document, :question_markdown_options) || []

    MDEx.traverse_and_update(document, fn node ->
      if question?(node) do
        %{question: question, answer: answer} = parse(node.literal)
        %MDEx.HtmlBlock{literal: html(question, answer, opts)}
      else
        node
      end
    end)
  end

  @doc """
  The static HTML of a question: the question rendered from Markdown (raw
  HTML escaped) and the answer as escaped text.
  """
  def html(question, answer, markdown_options \\ []) do
    question_html =
      case MDEx.to_html(question, Keyword.merge(markdown_options, render: [unsafe: false])) do
        {:ok, html} -> html
        {:error, _} -> escape(question)
      end

    answer_html =
      case answer do
        nil -> ~s(<p class="plan-answer-none">No answer yet.</p>)
        text -> ~s(<div class="plan-answer-text">#{escape(text)}</div>)
      end

    state = if answer, do: "answered", else: "open"

    ~s(<section class="plan-question" data-state="#{state}">) <>
      ~s(<div class="plan-question-text">#{question_html}</div>#{answer_html}</section>)
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
