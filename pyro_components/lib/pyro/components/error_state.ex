defmodule Pyro.Components.ErrorState do
  @moduledoc "The place of a list or a page that could not load, with Try again."
  use Pyro.Component, design: "design.json"

  component :error_state do
    propagate [:color, :font_size, :text_align]
    description "The place of a list or a page that could not load, with Try again."

    guide """
    Show it where records failed to load: `title` says what failed and
    `message` why. When someone handles `retry`, a Try again button sends
    it. It is an alert, so assistive technology reads it when it shows.
    """

    prop :title, :string,
      text?: true,
      required?: true,
      doc: "What failed, such as The batches did not load."

    prop :message, :string, text?: true, doc: "Why, such as the error of the server."
    event :retry, doc: "The user pressed Try again."

    template ~PYRO"""
    <div role="alert">
      <Pyro.Components.Icon :part="icon" name="alert" size={:lg} />
      <p :part="title">{title}</p>
      <p :if={message != nil} :part="message">{message}</p>
      <Pyro.Components.Button
        :if={handled?(:retry)}
        :part="retry"
        label={msg(:retry)}
        variant={:outline}
        icon="refresh"
        :on-click={emit(:retry)}
      />
    </div>
    """

    style ~CSS"""
    :host {
      display: grid;
      gap: --space(2);
      justify-items: center;
      padding: --space(8) --space(4);
      text-align: center;
    }

    [part~="icon"] {
      color: --color(danger, accent);
    }

    [part~="title"] {
      margin: 0;
      font-size: --font-size(heading_sm);
      font-weight: --font-weight(strong);
    }

    [part~="message"] {
      max-inline-size: --width(prose);
      margin: 0;
      color: --color(neutral, contrast_muted);
    }
    """

    messages do
      message :retry, "Try again", doc: "The button that loads again."
    end

    stories do
      story :default do
        props title: "The batches did not load", message: "The server did not answer."
        handles [:retry]
        part :retry
        text :title, "The batches did not load"
      end

      story :german do
        locale "de"
        props title: "Die Sude wurden nicht geladen"
        handles [:retry]
        text :retry, "Erneut versuchen"
      end
    end
  end
end
