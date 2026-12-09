defmodule Pyro.Components.Comments do
  @moduledoc "A thread of comments on a record, with a composer that mentions people."
  use Pyro.Component, design: "design.json"

  @comment {:map,
            [
              id: :string,
              author_name: :string,
              author_id: {:optional, :string},
              body: {:optional, :string},
              body_html: {:optional, :string},
              mentioned: {:optional, {:list, {:map, [id: :string, name: :string]}}},
              inserted_at: :string,
              edited: {:optional, :boolean},
              deleted: {:optional, :boolean},
              mine: {:optional, :boolean},
              reply_to: {:optional, :string},
              attachments:
                {:optional,
                 {:list,
                  {:map,
                   [
                     id: :string,
                     name: :string,
                     size: {:optional, :integer},
                     content_type: {:optional, :string},
                     url: {:optional, :string}
                   ]}}}
            ]}

  component :comments do
    propagate [
      :color,
      :font,
      :font_family,
      :font_size,
      :line_height,
      :list_style,
      :text_align,
      :white_space
    ]

    description "A thread of comments on a record, with a composer that mentions people."

    guide """
    The thread lists `comments`, oldest first: each has its author, the
    moment it was written (relative, the full date on hover), its body, and
    "edited" when it changed. A body is text, or HTML in `body_html` (the
    caller's Markdown, which the caller has sanitized: it goes into the
    page as it is). A deleted comment keeps its place and says so. A reply
    (`reply_to`, the author it answers) is indented. A comment's
    `attachments` (an id, a name, and an optional size, content type and
    url) show under its body as AttachmentBadges, links when they have a
    url.

    When someone handles `post`, the composer ends the thread: Post (or
    Ctrl+Enter) sends `post` with the body, the ids of the mentioned people
    and the id of the comment it replies to (empty for none), and clears
    the text. Typing `@` and a name sends `search` with the name, and lists
    the `people` whose name contains it (the caller may answer the search
    with them); Enter, Tab or a click puts `@Name` into the text and the
    person into `mentions`. An edit keeps the comment's `mentioned` people
    while their `@Name` stays.
    Reply on a comment makes the next post a reply to it. A comment of the
    user (`mine`) has Edit (when someone handles `edit`: its text goes into
    the composer, and Save sends `edit`) and Delete (`delete`). Escape
    leaves a reply or an edit.

    When someone handles `attach`, the composer has a file button ("Attach
    files"), which opens the browser's file dialog; files dropped on the
    composer or pasted into its text come too. Each choice sends `attach`
    with the `File` objects (Solid): the caller uploads them, and lists
    them in `pending_files` (an id, a name, an optional size and content
    type, and a `status`: `uploading`, `ready` or `failed`), which show
    under the text with their state. With `remove_file` handled, each has
    a Remove button that sends its id. Post sends the ids of the `ready`
    files in `files`; while a file uploads, Post waits and says so. The
    caller clears `pending_files` after the post. An edit takes no files.

    `typing` names who else is writing ("Ana is typing…"), and `busy` marks
    the thread while it loads.
    """

    controller "comments.ts",
      props: [:people, :comments, :pending_files],
      emits: [:post, :edit, :delete, :search, :attach]

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the thread."

    collection :comments do
      doc "The comments, oldest first."
      shape @comment
      whole true
    end

    prop :people, {:list, {:map, [id: :string, name: :string]}},
      default: [],
      doc: "The people that a comment may mention: `id` and `name`."

    prop :typing, :string, text?: true, doc: "Who else is writing, such as \"Ana is typing…\"."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, a bar shows that the thread loads. The comments stay."

    prop :pending_files,
         {:list,
          {:map,
           [
             id: :string,
             name: :string,
             size: {:optional, :integer},
             content_type: {:optional, :string},
             status: {:enum, [:uploading, :ready, :failed]}
           ]}},
         default: [],
         doc:
           "The files that the next post takes, which the caller uploads after `attach`: `id`, `name`, `size`, `content_type` and `status` (`uploading`, `ready`, `failed`)."

    event :post,
      detail: [
        body: :string,
        mentions: {:list, :string},
        reply_to: :string,
        files: {:list, :string}
      ],
      doc:
        "The user posted a comment: its body, the mentioned ids, the comment it answers, and the ids of the `ready` pending files."

    event :attach,
      detail: [files: {:list, :file}],
      doc:
        "The user chose, dropped or pasted files for the next post (Solid): the caller uploads them."

    event :remove_file,
      detail: [id: :string],
      doc: "The user removed a pending file from the next post."

    event :edit,
      detail: [id: :string, body: :string, mentions: {:list, :string}],
      doc: "The user changed the body of their comment."

    event :delete, detail: [id: :string], doc: "The user deleted their comment."

    event :search,
      detail: [query: :string],
      doc: "The user typed `@` and a name: the caller may give the matching `people`."

    messages do
      message :empty, "No comments yet.", doc: "The text of a thread without comments."
      message :edited, "edited", doc: "After the time of a comment that changed."
      message :deleted, "This comment was deleted.", doc: "The text of a deleted comment."
      message :reply, "Reply", doc: "The button that answers a comment."
      message :edit, "Edit", doc: "The button that changes the user's own comment."
      message :delete, "Delete", doc: "The button that deletes the user's own comment."
      message :new_comment, "Comment", doc: "The label of the composer."

      message :placeholder, "Write a comment. Type @ to mention someone.",
        doc: "The placeholder of the composer."

      message :post, "Post", doc: "The button that posts the comment."
      message :save, "Save", doc: "The button that saves an edited comment."
      message :cancel, "Cancel", doc: "The button that leaves a reply or an edit."
      message :replying, "Replying to", doc: "Before the name of the author a reply answers."
      message :editing, "Editing your comment", doc: "Above the composer while it edits."
      message :people, "People", doc: "The accessible name of the list of people to mention."
      message :attachments, "Attachments", doc: "The accessible name of a comment's files."
      message :attach, "Attach files", doc: "The name of the composer's file button."
      message :pending, "Files to post", doc: "The accessible name of the files of the next post."
      message :uploading, "Uploading…", doc: "After a file of the next post that uploads."
      message :failed, "Upload failed", doc: "After a file of the next post that did not upload."

      message :remove_file, "Remove {$name :string}",
        doc: "The name of a pending file's Remove button."

      message :waiting, "Wait until the files are uploaded.",
        doc: "Said when the user posts while a file uploads."
    end

    keep_focus :pending do
      focus :remove_file
      fallback :attach
    end

    template ~PYRO"""
    <section aria-label={label}>
      <ol :if={Enum.count(comments) > 0} :part="thread">
        <li
          :for={c <- comments}
          :key={c.id}
          :part="comment"
          data-comment={c.id}
          data-author={c.author_name}
          data-reply={c.reply_to != nil and "true"}
          data-deleted={c.deleted == true and "true"}
        >
          <div :part="head">
            <Pyro.Components.Avatar name={c.author_name} user_id={c.author_id} size={:sm} decorative />
            <span :part="author">{c.author_name}</span>
            <span :part="when"><Pyro.Components.Time
              id={id_of(:when) <> "-" <> c.id}
              value={c.inserted_at}
            /></span>
            <span :if={c.edited == true and c.deleted != true} :part="edited">{msg(:edited)}</span>
          </div>
          <p :if={c.deleted != true and c.body_html == nil} :part="body">{c.body}</p>
          <div
            :if={c.deleted != true and c.body_html != nil}
            :part="body_html"
            :concept={rich_text()}
            data-html={c.id}
          >
          </div>
          <ul
            :if={c.deleted != true and not Enum.empty?(c.attachments || [])}
            :part="attachments"
            aria-label={msg(:attachments)}
          >
            <li :for={file <- c.attachments || []} :key={file.id} :part="attachment">
              <Pyro.Components.AttachmentBadge
                name={file.name}
                size={file.size}
                content_type={file.content_type}
                url={file.url}
              />
            </li>
          </ul>
          <p :if={c.deleted == true} :part="deleted">{msg(:deleted)}</p>
          <div :if={c.deleted != true} :part="actions">
            <button
              :if={handled?(:post)}
              :part="reply"
              :concept={control(:ghost, nil, :sm)}
              type="button"
              :on-click={controller(:reply)}
            >
              {msg(:reply)}
            </button>
            <button
              :if={c.mine == true and handled?(:edit)}
              :part="edit"
              :concept={control(:ghost, nil, :sm)}
              type="button"
              :on-click={controller(:start_edit)}
            >
              {msg(:edit)}
            </button>
            <button
              :if={c.mine == true and handled?(:delete)}
              :part="delete"
              :concept={control(:ghost, :destroy, :sm)}
              type="button"
              :on-click={controller(:remove)}
            >
              {msg(:delete)}
            </button>
          </div>
        </li>
      </ol>
      <p :if={Enum.count(comments) == 0 and not busy} :part="empty">{msg(:empty)}</p>
      <p :part="typing" aria-live="polite">{typing || ""}</p>
      <div
        :if={handled?(:post)}
        :part="composer"
        :on-dragover={controller(:over)}
        :on-dragleave={controller(:out)}
        :on-drop={controller(:dropped)}
      >
        <p :part="replying" hidden>
          <span :part="replying_label">{msg(:replying)}</span>
          <span :part="replying_name"></span>
        </p>
        <p :part="editing" hidden>{msg(:editing)}</p>
        <label :part="composer_label" for={id_of(:input)}>{msg(:new_comment)}</label>
        <textarea
          :part="input"
          :concept={field(:standard, nil, :md)}
          id={id_of(:input)}
          rows="3"
          placeholder={msg(:placeholder)}
          aria-autocomplete="list"
          aria-controls={id_of(:people)}
          :on-input={controller(:typed)}
          :on-keydown={controller(:key)}
          :on-paste={controller(:pasted)}
        ></textarea>
        <ul :part="people" id={id_of(:people)} role="listbox" aria-label={msg(:people)} hidden>
          <li
            :for={person <- people}
            :key={person.id}
            :part="person"
            role="option"
            aria-selected="false"
            data-person={person.id}
            data-name={person.name}
            hidden
            :on-mousedown={controller(:pick)}
          >
            {person.name}
          </li>
        </ul>
        <ul :if={not Enum.empty?(pending_files)} :part="pending" aria-label={msg(:pending)}>
          <li
            :for={file <- pending_files}
            :key={file.id}
            :part="pending_file"
            data-value={file.id}
            data-status={file.status}
          >
            <Pyro.Components.AttachmentBadge
              name={file.name}
              size={file.size}
              content_type={file.content_type}
            />
            <span :if={file.status == :uploading} :part="file_status">{msg(:uploading)}</span>
            <span :if={file.status == :failed} :part="file_failed">{msg(:failed)}</span>
            <Pyro.Components.IconButton
              :if={handled?(:remove_file)}
              :part="remove_file"
              icon="x"
              size={:sm}
              label={msg(:remove_file, name: file.name)}
              :on-click={emit(:remove_file, id: file.id)}
            />
          </li>
        </ul>
        <p :part="notice" aria-live="polite"><span :part="waiting" hidden>{msg(:waiting)}</span></p>
        <div :part="buttons">
          <span :if={handled?(:attach)} :part="files">
            <button
              :part="attach"
              :concept={control(:ghost, nil, :sm)}
              type="button"
              title={msg(:attach)}
              :on-click={controller(:browse)}
            >
              <span :part="attach_icon" aria-hidden="true"><Pyro.Components.Icon
                name="paperclip"
                size={:sm}
              /></span>
              <span :sr-only>{msg(:attach)}</span>
            </button>
            <input
              :part="file_input"
              type="file"
              multiple
              tabindex="-1"
              hidden
              :on-change={controller(:chosen)}
            />
          </span>
          <span :part="leave" hidden>
            <button
              :part="cancel"
              :concept={control(:ghost, nil, :sm)}
              type="button"
              :on-click={controller(:cancel)}
            >
              {msg(:cancel)}
            </button>
          </span>
          <button
            :part="send"
            :concept={control(:solid, :confirm, :sm)}
            type="button"
            :on-click={controller(:send)}
          >
            <span :part="send_post">{msg(:post)}</span>
            <span :part="send_save" hidden>{msg(:save)}</span>
          </button>
        </div>
      </div>
    </section>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(3);
    }

    :host([data-busy]) [part~="thread"] {
      opacity: 0.6;
    }

    [part~="thread"] {
      display: flex;
      flex-direction: column;
      gap: --space(3);
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="comment"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
    }

    [part~="comment"]:is([data-reply]) {
      padding-inline-start: --space(4);
      border-inline-start: solid --border-width(strong) --color(neutral, muted);
    }

    [part~="head"] {
      display: flex;
      gap: --space(2);
      align-items: center;
    }

    [part~="author"] {
      font-weight: --font-weight(strong);
    }

    [part~="when"], [part~="edited"], [part~="deleted"], [part~="empty"], [part~="typing"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
    }

    [part~="body"], [part~="deleted"], [part~="empty"], [part~="typing"], [part~="replying"], [part~="editing"] {
      margin: 0;
    }

    [part~="body"] {
      overflow-wrap: anywhere;
      white-space: pre-wrap;
    }

    [part~="body-html"] {
      overflow-wrap: anywhere;
    }

    [part~="deleted"] {
      font-style: italic;
    }

    [part~="attachments"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(1) --space(3);
      margin: 0;
      padding: 0;
      list-style: none;
    }

    /* The live region stays in the page (so a change is announced), and
       takes no room while nobody is typing. */
    [part~="typing"]:empty {
      display: none;
    }

    [part~="actions"], [part~="buttons"] {
      display: flex;
      gap: --space(1);
    }

    [part~="buttons"] {
      justify-content: flex-end;
    }

    [part~="composer"] {
      position: relative;
      display: flex;
      flex-direction: column;
      gap: --space(1);
    }

    [part~="composer-label"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="replying"], [part~="editing"] {
      color: --color(primary, contrast);
      font-size: --font-size(small);
    }

    [part~="input"] {
      padding-block: --space(1);
      font-family: inherit;
      resize: vertical;
    }

    [part~="people"] {
      display: flex;
      flex-direction: column;
      max-block-size: 12rem;
      margin: 0;
      padding: --space(1);
      overflow: auto;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      box-shadow: --shadow(floating);
      list-style: none;
    }

    [part~="person"] {
      padding: --space(1) --space(2);
      border-radius: --radius(small);
      cursor: pointer;
    }

    [part~="person"]:is([aria-selected="true"]), [part~="person"]:hover {
      background-color: --color(primary, subtle);
    }

    /* Files over the composer: it takes a drop. */
    [part~="composer"]:is([data-over]) {
      border-radius: --radius(control);
      outline: dashed --border-width(strong) --color(primary, accent);
      outline-offset: --space(1);
    }

    [part~="pending"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(1) --space(3);
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="pending-file"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      min-inline-size: 0;
      max-inline-size: 100%;
    }

    [part~="file-status"], [part~="file-failed"] {
      font-size: --font-size(caption);
    }

    [part~="file-status"] {
      color: --color(neutral, contrast_muted);
    }

    [part~="file-failed"] {
      color: --color(danger, contrast);
      font-weight: --font-weight(medium);
    }

    [part~="notice"] {
      margin: 0;
      color: --color(warning, contrast);
      font-size: --font-size(small);
    }

    [part~="notice"]:not(:has(:not([hidden]))) {
      display: none;
    }

    [part~="files"] {
      display: inline-flex;
      margin-inline-end: auto;
    }

    [part~="attach-icon"] {
      display: inline-flex;
    }

    [part~="people"]:is([hidden]), [part~="person"]:is([hidden]), [part~="replying"]:is([hidden]), [part~="editing"]:is([hidden]), [part~="leave"]:is([hidden]), [part~="send-post"]:is([hidden]), [part~="send-save"]:is([hidden]), [part~="files"]:is([hidden]), [part~="waiting"]:is([hidden]) {
      display: none;
    }
    """

    stories do
      story :default do
        description "A thread with a reply, an edited comment, a deleted one, and the composer."

        props label: "Comments on B-2026-040",
              comments: [
                %{
                  id: "c1",
                  author_name: "Ana Lima",
                  author_id: "u1",
                  body: "Dry hop **tomorrow**?",
                  body_html: "<p>Dry hop <strong>tomorrow</strong>?</p>",
                  inserted_at: "2026-11-12T08:15:00Z",
                  attachments: [
                    %{
                      id: "f1",
                      name: "hop-schedule.pdf",
                      size: 48_213,
                      content_type: "application/pdf",
                      url: "/files/hop-schedule.pdf"
                    },
                    %{id: "f2", name: "gravity.png", size: 210_400}
                  ]
                },
                %{
                  id: "c2",
                  author_name: "Ben Ito",
                  author_id: "u2",
                  body: "@Ana Lima yes, at nine.",
                  inserted_at: "2026-11-12T09:00:00Z",
                  edited: true,
                  mine: true,
                  reply_to: "Ana Lima"
                },
                %{
                  id: "c3",
                  author_name: "Cleo Park",
                  inserted_at: "2026-11-12T10:00:00Z",
                  deleted: true
                }
              ],
              people: [%{id: "u1", name: "Ana Lima"}, %{id: "u2", name: "Ben Ito"}]

        handles [:post, :edit, :delete, :search]
        part :thread
        part :composer
        part :edited
        part :deleted
        part :edit
        part :body_html
        part :attachments
        no_part :empty
        no_part :attach
        no_part :pending
      end

      story :files do
        description "The composer with a file button and three files for the next post: ready, uploading and failed."

        props label: "Comments on B-2026-040",
              pending_files: [
                %{
                  id: "b1",
                  name: "gravity.csv",
                  size: 640,
                  content_type: "text/csv",
                  status: :ready
                },
                %{id: "b2", name: "krausen.jpg", size: 2_411_725, status: :uploading},
                %{id: "b3", name: "notes.pdf", size: 48_213, status: :failed}
              ]

        handles [:post, :attach, :remove_file]
        part :attach
        part :pending
        part :remove_file
        text :file_status, "Uploading…"
        text :file_failed, "Upload failed"
      end

      story :empty do
        description "No comments yet; nobody handles post, so there is no composer."
        props label: "Comments"
        part :empty
        no_part :thread
        no_part :composer
      end

      story :typing do
        props label: "Comments", typing: "Ana is typing…"
        handles [:post]
        text :typing, "Ana is typing…"
      end

      story :german do
        locale "de"
        props label: "Kommentare"
        handles [:post]
        text :empty, "Noch keine Kommentare."
      end

      story :german_files do
        locale "de"

        props label: "Kommentare",
              pending_files: [%{id: "b1", name: "maische.csv", size: 640, status: :uploading}]

        handles [:post, :attach]
        text :file_status, "Wird hochgeladen…"
        no_part :remove_file
      end
    end

    conformance do
      behavior "Post sends the body and clears it" do
        story :typing
        focus part: :input
        press "H"
        press "i"
        click part: :send
        emitted :post, body: "Hi", mentions: [], reply_to: "", files: []
      end

      behavior "a mention lists the people and puts the person into mentions" do
        story :default
        focus part: :input
        press "@"
        press "B"
        click text: "Ben Ito"
        click part: :send
        emitted :post, body: "@Ben Ito", mentions: ["u2"], reply_to: "", files: []
      end

      behavior "Post waits for the uploads, then sends the ids of the ready files" do
        story :files
        focus part: :input
        press "H"
        press "i"
        click part: :send
        not_emitted :post
        visible part: :waiting

        set_props pending_files: [
                    %{id: "b1", name: "gravity.csv", size: 640, status: :ready},
                    %{id: "b3", name: "notes.pdf", size: 48_213, status: :failed}
                  ]

        not_visible part: :file_status
        not_visible part: :waiting
        click part: :send
        emitted :post, body: "Hi", mentions: [], reply_to: "", files: ["b1"]
        not_visible part: :waiting
      end

      behavior "Remove sends the id of the pending file" do
        story :files
        click part: :remove_file
        emitted :remove_file, id: "b1"
      end

      behavior "the file button is a named button" do
        story :files
        attrs part: :attach, type: "button", title: "Attach files"
      end

      behavior "a mention sends the name to search" do
        story :default
        focus part: :input
        press "@"
        press "B"
        emitted :search, query: "B"
      end

      behavior "Delete sends the id of the user's comment" do
        story :default
        click part: :delete
        emitted :delete, id: "c2"
      end
    end
  end
end
