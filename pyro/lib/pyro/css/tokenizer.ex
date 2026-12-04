defmodule Pyro.CSS.Tokenizer do
  @moduledoc """
  Splits CSS source into tokens, as CSS Syntax Level 3 specifies.

  The tokenizer never fails. It marks problems in the tokens instead, for
  example a `:bad_string` token or a `:string` token with `flag: :unclosed`.
  `Pyro.CSS` reports these problems as parse errors.

  Comments are kept as `:comment` tokens. Newlines are not normalized, so the
  `raw` fields of all tokens join back to the source.

  ## Options

    * `:line` - the line of the first character. The default is `1`.
    * `:column` - the column of the first character. The default is `1`.
    * `:indentation` - the number of columns before each later line. Use it for
      heredocs, where Elixir removes this indentation. The default is `0`.
  """

  alias Pyro.CSS.Token

  @doc """
  Returns the list of tokens for `source`.
  """
  def tokenize(source, opts \\ []) when is_binary(source) do
    state = %{
      line: Keyword.get(opts, :line, 1),
      column: Keyword.get(opts, :column, 1),
      indentation: Keyword.get(opts, :indentation, 0),
      offset: 0
    }

    loop(source, state, [])
  end

  defp loop("", _state, acc), do: Enum.reverse(acc)

  defp loop(bin, state, acc) do
    {type, value, flag, unit, rest} = consume(bin)
    raw = binary_part(bin, 0, byte_size(bin) - byte_size(rest))
    value = if value == :raw, do: raw, else: value

    token = %Token{
      type: type,
      value: value,
      raw: raw,
      line: state.line,
      column: state.column,
      offset: state.offset,
      flag: flag,
      unit: unit
    }

    loop(rest, advance(raw, state), [token | acc])
  end

  @doc false
  def advance(raw, state) do
    state = %{state | offset: state.offset + byte_size(raw)}
    do_advance(raw, state)
  end

  defp do_advance("", state), do: state

  defp do_advance(<<"\r\n", rest::binary>>, state), do: do_advance(rest, newline(state))

  defp do_advance(<<c, rest::binary>>, state) when c in [?\n, ?\r, ?\f],
    do: do_advance(rest, newline(state))

  defp do_advance(<<_::utf8, rest::binary>>, state),
    do: do_advance(rest, %{state | column: state.column + 1})

  defp do_advance(<<_, rest::binary>>, state),
    do: do_advance(rest, %{state | column: state.column + 1})

  defp newline(state), do: %{state | line: state.line + 1, column: state.indentation + 1}

  # Character classes

  defguardp is_digit(c) when c in ?0..?9
  defguardp is_hex(c) when c in ?0..?9 or c in ?a..?f or c in ?A..?F
  defguardp is_newline(c) when c in [?\n, ?\r, ?\f]
  defguardp is_whitespace(c) when c in [?\s, ?\t, ?\n, ?\r, ?\f]
  defguardp is_ident_start(c) when c in ?a..?z or c in ?A..?Z or c == ?_ or c >= 0x80
  defguardp is_ident_char(c) when is_ident_start(c) or is_digit(c) or c == ?-

  defguardp is_non_printable(c)
            when c in 0x00..0x08 or c == 0x0B or c in 0x0E..0x1F or c == 0x7F

  defp valid_escape?(<<?\\, c, _::binary>>) when not is_newline(c), do: true
  defp valid_escape?(_), do: false

  defp starts_ident?(<<?-, ?-, _::binary>>), do: true
  defp starts_ident?(<<?-, c::utf8, _::binary>>) when is_ident_start(c), do: true
  defp starts_ident?(<<?-, rest::binary>>), do: valid_escape?(rest)
  defp starts_ident?(<<c::utf8, _::binary>>) when is_ident_start(c), do: true
  defp starts_ident?(<<?\\, _::binary>> = bin), do: valid_escape?(bin)
  defp starts_ident?(_), do: false

  defp starts_number?(<<s, d, _::binary>>) when s in [?+, ?-] and is_digit(d), do: true
  defp starts_number?(<<s, ?., d, _::binary>>) when s in [?+, ?-] and is_digit(d), do: true
  defp starts_number?(<<?., d, _::binary>>) when is_digit(d), do: true
  defp starts_number?(<<d, _::binary>>) when is_digit(d), do: true
  defp starts_number?(_), do: false

  # Main dispatch. Returns {type, value, flag, unit, rest}.

  defp consume(<<"/*", rest::binary>>) do
    case :binary.match(rest, "*/") do
      {pos, 2} ->
        <<text::binary-size(^pos), "*/", after_comment::binary>> = rest
        {:comment, text, nil, nil, after_comment}

      :nomatch ->
        {:comment, rest, :unclosed, nil, ""}
    end
  end

  defp consume(<<c, _::binary>> = bin) when is_whitespace(c) do
    {:whitespace, :raw, nil, nil, skip_whitespace(bin)}
  end

  defp consume(<<q, rest::binary>>) when q in [?", ?'], do: consume_string(rest, q, [])

  defp consume(<<?#, rest::binary>> = bin) do
    case rest do
      <<c::utf8, _::binary>> when is_ident_char(c) -> hash(rest)
      _ -> if valid_escape?(rest), do: hash(rest), else: delim(bin)
    end
  end

  defp consume(<<"(", rest::binary>>), do: {:"(", :raw, nil, nil, rest}
  defp consume(<<")", rest::binary>>), do: {:")", :raw, nil, nil, rest}
  defp consume(<<"[", rest::binary>>), do: {:"[", :raw, nil, nil, rest}
  defp consume(<<"]", rest::binary>>), do: {:"]", :raw, nil, nil, rest}
  defp consume(<<"{", rest::binary>>), do: {:"{", :raw, nil, nil, rest}
  defp consume(<<"}", rest::binary>>), do: {:"}", :raw, nil, nil, rest}
  defp consume(<<",", rest::binary>>), do: {:comma, :raw, nil, nil, rest}
  defp consume(<<":", rest::binary>>), do: {:colon, :raw, nil, nil, rest}
  defp consume(<<";", rest::binary>>), do: {:semicolon, :raw, nil, nil, rest}

  defp consume(<<?+, _::binary>> = bin) do
    if starts_number?(bin), do: consume_numeric(bin), else: delim(bin)
  end

  defp consume(<<?-, _::binary>> = bin) do
    cond do
      starts_number?(bin) ->
        consume_numeric(bin)

      match?(<<"-->", _::binary>>, bin) ->
        {:cdc, :raw, nil, nil, binary_part(bin, 3, byte_size(bin) - 3)}

      starts_ident?(bin) ->
        consume_ident_like(bin)

      true ->
        delim(bin)
    end
  end

  defp consume(<<?., _::binary>> = bin) do
    if starts_number?(bin), do: consume_numeric(bin), else: delim(bin)
  end

  defp consume(<<"<!--", rest::binary>>), do: {:cdo, :raw, nil, nil, rest}

  defp consume(<<?@, rest::binary>> = bin) do
    if starts_ident?(rest) do
      {name, rest} = consume_name(rest, [])
      {:at_keyword, name, nil, nil, rest}
    else
      delim(bin)
    end
  end

  defp consume(<<?\\, _::binary>> = bin) do
    if valid_escape?(bin), do: consume_ident_like(bin), else: delim(bin)
  end

  defp consume(<<d, _::binary>> = bin) when is_digit(d), do: consume_numeric(bin)

  defp consume(<<c::utf8, _::binary>> = bin) when is_ident_start(c), do: consume_ident_like(bin)

  defp consume(bin), do: delim(bin)

  defp delim(<<c::utf8, rest::binary>>), do: {:delim, <<c::utf8>>, nil, nil, rest}
  defp delim(<<c, rest::binary>>), do: {:delim, <<c>>, nil, nil, rest}

  defp hash(rest) do
    flag = if starts_ident?(rest), do: :id, else: :unrestricted
    {name, rest} = consume_name(rest, [])
    {:hash, name, flag, nil, rest}
  end

  defp skip_whitespace(<<c, rest::binary>>) when is_whitespace(c), do: skip_whitespace(rest)
  defp skip_whitespace(rest), do: rest

  # Names and escapes

  defp consume_name(<<c::utf8, rest::binary>>, acc) when is_ident_char(c),
    do: consume_name(rest, [acc, <<c::utf8>>])

  defp consume_name(<<?\\, rest::binary>> = bin, acc) do
    if valid_escape?(bin) do
      {char, rest} = consume_escape(rest)
      consume_name(rest, [acc, char])
    else
      {IO.iodata_to_binary(acc), bin}
    end
  end

  defp consume_name(rest, acc), do: {IO.iodata_to_binary(acc), rest}

  # Called after the backslash.
  defp consume_escape(<<c, _::binary>> = bin) when is_hex(c) do
    {hex, rest} = take_hex(bin, [], 0)

    rest =
      case rest do
        <<"\r\n", r::binary>> -> r
        <<w, r::binary>> when is_whitespace(w) -> r
        r -> r
      end

    code = String.to_integer(hex, 16)

    char =
      if code == 0 or code in 0xD800..0xDFFF or code > 0x10FFFF,
        do: <<0xFFFD::utf8>>,
        else: <<code::utf8>>

    {char, rest}
  end

  defp consume_escape(""), do: {<<0xFFFD::utf8>>, ""}
  defp consume_escape(<<c::utf8, rest::binary>>), do: {<<c::utf8>>, rest}
  defp consume_escape(<<_c, rest::binary>>), do: {<<0xFFFD::utf8>>, rest}

  defp take_hex(<<c, rest::binary>>, acc, n) when is_hex(c) and n < 6,
    do: take_hex(rest, [acc, c], n + 1)

  defp take_hex(rest, acc, _n), do: {IO.iodata_to_binary(acc), rest}

  # Strings

  defp consume_string(<<q, rest::binary>>, q, acc),
    do: {:string, IO.iodata_to_binary(acc), nil, nil, rest}

  defp consume_string("", _q, acc), do: {:string, IO.iodata_to_binary(acc), :unclosed, nil, ""}

  defp consume_string(<<c, _::binary>> = bin, _q, acc) when is_newline(c),
    do: {:bad_string, IO.iodata_to_binary(acc), nil, nil, bin}

  defp consume_string(<<?\\>>, q, acc), do: consume_string("", q, acc)
  defp consume_string(<<?\\, "\r\n", rest::binary>>, q, acc), do: consume_string(rest, q, acc)

  defp consume_string(<<?\\, c, rest::binary>>, q, acc) when is_newline(c),
    do: consume_string(rest, q, acc)

  defp consume_string(<<?\\, rest::binary>>, q, acc) do
    {char, rest} = consume_escape(rest)
    consume_string(rest, q, [acc, char])
  end

  defp consume_string(<<c::utf8, rest::binary>>, q, acc),
    do: consume_string(rest, q, [acc, <<c::utf8>>])

  defp consume_string(<<c, rest::binary>>, q, acc), do: consume_string(rest, q, [acc, <<c>>])

  # Numbers

  defp consume_numeric(bin) do
    {value, flag, rest} = consume_number(bin)

    cond do
      starts_ident?(rest) ->
        {unit, rest} = consume_name(rest, [])
        {:dimension, value, flag, unit, rest}

      match?(<<?%, _::binary>>, rest) ->
        <<?%, rest::binary>> = rest
        {:percentage, value, flag, nil, rest}

      true ->
        {:number, value, flag, nil, rest}
    end
  end

  defp consume_number(bin) do
    {sign, rest} = take_sign(bin)
    {int, rest} = take_digits(rest, [])
    {frac, rest} = take_fraction(rest)
    {exp, rest} = take_exponent(rest)

    if frac == nil and exp == nil do
      {String.to_integer(sign <> int), :integer, rest}
    else
      {float_value(sign, int, frac, exp), :number, rest}
    end
  end

  defp take_sign(<<s, r::binary>>) when s in [?+, ?-], do: {<<s>>, r}
  defp take_sign(bin), do: {"", bin}

  defp take_fraction(<<?., d, _::binary>> = rest) when is_digit(d),
    do: take_digits(binary_part(rest, 1, byte_size(rest) - 1), [])

  defp take_fraction(rest), do: {nil, rest}

  defp take_exponent(<<e, d, _::binary>> = rest) when e in [?e, ?E] and is_digit(d),
    do: take_digits(binary_part(rest, 1, byte_size(rest) - 1), [])

  defp take_exponent(<<e, s, d, _::binary>> = rest)
       when e in [?e, ?E] and s in [?+, ?-] and is_digit(d) do
    {digits, r} = take_digits(binary_part(rest, 2, byte_size(rest) - 2), [])
    {<<s>> <> digits, r}
  end

  defp take_exponent(rest), do: {nil, rest}

  defp float_value(sign, int, frac, exp) do
    int = if int == "", do: "0", else: int
    repr = "#{sign}#{int}.#{frac || "0"}e#{exp || "0"}"

    case Float.parse(repr) do
      {float, ""} -> float
      _ -> repr
    end
  end

  defp take_digits(<<d, rest::binary>>, acc) when is_digit(d), do: take_digits(rest, [acc, d])
  defp take_digits(rest, acc), do: {IO.iodata_to_binary(acc), rest}

  # Identifiers, functions and URLs

  defp consume_ident_like(bin) do
    {name, rest} = consume_name(bin, [])

    case rest do
      <<?(, after_paren::binary>> ->
        if String.downcase(name) == "url" and not quoted_url?(skip_whitespace(after_paren)) do
          consume_url(skip_whitespace(after_paren))
        else
          {:function, name, nil, nil, after_paren}
        end

      _ ->
        {:ident, name, nil, nil, rest}
    end
  end

  defp quoted_url?(<<q, _::binary>>) when q in [?", ?'], do: true
  defp quoted_url?(_), do: false

  defp consume_url(bin), do: consume_url(bin, [])

  defp consume_url(<<?), rest::binary>>, acc),
    do: {:url, IO.iodata_to_binary(acc), nil, nil, rest}

  defp consume_url("", acc), do: {:url, IO.iodata_to_binary(acc), :unclosed, nil, ""}

  defp consume_url(<<c, _::binary>> = bin, acc) when is_whitespace(c) do
    case skip_whitespace(bin) do
      <<?), rest::binary>> -> {:url, IO.iodata_to_binary(acc), nil, nil, rest}
      "" -> {:url, IO.iodata_to_binary(acc), :unclosed, nil, ""}
      rest -> bad_url(rest)
    end
  end

  defp consume_url(<<c, _::binary>> = bin, _acc) when c in [?", ?', ?(] or is_non_printable(c),
    do: bad_url(bin)

  defp consume_url(<<?\\, rest::binary>> = bin, acc) do
    if valid_escape?(bin) do
      {char, rest} = consume_escape(rest)
      consume_url(rest, [acc, char])
    else
      bad_url(bin)
    end
  end

  defp consume_url(<<c::utf8, rest::binary>>, acc), do: consume_url(rest, [acc, <<c::utf8>>])
  defp consume_url(<<c, rest::binary>>, acc), do: consume_url(rest, [acc, <<c>>])

  defp bad_url(<<?), rest::binary>>), do: {:bad_url, nil, nil, nil, rest}
  defp bad_url(""), do: {:bad_url, nil, :unclosed, nil, ""}

  defp bad_url(<<?\\, rest::binary>> = bin) do
    if valid_escape?(bin) do
      {_char, rest} = consume_escape(rest)
      bad_url(rest)
    else
      bad_url(rest)
    end
  end

  defp bad_url(<<_::utf8, rest::binary>>), do: bad_url(rest)
  defp bad_url(<<_, rest::binary>>), do: bad_url(rest)
end
