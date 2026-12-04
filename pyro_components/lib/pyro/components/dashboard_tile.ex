defmodule Pyro.Components.DashboardTile do
  @moduledoc "A tile of a dashboard grid: a title, the actions and the content, one or two columns or the whole row wide."
  use Pyro.Component, design: "design.json"

  component :dashboard_tile do
    propagate [:font_size]

    description "A tile of a dashboard grid: a title, the actions and the content, one or two columns or the whole row wide."

    guide """
    Put tiles in a dashboard grid, one for each chart or short table. `title`
    is the heading of the tile, small so that the content stands out; put a
    link to the whole list, such as View all, in the `actions` slot, at the
    end of the heading's line.

    A tile takes one column of the grid. A wide table, such as a pivot
    table, takes `span={:two}` columns when the grid has two or more, and
    a calendar takes the whole row with `span={:row}`.
    """

    prop :title, :string, text?: true, required?: true, doc: "The heading of the tile."

    prop :span, {:enum, [:one, :two, :row]},
      default: :one,
      reflect?: true,
      doc: "The columns that the tile takes: one, two (when the grid has two), or the whole row."

    slot :actions, doc: "The actions of the tile, such as a link to the whole list."
    slot :inner_block, doc: "The content of the tile: a chart or a short table."

    template ~PYRO"""
    <section aria-label={title}>
      <div :part="header">
        <h2 :part="heading">{title}</h2>
        <div :if={slotted?(:actions)} :part="actions"><:slot name="actions" /></div>
      </div>
      <div :part="content"><:slot /></div>
    </section>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      min-inline-size: 0;
    }

    /* Two columns of the grid (a dashboard grid is a container, whose
       tiles grow by their share) once two tiles of a panel fit side by
       side: 2 × 22rem and the gap. */
    @container (min-width: 45rem) {
      :host([data-span="two"]) {
        flex: 2 1 calc(2 * --width(panel) + --space(4));
      }
    }

    :host([data-span="row"]) {
      flex: 1 1 100%;
    }

    [part~="header"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(1) --space(3);
      align-items: baseline;
      justify-content: space-between;
    }

    [part~="heading"] {
      flex: 1 1 auto;
      min-inline-size: 0;
      margin: 0;
      color: --color(neutral, contrast);
      font-size: --font-size(heading_xs);
      font-weight: --font-weight(heading);
      line-height: 1.3;
    }

    [part~="actions"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: baseline;
      font-size: --font-size(small);
    }

    [part~="content"] {
      flex: 1 1 auto;
      min-inline-size: 0;
    }
    """

    stories do
      story :default do
        props title: "Volume by stage"
        slots inner_block: "A chart"
        root tag: :section, attrs: [aria_label: "Volume by stage", data_span: "one"]
        text :heading, "Volume by stage"
        text :content, "A chart"
        no_part :actions
      end

      story :actions do
        props title: "Late batches", span: :two

        slots inner_block: "A table",
              actions: [{Pyro.Components.Link, [href: "#late"], [inner_block: "View all"]}]

        root attrs: [data_span: "two"]
        part :actions
        text :actions, "View all"
      end

      story :row do
        props title: "Brew calendar", span: :row
        slots inner_block: "A calendar"
        root attrs: [data_span: "row"]
      end
    end
  end
end
