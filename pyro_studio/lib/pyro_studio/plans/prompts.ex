defmodule Pyro.Studio.Plans.Prompts do
  @moduledoc """
  The prompts that the plans reader sends to the agent (`Pyro.Studio.Agent`)
  for a plan: *Process answers*, *Implement* and a free question. Each names
  the plan by its path from the workspace (`plans/<path>`) and leaves the
  rules to the workspace's `CLAUDE.md`, which says how plans are edited.
  """

  @doc "Works the answered questions of a plan into it."
  def process_answers(file) do
    """
    Process the answered questions in #{file}.

    Read the plan again first; the developer edits it in the plans reader. For each \
    `question` block with a `--- answer` line, work the answer into the plan as the plan \
    rules of CLAUDE.md say, and remove the block. An answer that is unclear stays a \
    question: add a new block that quotes it and asks for what you need. Change only the \
    blocks that you mean to change. Do not implement anything.

    End with a short summary: the answers you worked in, and the new questions.
    """
  end

  @doc """
  Implements the open work of a plan, or of one of its sections, with
  optional instructions from the developer.
  """
  def implement(file, section \\ nil, instructions \\ nil) do
    scope = if section in [nil, ""], do: file, else: "the section \"#{section}\" of #{file}"

    extra =
      case instructions && String.trim(instructions) do
        nil -> ""
        "" -> ""
        text -> "\nThe developer adds:\n\n#{text}\n"
      end

    """
    Implement the open work of #{scope}.

    Read the plan again first, with its answered questions, and follow CLAUDE.md. Work \
    in the plan's order and run only the tests that the work touches. When a piece is \
    done, replace it in the plan with a one-line note of what was built. Put new \
    questions and decisions in `question` blocks next to the part they are about.
    #{extra}
    End with a short summary: what you built, what you tested, and the questions you added.
    """
  end

  @doc "A free question about a plan."
  def ask(file, text), do: "About #{file}: #{String.trim(text)}"
end
