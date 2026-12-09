defmodule Pyro.Components.Step do
  @moduledoc "One step of a form, or one state of a workflow, in steps."
  use Pyro.Component, design: "design.json"

  component :step do
    member_of Pyro.Components.Steps
    propagate [:color, :cursor, :font, :font_size, :font_weight, :text_align, :white_space]
    description "One step of a form, or one state of a workflow, in steps."

    guide """
    Put steps in Steps, in order. The content of a step is its label. Set
    `value` to the value that the steps' `select` sends, and `status` to
    complete, current, upcoming, error or skipped. The marker shows the
    number of the step, or the icon of its status; the status is also in
    the text for assistive technology. When the caller of the steps handles
    `select`, a complete step is a button. Set `description` for a short
    text under the label, and `optional` for a step that the user may skip.
    """

    prop :value, :string,
      required?: true,
      doc: "The value of the step, which `select` of the steps sends."

    prop :status, {:enum, [:complete, :current, :upcoming, :error, :skipped]},
      reflect?: true,
      doc:
        "The state of the step. The step that is the `value` of the steps is current whatever its status; without a status, another step is upcoming."

    prop :description, :string,
      text?: true,
      doc: "A short text under the label, such as what the step asks for or its date."

    prop :optional, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the user may skip the step: it shows \"Optional\" under the label."

    slot :inner_block, required?: true, doc: "The label of the step."

    from_parent :current, {:optional, :string},
      doc: "The value of the current step, when the caller of the steps controls it."

    from_parent :selectable, :boolean,
      doc: "True when the caller of the steps handles `select`, so a complete step is a button."

    event :select,
      detail: [id: :string],
      from_parent?: true,
      doc: "The user chose the complete step, to go back to it."

    messages do
      message :complete, "completed", doc: "The hidden status of a complete step."
      message :current, "current step", doc: "The hidden status of the current step."
      message :upcoming, "not started", doc: "The hidden status of an upcoming step."
      message :error, "has errors", doc: "The hidden status of a step with errors."
      message :skipped, "skipped", doc: "The hidden status of a skipped step."
      message :optional, "Optional", doc: "The note under the label of an optional step."
    end

    helper :state do
      arg :status, {:optional, {:enum, [:complete, :current, :upcoming, :error, :skipped]}}
      arg :current, {:optional, :string}
      arg :value, :string
      returns {:enum, [:complete, :current, :upcoming, :error, :skipped]}

      doc "The state of a step: current when it is the steps' value, else its status, else upcoming."

      examples [
        {[:complete, "b", "a"], :complete},
        {[:complete, "a", "a"], :current},
        {[nil, "a", "a"], :current},
        {[nil, nil, "a"], :upcoming}
      ]

      body do
        if current == value do
          :current
        else
          if status != nil, do: status, else: :upcoming
        end
      end
    end

    helper :status_key do
      arg :status, {:enum, [:complete, :current, :upcoming, :error, :skipped]}
      returns :string
      doc "The message key of a status."
      examples [{[:complete], "complete"}, {[:skipped], "skipped"}]

      body do
        if status == :complete,
          do: "complete",
          else:
            if(status == :current,
              do: "current",
              else:
                if(status == :upcoming,
                  do: "upcoming",
                  else: if(status == :error, do: "error", else: "skipped")
                )
            )
      end
    end

    fragment :content, ~PYRO"""
    <span :part="marker" aria-hidden="true">
      <Pyro.Components.Icon :if={state(status, current, value) == :complete} name="check" size={:sm} />
      <Pyro.Components.Icon :if={state(status, current, value) == :error} name="alert" size={:sm} />
      <Pyro.Components.Icon :if={state(status, current, value) == :skipped} name="minus" size={:sm} />
      <span
        :if={state(status, current, value) == :current or state(status, current, value) == :upcoming}
        :part="number"
      ></span>
    </span>
    <span :part="text">
      <span :part="label" :no-format><:slot /><span :sr-only>{", " <> msg(status_key(state(status, current, value)))}</span></span>
      <span :if={optional} :part="optional">{msg(:optional)}</span>
      <span :if={description != nil} :part="description">{description}</span>
    </span>
    """

    template ~PYRO"""
    <li aria-current={if state(status, current, value) == :current, do: "step", else: nil}>
      <button
        :if={selectable and state(status, current, value) == :complete}
        :part="button"
        :concept={control(:ghost, nil, :sm)}
        type="button"
        :on-click={emit(:select, id: value)}
      >
        <.content />
      </button>
      <span :else :part="target"><.content /></span>
    </li>
    """

    style ~CSS"""
    :host {
      --_step-solid: --color(neutral, accent);
      --_step-bg: --color(neutral, surface);
      --_step-fg: --color(neutral, contrast_muted);
      display: flex;
      flex: 1 1 auto;
      gap: --space(2);
      align-items: center;
      min-inline-size: 0;
      counter-increment: step;
    }

    :host(:last-child) {
      flex: 0 0 auto;
    }

    /* The line to the next step. */
    :host(:not(:last-child))::after {
      flex: 1 1 --space(6);
      min-inline-size: --space(4);
      block-size: --border-width(strong);
      border-radius: --radius(pill);
      background-color: --color(neutral, selected);
      content: "";
    }

    :host([data-status="complete"])::after, :host([data-status="skipped"])::after {
      background-color: --color(primary, accent);
    }

    :host([data-status="complete"]) {
      --_step-solid: --color(primary, accent);
      --_step-fg: --color(neutral, contrast);
    }

    :host([data-status="current"]), :host(:is([aria-current="step"])) {
      --_step-solid: --color(primary, accent);
      --_step-bg: --color(primary, subtle);
      --_step-fg: --color(neutral, contrast);
    }

    :host([data-status="error"]) {
      --_step-solid: --color(danger, accent);
      --_step-bg: --color(danger, subtle);
      --_step-fg: --color(danger, contrast);
    }

    [part~="target"] {
      display: inline-flex;
      gap: --space(2);
      align-items: center;
      min-inline-size: 0;
      padding-block: --space(1);
      padding-inline: --space(1) --space(2);
      color: var(--_step-fg);
      font-size: --font-size(small);
      font-weight: --font-weight(medium);
      text-align: start;
    }

    [part~="button"] {
      --_control-padding-inline: --space(1) --space(2);
    }

    :host([data-status="current"]) [part~="target"], :host(:is([aria-current="step"])) [part~="target"] {
      font-weight: --font-weight(heading);
    }

    [part~="marker"] {
      display: inline-flex;
      flex: none;
      align-items: center;
      justify-content: center;
      inline-size: --size(control_sm);
      block-size: --size(control_sm);
      border: solid --border-width(strong) var(--_step-solid);
      border-radius: --radius(pill);
      background-color: var(--_step-bg);
      color: var(--_step-fg);
      font-size: --font-size(small);
      font-weight: --font-weight(heading);
    }

    :host([data-status="complete"]) [part~="marker"] {
      background-color: --color(primary, accent);
      color: --color(neutral, surface);
    }

    :host([data-status="skipped"]) [part~="marker"] {
      border-style: dashed;
    }

    /* The number of the step: the steps count their steps. */
    [part~="number"]::before {
      font-variant-numeric: tabular-nums;
      content: counter(step);
    }

    /* The label, and the note and the description under it. */
    [part~="text"] {
      display: inline-flex;
      flex-direction: column;
      min-inline-size: 0;
    }

    [part~="label"] {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="optional"], [part~="description"] {
      overflow: hidden;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(regular);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    :parent([data-orientation="vertical"]) [part~="description"] {
      white-space: normal;
    }

    :host([data-status="skipped"]) [part~="label"] {
      text-decoration: line-through;
    }

    :parent([data-orientation="vertical"]) [part~="label"] {
      white-space: normal;
    }
    """
  end
end
