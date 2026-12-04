defmodule Pyro.Components.Tab do
  @moduledoc "A tab of a tab list."
  use Pyro.Component, design: "design.json"

  component :tab do
    member_of Pyro.Components.Tabs
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :white_space]
    description "A tab of a tab list."

    guide """
    Put one tab in Tabs for each view, in order. The content of a tab is its
    label. Set `value` to the value that `selected` of the tabs names and
    that their `select` sends. A tab can show a `count` and a number of
    `errors`, which it names in text. A tab with an `href` is a link, which
    the arrow keys only focus. The tabs give each tab its selected state,
    its id and the panel that it controls.
    """

    prop :value, :string,
      required?: true,
      doc: "The value of the tab: `selected` of the tabs names it, and `select` sends it."

    prop :count, :integer, doc: "A number after the label, such as the rows of a view."

    prop :errors, :integer,
      doc: "The number of errors in the view. More than 0 shows a marker that names them."

    prop :href, :string, doc: "The link target. A tab with an href is a link."

    slot :inner_block, required?: true, doc: "The label of the tab."

    from_parent :selected, {:optional, :string}, doc: "The value of the selected tab."
    from_parent :base, :string, doc: "The start of the ids of the tabs."
    from_parent :panel, {:optional, :string}, doc: "The id of the panel, when there is one."

    event :select,
      detail: [id: :string],
      from_parent?: true,
      doc: "The user chose the tab; its value is the `id`."

    messages do
      message :errors,
              ".match {$count :integer}\none {{{$count} error}}\n* {{{$count} errors}}",
              doc: "The hidden text of the error marker."
    end

    fragment :content, ~PYRO"""
    <span :part="indicator" aria-hidden="true"></span>
    <span :part="label"><:slot /></span>
    <Pyro.Components.Badge :if={count != nil} :part="count">
      {Integer.to_string(count)}
    </Pyro.Components.Badge>
    <span :if={errors != nil and errors > 0} :part="errors">
      <Pyro.Components.Icon :part="errors_icon" name="alert" size={:sm} />
      <span aria-hidden="true">{Integer.to_string(errors)}</span>
      <span :sr-only>{msg(:errors, count: errors)}</span>
    </span>
    """

    template ~PYRO"""
    <a
      :if={href != nil}
      :concept={control(:ghost, nil, :md)}
      role="tab"
      id={base <> "-" <> value}
      href={href}
      aria-selected={selected == value}
      aria-controls={panel}
      tabindex={if selected == value, do: 0, else: -1}
    >
      <.content />
    </a>
    <button
      :else
      :concept={control(:ghost, nil, :md)}
      type="button"
      role="tab"
      id={base <> "-" <> value}
      aria-selected={selected == value}
      aria-controls={panel}
      tabindex={if selected == value, do: 0, else: -1}
      :on-click={emit(:select, id: value)}
    >
      <.content />
    </button>
    """

    style ~CSS"""
    :host {
      --_control-padding-inline: --space(3);
      position: relative;
      flex: none;
      font-weight: --font-weight(medium);
    }

    /* The line under the selected tab, at the side in a vertical list. */
    [part~="indicator"] {
      position: absolute;
      inset: auto --space(2) calc(-1 * --border-width(control));
      block-size: --border-width(strong);
      border-radius: --radius(pill);
      background-color: --color(primary, accent);
      transition: scale --duration(base) --easing(standard);
      scale: 0 1;
    }

    :parent([data-orientation="vertical"]) [part~="indicator"] {
      inset: --space(2) calc(-1 * --border-width(control)) --space(2) auto;
      block-size: auto;
      inline-size: --border-width(strong);
      scale: 1 0;
    }

    :host(:is([aria-selected="true"])) [part~="indicator"] {
      scale: 1 1;
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="indicator"] {
        transition: none;
      }
    }

    [part~="errors"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      padding-inline: --space(2);
      border-radius: --radius(pill);
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
    }
    """
  end
end
