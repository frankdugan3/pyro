defmodule Pyro.Exemplars.Tree do
  @moduledoc false
  # A fragment with an arg that renders itself: each node of a flat list
  # renders its children, found by their `parent`. LiveView gets a private
  # function component with an `attr` per arg that calls itself; Solid a
  # local function that takes its args as one object, `a`.
  use Pyro.Component, design: "../design.json"

  component :ex_tree do
    description "A tree from a flat list."
    guide "An exemplar of a fragment that renders itself."

    prop :nodes,
         {:list, {:map, [id: :string, parent: {:optional, :string}, label: :string]}},
         default: [],
         doc: "The nodes, each with its parent's id."

    prop :marker, :string, default: "-", doc: "The text before each label."

    fragment :branch,
             ~PYRO"""
             <li :part="node" data-id={node.id}>
               <span :part="label">{marker <> " " <> node.label}</span>
               <ul :if={Enum.any?(nodes, &(&1.parent == node.id))} :part="children">
                 <.branch :for={child <- Enum.filter(nodes, &(&1.parent == node.id))} node={child} />
               </ul>
             </li>
             """,
             args: [node: {:map, [id: :string, parent: {:optional, :string}, label: :string]}]

    template ~PYRO"""
    <ul>
      <.branch :for={root <- Enum.filter(nodes, &(&1.parent == nil))} node={root} />
    </ul>
    """

    stories do
      story :default do
        props nodes: [
                %{id: "a", label: "Ales"},
                %{id: "b", parent: "a", label: "Pale"},
                %{id: "c", parent: "b", label: "IPA"},
                %{id: "d", label: "Lagers"}
              ]

        part :node
        part :children
      end

      story :empty do
        no_part :node
      end
    end
  end
end
