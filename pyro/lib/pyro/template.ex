defmodule Pyro.Template do
  @moduledoc """
  A `~PYRO` template: HEEx-like markup with typed expressions in `{...}`.

      template ~PYRO\"\"\"
      <button :concept={control(variant, intent, size)} type={type} disabled={disabled or busy}>
        <Pyro.Components.Spinner :if={busy} :part="spinner" size={size} />
        <span :part="label"><:slot>{label}</:slot></span>
      </button>
      \"\"\"

  The sigil (`Pyro.Template.Sigil`) parses the markup at compile time, with
  the exact line and column of every node and expression in the file
  (`Pyro.Template.Parser`). `Pyro.Template.Types` then checks every
  expression against the props of the component and gives it a type
  (`Pyro.Template.Typed`), and the emitters lower it to plain Elixir and
  plain TypeScript.

  ## Syntax

    * Elements: `<span>...</span>`, `<input />`. Void elements need no end tag.
    * Text, and `{expr}` for a value in text.
    * Attributes: `name="text"`, `name={expr}`, or `name` alone (true).
    * Pyro attributes start with a colon: `:if={expr}`, `:else` (on the
      element right after an `:if`), `:part="name"`, `:concept={control(...)}`,
      `:sr-only` (hidden from the screen, read by assistive technology: the
      `data-pyro-sr-only` attribute), `:no-format` (the element's content
      keeps its whitespace as written; see "Whitespace") and
      `:on-<event>={...}`. A template
      extension adds directives of its own (`Pyro.Template.Extension`).
    * A nested component: `<Pyro.Components.Icon name={icon} />`; its slot
      entries are `<:name>...</:name>`.
    * A fragment: `<.content />` renders the fragment `:content`.
    * A slot outlet: `<:slot name="leading">fallback</:slot>`, or `<:slot>`
      for the default slot. The fallback renders when the slot is empty.

  ## Whitespace

  Whitespace between nodes renders as in HTML (and HEEx): a run of it,
  with or without a line break, is one space between two inline nodes, so
  the formatter may turn a space into a line break and back
  (`Pyro.Formatter.Template`). Between two block elements it renders
  nothing; at the start and the end of an element's content it goes. In an
  element whose content has no text (`table`, `tbody`, `tr`, `select`,
  ...), it renders nothing. `spaces/1` and `spaces/2` tell the emitters
  which runs render.

  `:no-format` on an element, a flag like HEEx's `phx-no-format`, keeps
  the whitespace of its content as written, for the rare content whose
  spacing matters (`<pre :no-format>`, or a `white-space: pre` part):

      <pre :no-format :part="code">def  hello,
        do: {greeting}</pre>

  The formatter leaves the element as written. LiveView gets the content
  verbatim, with `phx-no-format` on the element so that `mix format` keeps
  it too; Solid gets each text as a string expression (`{"def  hello,\\n  do: "}`),
  which JSX does not trim. Both render the same text. In the content, a
  nested component takes no content and a `<:slot>` no fallback: LiveView
  would lay their content out on lines of its own.
  """

  defstruct nodes: [], source: "", file: nil, line: 1, column: 1, indentation: 0

  # The inline elements of HTML, as Phoenix's HEEx formatter has them.
  @inline ~w(a abbr b bdi bdo br button cite code data del dfn em i img input ins kbd label
             mark meter output progress q s samp select small span strong sub sup svg textarea
             time u var wbr)

  # The elements whose content has no text: the browser drops or moves the
  # whitespace in them.
  @textless ~w(table thead tbody tfoot tr colgroup select optgroup datalist)

  @doc "True when `tag` is an inline element of HTML (`span`, `a`, `button`, ...)."
  def inline_tag?(tag), do: tag in @inline

  @doc """
  True when the content of `tag` has no text (`table`, `tbody`, `tr`,
  `select`, ...): HTML drops the whitespace in it, or moves it out of the
  table.
  """
  def textless_tag?(tag), do: tag in @textless

  @doc """
  `spaces/1` for the children of a `tag` element: in an element whose
  content has no text (`textless_tag?/1`), the whitespace between the
  children renders nothing and goes (Solid's compiler rejects text in a
  `<tbody>`).
  """
  def spaces(nodes, tag) when is_list(nodes) do
    if textless_tag?(tag),
      do: Enum.reject(nodes, &(is_struct(&1, Pyro.Template.Text) and String.trim(&1.text) == "")),
      else: spaces(nodes)
  end

  @doc """
  The sibling `nodes` with each run of whitespace that renders as a space
  (`%Text{text: " "}`, or a text's leading or trailing space): a run
  between two nodes unless both are block elements (a component, a slot
  or a fragment may render inline, and a `div` beside an inline node may
  be styled `inline-block`, so a space there renders as in HEEx). A run
  between two block elements, or at the start or the end of `nodes`,
  stays as it is.
  """
  def spaces(nodes) when is_list(nodes) do
    last = length(nodes) - 1

    nodes
    |> Enum.with_index()
    |> Enum.map(fn
      {%Pyro.Template.Text{text: t} = text, i} when i > 0 and i < last ->
        prev = Enum.at(nodes, i - 1)
        next = Enum.at(nodes, i + 1)

        if block?(prev) and block?(next),
          do: text,
          else: %{text | text: space_edges(t, true, true)}

      {%Pyro.Template.Text{text: t} = text, 0} when last > 0 ->
        if block?(Enum.at(nodes, 1)), do: text, else: %{text | text: space_edges(t, false, true)}

      {%Pyro.Template.Text{text: t} = text, ^last} when last > 0 ->
        if block?(Enum.at(nodes, last - 1)),
          do: text,
          else: %{text | text: space_edges(t, true, false)}

      {node, _i} ->
        node
    end)
  end

  # A run of whitespace with a line break at an edge beside a sibling
  # becomes a space; a text of whitespace only, between two siblings.
  defp space_edges(t, lead?, trail?) do
    if String.trim(t) == "" do
      if lead? and trail?, do: " ", else: t
    else
      t = if lead?, do: String.replace(t, ~r/\A\s*\n\s*/, " "), else: t
      if trail?, do: String.replace(t, ~r/\s*\n\s*\z/, " "), else: t
    end
  end

  defp block?(%Pyro.Template.Element{tag: tag}), do: not inline_tag?(tag)
  defp block?(%Pyro.Template.If{then: t, else: e}), do: block?(t) and (e == nil or block?(e))
  defp block?(%Pyro.Template.For{body: b}), do: block?(b)
  defp block?(%Pyro.Template.Comment{}), do: true
  defp block?(_node), do: false

  @doc "Every node of `nodes`, depth first, with the nodes inside `If` branches and slots."
  def walk(nodes, fun) when is_list(nodes), do: Enum.each(nodes, &walk_node(&1, fun))

  defp walk_node(node, fun) do
    fun.(node)
    Enum.each(children(node), &walk_node(&1, fun))
  end

  @doc "Folds `fun` over every node of `nodes`, depth first, in template order."
  def reduce(nodes, acc, fun) when is_list(nodes),
    do: Enum.reduce(nodes, acc, fn node, acc -> reduce(children(node), fun.(node, acc), fun) end)

  @doc "The direct child nodes of a node, including `If` branches and slot entries."
  def children(%Pyro.Template.If{then: t, else: e}), do: Enum.reject([t, e], &is_nil/1)
  def children(%Pyro.Template.For{body: b}), do: [b]
  def children(%Pyro.Template.Element{children: c}), do: c

  def children(%Pyro.Template.Component{children: c, slots: s}),
    do: c ++ Enum.flat_map(s, & &1.children)

  def children(%Pyro.Template.Slot{children: c}), do: c
  def children(_), do: []

  @doc "Maps `fun` over every node, bottom up, and keeps the tree shape."
  def map(nodes, fun) when is_list(nodes), do: Enum.map(nodes, &map_node(&1, fun))

  defp map_node(%Pyro.Template.If{} = n, fun),
    do: fun.(%{n | then: map_node(n.then, fun), else: n.else && map_node(n.else, fun)})

  defp map_node(%Pyro.Template.For{} = n, fun), do: fun.(%{n | body: map_node(n.body, fun)})

  defp map_node(%Pyro.Template.Element{} = n, fun),
    do: fun.(%{n | children: map(n.children, fun)})

  defp map_node(%Pyro.Template.Component{} = n, fun),
    do:
      fun.(%{
        n
        | children: map(n.children, fun),
          slots: Enum.map(n.slots, &%{&1 | children: map(&1.children, fun)})
      })

  defp map_node(%Pyro.Template.Slot{} = n, fun), do: fun.(%{n | children: map(n.children, fun)})
  defp map_node(n, fun), do: fun.(n)
