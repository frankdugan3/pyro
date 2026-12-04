defmodule Pyro.Credo.NoSpec do
  @moduledoc """
  Pyro uses the type checker built into Elixir. It does not write `@spec`.
  """
  use Credo.Check,
    base_priority: :high,
    category: :readability,
    explanations: [check: "Do not write `@spec`. Elixir infers and checks types without annotations."]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
  end

  defp traverse({:@, meta, [{:spec, _, _}]} = ast, issues, issue_meta) do
    {ast, [format_issue(issue_meta, message: "Do not write `@spec`.", trigger: "@spec", line_no: meta[:line]) | issues]}
  end

  defp traverse(ast, issues, _issue_meta), do: {ast, issues}
end
