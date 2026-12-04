defmodule Mix.Tasks.Pyro.Ste do
  @shortdoc "Checks prose against the STE writing rules"
  @moduledoc """
  Checks prose against the mechanical ASD-STE100 rules in `Pyro.STE`.

      mix pyro.ste
      mix pyro.ste --strict
      mix pyro.ste documentation/guide.md

  Without arguments, it checks `README.md` and `documentation/**/*.md`. When
  the project config sets `pyro: [library: ...]`, it also checks every
  `description`, `guide` and `doc` string of the library.

  Findings are warnings. With `--strict`, an error finding fails the task,
  as in CI. The glossary is `documentation/glossary.md`, or the file in
  `--glossary`.
  """

  use Mix.Task

  alias Pyro.Library.Info

  @impl true
  def run(args) do
    {opts, files} = OptionParser.parse!(args, strict: [strict: :boolean, glossary: :string])
    glossary_path = opts[:glossary] || "documentation/glossary.md"
    glossary = Pyro.STE.glossary(glossary_path)

    files =
      if files == [],
        do:
          (Path.wildcard("README.md") ++ Path.wildcard("documentation/**/*.md")) --
            [glossary_path, "documentation/errors.md"],
        else: files

    file_issues = Enum.flat_map(files, &Pyro.STE.check(File.read!(&1), &1, glossary))
    dsl_issues = dsl_issues(glossary)
    issues = file_issues ++ dsl_issues

    for i <- issues do
      Mix.shell().info("#{i.severity}: #{i.source}:#{i.line}: #{i.message}\n    #{i.text}")
    end

    errors = Enum.count(issues, &(&1.severity == :error))
    Mix.shell().info("#{length(issues)} findings, #{errors} errors.")

    if opts[:strict] == true and errors > 0,
      do: Mix.raise("STE check failed with #{errors} errors.")
  end

  defp dsl_issues(glossary) do
    case Mix.Project.config()[:pyro][:library] do
      nil ->
        []

      library ->
        Mix.Task.run("compile", [])
        lib = Info.ir(library)

        texts =
          for c <- lib.components,
              {label, text} <-
                [{"description", c.description}, {"guide", c.guide}] ++
                  Enum.map(c.props, &{"prop #{&1.name}", &1.doc}) ++
                  Enum.map(c.events, &{"event #{&1.name}", &1.doc}) ++
                  Enum.map(c.slots, &{"slot #{&1.name}", &1.doc}),
              is_binary(text),
              do: {"#{inspect(c.module)} #{label}", text}

        Enum.flat_map(texts, fn {source, text} -> Pyro.STE.check(text, source, glossary) end)
    end
  end
end
