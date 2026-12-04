defmodule Pyro.Components.FilterChip do
  @moduledoc "One condition of a filter bar: its text, an optional link, Remove and an error."
  use Pyro.Component, design: "design.json"

  component :filter_chip do
    member_of Pyro.Components.FilterBar

    propagate [
      :color,
      :cursor,
      :font,
      :font_size,
      :font_weight,
      :line_height,
      :text_align,
      :white_space
    ]

    description "One condition of a filter bar: its text, an optional link, Remove and an error."

    guide """
    Put one chip in a FilterBar for each condition of the active filter,
    in order. Set `value` to the id of the condition, which the bar's
    events send as `id`, and `label` to its full text, such as "Status is
    Fermenting". With `editable`, the text is a button that sends the
    bar's `chip_edit`; else it is a text that takes the focus. A `group`
    chip, such as "2 conditions", stands for a group of conditions: its
    border is dashed and it has a layers icon. With `href`, a link follows
    the text. An `error` shows under the chip and describes it. Remove,
    and Backspace or Delete on the text, send the bar's `chip_remove`.
    """

    prop :value, :string,
      required?: true,
      doc: "The id of the condition, which the bar's events send as `id`."

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The full text of the condition, such as \"Status is Fermenting\"."

    prop :group, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the chip stands for a group of conditions."

    prop :error, :string, text?: true, doc: "An error of the condition, shown under the chip."
    prop :href, :string, doc: "The address of a link after the text."

    prop :editable, :boolean,
      default: false,
      doc: "When true, the text is a button that sends the bar's `chip_edit`."

    from_parent :base, :string, doc: "The start of the ids of the chips."

    event :chip_edit,
      detail: [id: :string, anchor_id: :string],
      from_parent?: true,
      doc: "The user pressed the text: its value is the `id`, its id the `anchor_id`."

    event :chip_remove,
      detail: [id: :string],
      from_parent?: true,
      doc: "The user removed the chip; its value is the `id`."

    # The error describes the text while it shows.
    describe :body, by: :error, base: base <> "-" <> value

    fragment :content, ~PYRO"""
    <Pyro.Components.Icon
      :if={group or error != nil}
      :part="icon"
      name={if group, do: :layers, else: :alert}
      size={:sm}
    />
    <span :part="label">{label}</span>
    """

    template ~PYRO"""
    <li data-value={value}>
      <span :part="chip" data-error={error != nil and ""}>
        <button
          :if={editable}
          :part="body"
          type="button"
          id={base <> "-" <> value}
          aria-haspopup="dialog"
          title={msg(:edit, label: label)}
          :on-click={emit(:chip_edit, id: value, anchor_id: base <> "-" <> value)}
        >
          <.content />
        </button>
        <span
          :else
          :part="body"
          id={base <> "-" <> value}
          tabindex="0"
        >
          <.content />
        </span>
        <a
          :if={href != nil}
          :part="link"
          href={href}
          aria-label={msg(:open, label: label)}
          title={msg(:open, label: label)}
        >
          <Pyro.Components.Icon name="arrow-right" size={:sm} />
        </a>
        <button
          :part="remove"
          type="button"
          aria-label={msg(:remove, label: label)}
          title={msg(:remove, label: label)}
          :on-click={emit(:chip_remove, id: value)}
        >
          <Pyro.Components.Icon name="x" size={:sm} />
        </button>
      </span>
      <span :if={error != nil} :part="error">
        <Pyro.Components.Icon name="alert" size={:sm} />
        {error}
      </span>
    </li>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
      flex-direction: column;
      gap: --space(1);
      max-inline-size: 100%;
    }

    [part~="chip"] {
      display: inline-flex;
      align-items: stretch;
      max-inline-size: 100%;
      min-block-size: --size(control_sm);
      border: solid --border-width(control) --color(primary, accent);
      border-radius: --radius(pill);
      background-color: --color(primary, subtle);
      color: --color(primary, contrast);
      font-size: --font-size(small);
      font-weight: --font-weight(medium);
      line-height: 1.2;
    }

    :host([data-group]) [part~="chip"] {
      border-style: dashed;
      border-color: --color(neutral, accent);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast);
    }

    [part~="chip"]:is([data-error]) {
      border-color: --color(danger, accent);
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
    }

    [part~="body"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      min-inline-size: 0;
      margin: 0;
      padding-block: 0;
      padding-inline: --space(3) --space(2);
      border: 0;
      border-start-start-radius: --radius(pill);
      border-end-start-radius: --radius(pill);
      outline: none;
      background-color: transparent;
      color: inherit;
      font: inherit;
      text-align: start;
    }

    [part~="body"]:is([type="button"]) {
      cursor: pointer;

      &:hover {
        background-color: --color(primary, selected);
      }
    }

    [part~="body"], [part~="remove"], [part~="link"] {
      /* Positioned, so its ring paints over the next segment of the chip. */
      &:focus-visible {
        position: relative;
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: 1px;
      }
    }

    [part~="icon"] {
      flex: none;
    }

    [part~="label"] {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="link"], [part~="remove"] {
      display: inline-flex;
      flex: none;
      align-items: center;
      justify-content: center;
      inline-size: --size(control_sm);
      margin: 0;
      padding: 0;
      border: 0;
      border-inline-start: solid --border-width(control) --color(primary, selected);
      background-color: transparent;
      color: inherit;
      cursor: pointer;

      &:hover {
        background-color: --color(primary, selected);
      }
    }

    [part~="remove"] {
      border-start-end-radius: --radius(pill);
      border-end-end-radius: --radius(pill);
    }

    [part~="error"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      padding-inline: --space(2);
      color: --color(danger, contrast);
      font-size: --font-size(caption);
      font-weight: --font-weight(medium);
    }

    /* A touch target of the full control size. */
    @media (pointer: coarse) {
      [part~="chip"] {
        min-block-size: --size(control);
      }

      [part~="link"], [part~="remove"] {
        inline-size: --size(control);
      }
    }
    """

    messages do
      message :edit, "Edit filter {$label :string}",
        doc: "The tooltip of the text of an editable chip."

      message :open, "Open {$label :string}", doc: "The accessible name of the link of a chip."

      message :remove, "Remove filter {$label :string}",
        doc: "The accessible name of the button that removes a chip."
    end
  end
end
