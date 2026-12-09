defmodule Pyro.Emitter.Docs do
  @moduledoc """
  Emits the documentation of every component: one page that every target
  shares, with each target's call syntax.

    * `docs/<name>.md` - the page of a component.
    * `docs/README.md` - the index.
    * `exdoc/<name>.md` - the same page, for the `extras` of ExDoc.
  """

  @behaviour Pyro.Emitter

  alias Pyro.IR
  alias Pyro.IR.Names
  alias Pyro.Template.Types

  @impl true
  def emit(%IR.Library{} = lib, _opts) do
    pages = for c <- lib.components, do: {c, page(lib, c)}

    Enum.flat_map(pages, fn {c, page} ->
      [{"docs/#{c.name}.md", page}, {"exdoc/#{c.name}.md", page}]
    end) ++
      [{"docs/README.md", index(lib)}]
  end

  defp index(lib) do
    """
    # #{inspect(lib.module)}

    #{lib.description}

    #{lib.guide}

    ## Components

    #{Enum.map_join(lib.components, "\n", &"- [#{Names.pascal(&1.name)}](#{&1.name}.md): #{&1.description}")}
    """
  end

  @doc "The Markdown page of a component."
  def page(lib, %IR.Component{} = c) do
    sections =
      [
        "# #{Names.pascal(c.name)}",
        c.description,
        c.guide,
        usage(lib, c),
        props(c),
        events(c),
        slots(c),
        keys(c),
        parts(c),
        custom_properties(c),
        stories(c)
      ]
      |> Enum.reject(&(&1 in [nil, ""]))

    Enum.join(sections, "\n\n") <> "\n"
  end

  defp usage(lib, c) do
    live =
      if Pyro.Frameworks.LiveView in lib.frameworks,
        do:
          "- LiveView: `<#{inspect(Pyro.Frameworks.LiveView.module(lib, c))}.#{c.name} />`, with `import`ed `<.#{c.name} />`."

    solid =
      if Enum.any?(lib.frameworks, &(to_string(&1) =~ "Solid")),
        do: "- Solid: `<#{Names.pascal(c.name)} />` from `#{IR.Library.package(lib, :solid)}`."

    case Enum.reject([live, solid], &is_nil/1) do
      [] -> nil
      lines -> "## Use\n\n" <> Enum.join(lines, "\n")
    end
  end

  defp props(%{props: []}), do: nil

  defp props(c) do
    rows =
      Enum.map(c.props, fn p ->
        "| `#{p.name}` | #{Types.show(p.type)} | #{default(p)} | #{p.doc || ""} |"
      end)

    "## Props\n\n| Prop | Type | Default | Description |\n| --- | --- | --- | --- |\n" <>
      Enum.join(rows, "\n")
  end

  defp default(%IR.Prop{required: true}), do: "required"
  defp default(%IR.Prop{default: nil}), do: "none"
  defp default(%IR.Prop{default: d}), do: "`#{inspect(d)}`"

  defp events(%{events: []}), do: nil

  defp events(c) do
    rows =
      Enum.map(c.events, fn e ->
        how =
          cond do
            e.native ->
              "the root's native `#{e.name}`: `phx-#{e.name}` in LiveView, `on#{String.capitalize(to_string(e.name))}` in Solid"

            e.on ->
              "a `#{elem(e.on, 0)}` on the part `#{elem(e.on, 1)}`"

            true ->
              ""
          end

        "| `#{e.name}` | #{how} | #{e.doc || ""} |"
      end)

    "## Events\n\n| Event | How | Description |\n| --- | --- | --- |\n" <> Enum.join(rows, "\n")
  end

  defp slots(%{slots: []}), do: nil

  defp slots(c) do
    "## Slots\n\n" <>
      Enum.map_join(c.slots, "\n", fn s ->
        name = if s.name == :inner_block, do: "default", else: "`#{s.name}`"
        "- #{name}: #{s.doc}"
      end)
  end

  defp keys(%{keys: []}), do: nil

  # The keys that the component takes while the focus is in it, its own and
  # those of the components in its template, once each.
  defp keys(c) do
    rows =
      c.keys
      |> Enum.uniq_by(&{&1.keys, &1.help})
      |> Enum.map(fn k ->
        from =
          if k.component in [nil, c.module], do: "", else: " (#{component_name(k.component)})"

        "| #{keys_text(k.keys)} | #{k.help || ""}#{from} |"
      end)

    logical =
      if Enum.any?(c.keys, &(&1.keys =~ ~r/Inline(Start|End)/)),
        do:
          "\n\n`InlineStart` and `InlineEnd` are the arrows that follow the writing direction: Left and Right in a left-to-right page, Right and Left in a right-to-left one.",
        else: ""

    "## Keys\n\nThe keys that the component takes while the focus is in it.\n\n| Keys | Action |\n| --- | --- |\n" <>
      Enum.join(rows, "\n") <> logical
  end

  # `ArrowUp | ArrowDown` as `` `ArrowUp` or `ArrowDown` ``; `InlineStart`
  # follows the writing direction.
  defp keys_text(text) do
    text
    |> String.split("|")
    |> Enum.map_join(" or ", &"`#{String.trim(&1)}`")
  end

  defp component_name(module) when is_atom(module),
    do: module |> Module.split() |> List.last()

  defp component_name(other), do: to_string(other)

  defp parts(%{parts: []}), do: nil

  defp parts(c),
    do:
      "## Parts\n\nThe CSS hooks of the component, as `[data-part~=\"name\"]`; the root is `.#{c.root_class}`.\n\n" <>
        Enum.map_join(c.parts, "\n", &"- `#{Names.kebab(&1.name)}`")

  defp custom_properties(%{custom_properties: []}), do: nil

  defp custom_properties(c) do
    "## Custom properties\n\n" <>
      Enum.map_join(c.custom_properties, "\n", fn cp ->
        "- `--#{c.root_class}-#{Names.kebab(cp.name)}` (#{cp.type}): #{cp.description}"
      end)
  end

  defp stories(%{stories: []}), do: nil

  defp stories(c),
    do:
      "## Stories\n\n" <>
        Enum.map_join(
          c.stories,
          "\n",
          &"- `#{&1.name}`#{&1.description && ": " <> &1.description}"
        )
end
