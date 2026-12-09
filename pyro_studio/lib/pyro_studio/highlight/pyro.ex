defmodule Pyro.Studio.Highlight.Pyro do
  @moduledoc """
  Highlighting of Pyro templates, which Lumis has no language for, and of
  the `~CSS` sigils of component files.

  `Pyro.Template.Highlight` lexes a template into scoped byte ranges; the
  Elixir inside each `{...}`, the Elixir around a sigil and the CSS of a
  `~CSS` sigil are highlighted by Lumis. The ranges become one Lumis event
  stream, which `Lumis.Formatter.HTML` renders the way the `:html_linked`
  formatter does, so `/highlight.css` colors them like any other code.

    * `html/2` renders a template (`language: "pyro"`) or an Elixir file
      with `~PYRO` and `~CSS` sigils (`language: "elixir"`).
      `line_numbers: true` adds the gutter of the code tabs.
    * `template?/1` tells whether Elixir source has one of the sigils.

  A directive and a function of a template carry their doc as a hover
  (`title`, `Pyro.Studio.Directives.annotate/2`); `hover: false` leaves
  it out.

  The lexer is part of `pyro`, which Studio has in dev and test only; without
  it, `available?/0` is false and callers highlight plain Elixir.
  """

  alias Lumis.Formatter.HTML

  @budget [match_limit: 65_536]

  # A `~PYRO` or `~CSS` heredoc: its content is from the line after the
  # opening quotes to the start of the line with the closing ones.
  @heredoc ~r/~(PYRO|CSS)("""|''')[^\n]*\n(.*?)^[ \t]*\2/ms
  @inline ~r/~(PYRO|CSS)(?:"(?!"")((?:[^"\\\n]|\\.)*)"|\|([^|\n]*)\||'(?!'')([^'\n]*)')/

  @doc "Whether the template lexer is loaded."
  def available?, do: Code.ensure_loaded?(Pyro.Template.Highlight)

  @doc "Whether Elixir source has a `~PYRO` or a `~CSS` sigil."
  def template?(source), do: available?() and String.contains?(source, ["~PYRO", "~CSS"])

  @doc """
  The highlighted HTML of `source`: `<pre class="lumis">` with one
  `<span class="l-line">` per line.
  """
  def html(source, opts) do
    language = Keyword.fetch!(opts, :language)

    segments =
      case language do
        "pyro" -> template(source, 0)
        "elixir" -> elixir(source)
      end

    lines = HTML.render_lines_from_events(source, events(source, segments, language), attrs())

    body =
      lines
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {line, n} ->
        if opts[:line_numbers],
          do:
            HTML.wrap_line(n, [
              ~s(<span class="l-line-number" aria-hidden="true">#{n}</span>),
              line
            ]),
          else: HTML.wrap_line(n, line)
      end)

    pre_class = Enum.join(["lumis" | List.wrap(opts[:pre_class])], " ")

    body =
      if opts[:hover] == false,
        do: String.replace(body, " data-expr>", ">"),
        else: Pyro.Studio.Directives.annotate(body)

    ~s(<pre class="#{pre_class}"><code class="language-#{language}" translate="no" tabindex="0">) <>
      body <> "</code></pre>"
  end

  # Elixir source: Lumis's segments, with each sigil's content replaced by
  # the template's or the CSS's.
  defp elixir(source) do
    ranges = ranges(source)

    outside =
      Enum.flat_map(lumis(source, "elixir"), fn {a, b, scope} ->
        ranges
        |> Enum.reduce([{a, b}], fn {ra, rb, _kind}, pieces ->
          Enum.flat_map(pieces, fn {pa, pb} ->
            Enum.filter([{pa, min(pb, ra)}, {max(pa, rb), pb}], fn {x, y} -> y > x end)
          end)
        end)
        |> Enum.map(fn {x, y} -> {x, y, scope} end)
      end)

    inside =
      Enum.flat_map(ranges, fn
        {a, b, "PYRO"} ->
          template(binary_part(source, a, b - a), a)

        {a, b, "CSS"} ->
          for {x, y, scope} <- lumis(binary_part(source, a, b - a), "css"),
              do: {x + a, y + a, scope}
      end)

    Enum.sort(outside ++ inside)
  end

  # The `{start, stop, "PYRO" | "CSS"}` ranges of the sigil contents in
  # Elixir source.
  defp ranges(source) do
    heredocs =
      for [_, {s, l}, _, {a, len}] <- Regex.scan(@heredoc, source, return: :index),
          do: {a, a + len, binary_part(source, s, l)}

    inline =
      for [_, {s, l} | groups] <- Regex.scan(@inline, source, return: :index),
          {a, len} = Enum.find(groups, {0, 0}, fn {a, _} -> a >= 0 end),
          len > 0,
          not Enum.any?(heredocs, fn {ha, hb, _} -> a >= ha and a < hb end),
          do: {a, a + len, binary_part(source, s, l)}

    Enum.sort(heredocs ++ inline)
  end

  # A template at `offset`: its tokens, with the Elixir ranges highlighted
  # by Lumis in one pass, one expression per line.
  defp template(source, offset) do
    tokens = Pyro.Template.Highlight.tokens(source)

    {parts, starts, _at} =
      for {a, b, :elixir} <- tokens, reduce: {[], [], 0} do
        {parts, starts, at} ->
          {[parts, binary_part(source, a, b - a), "\n"], [{at, a, b} | starts], at + b - a + 1}
      end

    elixir = if starts == [], do: [], else: lumis(IO.iodata_to_binary(parts), "elixir")

    mapped =
      for {at, a, b} <- starts,
          {x, y, scope} <- elixir,
          x < at + (b - a) and y > at,
          do: {a + max(x, at) - at, a + min(y, at + (b - a)) - at, expr_scope(scope)}

    tokens
    |> Enum.reject(&match?({_, _, :elixir}, &1))
    |> Kernel.++(mapped)
    |> Enum.sort()
    |> Enum.map(fn {a, b, scope} -> {a + offset, b + offset, scope} end)
  end

  # Lumis's highlight of `source`, as `{start, stop, innermost scope}`.
  defp lumis(source, language) do
    case Lumis.highlight(source,
           formatter: {__MODULE__.Events, language: language},
           budget: @budget
         ) do
      {:ok, binary} ->
        {segments, _stack} =
          binary
          |> :erlang.binary_to_term()
          |> Enum.reduce({[], []}, fn
            {:start, %{scope: scope}}, {acc, stack} ->
              {acc, [scope | stack]}

            :end, {acc, [_ | stack]} ->
              {acc, stack}

            {:source, %{start: a, end: b}}, {acc, stack} ->
              {[{a, b, List.first(stack)} | acc], stack}

            _, state ->
              state
          end)

        segments |> Enum.reverse() |> Enum.reject(fn {_, _, scope} -> is_nil(scope) end)

      {:error, _} ->
        []
    end
  end

  # Segments to events, with the bytes between them as plain source.
  defp events(source, segments, language) do
    {events, at} =
      Enum.reduce(segments, {[], 0}, fn {a, b, scope}, {acc, at} ->
        a = max(a, at)

        if b <= a do
          {acc, at}
        else
          gap = if a > at, do: [{:source, %{start: at, end: a}}], else: []

          span = [
            {:start, %{scope: scope, language: language}},
            {:source, %{start: a, end: b}},
            :end
          ]

          {[span, gap | acc], b}
        end
      end)

    tail =
      if at < byte_size(source), do: [{:source, %{start: at, end: byte_size(source)}}], else: []

    events |> Enum.reverse() |> List.flatten() |> Kernel.++(tail)
  end

  # The operators, keywords and calls of a template's expressions render
  # as Lumis's, marked `data-expr`, so the hover of an operator
  # (`Pyro.Studio.Directives.annotate/2`) goes only on an expression's, not
  # on the CSS's (`>`) or the Elixir's around the sigils (`|>`).
  @expr_scopes ~w(operator keyword.operator keyword function.call)

  defp expr_scope(scope) when scope in @expr_scopes, do: "pyro.expr." <> scope
  defp expr_scope(scope), do: scope

  defp attrs do
    case :persistent_term.get({__MODULE__, :attrs}, nil) do
      nil ->
        attrs =
          Map.new(HTML.classes(), fn {scope, _} -> {scope, HTML.span_linked_attrs(scope)} end)
          |> Map.merge(
            Map.new(
              @expr_scopes,
              &{"pyro.expr." <> &1, HTML.span_linked_attrs(&1) <> " data-expr"}
            )
          )

        :persistent_term.put({__MODULE__, :attrs}, attrs)
        attrs

      attrs ->
        attrs
    end
  end

  defmodule Events do
    @moduledoc false
    # A Lumis formatter that hands back the event stream itself.
    @behaviour Lumis.Formatter

    @impl true
    def render(_source, events, _options), do: :erlang.term_to_binary(events)
  end
end
