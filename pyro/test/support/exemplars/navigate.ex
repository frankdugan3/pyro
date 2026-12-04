defmodule Pyro.Exemplars.Navigate do
  @moduledoc false
  # `live_view: :navigate`: an `<a>` part whose href reads the prop is a
  # `<.link navigate>` in LiveView, with a plain `href` prop beside it.
  use Pyro.Component, design: "../design.json"

  component :ex_navigate do
    description "Navigation."
    guide "An exemplar of `live_view: :navigate`."

    prop :href, :string, doc: "A plain link."
    prop :navigate, :string, live_view: :navigate, doc: "A page of the app."

    template ~PYRO"""
    <div>
      <a :if={href != nil or navigate != nil} :part="back" href={href || navigate}>Back</a>
    </div>
    """

    stories do
      story :default do
        props navigate: "/batches"
        text :back, "Back"
      end

      story :plain do
        props href: "https://example.com"
        part :back
      end
    end
  end
end
