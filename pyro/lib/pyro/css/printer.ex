defmodule Pyro.CSS.Printer do
  @moduledoc """
  Prints a component's CSS IR as light-DOM CSS, which every target uses.

    * `:host` becomes `:scope` of `@scope (.<prefix>-<name>) to (...)`: the
      root of the component, which carries the class.
    * `[part~="x"]` becomes `[data-part~="x"]`.
    * `:host([data-size="sm"])` stays an attribute selector on the root:
      reflected props are `data-*` attributes in every target.
    * A selector with ancestor parts, such as `[part~="card"]:hover
      [part~="menu"]`, starts at `:where(:scope)`, so the ancestors match
      only inside the component.

  The scope stops inside nested components: an element whose class starts
  with the prefix is a component root, and its content is its own. A
  nested component whose slots hold the component's own parts
  (`:transparent`, its root classes) does not stop it.
  Everything is wrapped in `@layer <prefix>.components`.
  """

  alias Pyro.CSS.IR
  alias Pyro.CSS.IR.{Rule, Selector}
  alias Pyro.IR.Names

  @doc "The layer order statement that starts every stylesheet."
  def layer_order(prefix) do
    layers = ~w(reset tokens theme components utilities overrides)
    "@layer " <> Enum.map_join(layers, ", ", &"#{prefix}.#{&1}") <> ";"
  end

  @doc """
  Prints the light-DOM stylesheet of a component.

  Options: `:prefix` and `:root_class` (required), `:functions`
  (`:expand` or `:native`), and `:layer`, the start of the layer's name
  (the prefix, or `Pyro.IR.Design.layer_root/1`).
  """
  def light(%IR{} = ir, opts) do
    prefix = Keyword.fetch!(opts, :prefix)
    layer = Keyword.get(opts, :layer, prefix)
    root = Keyword.fetch!(opts, :root_class)
    mode = Keyword.get(opts, :functions, :expand)
    # A nested component whose slots hold this component's parts (such as
    # the Field around an input's control) does not stop the scope.
    open = Enum.map_join(Keyword.get(opts, :transparent, []), &":not(.#{&1})")
    limit = ~s| to (:scope :is([class^="#{prefix}-"], [class*=" #{prefix}-"])#{open} > *)|

    rules =
      ir.rules
      |> Enum.map(&rule(&1, mode))
      |> Enum.reject(&(&1 == ""))
      |> Enum.join("\n")

    reset = ":scope { box-sizing: border-box; }\n:scope[hidden] { display: none; }"

    blocks =
      [
        "@scope (.#{root})#{limit} {\n#{indent([reset, rules] |> Enum.reject(&(&1 == "")) |> Enum.join("\n"))}\n}"
      ] ++
        ir.keyframes

    """
    @layer #{layer}.components {
    #{indent(Enum.join(blocks, "\n"))}
    }
    """
  end

  defp rule(%Rule{declarations: []}, _mode), do: ""
  defp rule(%Rule{expand_only: true}, :native), do: ""

  defp rule(%Rule{} = rule, mode) do
    selectors = Enum.map_join(rule.selectors, ", ", &light_selector/1)

    decls =
      Enum.map_join(rule.declarations, "\n", fn d ->
        "  #{d.property}: #{if mode == :native, do: d.native || d.value, else: d.value};"
      end)

    body = "#{selectors} {\n#{decls}\n}"

    rule.conditions
    |> Enum.reverse()
    |> Enum.reduce(body, fn {name, prelude}, acc -> "@#{name} #{prelude} {\n#{indent(acc)}\n}" end)
  end

  @doc "Prints a selector in light-DOM form."
  def light_selector(%Selector{} = s) do
    host = Enum.map(s.host || [], &condition/1)

    ancestors =
      Enum.flat_map(s.ancestors, fn {part, pseudos, comb} ->
        [part_attr(part) <> Enum.join(pseudos), combinator(comb)]
      end)

    head = if s.child, do: [":scope" <> Enum.join(host), ">"], else: [light_host(s, host)]

    # `:parent(...)`: the family root around the member's root.
    head =
      case s.parent do
        {root, conditions} ->
          [
            "." <> parent_class!(root, conditions) <> Enum.map_join(conditions, &condition/1),
            ":scope" <> Enum.join(host)
          ]

        nil ->
          head
      end

    (head ++ ancestors ++ [light_target(s)])
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  # The family root's class, and its reflected attributes that `:parent(...)`
  # names.
  defp parent_class!(root, conditions) do
    ir = Pyro.Component.Info.ir(root)
    reflected = for p <- ir.props, p.reflect, do: p.attribute

    for {:attr, name, _} <- conditions, name not in reflected do
      raise ArgumentError,
            "`:parent([#{name}])` names an attribute that #{inspect(root)} does not reflect. It reflects: #{Enum.join(reflected, ", ")}."
    end

    ir.root_class
  end

  defp light_host(%Selector{part: nil} = s, conditions),
    do: ":scope" <> Enum.join(conditions) <> Enum.join(s.pseudos)

  defp light_host(%Selector{ancestors: [_ | _]}, []), do: ":where(:scope)"
  defp light_host(_s, []), do: nil
  defp light_host(_s, conditions), do: ":scope" <> Enum.join(conditions)

  defp light_target(%Selector{part: part, descendant: d} = s) when part != nil and d != nil,
    do: part_attr(part) <> Enum.join(s.pseudos) <> " " <> d

  defp light_target(%Selector{part: part} = s) when part != nil,
    do: part_attr(part) <> Enum.join(s.pseudos)

  defp light_target(_s), do: nil

  defp condition({:attr, name, nil}), do: "[#{name}]"
  defp condition({:attr, name, value}), do: ~s([#{name}="#{value}"])
  defp condition({:not_attr, name}), do: ":not([#{name}])"
  defp condition({:pseudo, text}), do: text

  defp combinator(:descendant), do: nil
  defp combinator(:child), do: ">"
  defp combinator(:next_sibling), do: "+"
  defp combinator(:subsequent_sibling), do: "~"

  # `:*` is a child of the root (`:host > *`).
  defp part_attr(:*), do: "*"
  defp part_attr(part), do: ~s([data-part~="#{Names.kebab(part)}"])

  @doc false
  def indent(text) do
    text
    |> String.split("\n")
    |> Enum.map_join("\n", fn
      "" -> ""
      line -> "  " <> line
    end)
  end
end
