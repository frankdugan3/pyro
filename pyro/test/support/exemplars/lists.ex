defmodule Pyro.Exemplars.Lists do
  @moduledoc false
  # `:for` over a list: HEEx `:for={size <- @sizes}`, Solid `<For each>`.
  # The variable has the item's type, and an empty list renders nothing.
  # `[]` is a list of any type: `tags || []` for an optional list.
  use Pyro.Component, design: "../design.json"

  component :ex_lists do
    description "Lists."
    guide "An exemplar of `:for` over a list."

    prop :sizes, {:list, :integer}, default: [10, 25, 50], doc: "The sizes."
    prop :size, :integer, default: 25, doc: "The current size."
    prop :tags, {:list, :string}, doc: "The tags, if any."

    template ~PYRO"""
    <div>
      <ul>
        <li :for={s <- sizes} :part="size" aria-current={if s == size, do: "true", else: nil}>
          {Integer.to_string(s)}
        </li>
      </ul>
      <p :for={t <- tags || []} :part="tag">{t}</p>
    </div>
    """

    stories do
      story :default do
        text :size, "10"
        no_part :tag
      end

      story :empty do
        props sizes: [], tags: ["new"]
        no_part :size
        text :tag, "new"
      end
    end
  end
end
