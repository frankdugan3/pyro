defmodule Pyro.Components.AttachmentBadge do
  @moduledoc "A file in a line of text: an icon by type, the name, the size, and a link."
  use Pyro.Component, design: "design.json"

  component :attachment_badge do
    propagate [:color, :font_size, :font_weight, :line_height]
    description "A file in a line of text: an icon by type, the name, the size, and a link."

    guide """
    Use an attachment badge for a file inside a value or a sentence, such
    as the certificate of a delivery in a table cell; an AttachmentList
    holds the files of a record. Set `name`; `size` (in bytes, shown in the
    locale's units), `content_type` and `url` are optional. The icon comes
    from the content type, or from the extension of the name, as an
    Attachment's does. With a `url` the badge is a link that opens the file
    in a new tab and says so; with `download` too, the link downloads it.
    """

    prop :name, :string, required?: true, doc: "The name of the file, such as \"recipe.pdf\"."
    prop :size, :integer, doc: "The size, in bytes."

    prop :content_type, :string,
      doc: "The content type, such as \"application/pdf\". It picks the icon."

    prop :url, :string, doc: "The address of the file. With it, the badge is a link."

    prop :download, :boolean,
      default: false,
      doc: "When true, the link downloads the file instead of opening it."

    template ~PYRO"""
    <span>
      <a
        :if={url != nil}
        :part="link"
        href={url}
        download={if download, do: name, else: nil}
        target={if download, do: nil, else: "_blank"}
        rel={if download, do: nil, else: "noopener noreferrer"}
      >
        <.content />
        <span :if={not download} :sr-only>{" " <> msg(:new_tab)}</span>
        <span :else :sr-only>{" " <> msg(:download)}</span>
      </a>
      <span :else :part="file"><.content /></span>
    </span>
    """

    fragment :content,
             ~PYRO"""
             <span :part="icon" aria-hidden="true">
               <Pyro.Components.Icon
                 name={Pyro.Components.Attachment.icon_for(content_type, name)}
                 size={:sm}
               />
             </span>
             <span :part="name">{name}</span>
             <span :if={size != nil} :part="size">{format(size, :bytes)}</span>
             """

    style ~CSS"""
    :host {
      display: inline-flex;
      vertical-align: middle;
      max-inline-size: 100%;
    }

    [part~="link"], [part~="file"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      min-inline-size: 0;
      max-inline-size: 100%;
      padding-block: calc(--space(1) / 2);
      padding-inline: --space(1) --space(2);
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(pill);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      font-size: --font-size(small);
      line-height: 1.25;
    }

    [part~="link"] {
      color: --color(primary, contrast);
      text-decoration: none;

      &:hover {
        border-color: --color(primary, accent);
        background-color: --color(primary, subtle);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: 2px;
      }
    }

    [part~="icon"] {
      display: inline-flex;
      flex: none;
    }

    [part~="name"] {
      min-inline-size: 0;
      overflow: hidden;
      font-weight: --font-weight(medium);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="link"] [part~="name"] {
      text-decoration: underline;
      text-underline-offset: 0.18em;
    }

    [part~="size"] {
      flex: none;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
    }
    """

    messages do
      message :new_tab, "(opens in a new tab)", doc: "The hidden text after the name of a link."
      message :download, "(downloads the file)", doc: "The hidden text after a download link."
    end

    stories do
      story :default do
        props name: "certificate.pdf",
              size: 182_000,
              content_type: "application/pdf",
              url: "/files/certificate.pdf"

        part :link
        part :icon
        text :name, "certificate.pdf"
        text :size, "178 KB"
      end

      story :download do
        props name: "gravity.csv", size: 2048, url: "/files/gravity.csv", download: true
        part :link
        text :name, "gravity.csv"
      end

      story :no_link do
        props name: "notes.txt"
        part :file
        no_part :link
        no_part :size
      end

      story :german do
        locale "de"
        props name: "Zertifikat.pdf", size: 2_400_000, url: "/files/zertifikat.pdf"
        text :size, "2,3 MB"
      end
    end
  end
end
