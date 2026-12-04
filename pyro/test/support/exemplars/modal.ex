defmodule Pyro.Exemplars.Modal do
  @moduledoc false
  # `modal`: the caller's `open` shows the `<dialog>` part with
  # `showModal()`; Escape and a press on the backdrop send `dismiss` with
  # their reason, and the close button sends its own. The focus is native:
  # the `autofocus` element takes it.
  use Pyro.Component, design: "../design.json"

  component :ex_modal do
    composite? true
    description "A modal dialog."
    guide "An exemplar of `modal`."

    prop :open, :boolean, default: false, doc: "Whether the dialog shows; the caller owns it."
    prop :title, :string, required?: true, doc: "The heading, and the dialog's name."
    slot :inner_block, doc: "The content."

    event :dismiss,
      detail: [reason: {:enum, [:close, :escape, :outside]}],
      doc: "The user asked to close the dialog. Set `open` to false."

    modal on: :panel, open: :open, dismiss: :dismiss

    template ~PYRO"""
    <div>
      <dialog :part="panel" aria-labelledby={id_of(:heading)}>
        <h2 :part="heading" id={id_of(:heading)}>{title}</h2>
        <button type="button" :part="close" autofocus :on-click={emit(:dismiss, reason: :close)}>Close</button>
        <:slot />
      </dialog>
    </div>
    """

    stories do
      story :default do
        props title: "Rename"
        slots inner_block: "Content"
        part :panel
        text :heading, "Rename"
      end

      story :open do
        props title: "Rename", open: true
        slots inner_block: "Content"
        part :panel
      end
    end
  end
end