end

defmodule Pyro.Template.Element do
  @moduledoc """
  An HTML element. `part` is the `:part` name; `concept` the `:concept`
  expression. With several names (`:part="bone line"`), `part` is the last,
  the element's own, and `shared_parts` the others, which many elements can
  have (`[part~="bone"]` styles them all). `dynamic_tag` is the `:tag`
  expression, the tag at run time; `tag` is then its default. `keep` lists
  the attributes that the browser owns after the first paint (`:keep`).
  `no_format` is true with `:no-format`: the emitters write the whitespace
  of its content as written. `raw` is the element's text as written, which
  the parser keeps in `format: true` mode for an element with
  `:no-format`, for the formatter to leave unchanged; nil otherwise.
  `ext` holds the directives of template extensions
  (`Pyro.Template.Directive`, `Pyro.Template.Extension`).
  """
  defstruct [
    :tag,
    :part,
    :concept,
    :dynamic_tag,
    :line,
    :column,
    :raw,
    keep: [],
    no_format: false,
    shared_parts: [],
    attrs: [],
    on: [],
    ext: [],
    children: [],
    self_closing: false
  ]
end

defmodule Pyro.Template.Component do
  @moduledoc """
  A nested component. `name` is its name as written; `slots` holds its
  `<:name>` entries; `ext` the directives of template extensions
  (`Pyro.Template.Directive`).
  """
  defstruct [
    :module,
    :name,
    :part,
    :line,
    :column,
    attrs: [],
    on: [],
    ext: [],
    children: [],
    slots: []
  ]
