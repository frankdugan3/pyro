defmodule Pyro.Template.Parser do
  @moduledoc """
  Parses the text of a `~PYRO` sigil into `Pyro.Template` nodes.

  The parser is hand-written and keeps the line and column of every node,
  as positions in the Elixir file: `:line` and `:column` are the position
  of the first character of the text, and `:indentation` is the number of
  columns that a heredoc removed from each later line. Every `{...}` is
  parsed with `Code.string_to_quoted/2` at its place in the file, so an
  error inside an expression points at its character.

  The parser does not stop at the first error. It returns every error that
  it finds, each as `%{line:, column:, message:}`, in source order.
  """

  alias Pyro.Dsl.Error
  alias Pyro.Library.Info, as: LibraryInfo

  alias Pyro.Template.{
    Attr,
    Comment,
    Component,
    Directive,
    Element,
    Expr,
    Extension,
    FragmentCall,
    If,
    Slot,
    SlotEntry,
    Text
  }

  @void ~w(area base br col embed hr img input link meta source track wbr)

  @doc """
  Parses `source`. Returns `{:ok, nodes}` or `{:error, errors}`.

  Options: `:file`, `:line`, `:column`, `:indentation`, `:env` (the
  caller's `Macro.Env`, which expands component aliases), `:extensions`,
  the template extensions whose directives the template may use
  (`Pyro.Template.Extension`), and `:libraries`, the `Pyro.Library`
  modules whose components a template names by their short name
  (`<DataTable>`, for `Pyro.Components.DataTable`). A short name that is
  not an alias resolves in the libraries; one that two libraries have is
  an error that asks for the module. With
  `format: true`, the parser keeps the template as written, for the
  formatter: every tag is a `Pyro.Template.Element` with all its
  attributes (the Pyro ones too) and `self_closing`, `:if` and `:else` are
  not paired, and text keeps its whitespace.
  """
  def parse(source, opts \\ []) when is_binary(source) do
    state = %{
      rest: source,
      line: 1,
      col: 1,
      errors: [],
      file: Keyword.get(opts, :file, "nofile"),
      base_line: Keyword.get(opts, :line, 1),
      base_col: Keyword.get(opts, :column, 1),
      indentation: Keyword.get(opts, :indentation, 0),
      env: Keyword.get(opts, :env),
      format: Keyword.get(opts, :format, false),
      extensions: Keyword.get(opts, :extensions, []),
      libraries: Keyword.get(opts, :libraries, [])
    }

    {nodes, state} = nodes(state, nil)

    case Enum.reverse(state.errors) do
      [] -> {:ok, nodes}
      errors -> {:error, errors |> Enum.uniq() |> Enum.take(20)}
    end
  end

  @doc """
  Parses `source` as one Pyro expression whose first character is at
  `:line` and `:column` of `:file`, in a template with `:indentation`
  (`parse/2`'s options). Returns `{:ok, %Pyro.Template.Expr{}}` or
  `{:error, %{line:, column:, message:}}`. `Pyro.Template.Syntax` parses
  a directive's holes with it.
  """
  def expression(source, opts \\ []) when is_binary(source) do
    state = %{
      file: Keyword.get(opts, :file, "nofile"),
      indentation: Keyword.get(opts, :indentation, 0),
      errors: []
    }

    case quote_expr_at(source, Keyword.get(opts, :line, 1), Keyword.get(opts, :column, 1), state) do
      {%Expr{} = e, _state} -> {:ok, e}
      {nil, %{errors: [error | _]}} -> {:error, error}
    end
  end

  # Nodes ----------------------------------------------------------------------

  # Parses sibling nodes until the end of the text or the end tag of `open`.
  defp nodes(state, open) do
    {items, state} = items(state, open, [])

    if state.format,
      do: {Enum.reverse(items), state},
      else: pair(Enum.reverse(items), state, [])
  end

  defp items(%{rest: ""} = state, nil, acc), do: {acc, state}

  defp items(%{rest: ""} = state, open, acc) do
    {acc, error(state, open.pos, "`<#{open.name}>` has no end tag `</#{open.name}>`.")}
  end

  defp items(%{rest: "<!--" <> _} = state, open, acc) do
    case :binary.match(state.rest, "-->") do
      {at, 3} ->
        start = pos(state)
        {comment, _} = String.split_at(state.rest, at + 3)

        node = %Comment{
          text: comment,
          line: file_line(state, start),
          column: file_col(state, start)
        }

        items(advance(state, comment), open, [node | acc])

      :nomatch ->
        {acc, error(skip_all(state), pos(state), "This comment has no end `-->`.")}
    end
  end

  defp items(%{rest: "</" <> _} = state, open, acc) do
    start = pos(state)
    {name, state} = state |> advance("</") |> read_name()
    state = skip_space(state)

    state =
      case state.rest do
        ">" <> _ -> advance(state, ">")
        _ -> error(state, pos(state), "The end tag `</#{name}` has no `>`.")
      end

    cond do
      open && name == open.name ->
        {acc, state}

      open ->
        {acc,
         error(
           state,
           start,
           "`</#{name}>` does not close `<#{open.name}>` (line #{file_line(state, open.pos)}). Close `<#{open.name}>` first."
         )}

      true ->
        items(error(state, start, "`</#{name}>` has no start tag."), open, acc)
    end
  end

  defp items(%{rest: "<" <> rest} = state, open, acc) do
    if tag_start?(rest) do
      {item, state} = tag(state)
      items(state, open, [item | acc])
    else
      {text, state} = text(state)
      items(state, open, [text | acc])
    end
  end

  defp items(%{rest: "{" <> _} = state, open, acc) do
    {expr, state} = brace_expr(state)
    items(state, open, if(expr, do: [expr | acc], else: acc))
  end

  defp items(state, open, acc) do
    {text, state} = text(state)
    items(state, open, [text | acc])
  end

  defp tag_start?(<<c, _::binary>>) when c in ?a..?z or c in ?A..?Z or c in [?., ?:], do: true
  defp tag_start?(_), do: false

  # Text up to the next `<` that starts a tag, or `{`.
  defp text(state) do
    start = pos(state)
    {chunk, rest} = take_text(state.rest, "")
    state = advance(state, chunk)
    state = %{state | rest: rest}
    {%Text{text: chunk, line: file_line(state, start), column: file_col(state, start)}, state}
  end

  defp take_text("", acc), do: {acc, ""}
  defp take_text("{" <> _ = rest, acc) when acc != "", do: {acc, rest}

  defp take_text("<" <> tail = rest, acc) when acc != "" do
    if tag_start?(tail) or String.starts_with?(tail, ["/", "!--"]),
      do: {acc, rest},
      else: take_text(tail, acc <> "<")
  end

  defp take_text(<<c::utf8, tail::binary>>, acc), do: take_text(tail, acc <> <<c::utf8>>)

  # `:if` and `:else` --------------------------------------------------------

  defp pair([], state, acc), do: {Enum.reverse(acc), state}

  defp pair([{:if, cond, node} | rest], state, acc) do
    case drop_space(rest) do
      [{:else, else_node, _pos} | rest] ->
        pair(rest, state, [%If{condition: cond, then: node, else: else_node} | acc])

      _ ->
        pair(rest, state, [%If{condition: cond, then: node, else: nil} | acc])
    end
  end

  defp pair([{:else, node, at} | rest], state, acc) do
    state =
      error(
        state,
        at,
        "`:else` has no `:if` before it. Put it on the element right after the one with `:if`."
      )

    pair(rest, state, [node | acc])
  end

  defp pair([node | rest], state, acc), do: pair(rest, state, [node | acc])

  defp drop_space([%Text{text: text} | rest] = list) do
    if String.trim(text) == "", do: drop_space(rest), else: list
  end

  defp drop_space([%Comment{} | rest]), do: drop_space(rest)

  defp drop_space(list), do: list

  # Tags ------------------------------------------------------------------------

  defp tag(%{format: true} = state) do
    start = pos(state)
    before = state.rest
    {name, state} = state |> advance("<") |> read_name()
    {attrs, closed, state} = attrs(state, [])

    {children, state} =
      if closed or name in @void,
        do: {[], state},
        else: nodes(state, %{name: name, pos: start})

    # `:no-format`: the formatter writes the element as it is written.
    raw =
      if Enum.any?(attrs, &(&1.name == ":no-format")),
        do: binary_part(before, 0, byte_size(before) - byte_size(state.rest))

    {%Element{
       tag: name,
       attrs: attrs,
       children: children,
       raw: raw,
       self_closing: closed,
       line: file_line(state, start),
       column: file_col(state, start)
     }, state}
  end

  defp tag(state) do
    start = pos(state)
    {name, state} = state |> advance("<") |> read_name()
    {attrs, closed, state} = attrs(state, [])
    at = %{line: file_line(state, start), column: file_col(state, start)}

    {directives, attrs, state} = directives(attrs, state)

    {node, state} =
      cond do
        String.starts_with?(name, ".") ->
          fragment_call(name, attrs, closed, at, start, state)

        name == ":slot" ->
          slot_outlet(attrs, closed, at, start, state)

        String.starts_with?(name, ":") ->
          slot_entry(name, attrs, closed, at, start, state)

        upper?(name) ->
          component(name, attrs, closed, at, start, state)

        true ->
          element(name, attrs, closed, at, start, state)
      end

    {node, state} = apply_directives(node, directives, state)
    {node, state} = put_ext(node, directives, state)
    {node, state} = let_and_key(node, directives, start, state)
    wrap(node, directives, start, state)
  end

  # `:let` names a slot entry's argument; `:key` keys a `:for` on an element,
  # a component or a fragment call (LiveView keys no slot entries).
  defp let_and_key(%SlotEntry{} = node, d, start, state) do
    state =
      if d[:key],
        do:
          error(
            state,
            start,
            "A slot entry cannot take `:key`: LiveView keys no slot entries. Key the `:for` around the component."
          ),
        else: state

    {%{node | let: d[:let]}, state}
  end

  defp let_and_key(node, d, start, state) do
    state =
      cond do
        d[:let] ->
          error(
            state,
            start,
            "`:let` goes on a slot entry of a nested component: `<:item :let={item}>`."
          )

        d[:key] && !d[:for] ->
          error(state, start, "`:key` goes with `:for`: `:for={item <- items} :key={item.id}`.")

        true ->
          state
      end

    {node, state}
  end

  defp upper?(<<c, _::binary>>) when c in ?A..?Z, do: true
  defp upper?(_), do: false

  defp element(name, attrs, closed, at, start, state) do
    {children, state} =
      cond do
        closed -> {[], state}
        name in @void -> {[], state}
        true -> nodes(state, %{name: name, pos: start})
      end

    state =
      cond do
        name in ~w(style script) ->
          error(
            state,
            start,
            "`<#{name}>` is not allowed in a template. Styles go in `style ~CSS`; behavior comes with the framework targets."
          )

        not valid_tag?(name) ->
          error(state, start, "`<#{name}>` is not a valid element name.")

        true ->
          state
      end

    {%Element{tag: name, attrs: attrs, children: children, line: at.line, column: at.column},
     state}
  end

  defp valid_tag?(name), do: Regex.match?(~r/^[a-z][a-z0-9]*(-[a-z0-9]+)*$/, name)

  defp component(name, attrs, closed, at, start, state) do
    {module, state} = resolve_module(name, start, state)
    {children, state} = if closed, do: {[], state}, else: nodes(state, %{name: name, pos: start})
    # A slot entry with `:if` comes wrapped, as an element does.
    children =
      Enum.map(children, fn
        %If{condition: c, then: %SlotEntry{} = s, else: nil} -> %{s | condition: c}
        other -> other
      end)

    {slots, children} = Enum.split_with(children, &match?(%SlotEntry{}, &1))

    {%Component{
       module: module,
       name: name,
       attrs: attrs,
       children: children,
       slots: slots,
       line: at.line,
       column: at.column
     }, state}
  end

  # A module, an alias of the caller, or the short name of a component of
  # the template's libraries (`<DataTable>`, `libraries:`).
  defp resolve_module(name, start, state) do
    case Code.string_to_quoted(name) do
      {:ok, {:__aliases__, _, segments} = ast} ->
        module = if state.env, do: Macro.expand(ast, state.env), else: Module.concat([name])

        if match?([_], segments) and state.libraries != [] and module == Module.concat([name]) and
             not Pyro.Component.component?(module),
           do: short_name(name, start, state),
           else: {module, state}

      _ ->
        {nil, error(state, start, "`<#{name}>` is not a module name.")}
    end
  end

  defp short_name(name, start, state) do
    found =
      for lib <- state.libraries,
          module <- LibraryInfo.components(lib),
          module |> Module.split() |> List.last() == name,
          do: {lib, module}

    case found do
      [{_, module}] ->
        {module, state}

      [] ->
        names =
          for lib <- state.libraries,
              module <- LibraryInfo.components(lib),
              do: module |> Module.split() |> List.last()

        hint =
          case Error.did_you_mean(name, names) do
            [one | _] -> " Did you mean `<#{one}>`?"
            [] -> ""
          end

        {Module.concat([name]),
         error(
           state,
           start,
           "`<#{name}>` is not a component of #{Enum.map_join(state.libraries, ", ", &inspect/1)}.#{hint} Another component is written by its module (`<MyApp.Badge>`) or an alias."
         )}

      [{_, first} | _] = many ->
        {first,
         error(
           state,
           start,
           "`<#{name}>` is a component of more than one library: #{Enum.map_join(many, " and ", fn {_, m} -> "`<#{inspect(m)}>`" end)}. Write its module, or alias the one you mean."
         )}
    end
  end

  defp fragment_call("." <> fname, attrs, closed, at, start, state) do
    state =
      cond do
        not Regex.match?(~r/^[a-z_][a-z0-9_]*$/, fname) ->
          error(state, start, "`<.#{fname}>` is not a fragment name.")

        not closed ->
          error(state, start, "A fragment takes no content. Write `<.#{fname} />`.")

        true ->
          state
      end

    {%FragmentCall{name: String.to_atom(fname), line: at.line, column: at.column, attrs: attrs},
     state}
  end

  defp slot_outlet(attrs, closed, at, start, state) do
    {args, attrs} = Enum.split_with(attrs, &match?(%Attr{name: "arg", value: %Expr{}}, &1))
    arg = Enum.find_value(args, & &1.value)
    {entries, attrs} = Enum.split_with(attrs, &match?(%Attr{name: "entry", value: %Expr{}}, &1))
    entry = Enum.find_value(entries, & &1.value)

    {name, state} =
      case attrs do
        [] when arg == nil ->
          {:inner_block, state}

        [] ->
          {nil,
           error(
             state,
             start,
             ~s(The default slot takes no `arg`: name the slot, `<:slot name="item" arg={item}>`.)
           )}

        [%Attr{name: "name", value: {:string, value}}] ->
          if Regex.match?(~r/^[a-z_][a-z0-9_]*$/, value),
            do: {String.to_atom(value), state},
            else: {nil, error(state, start, ~s(`name="#{value}"` is not a slot name.))}

        _ ->
          {nil,
           error(
             state,
             start,
             ~s(`<:slot>` takes only `name="..."`, `arg={...}` and `entry={...}`, such as `<:slot name="leading">`.)
           )}
      end

    {children, state} =
      if closed, do: {[], state}, else: nodes(state, %{name: ":slot", pos: start})

    {%Slot{
       name: name,
       arg: arg,
       entry: entry,
       children: children,
       line: at.line,
       column: at.column
     }, state}
  end

  # A slot entry takes `:if` (the entry is passed when it holds, such as a
  # slot of the parent passed on: `<:description :if={slotted?(:description)}>`),
  # `:let`, the directives of extensions that go on slot entries, and the
  # attributes of a slot with entries (`<:col id="name" label="Name">`),
  # which the types check against the slot's `entry:` fields.
  defp slot_entry(":" <> sname = name, attrs, closed, at, start, state) do
    state =
      if Regex.match?(~r/^[a-z_][a-z0-9_]*$/, sname),
        do: state,
        else: error(state, start, "`<#{name}>` is not a slot name.")

    {children, state} = if closed, do: {[], state}, else: nodes(state, %{name: name, pos: start})

    {%SlotEntry{
       name: String.to_atom(sname),
       attrs: attrs,
       children: children,
       line: at.line,
       column: at.column
     }, state}
  end

  # Directives ----------------------------------------------------------------

  defp directives(attrs, state) do
    {dirs, plain} = Enum.split_with(attrs, &String.starts_with?(&1.name, ":"))

    Enum.reduce(dirs, {%{on: [], ext: []}, plain, state}, fn %Attr{} = a, {d, plain, state} ->
      at = %{line: a.line, column: a.column}

      case {a.name, a.value} do
        {":if", %Expr{} = e} ->
          {Map.put(d, :if, e), plain, state}

        {":for", %Expr{} = e} ->
          {Map.put(d, :for, e), plain, state}

        {":key", %Expr{} = e} ->
          {Map.put(d, :key, e), plain, state}

        {":key", _} ->
          {d, plain, error_at(state, at, "`:key` takes an expression: `:key={item.id}`.")}

        {":let", %Expr{} = e} ->
          {Map.put(d, :let, e), plain, state}

        {":let", _} ->
          {d, plain, error_at(state, at, "`:let` takes a variable: `:let={item}`.")}

        {":else", true} ->
          {Map.put(d, :else, at), plain, state}

        # `:part="bone line"`: shared names, then the element's own.
        {":part", {:string, value}} ->
          names = String.split(value)

          if names != [] and Enum.all?(names, &Regex.match?(~r/^[a-z][a-z0-9_]*$/, &1)),
            do:
              {d
               |> Map.put(:part, String.to_atom(List.last(names)))
               |> Map.put(:shared_parts, names |> Enum.drop(-1) |> Enum.map(&String.to_atom/1)),
               plain, state},
            else:
              {d, plain,
               error_at(state, at, ~s(`:part="#{value}"` is not a part name: use snake_case.))}

        {":concept", %Expr{} = e} ->
          {Map.put(d, :concept, e), plain, state}

        # `<details :keep="open">`: attributes that the browser owns after the
        # first paint, such as a details element's `open`.
        {":keep", {:string, value}} ->
          {Map.put(d, :keep, String.split(value)), plain, state}

        {":keep", _} ->
          {d, plain, error_at(state, at, ~s(`:keep` takes attribute names: `:keep="open"`.))}

        # `<h2 :tag={heading(level)}>`: the tag at run time.
        {":tag", %Expr{} = e} ->
          {Map.put(d, :tag, e), plain, state}

        {":tag", _} ->
          {d, plain, error_at(state, at, "`:tag` takes an expression: `:tag={heading(level)}`.")}

        {":sr-only", true} ->
          attr = %Attr{name: "data-pyro-sr-only", value: true, line: a.line, column: a.column}
          {Map.put(d, :sr_only, attr), plain, state}

        # `:sr-only={hide_label}`: visually hidden when the boolean is true.
        {":sr-only", %Expr{} = e} ->
          attr = %Attr{name: "data-pyro-sr-only", value: e, line: a.line, column: a.column}
          {Map.put(d, :sr_only, attr), plain, state}

        {":sr-only", _} ->
          {d, plain,
           error_at(
             state,
             at,
             "`:sr-only` takes no value or a boolean: `<span :sr-only>`, `:sr-only={hidden}`."
           )}

        # `<pre :no-format>`: the content keeps its whitespace as written.
        {":no-format", true} ->
          {Map.put(d, :no_format, at), plain, state}

        {":no-format", _} ->
          {d, plain, error_at(state, at, "`:no-format` takes no value: `<pre :no-format>`.")}

        {":on-" <> event, %Expr{} = e} ->
          {%{d | on: d.on ++ [{event, e}]}, plain, state}

        {":if", _} ->
          {d, plain, error_at(state, at, "`:if` takes an expression: `:if={...}`.")}

        {":else", _} ->
          {d, plain, error_at(state, at, "`:else` takes no value.")}

        {":part", _} ->
          {d, plain, error_at(state, at, ~s(`:part` takes a name: `:part="label"`.))}

        {":" <> name, _} ->
          ext_directive(a, Extension.lookup(state.extensions, name), d, plain, state)
      end
    end)
  end

  defp extension_names([]),
    do: "; a template extension adds others (`use Pyro.Component, template_extensions: [...]`)"

  defp extension_names(exts),
    do: ", and those of the template's extensions (#{Enum.map_join(exts, ", ", &inspect/1)})"

  # A directive of an extension, parsed by its syntax.
  defp ext_directive(%Attr{name: name} = a, nil, d, plain, state) do
    case Extension.renamed(state.extensions, name) do
      nil -> unknown_directive(a, d, plain, state)
      message -> {d, plain, error_at(state, a, message)}
    end
  end

  defp ext_directive(%Attr{} = a, {ext, spec}, d, plain, state),
    do: known_directive(a, {ext, spec}, d, plain, state)

  @core_directives ~w(:if :else :for :key :let :part :concept :tag :keep :sr-only :no-format)

  # An unknown directive: the directives there are, then the closest names
  # of Pyro's and of the template's extensions ("Did you mean").
  defp unknown_directive(%Attr{name: name} = a, d, plain, state) do
    suggestions = closest_directives(name, state.extensions)

    {d, plain,
     error_at(
       state,
       a,
       "`#{name}` is not a Pyro attribute. They are `:if`, `:else`, `:for`, `:key`, `:let`, `:part`, `:concept`, `:tag`, `:keep`, `:sr-only`, `:no-format` and `:on-<event>`#{extension_names(state.extensions)}." <>
         did_you_mean(suggestions)
     )}
  end

  # Names compare without their prefixes, which every directive of an
  # extension shares: `:pm-olumn` finds `:pm-column` (not `:pm-run`), and a
  # name without its prefix finds it too (`:colum`, `:read` for `:pm-read`).
  defp closest_directives(":" <> written, extensions) do
    known =
      Enum.map(@core_directives, &{&1, String.trim_leading(&1, ":")}) ++
        Extension.attr_names(extensions)

    prefixes =
      for {":" <> attr, bare} <- known,
          attr != bare,
          uniq: true,
          do: String.replace_suffix(attr, bare, "")

    bare =
      Enum.find_value(
        prefixes,
        written,
        &(String.starts_with?(written, &1) && String.replace_prefix(written, &1, ""))
      )

    # Close: a few edits away (one for a short name, a swap of two letters
    # is one), or alike by Jaro, which forgives more in a long name.
    known
    |> Enum.map(fn {name, b} -> {name, edits(bare, b), String.jaro_distance(bare, b)} end)
    |> Enum.filter(fn {_, edits, jaro} ->
      edits <= max(1, div(String.length(bare), 4)) or jaro >= 0.8
    end)
    |> Enum.sort_by(fn {name, edits, jaro} -> {edits, -jaro, name} end)
    |> Enum.take(3)
    |> Enum.map(&elem(&1, 0))
  end

  # The edits between two names: a letter added, removed, changed, or two
  # neighbours swapped (the optimal string alignment distance).
  defp edits(a, b) do
    a = String.graphemes(a)
    b = String.graphemes(b)
    width = length(b)

    {last, _} =
      a
      |> Enum.with_index(1)
      |> Enum.reduce({Enum.to_list(0..width), nil}, fn {ca, i}, {prev, prev2} ->
        row =
          b
          |> Enum.with_index(1)
          |> Enum.reduce([i], fn {cb, j}, [left | _] = acc ->
            cost = if ca == cb, do: 0, else: 1
            best = Enum.min([left + 1, Enum.at(prev, j) + 1, Enum.at(prev, j - 1) + cost])

            best =
              if prev2 && i > 1 && j > 1 && ca == Enum.at(b, j - 2) && Enum.at(a, i - 2) == cb,
                do: min(best, Enum.at(prev2, j - 2) + 1),
                else: best

            [best | acc]
          end)
          |> Enum.reverse()

        {row, prev}
      end)

    List.last(last)
  end

  defp did_you_mean([]), do: ""

  defp did_you_mean(names),
    do: "\n\n  Did you mean:\n" <> Enum.map_join(names, "\n", &"    * `#{&1}`")

  defp known_directive(%Attr{} = a, {ext, spec}, d, plain, state) do
    at = %{line: a.line, column: a.column}
    directive = %Directive{name: spec.name, extension: ext, line: a.line, column: a.column}

    case ext_value(spec.syntax, a, directive, state) do
      {:ok, directive} ->
        {%{d | ext: d.ext ++ [directive]}, plain, state}

      {:error, errors} when is_list(errors) ->
        {d, plain, Enum.reduce(errors, state, &error_at(&2, &1, &1.message))}

      {:error, message} ->
        {d, plain, error_at(state, at, message)}
    end
  end

  # The aliases in an extension's expression are expanded by the template's
  # module (`:run={create(Batch)}` names `MyApp.Batch`); `raw` keeps the
  # text as written.
  defp ext_value(syntax, %Attr{value: %Expr{} = e}, directive, state)
       when syntax in [:expr, :value],
       do:
         {:ok,
          %{directive | value: %{e | quoted: expand_aliases(e.quoted, state)}, raw: e.source}}

  # `:value` takes quoted text too, a string (`:confirm="Delete it?"`).
  defp ext_value(:value, %Attr{value: {:string, text}} = a, directive, _state) do
    e = %Expr{
      quoted: text,
      source: inspect(text),
      line: a.value_line || a.line,
      column: a.value_column || a.column
    }

    {:ok, %{directive | value: e, raw: text}}
  end

  defp ext_value(:expr, a, _directive, _state),
    do: {:error, "`#{a.name}` takes an expression: `#{a.name}={...}`."}

  defp ext_value(:value, a, _directive, _state),
    do:
      {:error,
       ~s(`#{a.name}` takes an expression or quoted text: `#{a.name}={...}` or `#{a.name}="..."`.)}

  defp ext_value(:flag, %Attr{value: true}, directive, _state),
    do: {:ok, %{directive | value: true}}

  defp ext_value(:flag, a, _directive, _state),
    do: {:error, "`#{a.name}` takes no value: `<div #{a.name}>`."}

  defp ext_value(syntax, %Attr{value: {:string, text}} = a, directive, state) do
    ctx = %{
      name: directive.name,
      attr: Extension.attr_name(directive),
      text: text,
      file: state.file,
      line: a.value_line,
      column: a.value_column,
      indentation: state.indentation,
      env: state.env
    }

    with {:ok, parts} <- Pyro.Template.Syntax.split(text, ctx),
         {:ok, value} <- syntax_parse(syntax, parts, ctx) do
      {:ok, %{directive | value: value, raw: text}}
    end
  end

  defp ext_value(_syntax, a, _directive, _state),
    do: {:error, ~s(`#{a.name}` takes quoted text: `#{a.name}="..."`.)}

  defp expand_aliases(quoted, %{env: %Macro.Env{} = env}) do
    Macro.prewalk(quoted, fn
      {:__aliases__, _, _} = ast -> Macro.expand(ast, env)
      other -> other
    end)
  end

  defp expand_aliases(quoted, _state), do: quoted

  defp syntax_parse(syntax, parts, ctx) do
    case syntax.parse(parts, ctx) do
      {:ok, value} ->
        {:ok, value}

      {:error, message, pos} ->
        {:error, [%{line: pos.line, column: pos.column, message: message}]}
    end
  end

  # The directives of extensions go where their `:on` says.
  defp put_ext(node, %{ext: []}, state), do: {node, state}

  defp put_ext(node, %{ext: ext}, state) do
    kind = Extension.kind(node)

    {ok, bad} =
      Enum.split_with(ext, fn %Directive{} = dir ->
        kind in Extension.spec(dir.extension, dir.name).on
      end)

    state =
      Enum.reduce(bad, state, fn dir, state ->
        spec = Extension.spec(dir.extension, dir.name)
        where = Enum.map_join(spec.on, " or ", &kind_name/1)
        error_at(state, dir, "`#{Extension.attr_name(dir)}` goes on #{where}.")
      end)

    {if(kind, do: %{node | ext: ok}, else: node), state}
  end

  defp kind_name(:element), do: "an element"
  defp kind_name(:component), do: "a nested component"
  defp kind_name(:slot_entry), do: "a slot entry"

  # `:sr-only` is the `data-pyro-sr-only` attribute, first on the element.
  defp apply_directives(%Element{} = node, d, state) do
    attrs = if d[:sr_only], do: [d.sr_only | node.attrs], else: node.attrs
    state = if d[:no_format], do: no_format_content(node.children, state), else: state

    {%{
       node
       | part: d[:part],
         shared_parts: Map.get(d, :shared_parts, []),
         concept: d[:concept],
         dynamic_tag: d[:tag],
         keep: Map.get(d, :keep, []),
         no_format: Map.has_key?(d, :no_format),
         on: d.on,
         attrs: attrs
     }, state}
  end

  defp apply_directives(%Component{} = node, d, state) do
    state =
      cond do
        d[:concept] ->
          error_at(state, node, "`:concept` goes on an element, not on a nested component.")

        d[:tag] ->
          error_at(state, node, "`:tag` goes on an element, not on a nested component.")

        true ->
          state
      end

    state =
      if d[:sr_only],
        do:
          error_at(
            state,
            d.sr_only,
            "`:sr-only` goes on an element, not on a nested component: put it on the root element of that component."
          ),
        else: state

    state =
      if d[:no_format],
        do:
          error_at(
            state,
            d.no_format,
            "`:no-format` goes on an element, not on a nested component: put it on an element around it, or in it."
          ),
        else: state

    {%{node | part: d[:part], on: d.on}, state}
  end

  defp apply_directives(node, d, state) do
    bad =
      Enum.filter([:part, :concept, :sr_only, :no_format, :tag], &Map.has_key?(d, &1)) ++
        if(d.on != [], do: [:on], else: [])

    state =
      case bad do
        [] -> state
        [:sr_only | _] -> error_at(state, node, "`:sr-only` goes on an element.")
        [:no_format | _] -> error_at(state, d.no_format, "`:no-format` goes on an element.")
        [first | _] -> error_at(state, node, "`:#{first}` goes on an element or a component.")
      end

    {node, state}
  end

  # The content of a `:no-format` element: LiveView lays out the content of
  # a nested component and a slot's fallback on lines of their own, which
  # would add whitespace, so they have none there.
  defp no_format_content(nodes, state) do
    Pyro.Template.reduce(nodes, state, fn
      %Component{children: c, slots: s} = n, state when c != [] or s != [] ->
        error_at(
          state,
          n,
          "In a `:no-format` element, a nested component takes no content: put it outside the element, or give it its content in props."
        )

      %Slot{children: [_ | _]} = n, state ->
        error_at(
          state,
          n,
          "In a `:no-format` element, a `<:slot>` has no fallback: put the fallback outside the element."
        )

      _node, state ->
        state
    end)
  end

  defp wrap(node, d, start, state) do
    cond do
      Map.has_key?(d, :for) and (Map.has_key?(d, :if) or Map.has_key?(d, :else)) ->
        {node,
         error(
           state,
           start,
           "An element cannot have both `:for` and `:if`: put the `:if` on an element inside it, or around it."
         )}

      Map.has_key?(d, :for) ->
        {%Pyro.Template.For{
           expr: d.for,
           key: d[:key],
           body: node,
           line: d.for.line,
           column: d.for.column
         }, state}

      Map.has_key?(d, :if) and Map.has_key?(d, :else) ->
        {node, error(state, start, "An element cannot have both `:if` and `:else`.")}

      Map.has_key?(d, :if) ->
        {{:if, d.if, node}, state}

      Map.has_key?(d, :else) ->
        {{:else, node, start}, state}

      true ->
        {node, state}
    end
  end

  # Attributes ------------------------------------------------------------------

  defp attrs(state, acc) do
    state = skip_space(state)

    case state.rest do
      "/>" <> _ ->
        {Enum.reverse(acc), true, advance(state, "/>")}

      ">" <> _ ->
        {Enum.reverse(acc), false, advance(state, ">")}

      "" ->
        {Enum.reverse(acc), true, error(state, pos(state), "This tag has no `>`.")}

      _ ->
        start = pos(state)
        {name, state} = read_attr_name(state)

        if name == "" do
          <<c::utf8, _::binary>> = state.rest

          state =
            state
            |> error(start, "`#{<<c::utf8>>}` cannot start an attribute name.")
            |> advance(<<c::utf8>>)

          attrs(state, acc)
        else
          {value, state} = attr_value(skip_space(state), start)
          attr = %Attr{name: name, line: file_line(state, start), column: file_col(state, start)}
          attrs(state, [put_value(attr, value, state) | acc])
        end
    end
  end

  # A quoted value records where its text starts, and its quote.
  defp put_value(attr, {:quoted, value, quote, at}, state) do
    %{
      attr
      | value: value,
        quote: quote,
        value_line: file_line(state, at),
        value_column: file_col(state, at)
    }
  end

  defp put_value(attr, value, _state), do: %{attr | value: value}

  defp attr_value(%{rest: "=" <> _} = state, start) do
    state = state |> advance("=") |> skip_space()

    case state.rest do
      "\"" <> _ ->
        quoted_string(state, "\"")

      "'" <> _ ->
        quoted_string(state, "'")

      "{" <> _ ->
        {expr, state} = brace_expr(state)
        {expr, state}

      _ ->
        {true, error(state, start, ~s(An attribute value is `"text"` or `{expression}`.))}
    end
  end

  defp attr_value(state, _start), do: {true, state}

  defp quoted_string(state, quote) do
    start = pos(state)
    state = advance(state, quote)

    case :binary.match(state.rest, quote) do
      {at, 1} ->
        text = binary_part(state.rest, 0, at)
        {{:quoted, {:string, text}, quote, pos(state)}, state |> advance(text) |> advance(quote)}

      :nomatch ->
        {{:string, ""},
         error(skip_all(state), start, "This attribute value has no end `#{quote}`.")}
    end
  end

  # Expressions -----------------------------------------------------------------

  defp brace_expr(state) do
    start = pos(state)
    state = advance(state, "{")

    case scan_expr(state.rest, 0, "") do
      {:ok, src} ->
        inner = pos(state)
        state = state |> advance(src) |> advance("}")

        if String.trim(src) == "" do
          {nil, error(state, start, "`{}` is empty. Put an expression in it, or remove it.")}
        else
          quote_expr(src, inner, state)
        end

      :error ->
        {nil, error(skip_all(state), start, "This `{` has no matching `}`.")}
    end
  end

  defp scan_expr("", _depth, _acc), do: :error
  defp scan_expr("}" <> _, 0, acc), do: {:ok, acc}
  defp scan_expr("}" <> rest, depth, acc), do: scan_expr(rest, depth - 1, acc <> "}")
  defp scan_expr("{" <> rest, depth, acc), do: scan_expr(rest, depth + 1, acc <> "{")

  defp scan_expr("\"" <> rest, depth, acc) do
    case scan_string(rest, "\"") do
      {:ok, str, rest} -> scan_expr(rest, depth, acc <> "\"" <> str <> "\"")
      :error -> :error
    end
  end

  defp scan_expr(<<c::utf8, rest::binary>>, depth, acc),
    do: scan_expr(rest, depth, acc <> <<c::utf8>>)

  defp scan_string("", _q), do: :error

  defp scan_string("\\" <> <<c::utf8, rest::binary>>, q),
    do: cont_string(rest, q, "\\" <> <<c::utf8>>)

  defp scan_string("\"" <> rest, "\""), do: {:ok, "", rest}
  defp scan_string(<<c::utf8, rest::binary>>, q), do: cont_string(rest, q, <<c::utf8>>)

  defp cont_string(rest, q, prefix) do
    case scan_string(rest, q) do
      {:ok, str, rest} -> {:ok, prefix <> str, rest}
      :error -> :error
    end
  end

  defp quote_expr(src, inner, state),
    do: quote_expr_at(src, file_line(state, inner), file_col(state, inner), state)

  defp quote_expr_at(src, line, column, state) do
    # Code.string_to_quoted/2 starts every later line at column 1; a heredoc
    # removed `indentation` columns from them, so they get them back.
    padded =
      case String.split(src, "\n") do
        [single] ->
          single

        [first | more] ->
          Enum.join(
            [first | Enum.map(more, &(String.duplicate(" ", state.indentation) <> &1))],
            "\n"
          )
      end

    case Code.string_to_quoted(padded,
           file: state.file,
           line: line,
           column: column,
           columns: true,
           token_metadata: true
         ) do
      {:ok, quoted} ->
        {%Expr{quoted: quoted, source: String.trim(src), line: line, column: column}, state}

      {:error, {meta, message, token}} ->
        at = %{line: meta[:line] || line, column: meta[:column] || column}
        {nil, error_at(state, at, "Expression syntax: " <> format_message(message, token))}
    end
  end

  defp format_message({prefix, suffix}, token), do: "#{prefix}#{token}#{suffix}"
  defp format_message(message, token), do: "#{message}#{token}"

  # Scanning --------------------------------------------------------------------

  defp read_name(state) do
    {name, rest} = take_while(state.rest, &name_char?/1, "")
    {name, %{advance(state, name) | rest: rest}}
  end

  defp read_attr_name(state) do
    {name, rest} = take_while(state.rest, &attr_char?/1, "")
    {name, %{advance(state, name) | rest: rest}}
  end

  defp name_char?(c), do: c in ?a..?z or c in ?A..?Z or c in ?0..?9 or c in [?-, ?_, ?., ?:]

  defp attr_char?(c),
    do: c in ?a..?z or c in ?A..?Z or c in ?0..?9 or c in [?-, ?_, ?., ?:, ?@]

  defp take_while(<<c::utf8, rest::binary>>, pred, acc) do
    if pred.(c),
      do: take_while(rest, pred, acc <> <<c::utf8>>),
      else: {acc, <<c::utf8, rest::binary>>}
  end

  defp take_while("", _pred, acc), do: {acc, ""}

  defp skip_space(%{rest: <<c, _::binary>>} = state) when c in [?\s, ?\t, ?\n, ?\r],
    do: state |> advance(<<c>>) |> skip_space()

  defp skip_space(state), do: state

  defp skip_all(state), do: advance(state, state.rest)

  # Moves past `text`, which must start the rest, and updates the position.
  defp advance(state, text) do
    size = byte_size(text)
    <<_::binary-size(^size), rest::binary>> = state.rest

    {line, col} =
      text
      |> String.split("\n")
      |> case do
        [single] -> {state.line, state.col + String.length(single)}
        parts -> {state.line + length(parts) - 1, String.length(List.last(parts)) + 1}
      end

    %{state | rest: rest, line: line, col: col}
  end

  defp pos(state), do: {state.line, state.col}

  defp file_line(state, {line, _col}), do: state.base_line + line - 1

  defp file_col(state, {1, col}), do: state.base_col + col - 1
  defp file_col(state, {_line, col}), do: state.indentation + col

  defp error(state, at, message),
    do: %{
      state
      | errors: [
          %{line: file_line(state, at), column: file_col(state, at), message: message}
          | state.errors
        ]
    }

  defp error_at(state, %{line: line, column: column}, message),
    do: %{state | errors: [%{line: line, column: column, message: message} | state.errors]}
end
