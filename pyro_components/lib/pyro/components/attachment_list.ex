defmodule Pyro.Components.AttachmentList do
  @moduledoc "A list of files, each with its type, size and an optional Remove button."
  use Pyro.Component, design: "design.json"

  component :attachment_list do
    composite? true

    propagate [
      :color,
      :font_size,
      :font_weight,
      :line_height,
      :list_style,
      :text_align,
      :white_space
    ]

    description "A list of files, each with its type, size and an optional Remove button."

    guide """
    Name the list with `label`, and put one Attachment in it for each file,
    in order: slot entries in LiveView (`<:attachment :for={e <-
    @uploads.photos.entries} value={e.ref} name={e.client_name}
    size={e.client_size} />`), children in Solid. When you handle
    `remove`, each file has a Remove button that sends it with the file's
    value as `id`; remove the file, and the focus moves to the next Remove
    button. Without files the list shows `empty`, or "No files.".
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The name of the list, such as \"Chosen photos\"."

    prop :empty, :string, text?: true, doc: "The text of an empty list. \"No files.\" without it."

    event :remove,
      detail: [id: :string],
      doc: "The user removed a file. The detail holds its value as `id`."

    family do
      member Pyro.Components.Attachment, as: :attachment
      provide :removable, handled?(:remove)
    end

    keep_focus :list do
      focus :remove
    end

    template ~PYRO"""
    <div>
      <ul :part="list" aria-label={label} tabindex="-1">
        <:slot name="attachment" />
      </ul>
      <p :part="empty">{empty || msg(:empty)}</p>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="list"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="list"]:focus-visible {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: --border-width(strong);
    }

    /* The list shows when it has files; else the empty text. */
    [part~="list"]:not(:has(> *)) {
      display: none;
    }

    [part~="list"]:has(> *) + [part~="empty"] {
      display: none;
    }

    [part~="empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }
    """

    messages do
      message :empty, "No files.", doc: "The text of an empty list."
    end

    stories do
      story :default do
        props label: "Attachments"
        handles remove: {:drop, :attachment, :id}

        slots attachment: [
                {Pyro.Components.Attachment,
                 [
                   value: "1",
                   name: "recipe.pdf",
                   size: 482_133,
                   content_type: "application/pdf",
                   url: "#recipe"
                 ], []},
                {Pyro.Components.Attachment,
                 [value: "2", name: "gravity.csv", size: 640, content_type: "text/csv"], []},
                {Pyro.Components.Attachment, [value: "3", name: "label.png", size: 2_411_725], []}
              ]

        part :list
      end

      story :read_only do
        props label: "Attachments"

        slots attachment: [
                {Pyro.Components.Attachment, [value: "1", name: "recipe.pdf", size: 482_133], []}
              ]
      end

      story :empty do
        props label: "Attachments"
        text :empty, "No files."
      end

      story :german do
        locale "de"
        props label: "Anhänge"
        handles [:remove]

        slots attachment: [
                {Pyro.Components.Attachment, [value: "1", name: "rezept.pdf", size: 482_133], []}
              ]
      end
    end

    conformance do
      behavior "Remove sends remove" do
        story :default
        click part: :remove, in: {Pyro.Components.Attachment, "2"}
        emitted :remove, id: "2"
      end

      behavior "the focus moves to the next Remove button when the caller removes a file" do
        story :default
        focus part: :remove, in: {Pyro.Components.Attachment, "2"}
        press "Enter"
        emitted :remove, id: "2"
        focused part: :remove, in: {Pyro.Components.Attachment, "3"}
        press "Enter"
        emitted :remove, id: "3"
        focused part: :remove, in: {Pyro.Components.Attachment, "1"}
      end
    end
  end
end
