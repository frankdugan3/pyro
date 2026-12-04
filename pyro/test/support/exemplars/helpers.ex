defmodule Pyro.Exemplars.Helpers do
  @moduledoc false
  # `helper`: a function that the template calls, one expression of Expr,
  # which both targets lower as they lower the template. A helper calls
  # functions (`Pyro.Expr.Function`), here the built-ins `initials/1`,
  # `hash_hue/1` and `list_at/2`. The examples test both targets.
  use Pyro.Component, design: "../design.json"

  component :ex_helpers do
    description "Helpers."
    guide "An exemplar of helpers."

    prop :name, :string, required?: true, doc: "A name."
    prop :short, :string, doc: "A short form of the name. Without it, it comes from `name`."
    prop :palette, {:list, :string}, default: ~w(primary danger), doc: "The names to pick from."

    helper :monogram do
      arg :name, :string
      returns :string
      doc "The first letters of the first and the last word of the name, in capitals."
      examples [{["Ada Lovelace"], "AL"}, {["ada"], "A"}, {[""], ""}, {["émile zola"], "ÉZ"}]
      body do: initials(name)
    end

    helper :pick do
      arg :key, :string
      arg :palette, {:list, :string}
      returns :string
      doc "A name of the palette, by the hue of the key."

      examples [
        {["Ada", ["primary", "danger"]], "primary"},
        {["Bo", ["primary", "danger"]], "danger"},
        {["Bo", []], "neutral"}
      ]

      body do
        if Enum.empty?(palette),
          do: "neutral",
          else: list_at(palette, rem(hash_hue(key), Enum.count(palette))) || "neutral"
      end
    end

    template ~PYRO"""
    <span data-pick={pick(name, palette)}>{short || monogram(name)}</span>
    """

    stories do
      story :default do
        props name: "Ada Lovelace"
        root attrs: [data_pick: "danger"]
      end

      story :short do
        props name: "Ada Lovelace", short: "Ada"
      end
    end
  end
end
