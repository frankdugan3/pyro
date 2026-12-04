defmodule Pyro.Message do
  @moduledoc """
  The text of a `message`: MessageFormat 2 with variables, such as
  `"Page {$page :integer}"`.

  A placeholder is `{$name}` (a string) or `{$name :integer}` /
  `{$name :string}`; `\\{`, `\\}` and `\\\\` escape the text. A plural is a
  `.match` on one `:integer` variable, with a quoted pattern per CLDR
  category and `*` for the others. A key that is an integer matches that
  count exactly, before the categories:

      .match {$count :integer}
      0 {{No errors}}
      one {{{$count} error}}
      * {{{$count} errors}}

  Other declarations (`.input`, `.local`) are not built.

  The parts of a text are strings and `{:var, name, type}`. LiveView reads
  the Gettext form (`"Page %{page}"`, the `msgid` of the PO files); Solid
  a function of the variables in its catalog.
  """

  @functions %{"integer" => :integer, "string" => :string}

  @categories ~w(zero one two few many other)

  @doc """
  Parses a text into its parts. Returns `{:ok, parts}`, `{:ok, {:match,
  name, [{category, parts}]}}` for a plural, or `{:error, why}`.
  """
  def parse(".match" <> _ = source) do
    with [_, name, rest] <-
           Regex.run(~r/^\.match\s*\{\s*\$([a-z][a-z0-9_]*)\s+:integer\s*\}(.*)$/s, source),
         variants when variants != [] <-
           Regex.scan(~r/\s*(\S+)\s*\{\{(.*?)\}\}(?=\s|$)/s, rest) do
      variants =
        for [_, key, pattern] <- variants do
          category = if key == "*", do: "other", else: key

          unless category in @categories or exact?(category),
            do:
              throw(
                {:message_error,
                 "`#{key}` is not a plural category or a count: use #{Enum.join(@categories -- ["other"], ", ")}, an integer such as `0`, or `*`"}
              )

          {:ok, parts} = parse(pattern)
          {category, parts}
        end

      unless List.keymember?(variants, "other", 0),
        do: throw({:message_error, "a `.match` needs a `*` variant, for the other counts"})

      {:ok, {:match, String.to_atom(name), variants}}
    else
      _ -> {:error, "a plural is `.match {$count :integer}` and `one {{...}} * {{...}}`"}
    end
  catch
    {:message_error, why} -> {:error, why}
  end

  def parse("." <> _),
    do: {:error, "declarations other than `.match` are not built"}

  def parse(source) when is_binary(source) do
    {:ok, source |> scan([], "") |> Enum.reverse()}
  catch
    {:message_error, why} -> {:error, why}
  end

  defp scan("", parts, text), do: push(parts, text)

  defp scan("\\" <> <<c::utf8, rest::binary>>, parts, text) when c in ~c"{}\\",
    do: scan(rest, parts, text <> <<c::utf8>>)

  defp scan("}" <> _, _parts, _text),
    do: throw({:message_error, "a `}` has no `{`; write `\\}` for the character"})

  defp scan("{" <> rest, parts, text) do
    case String.split(rest, "}", parts: 2) do
      [inner, rest] -> scan(rest, [placeholder(String.trim(inner)) | push(parts, text)], "")
      [_] -> throw({:message_error, "a `{` has no `}`; write `\\{` for the character"})
    end
  end

  defp scan(<<c::utf8, rest::binary>>, parts, text), do: scan(rest, parts, text <> <<c::utf8>>)

  defp push(parts, ""), do: parts
  defp push(parts, text), do: [text | parts]

  defp placeholder(inner) do
    case Regex.run(~r/^\$([a-z][a-z0-9_]*)(?:\s+:([a-z]+))?$/, inner) do
      [_, name] ->
        {:var, String.to_atom(name), :string}

      [_, name, fun] ->
        case Map.fetch(@functions, fun) do
          {:ok, type} ->
            {:var, String.to_atom(name), type}

          :error ->
            throw(
              {:message_error,
               "`:#{fun}` is not a function of messages; use `:integer` or `:string`"}
            )
        end

      nil ->
        throw({:message_error, "`{#{inner}}` is not a variable such as `{$page :integer}`"})
    end
  end

  @doc """
  True when a `.match` key is an exact count (`0`, `12`), which matches
  before the CLDR categories.
  """
  def exact?(key), do: Regex.match?(~r/^(0|[1-9][0-9]*)$/, key)

  @doc "The variables of the parts, in order: `[{name, type}]`."
  def variables(parts), do: Enum.uniq(for {:var, name, type} <- parts, do: {name, type})

  @doc "The Gettext form of the parts: `\"Page %{page}\"`."
  def gettext(parts),
    do:
      Enum.map_join(parts, fn
        {:var, name, _} -> "%{#{name}}"
        text -> text
      end)

  @doc """
  The parts of a Gettext text (a translation): strings and `{:var, name}`
  for `%{name}`.
  """
  def gettext_parts(text) do
    ~r/%\{([a-z][a-z0-9_]*)\}/
    |> Regex.split(text, include_captures: true, trim: true)
    |> Enum.map(fn part ->
      case Regex.run(~r/^%\{([a-z][a-z0-9_]*)\}$/, part) do
        [_, name] -> {:var, String.to_atom(name)}
        nil -> part
      end
    end)
  end
end
