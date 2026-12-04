# CLAUDE.md

Guidance for Claude Code in this workspace (Pyro, its packages and demos). The packages have their own files where they need them, such as `pyro_maniac/CLAUDE.md`.

## Plans

The main plan is `plans/pyro.md`; `plans/dsl.md` is the plan for the DSL and the emitters, one component group at a time. Frank reads, edits and answers them in Pyro Studio's plans reader: `http://127.0.0.1:4242/plans/pyro.md`. Write for that reader.

- New work, findings and questions go into the section of `plans/pyro.md` that they belong to, not into a new plan or a notes file. Before adding a question, look for one on the same topic and extend it instead of asking twice.
- When an item is done, replace it with a one-line note of what was built (or remove it), so the plan holds only open work and the decisions to review.
- A separate file in `plans/` is only for material that the plan links to and that would bury the plan (a long research write-up); keep its open work and questions in the plan.

### Questions and decisions go in question blocks

Every question for Frank, and every decision that he should review, is a `question` block in the plan, never a plain list item and never only in the chat:

````markdown
```question
**Sort rows.** (a) keep them as data, or (b) make them `sort_rule` children? (a) keeps the contract small; (b) lets an app compose the rows.
```
````

- One question or decision per block. Start with a short bold title, then give the options and your recommendation, so the block can be answered alone.
- A block is complete on its own: it gives the background it needs (which component or feature, what exists, what the problem is), shows each option concretely (code examples where they help), and never says "see the plan", "as above" or names a section instead of explaining. Frank answers it without reading the plan.
- Do not write plan text that depends on an open question. Open work that a question blocks is one line that says so; the details go in the question. A done item's note does not restate a choice that a question still asks about.
- Put a decision that you already made in a block too, worded so that "yes" accepts it ("Dialog is now controlled: no `trigger` slot. Keep it?").
- The block's text is Markdown. If it contains a run of three backticks, use a longer fence (four or more); the reader does this itself when it saves.
- Frank answers in the reader. His answer is stored in the block after a `--- answer` line:

  ````markdown
  ```question
  **Sort rows.** ...
  --- answer
  (a). Keep them as data.
  ```
  ````

- Put each question next to the part of the plan it is about. The reader counts the open questions at the top of the plan and links each one from the plan's contents.
- When you finish a piece of work that leaves questions or decisions, write them into the plan and tell Frank in the chat how many there are and where (`/plans/<path>`). Do not repeat them in full in the chat.

### Reading answers

- Before you continue work on a plan, read the plan again and look for answered questions (blocks with a `--- answer` line). Treat each answer as Frank's instruction for that question.
- Work each answer into the plan, then remove its block: the body of the plan states the decision on its own (what was decided, and why when it matters), so the plan holds only open questions. Do not reword the answer into something Frank did not say. If an answer raises a new question, ask it in a new block.
- An answer that is unclear stays a question: add a new block that quotes it and asks for what you need.

### Editing plans

- Frank edits plans in the reader while you work, block by block. Read a plan again right before you edit it, and change only the blocks that you mean to change; do not rewrite a whole file from an old copy.
- The reader escapes raw HTML, renders tables, task lists, alerts and footnotes, and highlights code blocks. Links to other files in `plans/`, and inline code that names one (`` `plans/pyro.md` ``), open in the reader.
- Studio's README (`pyro_studio/README.md`, "Plans") describes the reader; `Pyro.Studio.Plans.Question` defines the block format.