end

defmodule Pyro.Template.Comment do
  @moduledoc "An HTML comment, kept for the formatter. The emitters leave it out."
  defstruct [:text, :line, :column]
end

defmodule Pyro.Template.SlotEntry do
  @moduledoc """
  A `<:name>` entry of a nested component: `condition` is its `:if`, or
  nil; `let` is the `:let={var}` naming the slot's argument (an `Expr`,
  then the variable once typed), or nil. `attrs` are the attributes of an
  entry of a slot with entries (`<:col id="name" label="Name">`), typed
  against the slot's `entry:` fields. `ext` holds the directives of
  template extensions (`Pyro.Template.Directive`).
  """
  defstruct [:name, :condition, :let, :line, :column, attrs: [], ext: [], children: []]
end

defmodule Pyro.Template.Slot do
  @moduledoc """
  A slot outlet, `<:slot name="...">fallback</:slot>`. The default slot is
  `:inner_block`. `arg` is the value a slot with an argument gets
  (`<:slot name="item" arg={item}>`), an `Expr`, or nil. `entry` is the
  entry of a slot with entries that renders (`<:slot name="col" entry={c}
  arg={row}>`), an `Expr`, or nil.
  """
  defstruct [:name, :arg, :entry, :line, :column, children: []]
end

defmodule Pyro.Template.FragmentCall do
  @moduledoc "`<.name />`: renders the fragment `name`; `attrs` pass its args (`<.group node={child} />`)."
  defstruct [:name, :line, :column, attrs: []]
end

defmodule Pyro.Template.Text do
  @moduledoc "Literal text."
  defstruct [:text, :line, :column]
end

defmodule Pyro.Template.Expr do
  @moduledoc """
  An expression: in `{...}` text, or an attribute value. `quoted` is the
  Elixir AST, with the file's lines and columns. `typed` is the
  `Pyro.Template.Typed` tree, which `Pyro.Template.Types` fills in.
  `modifiers` are those of an emit in an `:on-*`, in order:
  `{:debounce, ms}`, `{:throttle, ms}` and `{:then_focus, part, key}`
  (`key` typed, or nil).
  """
  defstruct [:quoted, :source, :line, :column, :typed, modifiers: []]

  @type t :: %__MODULE__{}
end

defmodule Pyro.Template.Attr do
  @moduledoc """
  An attribute. `value` is `{:string, text}`, a `Pyro.Template.Expr` or
  `true`. For a quoted value, `value_line` and `value_column` are the
  position in the file of the first character of the text (after the
  quote), and `quote` is the quote character (`"` or `'`).
  """
  defstruct [:name, :value, :line, :column, :value_line, :value_column, :quote]
end

defmodule Pyro.Template.Directive do
  @moduledoc """
  A directive of a template extension (`Pyro.Template.Extension`) on an
  element, a nested component or a slot entry, in the node's `ext` list.

    * `name` - the directive's name, an atom without the colon (`:greet`);
    * `extension` - the extension module that declares it;
    * `value` - an `Pyro.Template.Expr` for an `:expr` directive
      (`:greet={name}`), `true` for a `:flag`, or what the syntax module's
      `parse/2` returned for a custom syntax (`:keymap="..."`);
    * `raw` - the value as written: the expression's source, or the
      quoted text; nil for a flag;
    * `line`, `column` - the position of the attribute in the file;
    * `handler` - for an `:on-*` handler that the extension claims
      (`c:Pyro.Template.Extension.handlers/0`), the event (`"move"`); the
      name is then the attribute's (`:"on-move"`). Nil for a directive.

  An extension's `check` may replace `value` (with typed holes, say) and
  put the directive back on the node (`Pyro.Template.Extension.put/2`).
  """
  defstruct [:name, :extension, :value, :raw, :line, :column, :handler]

  @type t :: %__MODULE__{}
end

defmodule Pyro.Template.For do
  @moduledoc """
  A node with `:for`: over a range, `:for={i <- a..b}`, the node once for
  each integer, step 1, none when `b < a` (`from` and `to` are the typed
  bounds); or over a list, `:for={size <- page_sizes}` (`list` is the typed
  list). `var` is the loop variable (`Pyro.Template.Types`). Over a list,
  `:for={{item, i} <- Enum.with_index(items)}` also names `index`, and
  `:key={item.id}` keys the items (`key`, then its typed expression).
  """
  defstruct [:expr, :var, :index, :key, :from, :to, :list, :body, :line, :column]
end

defmodule Pyro.Template.If do
  @moduledoc "A node with `:if`, and the node with `:else` right after it, if any."
  defstruct [:condition, :then, :else]
end
