defmodule Pyro.CSS.Parser do
  @moduledoc false
  # Builds the CST from tokens, as CSS Syntax Level 3 specifies, with the 2024
  # nesting update. It reports syntax errors instead of recovering from them.
  # Use `Pyro.CSS` for the public API.

  alias Pyro.CSS.{ParseError, Token, Tokenizer}

  alias Pyro.CSS.CST.{
    AtRule,
    Block,
    Comment,
    Declaration,
    Function,
    QualifiedRule,
    SimpleBlock,
    Stylesheet
  }

  @doc false
  # Returns {:ok, stylesheet} or {:error, reason, %ParseError{}}.
  def stylesheet(source, opts) do
    run(source, opts, fn tokens ->
      %Stylesheet{
        children: top_level(tokens, []),
        source: source,
        line: Keyword.get(opts, :line, 1),
        column: Keyword.get(opts, :column, 1)
      }
    end)
  end

  @doc false
  def values(source, opts) do
    run(source, opts, fn tokens -> value_list(tokens, []) end)
  end

  defp run(source, opts, fun) do
    tokens = source |> Tokenizer.tokenize(opts) |> Enum.map(&comment_node/1)
    check_tokens(tokens)
    {:ok, fun.(tokens)}
  catch
    {:css_error, reason, message, at} ->
      {:error, reason, %ParseError{message: message, line: at.line, column: at.column}}
  end

  defp comment_node(%Token{type: :comment, flag: :unclosed} = t) do
    error(:unclosed_comment, "This comment has no closing `*/`.", t)
  end

  defp comment_node(%Token{type: :comment} = t),
    do: %Comment{text: t.value, line: t.line, column: t.column}

  defp comment_node(t), do: t

  defp check_tokens(tokens) do
    Enum.each(tokens, fn
      %Token{type: :bad_string} = t ->
        error(:unclosed_string, "This string has no closing quote on the same line.", t)

      %Token{type: :string, flag: :unclosed} = t ->
        error(:unclosed_string, "This string has no closing quote.", t)

      %Token{type: :url, flag: :unclosed} = t ->
        error(:unclosed_url, "This URL has no closing `)`.", t)

      %Token{type: :bad_url} = t ->
        error(:bad_url, "This URL contains a character that is not allowed.", t)

      %Token{type: :delim, value: "\\"} = t ->
        error(:bad_escape, "A backslash before a line break or the end is not a valid escape.", t)

      _ ->
        :ok
    end)
  end

  defp error(reason, message, at), do: throw({:css_error, reason, message, at})

  defp tok?(%Token{type: type}, type), do: true
  defp tok?(_, _), do: false

  defp trivia?(%Comment{}), do: true
  defp trivia?(%Token{type: :whitespace}), do: true
  defp trivia?(_), do: false

  # Top level

  defp top_level([], acc), do: Enum.reverse(acc)

  defp top_level([t | rest], acc) do
    cond do
      trivia?(t) or tok?(t, :cdo) or tok?(t, :cdc) ->
        top_level(rest, [t | acc])

      tok?(t, :"}") ->
        stray_brace(t)

      tok?(t, :at_keyword) ->
        {rule, rest} = at_rule([t | rest], false)
        top_level(rest, [rule | acc])

      true ->
        case qualified_rule([t | rest], false) do
          {:ok, rule, rest} ->
            top_level(rest, [rule | acc])

          {:invalid, :eof} ->
            error(:no_block, "This rule has no `{}` block.", first_significant([t | rest]))
        end
    end
  end

  defp stray_brace(t), do: error(:stray_brace, "This `}` has no matching `{`.", t)

  defp first_significant(tokens), do: Enum.find(tokens, hd(tokens), &(not trivia?(&1)))

  # Rules

  defp at_rule([kw | rest], nested?) do
    rule = %AtRule{name: kw.value, raw: kw.raw, line: kw.line, column: kw.column}
    at_rule_prelude(rest, rule, nested?, [])
  end

  defp at_rule_prelude([], rule, _nested?, acc), do: {%{rule | prelude: Enum.reverse(acc)}, []}

  defp at_rule_prelude([t | rest] = tokens, rule, nested?, acc) do
    cond do
      tok?(t, :semicolon) ->
        {%{rule | prelude: Enum.reverse(acc), semicolon?: true}, rest}

      tok?(t, :"}") and nested? ->
        {%{rule | prelude: Enum.reverse(acc)}, tokens}

      tok?(t, :"}") ->
        stray_brace(t)

      tok?(t, :"{") ->
        {block, rest} = block(t, rest)
        {%{rule | prelude: Enum.reverse(acc), block: block}, rest}

      true ->
        {value, rest} = component_value(tokens)
        at_rule_prelude(rest, rule, nested?, [value | acc])
    end
  end

  defp qualified_rule(tokens, nested?), do: qualified_rule(tokens, nested?, [])

  defp qualified_rule([], _nested?, _acc), do: {:invalid, :eof}

  defp qualified_rule([t | rest] = tokens, nested?, acc) do
    cond do
      tok?(t, :"{") ->
        {block, rest} = block(t, rest)
        prelude = Enum.reverse(acc)
        start = List.first(prelude, t)

        {:ok,
         %QualifiedRule{prelude: prelude, block: block, line: start.line, column: start.column},
         rest}

      tok?(t, :"}") and nested? ->
        {:invalid, :brace}

      tok?(t, :"}") ->
        stray_brace(t)

      tok?(t, :semicolon) and nested? ->
        {:invalid, :semicolon}

      true ->
        {value, rest} = component_value(tokens)
        qualified_rule(rest, nested?, [value | acc])
    end
  end

  # Blocks of rules: declarations, nested rules and at-rules in source order.

  defp block(open, tokens) do
    {children, rest} = block_contents(tokens, open, [])
    {%Block{children: children, line: open.line, column: open.column}, rest}
  end

  defp unclosed_block(open), do: error(:unclosed_block, "This block has no closing `}`.", open)

  defp block_contents([], open, _acc), do: unclosed_block(open)

  defp block_contents([t | rest] = tokens, open, acc) do
    cond do
      tok?(t, :"}") ->
        {Enum.reverse(acc), rest}

      trivia?(t) or tok?(t, :semicolon) ->
        block_contents(rest, open, [t | acc])

      tok?(t, :at_keyword) ->
        {rule, rest} = at_rule(tokens, true)
        block_contents(rest, open, [rule | acc])

      true ->
        block_item(tokens, open, acc)
    end
  end

  defp block_item([t | _] = tokens, open, acc) do
    case declaration(tokens) do
      {:ok, decl, rest} -> block_contents(rest, open, [decl | acc])
      :invalid -> nested_rule(tokens, t, open, acc)
    end
  end

  defp nested_rule(tokens, t, open, acc) do
    case qualified_rule(tokens, true) do
      {:ok, rule, rest} -> block_contents(rest, open, [rule | acc])
      {:invalid, :eof} -> unclosed_block(open)
      {:invalid, _} -> invalid_item(t)
    end
  end

  defp invalid_item(%Token{type: :ident} = t) do
    error(:missing_colon, "The declaration `#{t.raw}` has no `:` after its name.", t)
  end

  defp invalid_item(t) do
    error(:invalid_item, "This is not a declaration and not a rule with a `{}` block.", t)
  end

  # Declarations

  defp declaration([%Token{type: :ident} = name | rest]) do
    {before, rest} = Enum.split_while(rest, &trivia?/1)

    case rest do
      [%Token{type: :colon} | rest] -> declaration_after_colon(name, before, rest)
      _ -> :invalid
    end
  end

  defp declaration(_tokens), do: :invalid

  defp declaration_after_colon(name, before, rest) do
    {value, rest} = declaration_value(rest, [])
    {value, important} = split_important(value)

    if valid_value?(name.value, value) do
      {semicolon?, rest} = take_semicolon(rest)

      decl = %Declaration{
        name: name.value,
        raw: name.raw,
        before_colon: before,
        value: value,
        important?: important != [],
        important: important,
        semicolon?: semicolon?,
        line: name.line,
        column: name.column
      }

      {:ok, decl, rest}
    else
      :invalid
    end
  end

  defp take_semicolon([%Token{type: :semicolon} | rest]), do: {true, rest}
  defp take_semicolon(rest), do: {false, rest}

  defp declaration_value([], acc), do: {Enum.reverse(acc), []}

  defp declaration_value([%Token{type: type} | _] = tokens, acc) when type in [:semicolon, :"}"],
    do: {Enum.reverse(acc), tokens}

  defp declaration_value(tokens, acc) do
    {value, rest} = component_value(tokens)
    declaration_value(rest, [value | acc])
  end

  # Moves a trailing `! important` (with any trivia) from the value to its own list.
  defp split_important(value) do
    significant =
      value
      |> Enum.with_index()
      |> Enum.reject(fn {v, _} -> trivia?(v) end)

    case Enum.take(significant, -2) do
      [{%Token{type: :delim, value: "!"}, bang}, {%Token{type: :ident, value: ident}, _}] ->
        if String.downcase(ident) == "important",
          do: Enum.split(value, bang),
          else: {value, []}

      _ ->
        {value, []}
    end
  end

  # A `{}` block is allowed only as the whole value, except in custom properties.
  defp valid_value?("--" <> _, _value), do: true

  defp valid_value?(_name, value) do
    significant = Enum.reject(value, &trivia?/1)

    not (Enum.any?(significant, &match?(%SimpleBlock{kind: "{"}, &1)) and length(significant) > 1)
  end

  # Component values

  defp value_list([], acc), do: Enum.reverse(acc)

  defp value_list([t | _] = tokens, acc) do
    if tok?(t, :"}"), do: stray_brace(t)
    {value, rest} = component_value(tokens)
    value_list(rest, [value | acc])
  end

  defp component_value([%Token{type: :function} = t | rest]) do
    {children, rest} = until_close(rest, :")", t, [])

    {%Function{name: t.value, raw: t.raw, children: children, line: t.line, column: t.column},
     rest}
  end

  defp component_value([%Token{type: type} = t | rest]) when type in [:"(", :"[", :"{"] do
    close = %{"(": :")", "[": :"]", "{": :"}"}[type]
    {children, rest} = until_close(rest, close, t, [])
    {%SimpleBlock{kind: t.raw, children: children, line: t.line, column: t.column}, rest}
  end

  defp component_value([t | rest]), do: {t, rest}

  defp until_close([], _close, open, _acc) do
    case open.type do
      :function ->
        error(:unclosed_function, "The function `#{open.value}(` has no closing `)`.", open)

      :"{" ->
        unclosed_block(open)

      :"(" ->
        error(:unclosed_block, "This `(` has no closing `)`.", open)

      :"[" ->
        error(:unclosed_block, "This `[` has no closing `]`.", open)
    end
  end

  defp until_close([%Token{type: close} | rest], close, _open, acc), do: {Enum.reverse(acc), rest}

  defp until_close(tokens, close, open, acc) do
    {value, rest} = component_value(tokens)
    until_close(rest, close, open, [value | acc])
  end
end
