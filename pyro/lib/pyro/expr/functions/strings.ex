# The string functions of Expr. Each gives the same result in Elixir and
# in TypeScript: graphemes through `Intl.Segmenter`, code points through
# `codePointAt`, and no text order.

defmodule Pyro.Expr.Functions.Downcase do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :downcase,
    args: [text: :string],
    returns: :string,
    doc: "The text in small letters."

  examples [{["Image/PNG"], "image/png"}, {["ÉCOLE"], "école"}]

  def elixir(text), do: String.downcase(text)
  def typescript, do: ~S|(text: string): string => text.toLowerCase()|
end

defmodule Pyro.Expr.Functions.Upcase do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :upcase,
    args: [text: :string],
    returns: :string,
    doc: "The text in capitals."

  examples [{["ada"], "ADA"}, {["émile"], "ÉMILE"}]

  def elixir(text), do: String.upcase(text)
  def typescript, do: ~S|(text: string): string => text.toUpperCase()|
end

defmodule Pyro.Expr.Functions.StartsWith do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :starts_with?,
    args: [text: :string, prefix: :string],
    returns: :boolean,
    doc: "Whether the text starts with `prefix`."

  examples [{["image/png", "image/"], true}, {["text/plain", "image/"], false}]

  def elixir(text, prefix), do: String.starts_with?(text, prefix)
  def typescript, do: ~S|(text: string, prefix: string): boolean => text.startsWith(prefix)|
end

defmodule Pyro.Expr.Functions.EndsWith do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :ends_with?,
    args: [text: :string, suffix: :string],
    returns: :boolean,
    doc: "Whether the text ends with `suffix`."

  examples [{["hops.png", ".png"], true}, {["hops.png", ".csv"], false}]

  def elixir(text, suffix), do: String.ends_with?(text, suffix)
  def typescript, do: ~S|(text: string, suffix: string): boolean => text.endsWith(suffix)|
end

defmodule Pyro.Expr.Functions.Contains do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :contains?,
    args: [text: :string, part: :string],
    returns: :boolean,
    doc: "Whether the text contains `part`."

  examples [{["text/csv", "csv"], true}, {["text/plain", "csv"], false}]

  def elixir(text, part), do: String.contains?(text, part)
  def typescript, do: ~S|(text: string, part: string): boolean => text.includes(part)|
end

defmodule Pyro.Expr.Functions.ReplaceAll do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :replace_all,
    args: [text: :string, pattern: :string, replacement: :string],
    returns: :string,
    doc:
      "The text with each `pattern` replaced by `replacement`: `replace_all(href, \"{page}\", \"3\")`. An empty pattern replaces nothing."

  examples [
    {["?page={page}", "{page}", "3"], "?page=3"},
    {["a-b-c", "-", "+"], "a+b+c"},
    {["none", "x", "y"], "none"},
    {["abc", "", "-"], "abc"}
  ]

  def elixir(text, "", _replacement), do: text
  def elixir(text, pattern, replacement), do: String.replace(text, pattern, replacement)

  def typescript,
    do:
      ~S|(text: string, pattern: string, replacement: string): string => (pattern === "" ? text : text.split(pattern).join(replacement))|
end

defmodule Pyro.Expr.Functions.AfterLast do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :after_last,
    args: [text: :string, separator: :string],
    returns: :string,
    doc:
      "The text after the last `separator` (not empty), or the whole text when it has none: `after_last(name, \".\")` is a file's extension."

  examples [
    {["batch.tar.gz", "."], "gz"},
    {["notes", "."], "notes"},
    {["notes.", "."], ""}
  ]

  def elixir(text, separator), do: text |> String.split(separator) |> List.last()

  def typescript,
    do: ~S"""
    (text: string, separator: string): string => {
      const at = text.lastIndexOf(separator);
      return at < 0 ? text : text.slice(at + separator.length);
    }
    """
end

defmodule Pyro.Expr.Functions.GraphemeCount do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :grapheme_count,
    args: [text: :string],
    returns: :integer,
    doc: "The number of characters (graphemes) of the text."

  examples [{["Grüße"], 5}, {[""], 0}, {["🙂 Ada"], 5}, {["李小龍"], 3}]

  def elixir(text), do: String.length(text)

  def typescript,
    do: ~S"""
    (text: string): number => Array.from(new Intl.Segmenter(undefined, { granularity: "grapheme" }).segment(text)).length
    """
end

defmodule Pyro.Expr.Functions.Initials do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :initials,
    args: [name: :string],
    returns: :string,
    doc:
      "The first characters (graphemes) of the first and the last word of a name, in capitals. Words are separated by spaces."

  examples [
    {["Ada Lovelace"], "AL"},
    {["Grace Brewster Hopper"], "GH"},
    {["ada"], "A"},
    {[""], ""},
    {["  Ben   Ito "], "BI"},
    {["Émile Zola"], "ÉZ"},
    {["émile zola"], "ÉZ"},
    {["李 小龍"], "李小"},
    {["Ørjan Østby"], "ØØ"},
    {["Ζωή Παππά"], "ΖΠ"},
    {["🙂 Ada"], "🙂A"}
  ]

  def elixir(name) do
    case String.split(name, " ", trim: true) do
      [] -> ""
      [one] -> String.upcase(String.first(one))
      [first | rest] -> String.upcase(String.first(first) <> String.first(List.last(rest)))
    end
  end

  def typescript,
    do: ~S"""
    (name: string): string => {
      const segmenter = new Intl.Segmenter(undefined, { granularity: "grapheme" });
      const first = (word: string): string => {
        for (const { segment } of segmenter.segment(word)) return segment;
        return "";
      };
      const words = name.split(" ").filter((word) => word !== "");
      const head = words[0];
      const last = words.length > 1 ? words[words.length - 1] : undefined;
      if (head === undefined) return "";
      return (first(head) + (last === undefined ? "" : first(last))).toUpperCase();
    }
    """
end

defmodule Pyro.Expr.Functions.HashHue do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :hash_hue,
    args: [key: :string],
    returns: :integer,
    doc:
      "A hue from 0 to 359 that comes from the text: `h = h * 31 + code` over its code points, as a signed 32-bit integer, then the remainder of its absolute value by 360."

  examples [
    {["u1"], 76},
    {["Ada Lovelace"], 53},
    {["李小龍"], 348},
    {["🙂 Ada"], 336},
    {[""], 0}
  ]

  def elixir(key) do
    hash = key |> String.to_charlist() |> Enum.reduce(0, fn code, h -> int32(h * 31 + code) end)
    rem(abs(hash), 360)
  end

  defp int32(n) do
    low = rem(n, 0x100000000)

    cond do
      low >= 0x80000000 -> low - 0x100000000
      low < -0x80000000 -> low + 0x100000000
      true -> low
    end
  end

  def typescript,
    do: ~S"""
    (key: string): number => {
      let hash = 0;
      for (const char of key) hash = (hash * 31 + (char.codePointAt(0) ?? 0)) | 0;
      return Math.abs(hash) % 360;
    }
    """
end
