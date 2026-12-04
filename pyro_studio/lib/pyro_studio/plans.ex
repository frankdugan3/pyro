defmodule Pyro.Studio.Plans do
  @moduledoc """
  The plans reader: the Markdown files below `config :pyro_studio,
  :plans_path` (the workspace's `plans/`), rendered with MDEx.

    * `list/0` gives every `.md` file, with its title (the first heading)
      and its modification time.
    * `render/1` gives the HTML of one file, its title and a table of
      contents of its `##` and `###` headings. Code blocks are highlighted
      by Lumis with token classes, so `/highlight.css` colors them.
    * Links to other `.md` files, and inline code that names an existing
      plan (`` `plans/pyro.md` ``), become Studio links
      (`/plans/<path>`).

  Raw HTML in a plan is escaped. The Watcher (`watch: true`) broadcasts
  `{:plans_changed}` on `"pyro:plans"` when a file changes, so an open page
  re-renders.

  **Editing.** `load/1` gives a plan as top-level blocks
  (`Pyro.Studio.Plans.Blocks`) for the reader, which edits them:
  `update_block/3` replaces a block's source (an empty source deletes it),
  `answer/3` stores the answer of a question (`Pyro.Studio.Plans.Question`),
  `delete/1` removes a plan, and `restore/3` undoes the last change. A
  write finds the block again by its source text, so a file that changed
  since it was loaded (an agent editing it) is never overwritten blindly.
  """

  alias Pyro.Studio.Plans.Blocks
  alias Pyro.Studio.Plans.Question
  alias Pyro.Studio.Source

  @topic "pyro:plans"

  @extension [
    table: true,
    strikethrough: true,
    autolink: true,
    tasklist: true,
    footnotes: true,
    alerts: true,
    header_id_prefix: ""
  ]

  @doc "The plans directory."
  def dir, do: Application.fetch_env!(:pyro_studio, :plans_path) |> Path.expand()

  @doc "Subscribes the caller to plan changes (`{:plans_changed}`)."
  def subscribe, do: Phoenix.PubSub.subscribe(Pyro.Studio.PubSub, @topic)

  @doc "Tells the subscribers that a plan changed."
  def broadcast, do: Phoenix.PubSub.broadcast(Pyro.Studio.PubSub, @topic, {:plans_changed})

  @doc """
  Every plan, as `%{path:, title:, dir:, mtime:, open:}`. `path` is relative
  to the plans directory; `dir` is its directory (`""` at the top); `open` is
  the number of questions without an answer. Sorted with the top-level plans
  first, then by directory and name.
  """
  def list(dir \\ dir()) do
    dir
    |> Path.join("**/*.md")
    |> Path.wildcard()
    |> Enum.filter(&File.regular?/1)
    |> Enum.map(fn absolute ->
      path = Path.relative_to(absolute, dir)

      %{
        path: path,
        title: title(absolute) || Path.basename(path, ".md"),
        dir: path |> Path.dirname() |> then(&if(&1 == ".", do: "", else: &1)),
        mtime: mtime(absolute),
        open: open_questions(absolute)
      }
    end)
    |> Enum.sort_by(&{&1.dir != "", &1.dir, &1.path})
  end

  @doc """
  Renders a plan. Returns `{:ok, %{path:, title:, html:, toc:, mtime:}}`,
  where `toc` is `[%{level:, id:, text:}]` and `text` is HTML-escaped, or
  `{:error, reason}`.
  """
  def render(path, dir \\ dir()) when is_binary(path) do
    with :ok <- markdown?(path),
         {:ok, absolute} <- Source.resolve_readable(path, dir),
         {:ok, markdown} <- File.read(absolute),
         {:ok, html} <- to_html(markdown) do
      html = link_plans(html, Path.dirname(path), dir)

      {:ok,
       %{
         path: Path.relative_to(absolute, Path.expand(dir)),
         title: heading_text(markdown) || Path.basename(path, ".md"),
         html: html,
         toc: toc(html),
         mtime: mtime(absolute)
       }}
    end
  end

  @doc """
  Loads a plan as blocks. Returns `{:ok, %{path:, title:, blocks:, toc:,
  questions:, mtime:}}` or `{:error, reason}`. `questions` is
  `%{open: n, answered: n}`.

  `toc` lists the `##` and `###` headings and every question, in document
  order: a heading is `%{kind: :heading, level:, id:, text:}` (`text` is
  HTML-escaped); a question is `%{kind: :question, level:, id:, title:,
  answered?:}`, one level below the heading before it, and `id` is the id
  of its section in the reader (`question-<index>`).
  """
  def load(path, dir \\ dir()) when is_binary(path) do
    with {:ok, absolute, markdown} <- read(path, dir) do
      relative = Path.relative_to(absolute, Path.expand(dir))
      from = Path.dirname(relative)
      blocks = Blocks.split(markdown, &render_block(&1, from, dir))
      questions = Enum.filter(blocks, &(&1.kind == :question))

      {:ok,
       %{
         path: relative,
         title: heading_text(markdown) || Path.basename(path, ".md"),
         blocks: blocks,
         toc: toc_entries(blocks),
         questions: %{
           open: Enum.count(questions, &is_nil(&1.answer)),
           answered: Enum.count(questions, &(&1.answer != nil))
         },
         mtime: mtime(absolute)
       }}
    end
  end

  # The headings and the questions, in order. A question sits one level
  # below the last heading (level 2 before any heading).
  defp toc_entries(blocks) do
    blocks
    |> Enum.flat_map_reduce(1, fn
      %{kind: :heading, level: level} = block, _ when level in [2, 3] ->
        {[toc_entry(block)], level}

      %{kind: :heading, level: 1}, _ ->
        {[], 1}

      %{kind: :question} = block, level ->
        {[question_entry(block, level + 1)], level}

      _block, level ->
        {[], level}
    end)
    |> elem(0)
  end

  defp toc_entry(%{level: level, id: id, html: html}) do
    text =
      case Regex.run(~r/data-heading-content="([^"]*)"/, html, capture: :all_but_first) do
        [text] -> text
        _ -> id
      end

    %{kind: :heading, level: level, id: id, text: text}
  end

  defp question_entry(%{index: index, question: question, answer: answer}, level) do
    %{
      kind: :question,
      level: level,
      id: "question-#{index}",
      title: Question.title(question),
      answered?: answer != nil
    }
  end

  defp render_block(markdown, from, dir) do
    case to_html(markdown) do
      {:ok, html} -> link_plans(html, from, dir)
      {:error, _} -> markdown |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
    end
  end

  @doc """
  Replaces the source of `block` (from `load/1`) in the plan at `path`. An
  empty `source` deletes the block. Returns `{:ok, %{before:, after:}}` with
  the file's text before and after the change, or `{:error, :conflict}` when
  the block is no longer in the file (or is there more than once).
  """
  def update_block(path, block, source, dir \\ dir()) do
    with {:ok, absolute, markdown} <- read(path, dir),
         {:ok, first, last} <- locate(markdown, block),
         updated = Blocks.replace(markdown, first, last, source),
         :ok <- write(absolute, updated) do
      {:ok, %{before: markdown, after: updated}}
    end
  end

  defp locate(markdown, block) do
    with :error <- Blocks.locate(markdown, block), do: {:error, :conflict}
  end

  @doc "Stores `answer` in the question `block`. A blank answer reopens the question."
  def answer(path, %{kind: :question, question: question} = block, answer, dir \\ dir()),
    do: update_block(path, block, Question.source(question, answer), dir)

  @doc "Deletes a plan. Returns `{:ok, text}` with its text, for undo."
  def delete(path, dir \\ dir()) do
    with {:ok, absolute, markdown} <- read(path, dir),
         :ok <- File.rm(absolute) do
      broadcast()
      {:ok, markdown}
    end
  end

  @doc """
  Undoes a change: writes `before` to `path` when the file still holds
  `after` (`nil` when the change deleted the file). Returns `:ok` or
  `{:error, :conflict}`.
  """
  def restore(path, before, after_, dir \\ dir()) do
    with :ok <- markdown?(path),
         {:ok, absolute} <- Source.resolve_readable(path, dir),
         {:ok, current} <- current_text(absolute),
         :ok <- if(current == after_, do: :ok, else: {:error, :conflict}),
         :ok <- File.mkdir_p(Path.dirname(absolute)) do
      write(absolute, before)
    end
  end

  # The text of a file, or nil when it does not exist.
  defp current_text(absolute) do
    case File.read(absolute) do
      {:ok, text} -> {:ok, text}
      {:error, :enoent} -> {:ok, nil}
      error -> error
    end
  end

  defp read(path, dir) do
    with :ok <- markdown?(path),
         {:ok, absolute} <- Source.resolve_readable(path, dir),
         {:ok, markdown} <- File.read(absolute) do
      {:ok, absolute, markdown}
    end
  end

  # Writes through a temporary file and a rename, so the watcher and the
  # reader never see half a file.
  defp write(absolute, text) do
    tmp = absolute <> ".tmp-#{System.unique_integer([:positive])}"

    with :ok <- File.write(tmp, text),
         :ok <- File.rename(tmp, absolute) do
      broadcast()
      :ok
    else
      error ->
        File.rm(tmp)
        error
    end
  end

  defp markdown?(path),
    do: if(Path.extname(path) == ".md", do: :ok, else: {:error, :not_markdown})

  @markdown_options [
    extension: @extension,
    parse: [smart: false],
    render: [unsafe: false],
    syntax_highlight: [engine: :lumis, opts: [formatter: :html_linked]]
  ]

  # The whole document, with questions rendered by the plugin.
  defp to_html(markdown) do
    options =
      @markdown_options ++ [codefence_renderers: Pyro.Studio.Highlight.codefence_renderers()]

    MDEx.new([markdown: markdown] ++ options)
    |> Question.attach(question_markdown_options: Keyword.delete(options, :render))
    |> MDEx.to_html()
  end

  # The `##` and `###` headings. MDEx gives each an id and an anchor whose
  # `data-heading-content` holds the escaped heading text.
  defp toc(html) do
    ~r/<h([23]) id="([^"]+)">.*?data-heading-content="([^"]*)"/s
    |> Regex.scan(html, capture: :all_but_first)
    |> Enum.map(fn [level, id, text] ->
      %{level: String.to_integer(level), id: id, text: text}
    end)
  end

  # Links to Markdown files, and inline code that names an existing plan,
  # point at the plans reader.
  defp link_plans(html, from, dir) do
    html =
      Regex.replace(~r/href="([^":#?]+\.md)(#[^"]*)?"/, html, fn whole, target, anchor ->
        case plan_path(target, from, dir) do
          nil -> whole
          path -> ~s(href="/plans/#{path}#{anchor}")
        end
      end)

    Regex.replace(~r{<code>([^<\s]+\.md)</code>}, html, fn whole, target ->
      case plan_path(target, from, dir) || plan_path(target, ".", dir) do
        nil -> whole
        path -> ~s(<a href="/plans/#{path}"><code>#{target}</code></a>)
      end
    end)
  end

  # A link target as a path below the plans directory, or nil. Targets may
  # be relative to the plan, or name the directory (`plans/...`).
  defp plan_path(target, from, dir) do
    dir = Path.expand(dir)
    name = Path.basename(dir)

    [
      Path.expand(target, Path.join(dir, from)),
      Path.expand(String.replace_prefix(target, name <> "/", ""), dir)
    ]
    |> Enum.find(&(String.starts_with?(&1, dir <> "/") and File.regular?(&1)))
    |> then(&(&1 && Path.relative_to(&1, dir)))
  end

  # The top-level question blocks without an answer, as `load/2` counts them.
  defp open_questions(absolute) do
    with {:ok, markdown} <- File.read(absolute),
         {:ok, doc} <- MDEx.parse_document(markdown) do
      Enum.count(
        doc.nodes,
        &(Question.question?(&1) and Question.parse(&1.literal).answer == nil)
      )
    else
      _ -> 0
    end
  end

  defp title(absolute) do
    case File.open(absolute, [:read, :utf8], &read_heading/1) do
      {:ok, title} -> title
      _ -> nil
    end
  end

  # The first ATX heading in the first 40 lines.
  defp read_heading(io) do
    io
    |> IO.stream(:line)
    |> Enum.take(40)
    |> Enum.join()
    |> heading_text()
  end

  defp heading_text(markdown) do
    case Regex.run(~r/^#\s+(.+?)\s*#*\s*$/m, markdown, capture: :all_but_first) do
      # Backticks and bold markers go; underscores stay (`pyro_solid`).
      [title] -> String.replace(title, ~r/`|\*\*/, "")
      _ -> nil
    end
  end

  defp mtime(absolute) do
    case File.stat(absolute, time: :posix) do
      {:ok, %{mtime: t}} -> DateTime.from_unix!(t)
      _ -> nil
    end
  end
end
