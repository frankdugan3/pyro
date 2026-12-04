defmodule Mix.Tasks.Pyro.Messages.Extract do
  @shortdoc "Writes the PO files of the library's messages"
  @moduledoc """
  Writes the messages of the library's components (`message` in the DSL)
  into its `messages_path`:

    * `pyro.pot`, the template;
    * `<locale>/LC_MESSAGES/pyro.po` for each locale but the default, with
      the translations that the file already has. A new message gets an
      empty translation, and a message that is gone leaves the file.

      mix pyro.messages.extract

  Each entry has the component's name as `msgctxt` and the English text as
  `msgid`, so a component's strings are translated apart from another's.
  `mix pyro.gen` then ships them: the LiveView package for Gettext, the
  Solid package as `messages.<locale>.ts`.
  """

  use Mix.Task

  @requirements ["compile"]

  @impl Mix.Task
  def run(_args) do
    config = Mix.Project.config()[:pyro] || []

    library =
      Keyword.get(config, :library) ||
        Mix.raise("Set `pyro: [library: MyLibrary, out: \"dist\"]` in the project config.")

    lib = Pyro.Library.Info.ir(library)
    dir = lib.messages_path

    files =
      [{Path.join(dir, "pyro.pot"), Pyro.Messages.pot(lib)}] ++
        for locale <- lib.locales, locale != lib.default_locale do
          {Path.join([dir, locale, "LC_MESSAGES", "pyro.po"]),
           Pyro.Messages.po(lib, locale, Map.get(lib.translations, locale, %{}))}
        end

    for {path, contents} <- files do
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, contents)
    end

    Mix.shell().info("Wrote #{length(files)} files in #{dir}.")
  end
end
