defmodule Pyro.Components.Attachment do
  @moduledoc "One file of an attachment list: an icon by type, the name, the size and Remove."
  use Pyro.Component, design: "design.json"

  component :attachment do
    member_of Pyro.Components.AttachmentList
    propagate [:color, :font_size, :font_weight, :text_align, :white_space]
    description "One file of an attachment list: an icon by type, the name, the size and Remove."

    guide """
    Put one attachment in an AttachmentList for each file, in order. Set
    `value` to the id of the file, which the list's `remove` sends, and
    `name` to its name; `size` (in bytes, shown in the locale's units),
    `content_type` and `url` are optional. The icon comes from the content
    type, or from the extension of the name. A file with a `url` is a link
    that opens in a new tab, and says so. When the list's caller handles
    `remove`, the file has a Remove button.
    """

    prop :value, :string,
      required?: true,
      doc: "The id of the file, which the list's `remove` sends."

    prop :name, :string, required?: true, doc: "The name of the file, such as \"recipe.pdf\"."
    prop :size, :integer, doc: "The size, in bytes."

    prop :content_type, :string,
      doc: "The content type, such as \"application/pdf\". It picks the icon."

    prop :url, :string,
      doc: "The address of the file. With it, the name is a link that opens in a new tab."

    from_parent :removable, :boolean, doc: "Whether the list's caller handles `remove`."

    event :remove,
      detail: [id: :string],
      from_parent?: true,
      doc: "The user removed the file; its value is the `id`."

    helper :icon_for do
      arg :content_type, {:optional, :string}
      arg :name, :string
      returns {:enum, [:image, :table, :package, :clipboard, :file]}
      doc "The icon of a file, from its content type or the extension of its name."

      examples [
        {["image/png", "hops.png"], :image},
        {[nil, "gravity.csv"], :table},
        {["application/zip", "batch.zip"], :package},
        {["application/pdf", "recipe.pdf"], :clipboard},
        {[nil, "notes"], :file}
      ]

      body do
        if starts_with?(media_type(content_type), "image/") or
             extension(name) in ["png", "jpg", "jpeg", "gif", "webp", "svg"],
           do: :image,
           else:
             if(
               contains?(media_type(content_type), "csv") or
                 contains?(media_type(content_type), "spreadsheet") or
                 extension(name) in ["csv", "xls", "xlsx", "ods"],
               do: :table,
               else:
                 if(
                   contains?(media_type(content_type), "zip") or
                     contains?(media_type(content_type), "compressed") or
                     extension(name) in ["zip", "gz", "tar", "7z"],
                   do: :package,
                   else:
                     if(
                       starts_with?(media_type(content_type), "text/") or
                         contains?(media_type(content_type), "pdf") or
                         contains?(media_type(content_type), "document") or
                         extension(name) in ["pdf", "txt", "md", "doc", "docx"],
                       do: :clipboard,
                       else: :file
                     )
                 )
             )
      end
    end

    # The content type in small letters, or empty.
    helper :media_type do
      arg :content_type, {:optional, :string}
      returns :string
      private? true
      body do: if(content_type != nil, do: downcase(content_type), else: "")
    end

    # The extension of a file's name in small letters, or the name without one.
    helper :extension do
      arg :name, :string
      returns :string
      private? true
      body do: after_last(downcase(name), ".")
    end

    template ~PYRO"""
    <li data-value={value}>
      <span :part="icon"><Pyro.Components.Icon name={icon_for(content_type, name)} /></span>
      <span :part="text">
        <a :if={url != nil} :part="link" href={url} target="_blank" rel="noopener noreferrer">
          {name}<span :sr-only>{" " <> msg(:new_tab)}</span>
        </a>
        <span :else :part="name">{name}</span>
        <span :if={size != nil} :part="size">{format(size, :bytes)}</span>
      </span>
      <Pyro.Components.IconButton
        :if={removable}
        :part="remove"
        icon="x"
        size={:sm}
        label={msg(:remove, name: name)}
        :on-click={emit(:remove, id: value)}
      />
    </li>
    """

    style ~CSS"""
    :host {
      display: flex;
      gap: --space(3);
      align-items: center;
      min-inline-size: 0;
      padding-block: --space(2);
      padding-inline: --space(3) --space(2);
      border: solid --border-width(control) --color(neutral, selected);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
    }

    [part~="icon"] {
      display: inline-flex;
      flex: none;
      align-items: center;
      justify-content: center;
      inline-size: --size(control);
      block-size: --size(control);
      border-radius: --radius(small);
      background-color: --color(primary, subtle);
      color: --color(primary, contrast);
    }

    [part~="text"] {
      display: flex;
      flex: 1;
      flex-direction: column;
      min-inline-size: 0;
    }

    [part~="link"], [part~="name"] {
      overflow: hidden;
      color: --color(neutral, contrast);
      font-size: --font-size(small);
      font-weight: --font-weight(medium);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="link"] {
      color: --color(primary, contrast);
      text-decoration: underline;
      text-underline-offset: 0.18em;
    }

    [part~="size"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
    }
    """

    messages do
      message :remove, "Remove {$name :string}", doc: "The name of the Remove button."
      message :new_tab, "(opens in a new tab)", doc: "The hidden text after the name of a link."
    end
  end
end
