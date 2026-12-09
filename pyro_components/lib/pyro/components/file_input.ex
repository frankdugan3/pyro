defmodule Pyro.Components.FileInput do
  @moduledoc "A drop zone with a button that chooses files."
  use Pyro.Component, design: "design.json"

  component :file_input do
    composite? true
    propagate [:color, :cursor, :font_size, :font_weight, :line_height, :text_align]
    description "A drop zone with a button that chooses files."

    guide """
    The zone takes files from the "Choose files" button or from a drop;
    list the chosen files with an AttachmentList. `accept` limits the
    types (`image/*`, `.pdf`), and shows them as a hint; a dropped file of
    another type is left out, and the zone says so. In LiveView, pass the
    upload: `<.file_input upload={@uploads.photos} label="Photos" />`
    makes the input Phoenix's `<.live_file_input>` and the zone its drop
    target, and LiveView does the rest (`accept` and `multiple` come from
    `allow_upload/3`). In Solid, the zone sends `change` with the `File`
    objects, which you keep.

    In a LiveView form, `field={@form[:photo]}` fills the id, the name and,
    once the user has used the field, its errors, as for the other inputs;
    pass `upload` as well for a LiveView upload.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the zone."
    prop :name, :string, doc: "The name of the input in a plain form."

    prop :upload, :upload,
      live_view: :upload,
      doc: "The LiveView upload, such as `@uploads.photos`. LiveView only."

    prop :accept, :string, doc: "The types it takes, such as \"image/*\" or \".pdf, .csv\"."
    prop :multiple, :boolean, default: false, doc: "When true, it takes several files."
    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the zone."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs a file. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the zone takes no files."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    slot :description, doc: "Help text under the label, such as the largest size."

    event :change,
      detail: [files: {:list, :file}],
      doc: "The user chose or dropped files (Solid)."

    controller "file_input.ts", emits: [:change]

    messages do
      message :drop, "Drop files here, or", doc: "The text before the button."
      message :choose, "Choose files", doc: "The button that opens the file dialog."
      message :allowed, "Allowed: {$types :string}", doc: "The hint of the types it takes."

      message :refused, "A file of another type was left out.",
        doc: "The text after a refused drop."
    end

    announce :refused
    field on: :control, frame: Pyro.Components.Field, describe: :browse
    form_field name: :name, errors: :errors

    template ~PYRO"""
    <div>
      <div
        :part="zone"
        :on-dragover={controller(:over)}
        :on-dragleave={controller(:out)}
        :on-drop={controller(:drop)}
      >
        <span :part="zone_icon" aria-hidden="true"><Pyro.Components.Icon name="upload" /></span>
        <span :part="prompt">{msg(:drop)}</span>
        <button
          type="button"
          :part="browse"
          :concept={control(:outline, nil, :sm)}
          disabled={disabled}
          :on-click={controller(:browse)}
        >
          {msg(:choose)}
        </button>
        <input
          :part="control"
          type="file"
          aria-labelledby={id_of(:control) <> "-label"}
          name={name}
          accept={accept}
          multiple={multiple}
          required={required}
          disabled={disabled}
          tabindex="-1"
          :sr-only
          :on-change={controller(:chosen)}
        />
        <span :if={accept != nil} :part="hint">{msg(:allowed, types: accept)}</span>
        <p :part="refused" hidden>{msg(:refused)}</p>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="zone"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
      justify-content: center;
      padding: --space(5) --space(4);
      border: dashed --border-width(strong) --color(neutral, accent);
      border-radius: --radius(control);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      text-align: center;
      transition: border-color --duration(fast) --easing(standard), background-color --duration(fast) --easing(standard);
    }

    [part~="zone"]:is([data-over]) {
      border-color: --color(primary, accent);
      background-color: --color(primary, subtle);
    }

    [part~="zone-icon"] {
      display: inline-flex;
      color: --color(primary, accent);
    }

    [part~="hint"] {
      flex-basis: 100%;
      font-size: --font-size(caption);
    }

    [part~="refused"] {
      flex-basis: 100%;
      margin: 0;
      color: --color(danger, contrast);
      font-weight: --font-weight(medium);
    }
    """

    stories do
      story :default do
        props label: "Photos", accept: "image/*", multiple: true
        handles [:change]
        part :zone
        text :hint, "Allowed: image/*"
      end

      story :single do
        props label: "Recipe", name: "recipe", required: true
        slots description: "A PDF of at most 5 MB."
        no_part :hint
      end

      story :disabled do
        props label: "Photos", disabled: true
      end

      story :german do
        locale "de"
        props label: "Fotos", accept: ".pdf, .csv"
        text :hint, "Erlaubt: .pdf, .csv"
      end
    end
  end
end
