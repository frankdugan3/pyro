defmodule Pyro.Components.Notifications do
  @moduledoc "The user's notifications: a button with the unread count and a panel that lists them."
  use Pyro.Component, design: "design.json"

  @notification {:map,
                 [
                   id: :string,
                   text: :string,
                   at: :string,
                   href: {:optional, :string},
                   read: {:optional, :boolean}
                 ]}

  component :notifications do
    composite? true

    propagate [
      :color,
      :cursor,
      :font,
      :font_size,
      :font_weight,
      :line_height,
      :list_style,
      :text_align,
      :white_space
    ]

    description "The user's notifications: a button with the unread count and a panel that lists them."

    guide """
    The button shows how many `notifications` are unread (`read` is not
    true) and opens a native popover that lists them, newest first: each
    has its text and its moment (relative, the full date on hover). A press
    on a notification sends `read` with its id and closes the panel; with
    an `href` it also follows the link. When someone handles `read_all`,
    Mark all read sends it.

    `busy` marks the list while it loads.
    """

    collection :notifications do
      doc "The notifications, newest first: `id`, `text`, `at`, `href` and `read`."
      shape @notification
      whole true
    end

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the list shows that it loads. The notifications stay."

    event :read, detail: [id: :string], doc: "The user opened a notification."
    event :read_all, detail: [], doc: "The user marked all notifications as read."

    controller "notifications.ts", emits: [:read, :read_all]

    template ~PYRO"""
    <span>
      <button
        :part="trigger"
        :concept={control(:ghost, nil, :sm)}
        type="button"
        popovertarget={id_of(:panel)}
        aria-haspopup="dialog"
        title={msg(:notifications)}
      >
        <Pyro.Components.Icon name="inbox" size={:sm} />
        <span :sr-only>{msg(:notifications)}</span>
        <span :if={Enum.count(Enum.filter(notifications, &(&1.read != true))) > 0} :part="count">
          {Enum.count(Enum.filter(notifications, &(&1.read != true)))}
          <span :sr-only>{" " <> msg(:unread)}</span>
        </span>
      </button>
      <div
        :part="panel"
        id={id_of(:panel)}
        popover="auto"
        role="dialog"
        aria-label={msg(:notifications)}
      >
        <div :part="top">
          <h2 :part="heading">{msg(:notifications)}</h2>
          <button
            :if={handled?(:read_all) and
              Enum.count(Enum.filter(notifications, &(&1.read != true))) > 0}
            :part="read_all"
            :concept={control(:ghost, nil, :sm)}
            type="button"
            :on-click={controller(:read_all)}
          >
            {msg(:read_all)}
          </button>
        </div>
        <ul :if={Enum.count(notifications) > 0} :part="list">
          <li
            :for={n <- notifications}
            :key={n.id}
            :part="item"
            data-notification={n.id}
            data-read={n.read == true and "true"}
          >
            <a :if={n.href != nil} :part="open" href={n.href} :on-click={controller(:open)}>
              <span :part="text">{n.text}</span>
              <span :part="at"><Pyro.Components.Time id={id_of(:at) <> "-" <> n.id} value={n.at} /></span>
            </a>
            <button :else :part="open" type="button" :on-click={controller(:open)}>
              <span :part="text">{n.text}</span>
              <span :part="at"><Pyro.Components.Time id={id_of(:at) <> "-" <> n.id} value={n.at} /></span>
            </button>
          </li>
        </ul>
        <p :if={Enum.count(notifications) == 0 and not busy} :part="empty">{msg(:empty)}</p>
      </div>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
    }

    [part~="count"] {
      min-inline-size: --size(icon_sm);
      padding-inline: --space(1);
      border-radius: --radius(pill);
      background-color: --color(danger, contrast);
      color: --color(danger, surface);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      text-align: center;
    }

    /* The panel sits under the button, its implicit anchor. */
    [part~="panel"] {
      inset: auto;
      position-area: block-end span-inline-start;
      position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline;
      flex-direction: column;
      gap: --space(2);
      inline-size: min(--size(popover), calc(100vw - --space(4)));
      max-block-size: calc(100vh - --space(8));
      margin: --space(1) 0;
      padding: --space(3);
      overflow: auto;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
    }

    [part~="panel"]:popover-open {
      display: flex;
    }

    :host([data-busy]) [part~="list"] {
      opacity: 0.6;
    }

    [part~="top"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      justify-content: space-between;
    }

    [part~="heading"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      letter-spacing: 0.06em;
      text-transform: uppercase;
    }

    [part~="list"] {
      display: flex;
      flex-direction: column;
      gap: 1px;
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="open"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
      inline-size: 100%;
      padding: --space(2);
      border: 0;
      border-radius: --radius(small);
      outline: none;
      background-color: transparent;
      color: --color(neutral, contrast);
      font: inherit;
      font-size: --font-size(small);
      text-align: start;
      text-decoration: none;
      cursor: pointer;
    }

    [part~="open"]:hover, [part~="open"]:focus-visible {
      background-color: --color(neutral, hover);
    }

    [part~="open"]:focus-visible {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: calc(-1 * --border-width(strong));
    }

    [part~="item"]:is([data-read]) {
      color: --color(neutral, contrast_muted);
    }

    [part~="item"]:not([data-read]) [part~="text"] {
      font-weight: --font-weight(strong);
    }

    [part~="at"], [part~="empty"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
    }

    [part~="empty"] {
      margin: 0;
    }
    """

    messages do
      message :notifications, "Notifications", doc: "The name of the button and of the panel."

      message :unread, "unread",
        doc: "After the count of unread notifications, for screen readers."

      message :read_all, "Mark all read", doc: "The button that marks all notifications as read."
      message :empty, "No notifications.", doc: "The text of an empty list."
    end

    stories do
      story :default do
        description "Two unread notifications, one with a link, and a read one."

        props notifications: [
                %{
                  id: "n1",
                  text: "Ben Ito mentioned you: dry hop tomorrow?",
                  at: "2026-11-12T09:00:00Z",
                  href: "#batch"
                },
                %{id: "n2", text: "You brew B-2026-041.", at: "2026-11-12T08:00:00Z"},
                %{id: "n3", text: "You brew B-2026-040.", at: "2026-11-10T08:00:00Z", read: true}
              ]

        handles [:read, :read_all]
        part :trigger
        part :list
        text :count, "2 unread"
        no_part :empty
      end

      story :empty do
        description "Nothing to read: no count and no Mark all read."
        handles [:read, :read_all]
        part :empty
        no_part :count
        no_part :read_all
      end

      story :german do
        locale "de"

        props notifications: [
                %{id: "n1", text: "Du braust B-2026-041.", at: "2026-11-12T08:00:00Z"}
              ]

        handles [:read, :read_all]
        text :read_all, "Alle als gelesen markieren"
      end
    end

    conformance do
      behavior "a notification sends read and closes the panel" do
        story :default
        click part: :trigger
        open part: :panel
        click text: "You brew B-2026-041."
        emitted :read, id: "n2"
        closed part: :panel
      end

      behavior "Mark all read sends read_all" do
        story :default
        click part: :trigger
        click part: :read_all
        emitted :read_all
      end
    end
  end
end
