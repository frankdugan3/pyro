defmodule Pyro.CSS.CST do
  @moduledoc """
  The lossless concrete syntax tree (CST) of CSS source.

  `Pyro.CSS.parse/2` returns a `Pyro.CSS.CST.Stylesheet`. The tree keeps every
  token, comment and whitespace run. `to_string/1` prints the tree back to the
  source, byte for byte.

  Every node has a `line` and a `column` for its start position.

  ## Nodes

    * `Stylesheet` - the root. Its `children` are rules, at-rules, comments and trivia tokens.
    * `QualifiedRule` - a `prelude` (component values) and a `block`.
    * `AtRule` - a `name`, a `prelude` and a `block` or `nil`.
    * `Block` - the contents of `{}` in a rule: declarations, rules, at-rules and trivia.
    * `Declaration` - a property `name`, a `value` (component values) and `important?`.
    * `Function` - a function call with `name` and `children`.
    * `SimpleBlock` - a `(`, `[` or `{` block in a value, with `children`.
    * `Comment` - a comment with its `text`.
    * `Value` - a list of component values that is not a stylesheet. Only `~CSS` makes it.

  A component value is a `Pyro.CSS.Token`, a `Function`, a `SimpleBlock` or a
  `Comment`. Whitespace is a `Pyro.CSS.Token` with type `:whitespace`.
  """

  alias Pyro.CSS.Token

  defmodule Stylesheet do
    @moduledoc """
    The root of a parsed stylesheet. `source` holds the parsed text.
    """
    defstruct children: [], source: nil, line: 1, column: 1
  end

  defmodule QualifiedRule do
    @moduledoc """
    A style rule. The `prelude` holds the selector as component values,
    including trailing whitespace.
    """
    defstruct prelude: [], block: nil, line: nil, column: nil
  end

  defmodule AtRule do
    @moduledoc """
    An at-rule such as `@media`. The `name` has no `@`. `raw` holds the
    at-keyword as written. `block` is `nil` for statement at-rules.
    `semicolon?` tells if a `;` ends the rule.
    """
    defstruct name: nil,
              raw: nil,
              prelude: [],
              block: nil,
              semicolon?: false,
              line: nil,
              column: nil
  end

  defmodule Block do
    @moduledoc """
    The contents of a `{}` block of a rule. The `children` keep source order.
    """
    defstruct children: [], line: nil, column: nil
  end

  defmodule Declaration do
    @moduledoc """
    A declaration such as `color: red`.

    `name` is the decoded property name and `raw` the name as written.
    `before_colon` holds trivia between the name and the colon. `value`
    holds the component values after the colon, with whitespace. `important`
    holds the tokens of `!important`, and `semicolon?` tells if a `;` ends it.
    """
    defstruct name: nil,
              raw: nil,
              before_colon: [],
              value: [],
              important?: false,
              important: [],
              semicolon?: false,
              line: nil,
              column: nil
  end

  defmodule Function do
    @moduledoc """
    A function such as `var(--x)` or `--color(primary, surface)`. `raw` holds
    the name and the opening parenthesis as written.
    """
    defstruct name: nil, raw: nil, children: [], line: nil, column: nil
  end

  defmodule SimpleBlock do
    @moduledoc """
    A block in a component value list. The `kind` is `"("`, `"["` or `"{"`.
    """
    defstruct kind: nil, children: [], line: nil, column: nil
  end

  defmodule Comment do
    @moduledoc """
    A comment. The `text` excludes the `/*` and `*/` delimiters.
    """
    defstruct text: "", line: nil, column: nil
  end

  defmodule Value do
    @moduledoc """
    A list of component values that is not a stylesheet, for example
    `--color(primary, surface)`. Only `~CSS` makes this node.
    """
    defstruct children: [], source: nil, line: 1, column: 1
  end

  @closing %{"(" => ")", "[" => "]", "{" => "}"}

  @doc """
  Prints a node or a list of nodes back to CSS source, byte for byte.
  """
  def to_string(nodes) when is_list(nodes), do: nodes |> to_iodata() |> IO.iodata_to_binary()
  def to_string(node), do: node |> to_iodata() |> IO.iodata_to_binary()

  defp to_iodata(nodes) when is_list(nodes), do: Enum.map(nodes, &to_iodata/1)
  defp to_iodata(%Token{raw: raw}), do: raw
  defp to_iodata(%Stylesheet{children: c}), do: to_iodata(c)
  defp to_iodata(%Value{children: c}), do: to_iodata(c)
  defp to_iodata(%Comment{text: t}), do: ["/*", t, "*/"]
  defp to_iodata(%QualifiedRule{prelude: p, block: b}), do: [to_iodata(p), to_iodata(b)]
  defp to_iodata(%Block{children: c}), do: ["{", to_iodata(c), "}"]
  defp to_iodata(%Function{raw: raw, children: c}), do: [raw, to_iodata(c), ")"]
  defp to_iodata(%SimpleBlock{kind: k, children: c}), do: [k, to_iodata(c), @closing[k]]

  defp to_iodata(%AtRule{} = r) do
    tail =
      cond do
        r.block -> to_iodata(r.block)
        r.semicolon? -> ";"
        true -> ""
      end

    [r.raw, to_iodata(r.prelude), tail]
  end

  defp to_iodata(%Declaration{} = d) do
    [
      d.raw,
      to_iodata(d.before_colon),
      ":",
      to_iodata(d.value),
      to_iodata(d.important),
      if(d.semicolon?, do: ";", else: "")
    ]
  end

  @doc """
  Removes comments and whitespace that carry no meaning. Positions stay.

  Comments and whitespace go away from stylesheets, blocks and the area
  around a declaration name. In component value lists, leading and trailing
  whitespace goes away. A run of whitespace and comments between two values
  becomes one whitespace token, because it separates the values, for example
  in `1px solid` or the selector `a b`. Whitespace next to a comma goes away.

  A list is a list of component values, for example the result of
  `Pyro.CSS.parse_value/2`.
  """
  def strip_trivia(values) when is_list(values), do: strip_values(values)

  def strip_trivia(%Stylesheet{} = s), do: %{s | children: strip_structural(s.children)}
  def strip_trivia(%Value{} = v), do: %{v | children: strip_values(v.children)}
  def strip_trivia(%Block{} = b), do: %{b | children: strip_structural(b.children)}

  def strip_trivia(%QualifiedRule{} = r),
    do: %{r | prelude: strip_values(r.prelude), block: strip_trivia(r.block)}

  def strip_trivia(%AtRule{} = r),
    do: %{r | prelude: strip_values(r.prelude), block: r.block && strip_trivia(r.block)}

  def strip_trivia(%Declaration{} = d),
    do: %{
      d
      | before_colon: [],
        value: strip_values(d.value),
        important: strip_values(d.important)
    }

  def strip_trivia(%Function{} = f), do: %{f | children: strip_values(f.children)}
  def strip_trivia(%SimpleBlock{} = b), do: %{b | children: strip_values(b.children)}
  def strip_trivia(other), do: other

  defp strip_structural(children) do
    for child <- children, not trivia?(child), not match?(%Token{type: :semicolon}, child) do
      strip_trivia(child)
    end
  end

  @doc false
  def trivia?(%Comment{}), do: true
  def trivia?(%Token{type: :whitespace}), do: true
  def trivia?(%Token{type: t}) when t in [:cdo, :cdc], do: true
  def trivia?(_), do: false

  defp strip_values(values) do
    values
    |> collapse([], nil)
    |> Enum.reverse()
  end

  # `pending` holds the first whitespace or comment of a run.
  defp collapse([], acc, _pending), do: acc

  defp collapse([v | rest], acc, pending) do
    cond do
      trivia?(v) ->
        collapse(rest, acc, pending || v)

      match?(%Token{type: :comma}, v) ->
        collapse(rest, [v | acc], nil)

      pending != nil and acc != [] and not match?([%Token{type: :comma} | _], acc) ->
        collapse(rest, [strip_trivia(v), space(pending) | acc], nil)

      true ->
        collapse(rest, [strip_trivia(v) | acc], nil)
    end
  end

  defp space(%{line: line, column: column} = node) do
    offset = if is_struct(node, Token), do: node.offset, else: nil
    %Token{type: :whitespace, value: " ", raw: " ", line: line, column: column, offset: offset}
  end

  @doc """
  Prints a list of component values in a normal form.

  A run of whitespace becomes one space. Leading and trailing whitespace goes
  away. A comma gets no space before it and one space after it. Comments stay.
  """
  def value_to_string(values) when is_list(values) do
    values |> normalize(:value) |> IO.iodata_to_binary()
  end

  @selector_functions ~w(is where not has host host-context slotted matches any -webkit-any -moz-any)

  @doc false
  # Prints a rule prelude as a selector: like `value_to_string/1`, plus one space
  # around the combinators `>`, `+` and `~`.
  def selector_to_string(values) when is_list(values) do
    values |> normalize(:selector) |> IO.iodata_to_binary()
  end

  defp normalize(values, mode) do
    {acc, _sep} =
      Enum.reduce(values, {[], :none}, fn v, state -> normalize_step(v, state, mode) end)

    acc
  end

  defp normalize_step(%Token{type: :whitespace}, {acc, sep}, _mode),
    do: {acc, if(sep == :comma, do: :comma, else: :space)}

  defp normalize_step(%Token{type: :comma}, {acc, _sep}, _mode), do: {[acc, ","], :comma}

  defp normalize_step(v, {acc, sep}, mode) do
    if mode == :selector and combinator?(v) do
      {[acc, if(acc == [], do: "", else: " "), v.raw], :comma}
    else
      {[acc, gap(acc, sep), item(v, mode)], :tight}
    end
  end

  defp gap([], _sep), do: ""
  defp gap(_acc, sep) when sep in [:space, :comma], do: " "
  defp gap(_acc, _sep), do: ""

  defp combinator?(%Token{type: :delim, value: v}) when v in [">", "+", "~"], do: true
  defp combinator?(_), do: false

  defp item(%Token{raw: raw}, _mode), do: raw
  defp item(%Comment{text: t}, _mode), do: ["/*", t, "*/"]

  defp item(%Function{raw: raw, name: name, children: c}, mode) do
    inner_mode =
      if mode == :selector and String.downcase(name) in @selector_functions,
        do: :selector,
        else: :value

    [raw, normalize(c, inner_mode), ")"]
  end

  defp item(%SimpleBlock{kind: "[", children: c}, :selector), do: ["[", attribute(c), "]"]
  defp item(%SimpleBlock{kind: k, children: c}, _mode), do: [k, normalize(c, :value), @closing[k]]

  # Inside an attribute selector, whitespace goes away, except between two words.
  defp attribute(children) do
    {acc, _prev} =
      children
      |> Enum.reject(&match?(%Token{type: :whitespace}, &1))
      |> Enum.reduce({[], nil}, fn v, {acc, prev} ->
        gap = if word?(prev) and word?(v), do: " ", else: ""
        {[acc, gap, item(v, :value)], v}
      end)

    acc
  end

  defp word?(%Token{type: t}) when t in [:ident, :string], do: true
  defp word?(_), do: false
end
