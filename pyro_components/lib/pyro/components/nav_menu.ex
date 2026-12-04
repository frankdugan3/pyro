defmodule Pyro.Components.NavMenu do
  @moduledoc "The navigation of a site or an app: a sidebar or a bar of links."
  use Pyro.Component, design: "design.json"

  component :nav_menu do
    propagate [
      :color,
      :cursor,
      :font,
      :font_size,
      :font_weight,
      :list_style,
      :text_align,
      :white_space
    ]

    description "The navigation of a site or an app: a sidebar or a bar of links."

    guide """
    Set `label` to the name of the navigation, such as "Main", and put its
    entries in it, in order: a nav item for each page, and a nav group for
    pages that belong together. With `orientation` horizontal, it is a bar:
    give its groups `bar`, so their links open as a menu.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the navigation."

    prop :orientation, {:enum, [:vertical, :horizontal]},
      default: :vertical,
      reflect?: true,
      doc: "Vertical is a sidebar; horizontal is a bar."

    slot :inner_block, required?: true, doc: "The nav items and nav groups, in order."

    template ~PYRO"""
    <nav aria-label={label}>
      <ul :part="list"><:slot /></ul>
    </nav>
    """

    style ~CSS"""
    :host {
      display: block;
    }

    [part~="list"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
      margin: 0;
      padding: 0;
      list-style: none;
    }

    :host([data-orientation="horizontal"]) [part~="list"] {
      flex-direction: row;
      flex-wrap: wrap;
      align-items: center;
    }
    """

    stories do
      story :default do
        props label: "Main"

        slots inner_block: [
                {Pyro.Components.NavItem, [navigate: "#home", icon: "home", current: true],
                 [inner_block: "Home"]},
                {Pyro.Components.NavGroup, [label: "Brewing", icon: "flask", open: true],
                 [
                   inner_block: [
                     {Pyro.Components.NavItem, [navigate: "#batches"], [inner_block: "Batches"]},
                     {Pyro.Components.NavItem, [navigate: "#recipes", dot: true, variant: :info],
                      [inner_block: "Recipes"]}
                   ]
                 ]},
                {Pyro.Components.NavItem, [href: "https://example.com/docs", external: true],
                 [inner_block: "Docs"]}
              ]

        root tag: :nav, attrs: [aria_label: "Main", data_orientation: "vertical"]
        part :list
      end

      story :bar do
        props label: "Main", orientation: :horizontal

        slots inner_block: [
                {Pyro.Components.NavItem, [navigate: "#home", current: true],
                 [inner_block: "Home"]},
                {Pyro.Components.NavGroup, [label: "Brewing", bar: true],
                 [
                   inner_block: [
                     {Pyro.Components.NavItem, [navigate: "#batches"], [inner_block: "Batches"]}
                   ]
                 ]},
                {Pyro.Components.NavGroup, [label: "Settings", bar: true],
                 [
                   inner_block: [
                     {Pyro.Components.NavItem, [navigate: "#users"], [inner_block: "Users"]}
                   ]
                 ]}
              ]

        root attrs: [data_orientation: "horizontal"]
      end
    end

    conformance do
      behavior "a group in a bar opens under its button, and Escape returns the focus" do
        story :bar
        click text: "Brewing"
        focused text: "Brewing"
        press "Escape"
        focused text: "Brewing"
      end

      behavior "one group of a bar is open at a time, and Escape closes it" do
        story :bar
        click text: "Brewing"
        open text: "Batches"
        click text: "Settings"
        closed text: "Batches"
        open text: "Users"
        press "Escape"
        closed text: "Users"
      end
    end
  end
end
