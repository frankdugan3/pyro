defmodule Pyro.CSS.Selector do
  @moduledoc """
  Parses a rule prelude into a selector list.

  A selector list is a list of `Pyro.CSS.Selector.Complex` structs. A complex
  selector holds compound selectors and combinators in source order. A
  compound selector holds simple selectors.

  ## Combinators

  `:descendant` (whitespace), `:child` (`>`), `:next_sibling` (`+`) and
  `:subsequent_sibling` (`~`). A complex selector can start with a
  combinator, for example in `:has(> img)` or in a nested rule.

  ## Simple selectors

    * `{:type, name}` - for example `div`.
    * `{:universal}` - `*`.
    * `{:class, name}` - `.name`.
    * `{:id, name}` - `#name`.
    * `{:attribute, name, op, value, flags}` - `op` is `nil` or one of `"="`,
      `"~="`, `"|="`, `"^="`, `"$="` and `"*="`. `value` and `flags` are `nil` or strings.
    * `{:pseudo_class, name, args}` - `name` is in lowercase.
    * `{:pseudo_element, name, args}` - the same for `::name`.
    * `{:nesting}` - `&`.

  `args` is `nil` when there are no parentheses. For `:is`, `:where`, `:not`,
  `:has`, `:host`, `:host-context` and `::slotted`, `args` is a selector list.
  For other pseudo-classes, `args` is a list of component values without trivia.
  """

  import Kernel, except: [to_string: 1]

  alias Pyro.CSS
  alias Pyro.CSS.{CST, ParseError, Token}
  alias Pyro.CSS.CST.{Comment, Function, SimpleBlock}

  defmodule Complex do
    @moduledoc """
    A complex selector. `parts` holds `Pyro.CSS.Selector.Compound` structs and
    combinator atoms in source order.
    """
    defstruct parts: [], line: nil, column: nil
  end

  defmodule Compound do
    @moduledoc """
    A compound selector. `selectors` holds simple selector tuples. The
    position is the start of the first simple selector.
    """
    defstruct selectors: [], line: nil, column: nil
  end

  @selector_args ~w(is where not has host host-context slotted matches parent)
  @combinators %{">" => :child, "+" => :next_sibling, "~" => :subsequent_sibling}

  @doc """
  Parses a prelude into a selector list.

  `prelude` is a list of component values or a string. Options for a string
  are the same as for `Pyro.CSS.parse/2`. Returns `{:ok, [%Complex{}]}` or
  `{:error, %Pyro.CSS.ParseError{}}`.
  """
  def parse(prelude, opts \\ [])

  def parse(source, opts) when is_binary(source) do
    with {:ok, values} <- CSS.parse_value(source, opts), do: parse(values, opts)
  end

  def parse(values, _opts) when is_list(values) do
    {:ok, selector_list(values, first_position(values))}
  catch
    {:selector_error, message, at} ->
      {:error, %ParseError{message: message, line: at.line, column: at.column}}
  end

  @doc """
  Parses a prelude into a selector list. Raises `Pyro.CSS.ParseError` on an error.
  """
  def parse!(prelude, opts \\ []) do
    case parse(prelude, opts) do
      {:ok, list} -> list
      {:error, error} -> raise error
    end
  end

  defp error(message, at), do: throw({:selector_error, message, at})

  defp first_position([first | _]), do: first
  defp first_position([]), do: %{line: nil, column: nil}

  defp selector_list(values, fallback) do
    values
    |> Enum.reject(&match?(%Comment{}, &1))
    |> split_commas([], [])
    |> Enum.map(fn {part, comma} -> complex(trim(part), comma || fallback) end)
  end

  defp split_commas([], current, acc), do: Enum.reverse([{Enum.reverse(current), nil} | acc])

  defp split_commas([%Token{type: :comma} = c | rest], current, acc) do
    split_commas(rest, [], [{Enum.reverse(current), c} | acc])
  end

  defp split_commas([v | rest], current, acc), do: split_commas(rest, [v | current], acc)

  defp trim(values) do
    values
    |> Enum.drop_while(&whitespace?/1)
    |> Enum.reverse()
    |> Enum.drop_while(&whitespace?/1)
    |> Enum.reverse()
  end

  defp whitespace?(%Token{type: :whitespace}), do: true
  defp whitespace?(_), do: false

  defp complex([], at), do: error("A selector is missing here.", at)

  defp complex([first | _] = values, _at) do
    %Complex{parts: complex_parts(values, []), line: first.line, column: first.column}
  end

  defp complex_parts([], acc), do: Enum.reverse(acc)

  defp complex_parts(values, acc) do
    case combinator(values) do
      {nil, values} ->
        {compound, rest} = compound(values)
        acc = if acc != [] and match?(%Compound{}, hd(acc)), do: [:descendant | acc], else: acc
        complex_parts(rest, [compound | acc])

      {comb, rest} ->
        if acc != [] and is_atom(hd(acc)),
          do: error("Two combinators follow each other.", hd(values))

        if rest == [], do: error("A selector must follow this combinator.", hd(values))
        complex_parts(rest, [comb | acc])
    end
  end

  # Returns {combinator | nil, rest}. Whitespace alone is a descendant
  # combinator, which `complex_parts` adds between two compounds.
  defp combinator(values) do
    {_ws, rest} = Enum.split_while(values, &whitespace?/1)

    case rest do
      [%Token{type: :delim, value: v} | after_comb] when is_map_key(@combinators, v) ->
        {@combinators[v], Enum.drop_while(after_comb, &whitespace?/1)}

      _ ->
        {nil, rest}
    end
  end

  defp compound([first | _] = values) do
    {selectors, rest} = simples(values, [])
    {%Compound{selectors: selectors, line: first.line, column: first.column}, rest}
  end

  defp simples([], acc), do: {Enum.reverse(acc), []}
  defp simples([%Token{type: :whitespace} | _] = rest, acc), do: {Enum.reverse(acc), rest}

  defp simples([%Token{type: :delim, value: v} | _] = rest, acc) when is_map_key(@combinators, v),
    do: {Enum.reverse(acc), rest}

  defp simples(values, acc) do
    {simple, rest} = simple(values, acc)
    simples(rest, [simple | acc])
  end

  defp simple([%Token{type: :ident} = t | rest], acc) do
    if acc != [], do: error("A type selector must come first in a compound selector.", t)
    {{:type, t.value}, rest}
  end

  defp simple([%Token{type: :delim, value: "*"} | rest], _acc), do: {{:universal}, rest}
  defp simple([%Token{type: :delim, value: "&"} | rest], _acc), do: {{:nesting}, rest}

  defp simple([%Token{type: :delim, value: "."}, %Token{type: :ident} = t | rest], _acc),
    do: {{:class, t.value}, rest}

  defp simple([%Token{type: :hash, flag: :id} = t | rest], _acc), do: {{:id, t.value}, rest}
  defp simple([%SimpleBlock{kind: "["} = b | rest], _acc), do: {attribute(b), rest}

  defp simple([%Token{type: :colon}, %Token{type: :colon} | rest] = values, _acc) do
    {name, args, rest} = pseudo(rest, hd(values))
    {{:pseudo_element, name, args}, rest}
  end

  defp simple([%Token{type: :colon} = c | rest], _acc) do
    {name, args, rest} = pseudo(rest, c)
    {{:pseudo_class, name, args}, rest}
  end

  defp simple([v | _], _acc), do: error("A selector cannot contain `#{CST.to_string(v)}`.", v)

  defp pseudo([%Token{type: :ident} = t | rest], _at), do: {String.downcase(t.value), nil, rest}

  defp pseudo([%Function{} = f | rest], _at) do
    name = String.downcase(f.name)

    args =
      if name in @selector_args do
        selector_list(f.children, f)
      else
        CST.strip_trivia(f.children)
      end

    {name, args, rest}
  end

  defp pseudo(_rest, at), do: error("A name must follow this `:`.", at)

  defp attribute(%SimpleBlock{children: children} = block) do
    parts = Enum.reject(children, &(whitespace?(&1) or match?(%Comment{}, &1)))

    case parts do
      [%Token{type: :ident} = name] ->
        {:attribute, name.value, nil, nil, nil}

      [%Token{type: :ident} = name | rest] ->
        {op, rest} = attribute_op(rest, block)

        case rest do
          [%Token{type: t, value: value}] when t in [:ident, :string] ->
            {:attribute, name.value, op, value, nil}

          [%Token{type: t, value: value}, %Token{type: :ident, value: flags}]
          when t in [:ident, :string] ->
            {:attribute, name.value, op, value, String.downcase(flags)}

          _ ->
            error("This attribute selector has no valid value.", block)
        end

      _ ->
        error("This attribute selector has no valid name.", block)
    end
  end

  defp attribute_op([%Token{type: :delim, value: "="} | rest], _block), do: {"=", rest}

  defp attribute_op(
         [%Token{type: :delim, value: v}, %Token{type: :delim, value: "="} | rest],
         _block
       )
       when v in ["~", "|", "^", "$", "*"],
       do: {v <> "=", rest}

  defp attribute_op(_rest, block),
    do: error("This attribute selector has no valid operator.", block)

  @doc """
  Prints a selector list, a complex selector or a compound selector as CSS.
  """
  def to_string(list) when is_list(list), do: Enum.map_join(list, ", ", &__MODULE__.to_string/1)

  def to_string(%Complex{parts: parts}) do
    parts
    |> Enum.reject(&(&1 == :descendant))
    |> Enum.map_join(" ", fn
      :child -> ">"
      :next_sibling -> "+"
      :subsequent_sibling -> "~"
      %Compound{} = c -> __MODULE__.to_string(c)
    end)
  end

  def to_string(%Compound{selectors: selectors}),
    do: Enum.map_join(selectors, &simple_to_string/1)

  defp simple_to_string({:type, name}), do: escape_ident(name)
  defp simple_to_string({:universal}), do: "*"
  defp simple_to_string({:nesting}), do: "&"
  defp simple_to_string({:class, name}), do: "." <> escape_ident(name)
  defp simple_to_string({:id, name}), do: "#" <> escape_ident(name)
  defp simple_to_string({:attribute, name, nil, nil, nil}), do: "[" <> escape_ident(name) <> "]"

  defp simple_to_string({:attribute, name, op, value, flags}) do
    flags = if flags, do: " " <> flags, else: ""
    "[" <> escape_ident(name) <> op <> escape_string(value) <> flags <> "]"
  end

  defp simple_to_string({:pseudo_class, name, args}), do: ":" <> pseudo_to_string(name, args)
  defp simple_to_string({:pseudo_element, name, args}), do: "::" <> pseudo_to_string(name, args)

  defp pseudo_to_string(name, nil), do: escape_ident(name)

  defp pseudo_to_string(name, [%Complex{} | _] = list),
    do: escape_ident(name) <> "(" <> to_string(list) <> ")"

  defp pseudo_to_string(name, values),
    do: escape_ident(name) <> "(" <> CST.value_to_string(values) <> ")"

  @doc false
  # Serializes an identifier as CSSOM specifies.
  def escape_ident(name) do
    chars = String.to_charlist(name)

    case chars do
      [?-] ->
        "\\-"

      _ ->
        chars
        |> Enum.with_index()
        |> Enum.map_join(fn {c, i} -> escape_char(c, i, chars) end)
    end
  end

  defp escape_char(0, _i, _chars), do: <<0xFFFD::utf8>>
  defp escape_char(c, _i, _chars) when c in 0x01..0x1F or c == 0x7F, do: hex_escape(c)
  defp escape_char(c, 0, _chars) when c in ?0..?9, do: hex_escape(c)
  defp escape_char(c, 1, [?- | _]) when c in ?0..?9, do: hex_escape(c)

  defp escape_char(c, _i, _chars)
       when c >= 0x80 or c in [?-, ?_] or c in ?0..?9 or c in ?a..?z or c in ?A..?Z,
       do: <<c::utf8>>

  defp escape_char(c, _i, _chars), do: "\\" <> <<c::utf8>>

  defp hex_escape(c), do: "\\" <> String.downcase(Integer.to_string(c, 16)) <> " "

  defp escape_string(value) do
    escaped =
      value
      |> String.to_charlist()
      |> Enum.map_join(fn
        0 -> <<0xFFFD::utf8>>
        c when c in 0x01..0x1F or c == 0x7F -> hex_escape(c)
        ?" -> "\\\""
        ?\\ -> "\\\\"
        c -> <<c::utf8>>
      end)

    "\"" <> escaped <> "\""
  end
end
