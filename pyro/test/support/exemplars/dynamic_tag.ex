defmodule Pyro.Exemplars.DynamicTag do
  @moduledoc false
  # `:tag={...}`: the tag of an element at run time. LiveView renders
  # `<.dynamic_tag tag_name={...}>`; Solid `dynamic(() => ...)`, named after
  # the part.
  use Pyro.Component, design: "../design.json"

  component :ex_dynamic_tag do
    description "A dynamic tag."
    guide "An exemplar of `:tag`."

    prop :title, :string, required?: true, doc: "The heading."
    prop :level, :integer, default: 2, doc: "The heading level: 2, 3 or 4."

    helper :heading do
      arg :level, :integer
      returns :string
      doc "The tag of a heading of the level, h2 for any other."
      examples [{[3], "h3"}, {[4], "h4"}, {[9], "h2"}]

      body do: if(level == 3, do: "h3", else: if(level == 4, do: "h4", else: "h2"))
    end

    template ~PYRO"""
    <section>
      <h2 :part="heading" :tag={heading(level)}>{title}</h2>
    </section>
    """

    stories do
      story :default do
        props title: "Recipe"
        text :heading, "Recipe"
      end

      story :level_three do
        props title: "Steps", level: 3
        text :heading, "Steps"
      end
    end
  end
end
