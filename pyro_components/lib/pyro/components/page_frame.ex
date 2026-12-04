defmodule Pyro.Components.PageFrame do
  @moduledoc "The column of a page: its header, the tabs of its views, and the open view."
  use Pyro.Component, design: "design.json"

  component :page_frame do
    description "The column of a page: its header, the tabs of its views, and the open view."

    guide """
    Put the page header, the tabs and the open view in the default slot.
    `width` says what the page holds: full fills the content area, and
    record, form and prose are narrower and centered. Change the widths
    with the custom properties, not with a style on the frame. The parts of
    the page stack in a column with the design's gap between them, so do
    not add margins between them.
    """

    prop :width, {:enum, [:full, :record, :form, :prose]},
      default: :full,
      reflect?: true,
      doc: "The width of the page, by what it holds."

    slot :inner_block, doc: "The header, the tabs and the open view of the page."

    custom_property :record_width, :length do
      description "The maximum width of a page that shows one record."
      guide "Keep it wide enough for two columns of a form."
      themeable? true
    end

    custom_property :form_width, :length do
      description "The maximum width of a page that shows a form."
      guide "It defaults to the design's `page_form` width, so the lines of a form stay short."
      themeable? true
    end

    custom_property :prose_width, :length do
      description "The maximum width of a page that shows reading text."
      guide "It defaults to the design's `prose` width, a readable measure."
      themeable? true
    end

    template ~PYRO"""
    <div><:slot /></div>
    """

    style ~CSS"""
    /* The parts of the page are a column with a gap, so a page never
       spaces its header, tabs, filter bar, toolbar and view by hand. */
    :host {
      --_record-width: --default(record-width, --width(page_record));
      --_form-width: --default(form-width, --width(page_form));
      --_prose-width: --default(prose-width, --width(prose));
      display: flex;
      flex-direction: column;
      gap: --space(4);
      inline-size: 100%;
      min-inline-size: 0;
      margin-inline: auto;
    }

    :host([data-width="record"]) {
      max-inline-size: var(--_record-width);
    }

    :host([data-width="form"]) {
      max-inline-size: var(--_form-width);
    }

    :host([data-width="prose"]) {
      max-inline-size: var(--_prose-width);
    }
    """

    stories do
      story :default do
        slots inner_block: {:lorem, 24}
        root tag: :div, attrs: [data_width: "full"]
      end

      story :form do
        props width: :form
        slots inner_block: {:lorem, 24}
        root attrs: [data_width: "form"]
      end
    end
  end
end
