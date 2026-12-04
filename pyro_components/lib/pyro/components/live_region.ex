defmodule Pyro.Components.LiveRegion do
  @moduledoc "A hidden region that announces each new message to assistive technology."
  use Pyro.Component, design: "design.json"

  component :live_region do
    description "A hidden region that announces each new message to assistive technology."

    guide """
    Set `message` to the text to announce, such as "3 results" or "Saved".
    Each change of `message` is read once. A message equal to the last one
    is not read again, since the page does not change: clear the message
    first, or make it differ. Keep `politeness` polite for most messages,
    so the screen reader waits for a pause. Use assertive only for an error
    that stops the task. Keep the region in the page before the first
    message, so the screen reader knows it.
    """

    prop :message, :string,
      text?: true,
      default: "",
      doc: "The text to announce. An empty string announces nothing."

    prop :politeness, {:enum, [:polite, :assertive]},
      default: :polite,
      doc: "When the screen reader reads the message: at a pause, or at once."

    template ~PYRO"""
    <div
      :sr-only
      role={if politeness == :assertive, do: "alert", else: "status"}
      aria-live={politeness}
      aria-atomic="true"
    >
      {message}
    </div>
    """

    stories do
      story :default do
        props message: "3 results"

        root tag: :div,
             attrs: [
               role: "status",
               aria_live: "polite",
               aria_atomic: "true",
               data_pyro_sr_only: true
             ]
      end

      story :assertive do
        props message: "The file is too large.", politeness: :assertive
        root attrs: [role: "alert", aria_live: "assertive"]
      end
    end

    conformance do
      expect "an empty region is in the page" do
        root tag: :div, attrs: [role: "status"]
      end
    end
  end
end
