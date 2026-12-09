defmodule Pyro.Exemplars.DynamicTag do
  @moduledoc false
  # `:tag={...}`: the tag of an element at run time. LiveView renders
  # `<.dynamic_tag tag_name={...}>` (with its close tag when empty); Solid
  # `dynamic(() => ...)`, named after the part, in the function whose markup
  # has the element: a `:for`'s callback when the element is in the loop, so
  # the tag can read the loop variable.
  use Pyro.Component, design: "../design.json"

  component :ex_dynamic_tag do
    description "A dynamic tag."
    guide "An exemplar of `:tag`."

    prop :title, :string, required?: true, doc: "The heading."
    prop :level, :integer, default: 2, doc: "The heading level: 2, 3 or 4."

    prop :steps, {:list, {:map, [id: :string, label: :string, done: :boolean]}},
      default: [],
      doc: "The steps; a done one is struck through."

    helper :heading do
      arg :level, :integer
      returns :string
      doc "The tag of a heading of the level, h2 for any other."
      examples [{[3], "h3"}, {[4], "h4"}, {[9], "h2"}]

      body do: if(level == 3, do: "h3", else: if(level == 4, do: "h4", else: "h2"))
    end

    # An empty element keeps its close tag in LiveView: Phoenix renders an
    # empty `<.dynamic_tag />` as `<span ... />`, an open tag in HTML.
    template ~PYRO"""
    <section>
      <span :part="marker" :tag={if level == 2, do: "span", else: "i"} aria-hidden="true"></span>
      <h2 :part="heading" :tag={heading(level)}>{title}</h2>
      <ol>
        <li :for={step <- steps} :key={step.id}>
          <span :part="step" :tag={if step.done, do: "s", else: "span"}>{step.label}</span>
        </li>
      </ol>
    </section>
    """

    stories do
      story :default do
        props title: "Recipe"
        text :heading, "Recipe"
        text :marker, ""
        no_part :step
      end

      story :level_three do
        props title: "Steps", level: 3
        text :heading, "Steps"
        text :marker, ""
      end

      story :steps do
        props title: "Brew day",
              steps: [
                %{id: "m", label: "Mash", done: true},
                %{id: "b", label: "Boil", done: false}
              ]

        part :step
        text :step, "Mash"
      end
    end
  end
end
