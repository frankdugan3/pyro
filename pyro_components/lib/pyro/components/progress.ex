defmodule Pyro.Components.Progress do
  @moduledoc "A progress bar: how much of a task is done, or that it runs."
  use Pyro.Component, design: "design.json"

  component :progress do
    description "A progress bar: how much of a task is done, or that it runs."

    guide """
    Use a progress bar for a task that takes a while, such as an import or
    the fill of a tank. With `value` (of `max`, 100 by default) the bar is
    determinate and shows how much is done; without it, the bar is
    indeterminate: a stripe runs along it, and assistive technology hears
    only that it is busy. `label` names the bar; `show_value` shows the
    percentage beside the label. `decoration` colors it, such as `:success`
    for a finished task or `:danger` for a tank that is nearly full.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The name of the bar, which shows above it."

    prop :value, :integer, doc: "How much is done, from 0 to `max`. Without it, indeterminate."
    prop :max, :integer, default: 100, doc: "The value of a full bar."

    prop :show_value, :boolean,
      default: false,
      doc: "When true, the percentage shows beside the label."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :decoration, {:enum, [:info, :success, :warning, :danger]},
      default: :info,
      reflect?: true,
      doc: "The color of the bar."

    prop :size, {:enum, [:sm, :md]},
      default: :md,
      reflect?: true,
      doc: "The thickness of the bar."

    helper :share do
      arg :value, :integer
      arg :total, :integer
      returns :integer
      doc "The share of `total` that `value` is, in thousandths, from 0 to 1000."

      examples [
        {[50, 100], 500},
        {[1900, 2000], 950},
        {[150, 100], 1000},
        {[-1, 100], 0},
        {[1, 0], 0}
      ]

      body do
        if total <= 0 or value <= 0,
          do: 0,
          else: if(value >= total, do: 1000, else: div(value * 1000, total))
      end
    end

    template ~PYRO"""
    <div style={if value != nil,
      do: "--_progress-share: " <> Integer.to_string(share(value, max)),
      else: nil}>
      <div :if={not hide_label or (show_value and value != nil)} :part="head">
        <span :if={not hide_label} :part="label">{label}</span>
        <span :if={show_value and value != nil} :part="value" aria-hidden="true">
          {format(share(value, max) / 1000, :number, style: :percent)}
        </span>
      </div>
      <div
        :part="track"
        role="progressbar"
        aria-label={label}
        aria-valuemin="0"
        aria-valuemax={if value != nil, do: Integer.to_string(max), else: nil}
        aria-valuenow={if value != nil, do: Integer.to_string(value), else: nil}
        aria-valuetext={if value != nil,
          do: format(share(value, max) / 1000, :number, style: :percent),
          else: nil}
        aria-busy={value == nil}
      >
        <span :if={value != nil} :part="bar"></span>
        <span :else :part="runner"></span>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      --_progress-share: 0;
      --_progress-color: --color(info, accent);
      display: grid;
      gap: --space(1);
      min-inline-size: 0;
    }

    :host([data-decoration="success"]) {
      --_progress-color: --color(success, accent);
    }

    :host([data-decoration="warning"]) {
      --_progress-color: --color(warning, accent);
    }

    :host([data-decoration="danger"]) {
      --_progress-color: --color(danger, accent);
    }

    [part~="head"] {
      display: flex;
      gap: --space(2);
      align-items: baseline;
      justify-content: space-between;
      color: --color(neutral, contrast);
      font-size: --font-size(small);
    }

    [part~="value"] {
      color: --color(neutral, contrast_muted);
      font-variant-numeric: tabular-nums;
    }

    [part~="track"] {
      position: relative;
      block-size: --space(2);
      overflow: hidden;
      border-radius: --radius(pill);
      background-color: --color(neutral, muted);
    }

    :host([data-size="sm"]) [part~="track"] {
      block-size: --space(1);
    }

    [part~="bar"], [part~="runner"] {
      position: absolute;
      inset-block: 0;
      inset-inline-start: 0;
      border-radius: --radius(pill);
      background-color: var(--_progress-color);
    }

    [part~="bar"] {
      inline-size: calc(var(--_progress-share) * 0.1%);
      transition: inline-size --duration(base) --easing(standard);
    }

    [part~="runner"] {
      inline-size: 30%;
      animation: progress-run calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes progress-run {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="runner"] {
        inset-inline-start: 0;
        inline-size: 100%;
        opacity: 0.5;
        animation: none;
      }
    }
    """

    stories do
      story :default do
        props label: "Import", value: 40, show_value: true
        root attrs: [data_decoration: "info"]
        part :bar
        text :label, "Import"
        text :value, "40%"
      end

      story :indeterminate do
        props label: "Loading the batches"
        part :runner
        no_part :bar
        no_part :value
      end

      story :full_tank do
        props label: "Tank 3", value: 1900, max: 2000, decoration: :danger, show_value: true
        root attrs: [data_decoration: "danger"]
        text :value, "95%"
      end

      story :hidden_label do
        props label: "Upload", value: 10, hide_label: true, size: :sm
        no_part :head
      end

      story :german do
        locale "de"
        props label: "Import", value: 40, show_value: true
        text :value, "40 %"
      end
    end
  end
end
