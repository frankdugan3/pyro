defmodule BreweryWeb.StageProgress do
  @moduledoc """
  The stage of a batch: a badge in the stage's tone, and a bar of its place
  in the production line. A read that renders it loads what it reads of
  the batch (`stage`, `stage_tone`, `stage_step`).
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Batch

  component :stage_progress do
    prop(:batch, Batch, required?: true)

    template ~PYRO"""
    <span>
      <Badge variant={batch.stage_tone}>{pm_text(batch.stage)}</Badge>
      <Progress
        :part="line"
        label={pm_label(:stage)}
        hide_label
        size={:sm}
        value={batch.stage_step}
        max={5}
        decoration={
          if batch.stage_tone == :success,
            do: :success,
            else: if(batch.stage_tone == :danger, do: :danger, else: if(batch.stage_tone == :warning, do: :warning, else: :info))
        }
      />
    </span>
    """

    style(~CSS"""
    :host {
      display: inline-grid;
      gap: --space(1);
      justify-items: start;
    }

    [part~="line"] {
      inline-size: 100%;
      min-inline-size: --size(track_term);
    }
    """)
  end
end
