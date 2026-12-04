defmodule Mix.Tasks.PyroManiac.Gettext.Extract do
  @shortdoc "Extracts the texts of the PyroManiac pages into a Gettext POT file"
  @moduledoc """
  Writes the texts of the PyroManiac pages of the application into the POT
  file of the domain `pyro_maniac` (`PyroManiac.Gettext.msgids/1`): the
  literal strings of the DSL, the labels that come from names, the labels
  of enum values, and the strings of the renderers.

      mix pyro_maniac.gettext.extract
      mix gettext.merge priv/gettext

  The file is `pyro_maniac.pot` in the `priv` directory of the backend
  (`config :pyro_maniac, gettext: MyAppWeb.Gettext`), else in
  `priv/gettext`; `--output` gives another path. `--check` exits with an
  error when the file is not current.
  """
  use Mix.Task

  @requirements ["compile", "loadpaths"]

  @impl Mix.Task
  def run(argv) do
    {opts, _} = OptionParser.parse!(argv, strict: [output: :string, check: :boolean])
    otp_app = Mix.Project.config()[:app]
    Application.load(otp_app)

    path = opts[:output] || Path.join(priv(), "#{PyroManiac.Gettext.domain()}.pot")
    content = otp_app |> PyroManiac.Gettext.msgids() |> pot()

    cond do
      opts[:check] && File.read(path) != {:ok, content} ->
        Mix.raise("PyroManiac: #{path} is not current. Run mix pyro_maniac.gettext.extract.")

      opts[:check] ->
        Mix.shell().info("PyroManiac: #{path} is current.")

      true ->
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, content)
        Mix.shell().info("PyroManiac: wrote #{path}.")
    end
  end

  defp priv do
    case PyroManiac.Gettext.backend() do
      nil -> "priv/gettext"
      backend -> backend.__gettext__(:priv)
    end
  end

  @doc false
  def pot(msgids) do
    header = ~s(msgid ""\nmsgstr ""\n"Content-Type: text/plain; charset=UTF-8\\n"\n)
    Enum.map_join([header | Enum.map(msgids, &entry/1)], "\n", & &1)
  end

  defp entry(msgid), do: ~s(msgid "#{escape(msgid)}"\nmsgstr ""\n)

  defp escape(text) do
    text
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
    |> String.replace("\n", "\\n")
    |> String.replace("\t", "\\t")
  end
end
