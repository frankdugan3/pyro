defmodule Pyro.Components.DashboardGrid do
  @moduledoc "A dense grid of tiles: as many columns as fit, one on a phone."
  use Pyro.Component, design: "design.json"

  component :dashboard_grid do
    description "A dense grid of tiles: as many columns as fit, one on a phone."

    guide """
    Use a dashboard grid for the numbers, the charts and the short tables of
    a dashboard, so that they sit side by side and give an overview at a
    glance. Each child is a tile (a dashboard tile: a title, a View all and
    the content); the grid has as many columns as fit, each at least the
    width of `size` (the design's `tile`, `panel` or `panel_wide`). On a
    phone the tiles are a column. The tiles stretch to fill each line, so
    the last line has no gap: tiles that do not fill it share it. Put the
    tiles that matter most first. The grid is a container: a tile may take
    two columns once two fit, or the whole line (`span`).

    `size` fits the content: `tile` for metrics, `panel` for a chart,
    `wide` for a table. When `framed` (the default), each child gets the
    frame of a tile (a border, a padding and the surface); set it to false
    for children that have their own, such as metrics. Tiles of one row
    have the height of the tallest. With `label`, the grid is a group.
    """

    prop :size, {:enum, [:tile, :panel, :wide]},
      default: :panel,
      reflect?: true,
      doc: "The least width of a tile: a metric, a chart or a table."

    prop :framed, :boolean,
      default: true,
      reflect?: true,
      doc: "When true, each child has the frame of a tile."

    prop :label, :string,
      text?: true,
      doc: "The accessible name of the grid. With it, the grid is a group."

    slot :inner_block, doc: "The tiles of the grid."

    template ~PYRO"""
    <div role={label != nil and "group"} aria-label={label}><:slot /></div>
    """

    style ~CSS"""
    /* Lines of tiles that wrap: each tile is at least a column wide and
       grows by its share (a tile of two columns by two), so the tiles of
       full lines line up in columns and the last line has no gap. */
    :host {
      --_tile-min: --width(panel);
      --_gap: --space(4);
      display: flex;
      container-type: inline-size;
      flex-wrap: wrap;
      gap: var(--_gap);
      align-items: stretch;
      inline-size: 100%;
      min-inline-size: 0;
      margin-block: --space(4);
    }

    :host([data-size="tile"]) {
      --_tile-min: --width(tile);
      --_gap: --space(3);
    }

    :host([data-size="wide"]) {
      --_tile-min: --width(panel_wide);
    }

    :host > * {
      flex: 1 1 min(100%, var(--_tile-min));
      min-inline-size: 0;
    }

    :host([data-framed]) > * {
      padding: --space(3) --space(4);
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
    }
    """

    stories do
      story :default do
        props label: "Production"

        slots inner_block: [
                {Pyro.Components.DashboardTile, [title: "Volume by stage"],
                 [inner_block: "A chart"]},
                {Pyro.Components.DashboardTile, [title: "Batches by brewer", span: :two],
                 [inner_block: "A table"]}
              ]

        root tag: :div, attrs: [role: "group", aria_label: "Production", data_size: "panel"]
      end

      story :metrics do
        props size: :tile, framed: false

        slots inner_block: [
                {Pyro.Components.Metric, label: "Late batches", value: 2.0},
                {Pyro.Components.Metric, label: "In production", value: 9.0}
              ]

        root attrs: [data_size: "tile"]
        no_attr :role
      end
    end
  end
end
