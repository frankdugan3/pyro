defmodule Pyro.Template.Extension do
  @moduledoc """
  The behaviour of a template extension: a module that adds directives to
  the `~PYRO` template language, with their syntax, their types and their
  lowering per target. Pyro knows nothing of what an extension means
  (pyro_maniac's Ash directives, say); it parses, checks and lowers the
  directives through these callbacks.

  ## Registering

    * a component: `use Pyro.Component, design: "...", template_extensions:
      [MyApp.Greet]` (Spark already takes `extensions:` for DSL
      extensions). The `~PYRO` sigil reads the module attribute
      `@pyro_template_extensions`, which that option sets, so another DSL
      can set it too;
    * a template outside a component: `Pyro.Template.Parser.parse(source,
      extensions: [...])`, `Pyro.Template.Types.standalone_env(extensions:
      [...])` and `Pyro.Emitter.Solid.template_tsx(nodes, extensions:
      [...])`;
    * the formatter: `template_extensions: [...]` in `.formatter.exs`, next
      to `plugins: [Pyro.Formatter]` (the extension must be compiled);
    * the highlighter: `Pyro.Template.Highlight.tokens(source, extensions:
      [...])`.

  ## The prefix

  Every extension names its additions with a prefix, `c:prefix/0`
  (lower-case letters, such as `"pm"`), so that every name without one
  is Pyro's and Pyro can grow without clashing with an extension:

    * a directive `read` of `c:directives/0` is written `:pm-read`;
    * a handler `run` of `c:handlers/0` is written `pm_run(...)` in an
      `:on-*` (the check and the lowering see the call as `run(...)`);
    * a function of `c:functions/0` is named with the prefix in its
      module (`use Pyro.Expr.Function, name: :pm_text`), which Pyro
      checks.

  An extension without a prefix, with a prefix that is not lower-case
  letters, or with the prefix of another extension of the same template
  is an error. Pyro's own directives built on this API (`:keys`,
  `:shortcut`, `builtins/0`) have no prefix. `c:renamed/0` may name the
  old spellings of renamed directives, handlers and functions, so that
  their error says what they became.

  ## Directives

  `c:directives/0` lists the directives, `[{name, opts}]`, with the name
  an atom without the colon and the prefix (`read`, written `:pm-read`).
  A directive's `name` (`Pyro.Template.Directive`) is that bare name;
  `attr_name/1` spells it as the template writes it. Options:

    * `:syntax` - `:expr` (the default), written `:name={...}`; `:value`,
      an expression or quoted text (a string, `:name="..."`); `:flag`,
      written `:name` with no value; or a module of `Pyro.Template.Syntax`,
      written `:name="..."` with `{...}` holes;
    * `:on` - where it may appear: `:element`, `:component` and
      `:slot_entry` (default `[:element, :component]`);
    * `:doc` - one sentence for tools;
    * `:text` - for a `:value` directive, true when its quoted text is a
      text of the interface (`:confirm="Delete it?"`; see "Texts");
    * `:see` - the module whose moduledoc documents the directive in full,
      which tools link to (optional).

  The parser puts each occurrence in the node's `ext` list as a
  `Pyro.Template.Directive`; the built-in directives (`:if`, `:part`...)
  always win.

  ## Handlers

  `c:handlers/0` lists the calls that the extension claims in an `:on-*`
  handler, `[{name, opts}]` with `:doc`, by their bare names: `[run:
  [doc: "..."]]` of the prefix `pm` claims `:on-move={pm_run(...)}`, and
  the directive's value is the call as `run(...)`. Before it checks a template,
  `Pyro.Template.Types.check/2` moves each such handler of a node off its
  `on` into its `ext` (`claim/2`): a `Pyro.Template.Directive` named after
  the attribute (`:"on-move"`), with the event as its `handler` (`"move"`)
  and the expression as its value. The extension checks and lowers it as
  its other directives; its lowering binds the event (an `on_move`
  attribute on a component, say). Pyro's own calls (`emit`, `relay`,
  `controller`, a component's actions) are never claimed.

  ## Checking

  `Pyro.Template.Types.check/2` first calls `c:prepare/2` once for each
  extension of the template (the extensions found on its nodes, and
  those of `env.extensions`), with every occurrence of its directives in
  template order, each with its node as the template wrote it (`{directive,
  node}`), and the env with the template's nodes as written (`env.nodes`:
  its fragment calls, say). It returns template-wide bindings, `%{name => type}`:
  names that every expression of the template reads, before the node that
  declares them too (`:as="count"`, a read's `batches <- ...`). They are
  typed as props are (`{:var, type, name}`), so a binding with a prop's
  name is an error.

  Then, at each node, before Pyro checks the node itself, it calls
  `c:check/3` for each directive on it. On a slot entry, `env.parent` is
  the entry's component, as the template wrote it. `check` types the
  directive's expressions with `Pyro.Template.Types.type_expr/2` and may:

    * rewrite the node: add attributes that fill a component's prop (Pyro
      types them as written ones), or put the directive back with typed
      holes (`put/2`);
    * add bindings for the node's subtree, `%{name => type}`, read as a
      `:let` or a loop variable is (`{:param, type, name}`);
    * return errors, `%{line: line, column: column, message: message}`,
      reported as the other type errors; with the node too (`{:error,
      errors, node}`), Pyro checks that node, so a node that the check
      fixes up (a prop that the directive would have filled) gets no
      follow-on errors.

  The fields that a template reads (`Pyro.Template.Types.reads/3`) include
  those that a directive's typed holes read: the `%Expr{}`s of the checked
  value (`exprs/1`), or the typed values that `c:holes/1` gives.

  ## Lowering

  An emitter calls `c:bound/2` and then `c:lower/4` for each occurrence,
  in template order, before it renders the template. The targets are
  `:solid` and `:live_view`.

    * `c:bound/2` gives the Solid accessor of each template-wide binding
      that the occurrence declares: `%{count: "count"}` reads `{count}` as
      `count()`. Every lowering sees them in `ctx.bound`.
    * `c:lower/4` gives a map, each key optional: `:node`, the node
      rewritten for the target, or a node that wraps it (an `If` that
      renders it only when its condition holds, or a `For` that renders it
      for each item; the wrapped node is the innermost `then` or `body`);
      for Solid also `:setup`, lines that run in
      the component's body before the JSX, and `:imports`, import lines
      (merged with the component's, the names of one module in one line).
      A lower-case name that a line imports is imported under its `pyro`
      alias (`import { allOf } from "x";` becomes `import { allOf as
      pyroAllOf } from "x";`, `alias_imports/1`), so that no variable of
      the template hides it: the node and the setup call `pyroAllOf(...)`
      (`Pyro.IR.Names.pyro/1`). A capitalized name (a component, `<Show>`)
      and a type stay as they are.
      For LiveView only `:node` (a template-wide binding is the assign
      `@name`). `ctx` has `:component` (the `Pyro.IR.Component`), `:bound`,
      and for Solid `:ts`, a function from a typed expression
      (`%Expr{typed: typed}` or `typed`) to its TypeScript in the
      component's body.

  A target that the extension does not lower (no `lower/4`, or
  `:unsupported`) is a compile error at the directive, which says so.

  ## Prop types

  `c:prop_type/1` gives the Pyro type of a prop type that Pyro does not
  know, such as a module (`prop :batch, MyApp.Batch`): a map type, or nil
  when the extension does not know it either. A component asks each of
  its template extensions in order, for its props and for the `args` of
  its fragments (`fragment :late, ~PYRO"...", args: [batches: {:read,
  MyApp.Batch}]`): the type forms name the bindings that the extension's
  directives make, so a fragment can take them.

  A form that the extension owns but cannot resolve (`{:read, NotAResource}`)
  gives `{:error, message}`, which the compile error shows.
  `c:prop_types/0` lists the forms, `[{form, doc}]` (`[{"{:read,
  Resource}", "the state of a read of the resource"}]`), for the compile
  error of a type that no extension knows and for tools.

  ## Field types

  `c:field_type/3` types a field that a map type lacks, by the conditions
  around the read: pyro_maniac's form values hold the inputs that all of
  a fragment's actions take, and `form.actual_og` reads an input of
  `update` only under `:if={action_of(form) == :update}`. Pyro asks it
  before it reports the missing field.

  ## Texts

  `c:text/3` may give the expression of a literal text of an app
  component's template, for a target. The texts of a template
  (`texts/1`) are its text content and the strings of the attributes that
  are texts (`text_attr?/3`): a prop of a component with `text?: true`
  (`label="Volume"`), an attribute of a slot entry that the slot names in
  `texts:`, and an element's `title`, `alt`, `placeholder`, `label` and
  `aria-label` (and the other ARIA texts). The quoted text of a directive
  with `text: true` is one too; the extension that declares it lowers it
  (with `c:text/3`). The Solid emitter writes the expression in place of
  the string, so an extension translates the texts of the app
  (`pyroManiacT("Volume")`); nil leaves the text as written. The text is
  trimmed, its spaces single; the emitter keeps the spaces around it.

  ## Functions

  `c:functions/0` lists the Expr functions (`Pyro.Expr.Function`) that
  the extension brings: a template that uses the extension may call them.
  Each one's name starts with the prefix and an underscore (`pm_text`).

  ## Example

      defmodule MyApp.Greet do
        use Pyro.Template.Extension

        @impl true
        def prefix, do: "my"

        @impl true
        def directives, do: [greet: [on: [:component], doc: "Fills `text` with a greeting."]]

        # `<Badge :my-greet={name} />` is `<Badge text={"Hello, " <> name} />`.
        @impl true
        def check(%Directive{value: %Expr{} = e} = d, node, env) do
          case Types.type_expr(e, env) do
            {:ok, typed} ->
              if Types.type_of(typed.typed) == :string do
                quoted = {:<>, [line: e.line, column: e.column], ["Hello, ", e.quoted]}
                attr = %Attr{name: "text", value: %{e | quoted: quoted}, line: d.line, column: d.column}
                {:ok, %{node | attrs: node.attrs ++ [attr]}}
              else
                {:error, [%{line: e.line, column: e.column, message: "`:my-greet` takes a string."}]}
              end

            {:error, error} ->
              {:error, [error]}
          end
        end

        # Nothing is left to lower: the attribute is the component's own.
        @impl true
        def lower(_target, _directive, node, _ctx), do: %{node: node}
      end
  """

  alias Pyro.Component.Info, as: ComponentInfo
  alias Pyro.Template
  alias Pyro.Template.{Component, Directive, Element, Expr, If, Slot, SlotEntry}

  @typedoc "An error: its position in the file and a message."
  @type error :: %{line: pos_integer(), column: pos_integer(), message: String.t()}

  @doc """
  The prefix of the extension's directives, handlers and functions, in
  lower-case letters (see "The prefix"): `"pm"` makes `:pm-read`.
  Required of every extension but Pyro's own (`builtins/0`).
  """
  @callback prefix() :: String.t()

  @doc "The directives of the extension, `[{name, opts}]` (see \"Directives\")."
  @callback directives() :: [{atom(), keyword()}]

  @doc """
  The old spellings of renamed directives, handlers and functions, each
  with the error that names what it became: `[{":read", "`:read` is now
  `:pm-read`."}, {"text", "`text(...)` is now `pm_text(...)`."}]`. A
  directive is written with its colon.
  """
  @callback renamed() :: [{String.t(), String.t()}]

  @doc """
  Called once per template with every occurrence of the extension's
  directives, in template order, and the environment of
  `Pyro.Template.Types.check/2`. Returns `{:ok, bindings}`, the
  template-wide bindings `%{name => type}`, or `{:error, errors}`.
  """
  @callback prepare(directives :: [{Directive.t(), struct()}], env :: map()) ::
              {:ok, %{atom() => term()}} | {:error, [error()]}

  @doc """
  Checks one occurrence on its node (an `Element`, a `Component` or a
  `SlotEntry`, before Pyro checks it). Returns `{:ok, node}`, `{:ok, node,
  bindings}` (`%{name => type}` for the node's subtree), `{:error,
  errors}`, `{:error, errors, node}` (Pyro goes on with `node`), or
  `{:error, errors, node, bindings}` (and with the bindings). `env` is that
  of `Pyro.Template.Types.type_expr/2`, with `:parent` (the component) on a
  slot entry and `:nodes` (the template as written).
  """
  @callback check(directive :: Directive.t(), node :: struct(), env :: map()) ::
              {:ok, struct()}
              | {:ok, struct(), %{atom() => term()}}
              | {:error, [error()]}
              | {:error, [error()], struct()}
              | {:error, [error()], struct(), %{atom() => term()}}

  @doc """
  The typed values of one checked occurrence that read the template's
  bindings: `%Expr{}`s or typed expressions. Optional; without it, the
  `%Expr{}`s of the directive's value (`exprs/1`).
  """
  @callback holes(directive :: Directive.t()) :: [Expr.t() | term()]

  @doc """
  The accessors of the template-wide bindings that one occurrence
  declares, `%{name => accessor}`, for a target (Solid reads `{name}` as
  `accessor()`).
  """
  @callback bound(target :: atom(), directive :: Directive.t()) :: %{atom() => String.t()}

  @doc """
  Lowers one occurrence for a target (see "Lowering"): a map with
  `:node`, `:setup` and `:imports`, each optional, or `:unsupported`.
  """
  @callback lower(target :: atom(), directive :: Directive.t(), node :: struct(), ctx :: map()) ::
              map() | :unsupported

  @doc """
  The Pyro type of a prop type that Pyro does not know (see "Prop types"),
  or nil.
  """
  @callback prop_type(type :: term()) :: term() | {:error, String.t()} | nil

  @doc "The prop type forms that `c:prop_type/1` knows, `[{form, doc}]` (see \"Prop types\")."
  @callback prop_types() :: [{String.t(), String.t()}]

  @doc """
  The type of a field `key` that the map type of `subject` (a typed
  expression) lacks, by the conditions around the read (`facts`, as
  `Pyro.Template.Types.enum_left/3` takes them): `{:ok, type}`, `{:error,
  message}`, or nil for Pyro's own error (see "Field types").
  """
  @callback field_type(subject :: term(), key :: atom(), facts :: list()) ::
              {:ok, term()} | {:error, String.t()} | nil

  @doc "The Expr functions of the extension, modules of `Pyro.Expr.Function` (see \"Functions\")."
  @callback functions() :: [module()]

  @doc """
  The Solid accessors of the template-wide bindings that `c:prepare/2`
  gives a template with no directive of the extension (a binding of the
  app, such as the user of the session): `%{name => accessor}`, as in
  `c:bound/2`; an accessor here needs no import or setup line (a global).
  """
  @callback globals(target :: atom()) :: %{atom() => String.t()}

  @doc "The calls that the extension claims in an `:on-*` handler, `[{name, opts}]` (see \"Handlers\")."
  @callback handlers() :: [{atom(), keyword()}]

  @doc """
  The expression of a literal text of a template for a target (see
  "Texts"), or nil to leave it as written. `attr` is the name of the
  attribute that has the text (`"label"`), or nil for text content.
  """
  @callback text(target :: atom(), text :: String.t(), attr :: String.t() | nil) ::
              String.t() | nil

  @optional_callbacks prepare: 2,
                      prefix: 0,
                      renamed: 0,
                      text: 3,
                      check: 3,
                      holes: 1,
                      bound: 2,
                      lower: 4,
                      prop_type: 1,
                      prop_types: 0,
                      field_type: 3,
                      functions: 0,
                      handlers: 0,
                      globals: 1

  defmacro __using__(_opts) do
    quote do
      @behaviour Pyro.Template.Extension
      alias Pyro.Template.{Attr, Directive, Expr, Extension, Types}
    end
  end

  @kinds %{Element => :element, Component => :component, SlotEntry => :slot_entry}

  # Registry ----------------------------------------------------------------------

  @builtins [Pyro.Keys.Extension]

  @doc """
  The extensions that every template has: Pyro's own directives that are
  built on this API (`:keys` and `:shortcut`, `Pyro.Keys.Extension`).
  """
  def builtins, do: @builtins

  @doc """
  The directive written `name` (a string without the colon, with the
  prefix: `"pm-read"`) of `extensions`, else of Pyro's own (`builtins/0`):
  `{extension, spec}` with `spec` a map of `:name` (the bare name),
  `:attr` (the name as written), `:syntax`, `:on` and `:doc`, or nil.
  Raises when an extension has no valid prefix, or two have the same one.
  """
  def lookup(extensions, name) when is_binary(name) do
    extensions = Enum.uniq(extensions ++ @builtins)
    check_prefixes!(extensions)

    Enum.find_value(extensions, fn ext ->
      spec = Enum.find(specs(ext), &(&1.attr == name))
      spec && {ext, spec}
    end)
  end

  @doc """
  The directives of `extensions` and of Pyro's own (`builtins/0`), each
  as a template writes it and by its bare name (`{":pm-read", "read"}`,
  `{":keys", "keys"}`): the names that an unknown directive's "Did you
  mean" chooses from.
  """
  def attr_names(extensions) do
    extensions = Enum.uniq(extensions ++ @builtins)
    check_prefixes!(extensions)
    for ext <- extensions, spec <- specs(ext), do: {":" <> spec.attr, to_string(spec.name)}
  end

  @doc "The spec of the directive `name` (its bare name, an atom) of `ext`, or nil."
  def spec(ext, name) when is_atom(ext) and is_atom(name),
    do: Enum.find(specs(ext), &(&1.name == name))

  @doc """
  The directives of an extension, each a map of `:name` (the bare name),
  `:attr` (the name as written, with the prefix), `:syntax`, `:on`,
  `:doc`, `:text` and `:see`.
  """
  def specs(ext) when is_atom(ext) do
    unless compiled?(ext) and function_exported?(ext, :directives, 0) do
      raise ArgumentError,
            "#{inspect(ext)} is not a template extension: it has no `directives/0` (see Pyro.Template.Extension)."
    end

    prefix = prefix!(ext)

    for {name, opts} <- ext.directives() do
      %{
        name: name,
        attr: spell(prefix, "-", name),
        syntax: Keyword.get(opts, :syntax, :expr),
        on: Keyword.get(opts, :on, [:element, :component]),
        doc: Keyword.get(opts, :doc),
        text: Keyword.get(opts, :text, false),
        see: Keyword.get(opts, :see)
      }
    end
  end

  @doc """
  The prefix of `ext` (`c:prefix/0`), or nil for Pyro's own
  (`builtins/0`). Raises when an extension has none, or one that is not
  lower-case letters.
  """
  def prefix!(ext) when ext in @builtins, do: nil

  def prefix!(ext) when is_atom(ext) do
    prefix = if compiled?(ext) and function_exported?(ext, :prefix, 0), do: ext.prefix()

    cond do
      not (compiled?(ext) and function_exported?(ext, :directives, 0)) ->
        raise ArgumentError,
              "#{inspect(ext)} is not a template extension: it has no `directives/0` (see Pyro.Template.Extension)."

      is_nil(prefix) ->
        raise ArgumentError,
              "#{inspect(ext)} has no `prefix/0`: a template extension names its directives with a prefix (`def prefix, do: \"my\"` writes `:my-greet`), so that names without one stay Pyro's."

      not (is_binary(prefix) and Regex.match?(~r/^[a-z]+$/, prefix)) ->
        raise ArgumentError,
              "the prefix of #{inspect(ext)} is #{inspect(prefix)}; a prefix is lower-case letters, such as \"pm\"."

      true ->
        prefix
    end
  end

  @doc "Raises when two of `extensions` have the same prefix, or one has none (`prefix!/1`)."
  def check_prefixes!(extensions) do
    extensions
    |> Enum.uniq()
    |> Enum.filter(&(&1 not in @builtins))
    |> Enum.group_by(&prefix!/1)
    |> Enum.each(fn
      {_prefix, [_]} ->
        :ok

      {prefix, exts} ->
        raise ArgumentError,
              "#{Enum.map_join(exts, " and ", &inspect/1)} have the same prefix, #{inspect(prefix)}; give each template extension its own."
    end)
  end

  defp spell(nil, _sep, name), do: Atom.to_string(name)
  defp spell(prefix, sep, name), do: prefix <> sep <> Atom.to_string(name)

  @doc """
  A directive as the template writes it, with the colon: `":pm-read"`;
  `":on-move"` for a claimed handler.
  """
  def attr_name(%Directive{handler: event}) when is_binary(event), do: ":on-" <> event

  def attr_name(%Directive{extension: ext, name: name}) when is_atom(ext) and ext != nil,
    do: ":" <> spell(prefix!(ext), "-", name)

  def attr_name(%Directive{name: name}), do: ":#{name}"

  @doc """
  The name of a handler or a function of `ext` as the template writes it:
  `"pm_run"` for `run`.
  """
  def call_name(ext, name) when is_atom(ext) and is_atom(name),
    do: spell(prefix!(ext), "_", name)

  @doc """
  Checks that the functions of `ext` (`c:functions/0`, expanded as
  `Pyro.Expr.Functions.modules/1` does) are named with its prefix:
  `:ok` or `{:error, why}`.
  """
  def check_functions(ext, modules) do
    prefix = prefix!(ext)

    case Enum.reject(modules, &prefixed_function?(&1, prefix)) do
      [] ->
        :ok

      bad ->
        names = Enum.map_join(bad, ", ", &"`#{function_name(&1)}` (#{inspect(&1)})")

        {:error,
         "the functions of the template extension #{inspect(ext)} are named with its prefix, `#{prefix}_`: #{names} is not."}
    end
  end

  defp prefixed_function?(_module, nil), do: true

  defp prefixed_function?(module, prefix),
    do: String.starts_with?(Atom.to_string(function_name(module)), prefix <> "_")

  defp function_name(module) do
    if Pyro.Expr.Function.function?(module),
      do: Pyro.Expr.Function.spec(module).name,
      else: module
  end

  @doc """
  The error of an old spelling `old` (`":read"`, or `"text"` for a
  handler or a function) that one of `extensions` renamed
  (`c:renamed/0`), or nil.
  """
  def renamed(extensions, old) when is_binary(old) do
    Enum.find_value(extensions, fn ext ->
      if compiled?(ext) and function_exported?(ext, :renamed, 0) do
        Enum.find_value(ext.renamed(), fn
          {^old, message} -> message
          _ -> nil
        end)
      end
    end)
  end

  # Texts -------------------------------------------------------------------------

  # The attributes of an HTML element whose string is a text of the interface.
  @element_texts ~w(title alt placeholder label aria-label aria-description
                    aria-roledescription aria-placeholder aria-valuetext)

  @doc """
  True when the string of the attribute `name` of `node` is a text of the
  interface (see "Texts"): a prop of a component with `text?: true`, an
  attribute of a slot entry whose slot names it in `texts:` (`parent` is
  the entry's component), or a text attribute of an HTML element.
  """
  def text_attr?(node, name, parent \\ nil)

  def text_attr?(%Element{}, name, _parent), do: name in @element_texts

  def text_attr?(%Component{module: module}, name, _parent),
    do: component_text?(component_ir(module), name)

  def text_attr?(%SlotEntry{name: slot}, name, %Component{module: module}),
    do: entry_text?(component_ir(module), slot, name)

  def text_attr?(_node, _name, _parent), do: false

  @doc """
  True when the attribute `name` (a string) of a component (its
  `Pyro.IR.Component`) is a text: a prop with `text?: true`, or the
  `title` or `aria-label` that goes to its root.
  """
  def component_text?(%{props: props}, name),
    do:
      name in ~w(title aria-label) or
        Enum.any?(props, &(&1.text and Atom.to_string(&1.name) == name))

  def component_text?(_ir, name), do: name in ~w(title aria-label)

  @doc "True when the component's slot `slot` names the entry attribute `name` (a string) in `texts:`."
  def entry_text?(%{slots: slots}, slot, name),
    do:
      Enum.any?(
        slots,
        &(&1.name == slot and name in Enum.map(&1.texts, fn t -> Atom.to_string(t) end))
      )

  def entry_text?(_ir, _slot, _name), do: false

  defp component_ir(module) when is_atom(module) and module != nil do
    if compiled?(module) and Pyro.Component.component?(module),
      do: ComponentInfo.ir(module)
  end

  defp component_ir(_module), do: nil

  @doc """
  The literal texts of `nodes`, in template order, each trimmed with its
  spaces single, and none empty: text content, the strings of the text
  attributes (`text_attr?/3`) and the quoted texts of the directives with
  `text: true`. They are what an extension's `c:text/3` gets.
  """
  def texts(nodes) when is_list(nodes), do: nodes |> collect_texts(nil, []) |> Enum.reverse()

  @doc "A literal text as `texts/1` gives it: trimmed, its spaces single; nil when empty."
  def normalize_text(text) when is_binary(text) do
    case text |> String.replace(~r/\s+/u, " ") |> String.trim() do
      "" -> nil
      text -> text
    end
  end

  defp collect_texts(nodes, parent, acc) when is_list(nodes),
    do: Enum.reduce(nodes, acc, &collect_texts(&1, parent, &2))

  defp collect_texts(%Pyro.Template.Text{text: text}, _parent, acc), do: add_text(text, acc)

  defp collect_texts(%If{then: then, else: other}, parent, acc),
    do: collect_texts(Enum.reject([then, other], &is_nil/1), parent, acc)

  defp collect_texts(%Pyro.Template.For{body: body}, parent, acc),
    do: collect_texts([body], parent, acc)

  defp collect_texts(%Component{} = node, _parent, acc) do
    acc = node_texts(node, nil, acc)
    acc = collect_texts(node.children, nil, acc)
    collect_texts(node.slots, node, acc)
  end

  defp collect_texts(%SlotEntry{} = node, parent, acc),
    do: collect_texts(node.children, nil, node_texts(node, parent, acc))

  defp collect_texts(%Element{} = node, _parent, acc),
    do: collect_texts(node.children, nil, node_texts(node, nil, acc))

  defp collect_texts(%Slot{children: children}, _parent, acc),
    do: collect_texts(children, nil, acc)

  defp collect_texts(_node, _parent, acc), do: acc

  defp node_texts(node, parent, acc) do
    acc =
      Enum.reduce(node.attrs, acc, fn
        %Pyro.Template.Attr{name: name, value: {:string, text}}, acc ->
          if text_attr?(node, name, parent), do: add_text(text, acc), else: acc

        _attr, acc ->
          acc
      end)

    Enum.reduce(Map.get(node, :ext, []), acc, fn d, acc ->
      case directive_text(d) do
        nil -> acc
        text -> add_text(text, acc)
      end
    end)
  end

  @doc """
  The quoted text of a directive whose spec has `text: true`
  (`:confirm="Delete it?"`), or nil.
  """
  def directive_text(%Directive{extension: ext, name: name, value: value}) do
    text =
      case value do
        %Pyro.Template.Expr{quoted: text} when is_binary(text) -> text
        _ -> nil
      end

    if text && ext && compiled?(ext) && function_exported?(ext, :directives, 0) &&
         match?(%{text: true}, spec(ext, name)),
       do: text
  end

  def directive_text(_directive), do: nil

  defp add_text(text, acc) when is_binary(text) do
    case normalize_text(text) do
      nil -> acc
      text -> [text | acc]
    end
  end

  defp add_text(_text, acc), do: acc

  @doc """
  True when `module` is compiled. In the compiler, it waits for a module
  that compiles in parallel, such as an extension of the same project.
  """
  def compiled?(module) when is_atom(module),
    do: match?({:module, _}, Code.ensure_compiled(module))

  @doc """
  The typed values of a checked directive that read the template's
  bindings: its extension's `c:holes/1`, or `exprs/1` of its value.
  """
  def holes(%Directive{extension: mod, value: value} = d) do
    if (mod && compiled?(mod)) and function_exported?(mod, :holes, 1),
      do: mod.holes(d),
      else: exprs(value)
  end

  @doc """
  The `%Expr{}`s in a term (a directive's value), wherever it keeps them.

      iex> e = %Pyro.Template.Expr{source: "b.id"}
      iex> Pyro.Template.Extension.exprs(%{to: [id: {:hole, e, %{}}]}) == [e]
      true
  """
  def exprs(%Expr{} = e), do: [e]
  def exprs(%_{} = struct), do: struct |> Map.from_struct() |> exprs()
  def exprs(map) when is_map(map), do: Enum.flat_map(map, fn {_, v} -> exprs(v) end)
  def exprs(list) when is_list(list), do: Enum.flat_map(list, &exprs/1)
  def exprs(tuple) when is_tuple(tuple), do: tuple |> Tuple.to_list() |> exprs()
  def exprs(_other), do: []

  @doc """
  The Pyro type of `type` from the first of `extensions` that knows it
  (`c:prop_type/1`), `{:error, message}` from one that owns the form but
  cannot resolve it, or nil.
  """
  def prop_type(extensions, type) do
    Enum.find_value(extensions, fn ext ->
      if compiled?(ext) and function_exported?(ext, :prop_type, 1), do: ext.prop_type(type)
    end)
  end

  @doc """
  The type of a field that a map type lacks, from the first of
  `extensions` that types it (`c:field_type/3`), or nil.
  """
  def field_type(extensions, subject, key, facts) do
    Enum.find_value(extensions, fn ext ->
      if compiled?(ext) and function_exported?(ext, :field_type, 3),
        do: ext.field_type(subject, key, facts)
    end)
  end

  @doc "The prop type forms of `extensions` (`c:prop_types/0`), `[{form, doc}]`."
  def prop_types(extensions) do
    Enum.flat_map(extensions, fn ext ->
      if compiled?(ext) and function_exported?(ext, :prop_types, 0),
        do: ext.prop_types(),
        else: []
    end)
  end

  @doc """
  The expression of a literal text of the template for `target`, from the
  first of `extensions` that gives one (`c:text/3`), or nil: the text stays
  as written.
  """
  def text(extensions, target, text, attr) do
    Enum.find_value(extensions, fn ext ->
      if compiled?(ext) and function_exported?(ext, :text, 3), do: ext.text(target, text, attr)
    end)
  end

  @doc "The kind of a node for a directive's `:on`: `:element`, `:component`, `:slot_entry` or nil."
  def kind(%mod{}), do: Map.get(@kinds, mod)
  def kind(_), do: nil

  @doc "Puts `directive` back on `node`, in place of the one of the same name."
  def put(node, %Directive{name: name} = directive),
    do: %{node | ext: Enum.map(node.ext, &if(&1.name == name, do: directive, else: &1))}

  @own_calls [:emit, :relay, :controller, :cond, :if]

  @doc """
  Moves the `:on-*` handlers of `nodes` whose call one of `extensions`
  claims (`c:handlers/0`) into the node's `ext` (see "Handlers"). A node
  without such a handler is left as it is.
  """
  def claim(nodes, extensions) do
    claims =
      for ext <- extensions,
          compiled?(ext),
          function_exported?(ext, :handlers, 0),
          {name, _opts} <- ext.handlers(),
          name not in @own_calls,
          reduce: %{} do
        acc -> Map.put_new(acc, String.to_atom(call_name(ext, name)), {ext, name})
      end

    if claims == %{}, do: nodes, else: Template.map(nodes, &claim_node(&1, claims))
  end

  defp claim_node(%{on: [_ | _] = on, ext: ext} = node, claims) do
    {claimed, rest} =
      Enum.split_with(on, fn
        {_event, %Template.Expr{quoted: {call, _, args}}} when is_atom(call) and is_list(args) ->
          Map.has_key?(claims, call)

        _ ->
          false
      end)

    directives =
      for {event, %Template.Expr{quoted: {call, meta, args}} = e} <- claimed do
        {ext, bare} = Map.fetch!(claims, call)

        %Directive{
          name: String.to_atom("on-" <> event),
          extension: ext,
          value: %{e | quoted: {bare, meta, args}},
          raw: e.source,
          line: e.line,
          column: e.column,
          handler: event
        }
      end

    if directives == [], do: node, else: %{node | on: rest, ext: ext ++ directives}
  end

  defp claim_node(node, _claims), do: node

  @doc """
  Every directive of `nodes` with its node, in template order (slot
  entries too).
  """
  def occurrences(nodes) do
    nodes
    |> Template.reduce([], fn
      %Component{} = c, acc ->
        Enum.reverse(for(s <- c.slots, d <- s.ext, do: {d, s})) ++
          Enum.reverse(for d <- c.ext, do: {d, c}) ++ acc

      %{ext: ext} = n, acc ->
        Enum.reverse(for d <- ext, do: {d, n}) ++ acc

      _, acc ->
        acc
    end)
    |> Enum.reverse()
  end

  # Lowering ----------------------------------------------------------------------

  @doc """
  The accessors of the template-wide bindings of `nodes` for `target`
  (`c:bound/2` of each occurrence), merged, over those that `extensions`
  give every template (`c:globals/1`).
  """
  def bound(nodes, target, extensions \\ []) do
    globals =
      for ext <- extensions,
          compiled?(ext),
          function_exported?(ext, :globals, 1),
          reduce: %{},
          do: (acc -> Map.merge(acc, ext.globals(target)))

    for {%Directive{extension: ext} = d, _node} <- occurrences(nodes),
        compiled?(ext),
        function_exported?(ext, :bound, 2),
        reduce: globals do
      acc -> Map.merge(acc, ext.bound(target, d))
    end
  end

  @doc """
  Lowers every directive of `nodes` for `target`, in template order.
  Returns `{nodes, %{setup: lines, imports: lines}}`. `ctx` is given to
  `c:lower/4`; its `:module` and `:file`, when set, place the error of a
  directive that the extension does not lower for `target`.
  """
  def lower(nodes, target, ctx) do
    Enum.map_reduce(nodes, %{setup: [], imports: []}, &lower_node(&1, &2, target, ctx))
  end

  defp lower_node(%If{} = n, acc, target, ctx) do
    {then, acc} = lower_node(n.then, acc, target, ctx)
    {else_, acc} = if n.else, do: lower_node(n.else, acc, target, ctx), else: {nil, acc}
    {%{n | then: then, else: else_}, acc}
  end

  defp lower_node(%Template.For{} = n, acc, target, ctx) do
    {body, acc} = lower_node(n.body, acc, target, ctx)
    {%{n | body: body}, acc}
  end

  defp lower_node(%Component{} = n, acc, target, ctx) do
    {n, wrap, acc} = apply_lowering(n, acc, target, ctx)
    {children, acc} = lower(n.children, target, ctx) |> merge(acc)

    {slots, acc} =
      Enum.map_reduce(n.slots, acc, fn s, acc ->
        {s, _wrap, acc} = apply_lowering(s, acc, target, ctx)
        {children, acc} = lower(s.children, target, ctx) |> merge(acc)
        {%{s | children: children}, acc}
      end)

    {wrap.(%{n | children: children, slots: slots}), acc}
  end

  defp lower_node(%Element{} = n, acc, target, ctx) do
    {n, wrap, acc} = apply_lowering(n, acc, target, ctx)
    {children, acc} = lower(n.children, target, ctx) |> merge(acc)
    {wrap.(%{n | children: children}), acc}
  end

  defp lower_node(%Slot{} = n, acc, target, ctx) do
    {children, acc} = lower(n.children, target, ctx) |> merge(acc)
    {%{n | children: children}, acc}
  end

  defp lower_node(n, acc, _target, _ctx), do: {n, acc}

  defp merge({nodes, inner}, acc),
    do: {nodes, %{setup: acc.setup ++ inner.setup, imports: acc.imports ++ inner.imports}}

  # Each lowering gets the node itself; the wrappers that lowerings return
  # (`If`, `For`) go around the node at the end, the first outermost.
  defp apply_lowering(%{ext: ext} = node, acc, target, ctx) do
    Enum.reduce(ext, {node, & &1, acc}, fn %Directive{extension: mod} = d, {node, wrap, acc} ->
      result =
        if compiled?(mod) and function_exported?(mod, :lower, 4),
          do: mod.lower(target, d, node, ctx),
          else: :unsupported

      case result do
        :unsupported ->
          unsupported!(d, target, ctx)

        %{} = r ->
          valid!(r, d, target)
          {inner, outer} = unwrap(Map.get(r, :node, node))

          {inner, fn n -> wrap.(outer.(n)) end,
           %{
             setup: acc.setup ++ Map.get(r, :setup, []),
             imports: acc.imports ++ Map.get(r, :imports, [])
           }}
      end
    end)
  end

  defp unwrap(%If{then: then} = i) do
    {inner, outer} = unwrap(then)
    {inner, fn n -> %{i | then: outer.(n)} end}
  end

  defp unwrap(%Template.For{body: body} = f) do
    {inner, outer} = unwrap(body)
    {inner, fn n -> %{f | body: outer.(n)} end}
  end

  defp unwrap(node), do: {node, & &1}

  defp valid!(result, %Directive{} = d, target) do
    {keys, names} =
      if target == :solid,
        do: {[:node, :setup, :imports], "`:node`, `:setup` and `:imports`"},
        else: {[:node], "only `:node`"}

    case Map.keys(result) -- keys do
      [] ->
        :ok

      extra ->
        raise ArgumentError,
              "#{inspect(d.extension)}.lower(#{inspect(target)}, ...) for `#{attr_name(d)}` returned #{inspect(extra)}; a #{target_name(target)} lowering gives #{names}."
    end
  end

  defp unsupported!(%Directive{} = d, target, ctx) do
    Pyro.Dsl.Error.raise!(
      code: :template_target,
      module: ctx[:module],
      path: [:component, :template],
      location: Pyro.Dsl.Error.source_location(ctx[:file], d.line, d.column),
      why:
        "the directive `#{attr_name(d)}` of #{inspect(d.extension)} cannot be lowered to #{target_name(target)}: the extension has no #{target_name(target)} lowering.",
      fix:
        "emit this template for the targets that #{inspect(d.extension)} lowers, or give it a `lower(#{inspect(target)}, directive, node, ctx)` clause."
    )
  end

  defp target_name(:solid), do: "Solid"
  defp target_name(:live_view), do: "LiveView"
  defp target_name(other), do: inspect(other)

  @doc """
  Merges import lines: the named imports of one module (`import { a, b }
  from "x";`) become one line, in the place of the first, the names in
  the order they come; other lines are kept once.
  """
  def merge_imports(lines) do
    {order, names} = Enum.reduce(lines, {[], %{}}, &merge_import/2)

    order
    |> Enum.reverse()
    |> Enum.map(fn
      {:named, from} = key ->
        list = names |> Map.fetch!(key) |> Enum.uniq()
        ~s(import { #{Enum.join(list, ", ")} } from "#{from}";)

      line ->
        line
    end)
  end

  @doc """
  Merges import lines (`merge_imports/1`) and imports each lower-case
  name of a named import under its `pyro` alias (`Pyro.IR.Names.pyro/1`):

      import { allOf, Show, type Row } from "x";

  becomes

      import { allOf as pyroAllOf, Show, type Row } from "x";

  A capitalized name (a component), a type, a name that already has the
  prefix (`pyroField`) and a name with its own alias (`a as b`) stay.
  The generated code calls the alias, so a variable of the template
  (`:for={all_of <- ...}`, `allOf` in TypeScript) does not hide it.
  """
  def alias_imports(lines) do
    lines
    |> merge_imports()
    |> Enum.map(fn line ->
      case Regex.run(~r/^import \{ (.+) \} from "([^"]+)";$/, line) do
        [_, list, from] ->
          names = list |> String.split(", ") |> Enum.map(&alias_import/1) |> Enum.uniq()
          ~s(import { #{Enum.join(names, ", ")} } from "#{from}";)

        _ ->
          line
      end
    end)
  end

  defp alias_import(name) do
    if name =~ ~r/^[a-z][A-Za-z0-9_$]*$/ and not Pyro.IR.Names.pyro?(name),
      do: "#{name} as #{Pyro.IR.Names.pyro(name)}",
      else: name
  end

  defp merge_import(line, {order, names}) do
    {key, new} =
      case Regex.run(~r/^import \{ (.+) \} from "([^"]+)";$/, line) do
        [_, list, from] -> {{:named, from}, String.split(list, ", ")}
        _ -> {line, []}
      end

    order = if key in order, do: order, else: [key | order]
    {order, Map.update(names, key, new, &(&1 ++ new))}
  end
end
