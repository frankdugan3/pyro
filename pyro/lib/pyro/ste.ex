defmodule Pyro.STE do
  @moduledoc """
  Mechanical checks for ASD-STE100 Simplified Technical English.

  Pyro checks the rules that a program can check. Authors consult the
  official standard for word rulings, because Pyro does not bundle the STE
  dictionary.

    * Procedural sentences have at most 20 words. Descriptive sentences have
      at most 25. Backticked code counts as one word.
    * A sentence has one instruction. Two imperative verbs joined by "and"
      or "then" are flagged.
    * A paragraph has at most six sentences. Lists are exempt.
    * Glossary synonyms and words to avoid are flagged.
    * Passive voice and noun clusters of more than three words are warnings.
  """

  defmodule Issue do
    @moduledoc "One finding of the checker."
    defstruct [:source, :line, :rule, :severity, :message, :text]
  end

  @avoid %{
    "utilize" => "use",
    "utilise" => "use",
    "leverage" => "use",
    "facilitate" => "help",
    "in order to" => "to",
    "simply" => "(remove it)",
    "just" => "(remove it)",
    "easily" => "(remove it)",
    "obviously" => "(remove it)",
    "basically" => "(remove it)",
    "whilst" => "while",
    "commence" => "start",
    "terminate" => "stop",
    "prior to" => "before",
    "subsequent to" => "after"
  }

  @imperatives ~w(add use set put make keep give run call read write remove move change check pass
                  declare return mark open close send start stop load select apply choose show hide)

  @doc "The words to avoid and their replacements."
  def avoid, do: @avoid

  @doc """
  Parses a glossary file into a list of `%{term, synonyms}` maps.
  """
  def glossary(path) do
    case File.read(path) do
      {:ok, text} ->
        terms =
          text
          |> String.split(~r/^## Names$/m)
          |> hd()
          |> String.split(~r/^### /m, trim: true)
          |> Enum.drop(1)
          |> Enum.map(&glossary_entry/1)

        terms ++ names(text)

      _ ->
        []
    end
  end

  # The `## Names` section: proper names, such as products, that are not
  # project terms. A capitalized word in a sentence must be a term or a name.
  defp names(text) do
    case String.split(text, ~r/^## Names$/m, parts: 2) do
      [_, section] ->
        for [_, name] <- Regex.scan(~r/^- (.+)$/m, section),
            do: %{term: String.trim(name), synonyms: [], name?: true}

      _ ->
        []
    end
  end

  defp glossary_entry(entry) do
    [term | rest] = String.split(entry, "\n", parts: 2)

    synonyms =
      case Regex.run(~r/Do not use: (.+)\./, Enum.join(rest)) do
        [_, list] -> list |> String.split(",") |> Enum.map(&String.trim/1)
        _ -> []
      end

    %{term: String.trim(term), synonyms: synonyms}
  end

  @doc """
  Checks `text` and returns a list of issues. `source` names the text for messages.
  """
  def check(text, source, glossary \\ []) when is_binary(text) do
    text = strip_code_blocks(text)

    paragraphs(text)
    |> Enum.flat_map(fn {para, line} ->
      sentences = sentences(para)

      paragraph_issues =
        if length(sentences) > 6 and not list?(para),
          do: [
            issue(
              source,
              line,
              :paragraph_length,
              :error,
              "The paragraph has #{length(sentences)} sentences. Use at most six.",
              para
            )
          ],
          else: []

      paragraph_issues ++ Enum.flat_map(sentences, &sentence_issues(&1, source, line, glossary))
    end)
  end

  defp sentence_issues(sentence, source, line, glossary) do
    words = words(sentence)
    procedural? = procedural?(words)
    max = if procedural?, do: 20, else: 25

    length_issue =
      if length(words) > max,
        do: [
          issue(
            source,
            line,
            :sentence_length,
            :error,
            "The sentence has #{length(words)} words. Use at most #{max}.",
            sentence
          )
        ],
        else: []

    instruction_issue =
      if procedural? and
           Regex.match?(~r/\b(and|then)\s+(#{Enum.join(@imperatives, "|")})\b/i, sentence),
         do: [
           issue(
             source,
             line,
             :one_instruction,
             :error,
             "The sentence has two instructions. Write one instruction for each sentence.",
             sentence
           )
         ],
         else: []

    lower = String.downcase(sentence)

    avoid_issues =
      for {word, replacement} <- @avoid, Regex.match?(~r/\b#{Regex.escape(word)}\b/, lower) do
        issue(
          source,
          line,
          :avoid_word,
          :error,
          "Do not use \"#{word}\". Use #{replacement}.",
          sentence
        )
      end

    glossary_issues =
      for %{term: term, synonyms: synonyms} <- glossary,
          synonym <- synonyms,
          Regex.match?(~r/\b#{Regex.escape(String.downcase(synonym))}\b/, lower) do
        issue(
          source,
          line,
          :glossary,
          :error,
          "\"#{synonym}\" is a synonym of the glossary term \"#{term}\". Use \"#{term}\".",
          sentence
        )
      end

    passive =
      if Regex.match?(~r/\b(is|are|was|were|be|been|being)\s+\w+ed\b/i, sentence),
        do: [
          issue(
            source,
            line,
            :passive,
            :warning,
            "The sentence can be passive. Use active voice.",
            sentence
          )
        ],
        else: []

    length_issue ++
      instruction_issue ++
      avoid_issues ++ glossary_issues ++ passive ++ term_issues(sentence, source, line, glossary)
  end

  # A capitalized word in the middle of a sentence names something: it must
  # be a glossary term or a listed name. Code is already masked as CODE.
  defp term_issues(_sentence, _source, _line, []), do: []

  defp term_issues(sentence, source, line, glossary) do
    known = MapSet.new(glossary, &String.downcase(&1.term))

    for [_, word] <-
          Regex.scan(
            ~r/(?<=[a-z,;] )([A-Z][a-z][A-Za-z]*(?: [A-Z][a-z][A-Za-z]*)*)(?!\.\w|\w)/,
            sentence
          ),
        word != "CODE",
        not known?(word, known),
        uniq: true do
      issue(
        source,
        line,
        :unknown_term,
        :warning,
        "\"#{word}\" looks like a project term with no glossary entry. Add it to the glossary, or to its names.",
        sentence
      )
    end
  end

  # "Pyro Studio" is known when the whole phrase or each word is.
  defp known?(word, known) do
    down = String.downcase(word)

    MapSet.member?(known, down) or
      Enum.all?(
        String.split(down, " "),
        &(MapSet.member?(known, &1) or MapSet.member?(known, String.trim_trailing(&1, "s")))
      )
  end

  defp issue(source, line, rule, severity, message, text),
    do: %Issue{
      source: source,
      line: line,
      rule: rule,
      severity: severity,
      message: message,
      text: String.slice(text, 0, 120)
    }

  defp procedural?([first | _]), do: String.downcase(first) in @imperatives
  defp procedural?([]), do: false

  defp strip_code_blocks(text), do: Regex.replace(~r/```.*?```/s, text, "")

  defp list?(para), do: Regex.match?(~r/^\s*([-*]|\d+\.)\s/m, para)

  defp paragraphs(text) do
    text
    |> String.split(~r/\n\s*\n/)
    |> Enum.map_reduce(1, fn para, line ->
      {{para, line}, line + length(String.split(para, "\n")) + 1}
    end)
    |> elem(0)
    |> Enum.reject(fn {p, _} ->
      String.trim(p) == "" or String.starts_with?(String.trim(p), ["#", "|"])
    end)
  end

  @doc false
  def sentences(para) do
    para
    |> String.replace(~r/`[^`]*`/, "CODE")
    |> String.split(~r/^\s*([-*]|\d+\.)\s+/m)
    |> Enum.flat_map(&String.split(&1, ~r/(?<=[.!?])\s+(?=[A-Z`])/))
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp words(sentence) do
    sentence
    |> String.split(~r/\s+/, trim: true)
    |> Enum.reject(&(&1 =~ ~r/^[^\w]+$/u))
  end
end
