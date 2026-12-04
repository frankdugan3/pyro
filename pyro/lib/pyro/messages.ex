defmodule Pyro.Messages do
  @moduledoc """
  The messages of a library as PO files.

  Each `message` of a component is one entry of the `pyro` domain:
  `msgctxt` is the component's name (`"notice"`), `msgid` its English
  text, and the `doc` an extracted comment for translators. `pot/1` is the
  template, `po/3` the file of one locale with the translations that it
  is given. `mix pyro.messages.extract` writes them into the library's
  `messages_path`, and the LiveView package ships them for Gettext.
  """

  alias Pyro.IR

  @doc "The messages of the library: `{msgctxt, message}` in the order of the components."
  def entries(%IR.Library{components: components} = lib) do
    for(
      c <- components,
      m <- c.messages,
      entry <- variants(m),
      do: {Atom.to_string(c.name), entry}
    ) ++
      concept_entries(lib)
  end

  # A plural is one entry per category of its source (`one`, `other`), each
  # translated alone; a locale's other categories take the `other` text.
  defp variants(%IR.Message{plural: nil} = m), do: [m]

  defp variants(%IR.Message{plural: {_, texts}} = m) do
    for {category, text} <- texts,
        do: %{m | text: text, plural: nil, doc: "#{m.doc} (plural: #{category})"}
  end

  @doc """
  The text of a plural message for each category of `locale`, translated:
  `[{category, text}]`, `other` last.
  """
  def plural_texts(%IR.Message{plural: {_, texts}}, context, locale, lib) do
    translations = Map.get(lib.translations, locale, %{})
    default? = locale == lib.default_locale
    other = List.keyfind!(texts, "other", 0) |> elem(1)

    for category <- Pyro.Locale.Plural.categories(Pyro.Locale.Plural.rules(locale)) do
      source =
        case List.keyfind(texts, category, 0),
          do: (
            {_, t} -> t
            nil -> other
          )

      text = if default?, do: source, else: Map.get(translations, {context, source}, source)
      {category, text}
    end
  end

  @doc """
  The texts of a plural message's exact counts (`0 {{No results}}`) in
  `locale`, translated: `[{count, text}]`, in the order of the source.
  They match before the categories.
  """
  def exact_texts(%IR.Message{plural: {_, texts}}, context, locale, lib) do
    translations = Map.get(lib.translations, locale, %{})
    default? = locale == lib.default_locale

    for {key, source} <- texts, Pyro.Message.exact?(key) do
      text = if default?, do: source, else: Map.get(translations, {context, source}, source)
      {String.to_integer(key), text}
    end
  end

  @doc """
  The prefixes of the design's variants (`"prefix": "Warning:"`), as
  messages of the concept: `msgctxt` the concept's name, the key the
  variant's.
  """
  def concept_entries(%IR.Library{design: design}) do
    for concept <- design.concepts, v <- concept.variants, v.prefix do
      {Atom.to_string(concept.name),
       %IR.Message{
         key: v.name,
         text: v.prefix,
         doc: "The hidden prefix of the #{v.name} #{concept.name}, before its text."
       }}
    end
  end

  @doc "The concepts of the design whose variants have an icon or a prefix."
  def variant_concepts(%IR.Library{design: design}),
    do: Enum.filter(design.concepts, fn c -> Enum.any?(c.variants, &(&1.icon || &1.prefix)) end)

  @doc """
  The messages that have no translation, by locale: `[{locale, [{msgctxt,
  message}]}]` for each locale but the default.
  """
  def missing(%IR.Library{} = lib) do
    for locale <- lib.locales, locale != lib.default_locale do
      translations = Map.get(lib.translations, locale, %{})

      {locale,
       for(
         {context, m} <- entries(lib),
         not Map.has_key?(translations, {context, m.text}),
         do: {context, m}
       )}
    end
  end

  @doc """
  True when a component of the library has messages, or reads the locale
  through `format/3` (`Pyro.Format`).
  """
  def any?(%IR.Library{} = lib), do: entries(lib) != [] or Pyro.Format.used?(lib)

  @doc "The POT file: every message with an empty translation."
  def pot(%IR.Library{} = lib), do: compose(lib, nil, %{})

  @doc """
  The PO file of `locale`, with the translations of `translations`
  (`%{{msgctxt, msgid} => msgstr}`); a missing one is empty.
  """
  def po(%IR.Library{} = lib, locale, translations), do: compose(lib, locale, translations)

  defp compose(lib, locale, translations) do
    messages =
      for {context, m} <- entries(lib) do
        %Expo.Message.Singular{
          msgctxt: [context],
          msgid: [m.text],
          msgstr: [Map.get(translations, {context, m.text}, "")],
          extracted_comments: if(m.doc, do: [" " <> m.doc], else: [])
        }
      end

    headers =
      ["", "Content-Type: text/plain; charset=UTF-8\n"] ++
        if(locale, do: ["Language: #{locale}\n"], else: [])

    %Expo.Messages{headers: headers, messages: messages}
    |> Expo.PO.compose()
    |> IO.iodata_to_binary()
  end
end
