defmodule Pyro.Components.Icon do
  @moduledoc "An outline icon from the icon set, drawn with the current text color."
  use Pyro.Component, design: "design.json"

  @doc "The names of the icons: the `icons` section of the design."
  def names, do: "design.json" |> Pyro.Design.load!() |> Map.fetch!(:icons) |> Map.keys()

  component :icon do
    description "An outline icon from the icon set, drawn with the current text color."

    guide """
    Set `name` to an icon name, such as "plus", "edit" or "trash". The icons
    are the `icons` section of the design, drawn by `css/icons.css`. A name
    that the design does not define is a compile error in a story or a
    template, and draws nothing at runtime. Without `label`, the icon is
    decorative and is hidden from assistive technology. Set `label` when the
    icon is the only content that tells the meaning. The icon takes the
    color of the text.
    """

    prop :name, :icon,
      required?: true,
      doc: "The name of an icon of the design. An unknown name draws nothing."

    prop :label, :string,
      text?: true,
      doc: "The text alternative. Without it, the icon is decorative."

    prop :size, {:enum, [:sm, :md, :lg, :fill]},
      default: :md,
      reflect?: true,
      doc:
        "The size of the icon. `fill` fills the box that holds it, such as a tile that grows with its content."

    template ~PYRO"""
    <span
      role={label != nil and "img"}
      aria-label={label}
      aria-hidden={label == nil and "true"}
      data-icon={name}
    ></span>
    """

    stories do
      story :default do
        props name: "edit"
        root tag: :span, attrs: [aria_hidden: "true", data_icon: "edit"]
        no_attr :role
      end

      story :labelled do
        props name: "warning", label: "Warning"
        root attrs: [role: "img", aria_label: "Warning"]
        no_attr :aria_hidden
      end

      story :small do
        props name: "check", size: :sm
        root attrs: [data_size: "sm"]
      end
    end
  end
end
