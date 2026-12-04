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
              reply_to: {:optional, :string}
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
    (`reply_to`, the author it answers) is indented.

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

    `typing` names who else is writing ("Ana is typing…"), and `busy` marks
    the thread while it loads.
    """

    controller "comments.ts", props: [:people, :comments], emits: [:post, :edit, :delete, :search]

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

    event :post,
      detail: [body: :string, mentions: {:list, :string}, reply_to: :string],
      doc: "The user posted a comment: its body, the mentioned ids, and the comment it answers."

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
      <p :if={typing != nil} :part="typing" aria-live="polite">{typing}</p>
      <div :if={handled?(:post)} :part="composer">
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
        <div :part="buttons">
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

    [part~="people"]:is([hidden]), [part~="person"]:is([hidden]), [part~="replying"]:is([hidden]), [part~="editing"]:is([hidden]), [part~="leave"]:is([hidden]), [part~="send-post"]:is([hidden]), [part~="send-save"]:is([hidden]) {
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
                  inserted_at: "2026-11-12T08:15:00Z"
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
        no_part :empty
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
    end

    conformance do
      behavior "Post sends the body and clears it" do
        story :typing
        focus part: :input
        press "H"
        press "i"
        click part: :send
        emitted :post, body: "Hi", mentions: [], reply_to: ""
      end

      behavior "a mention lists the people and puts the person into mentions" do
        story :default
        focus part: :input
        press "@"
        press "B"
        click text: "Ben Ito"
        click part: :send
        emitted :post, body: "@Ben Ito", mentions: ["u2"], reply_to: ""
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
