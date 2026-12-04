defmodule Pyro.CSS do
  @moduledoc """
  Parses CSS source into a lossless concrete syntax tree (CST).

  The parser follows CSS Syntax Level 3, with the 2024 update for nested
  rules. It has no dependencies. See `Pyro.CSS.CST` for the node types.

  The parser does not recover from syntax errors. It reports the first error
  as a `Pyro.CSS.ParseError`. These are errors:

    * a block, string, URL, comment or function that has no end
    * a declaration without a colon in a declaration block
    * a `}` that has no matching `{`

  ## Options

  The options set the position of the first character. Use them when the CSS
  is part of a larger file, for example an Elixir sigil.

    * `:line` - the default is `1`.
    * `:column` - the default is `1`.
    * `:indentation` - the number of columns before each later line. The default is `0`.
  """

  alias Pyro.CSS.CST.Value
  alias Pyro.CSS.Parser

  @doc """
  Parses a stylesheet.

  Returns `{:ok, %Pyro.CSS.CST.Stylesheet{}}` or `{:error, %Pyro.CSS.ParseError{}}`.
  """
  def parse(source, opts \\ []) when is_binary(source) do
    case Parser.stylesheet(source, opts) do
      {:ok, sheet} -> {:ok, sheet}
      {:error, _reason, error} -> {:error, error}
    end
  end

  @doc """
  Parses a stylesheet. Raises `Pyro.CSS.ParseError` on a syntax error.
  """
  def parse!(source, opts \\ []) do
    case parse(source, opts) do
      {:ok, sheet} -> sheet
      {:error, error} -> raise error
    end
  end

  @doc """
  Parses a list of component values, for example `--color(primary, surface, 75%)`.

  Returns `{:ok, values}` or `{:error, %Pyro.CSS.ParseError{}}`. The list keeps
  whitespace and comments. Use `Pyro.CSS.CST.strip_trivia/1` to remove them.
  """
  def parse_value(source, opts \\ []) when is_binary(source) do
    case Parser.values(source, opts) do
      {:ok, values} -> {:ok, values}
      {:error, _reason, error} -> {:error, error}
    end
  end

  @doc false
  # Parses a stylesheet. When the source has no rule block at all, it parses
  # the source as a value instead and returns a `Pyro.CSS.CST.Value`.
  def parse_stylesheet_or_value(source, opts \\ []) do
    case Parser.stylesheet(source, opts) do
      {:ok, sheet} ->
        {:ok, sheet}

      {:error, :no_block, error} ->
        case Parser.values(source, opts) do
          {:ok, values} ->
            {:ok,
             %Value{
               children: values,
               source: source,
               line: Keyword.get(opts, :line, 1),
               column: Keyword.get(opts, :column, 1)
             }}

          {:error, _reason, _} ->
            {:error, error}
        end

      {:error, _reason, error} ->
        {:error, error}
    end
  end
end
