defmodule Pyro.Components.AccountMenu do
  @moduledoc "The user's account in the page header: who is signed in, their settings and the account's actions, in one panel."
  use Pyro.Component, design: "design.json"

  component :account_menu do
    propagate [:color, :cursor, :font_size, :font_weight, :line_height]

    description "The user's account in the page header: who is signed in, their settings and the account's actions, in one panel."

    guide """
    Put one at the end of the page header, for the user who is signed in.
    The button shows the user's avatar and name; it opens a panel with the
    user (the name, and the `detail` slot, such as the role), the settings
    (the default slot, such as `<Preferences inline shortcuts />`) and the
    account's actions (the `actions` slot, such as a Sign out link).

    The panel is a non-modal dialog (a native popover), not a menu: it holds
    form controls, which a `role="menu"` may not. Tab moves through it,
    Escape and a press outside close it, and the focus goes back to the
    button. Use a Menu when the panel would hold only actions.

    The button's accessible name is "Account: " and the name, so it
    contains the name that it shows; the panel's is `label`, the same by
    default. On a phone the button shows only the avatar, and keeps its
    name for assistive technology.
    """

    prop :name, :string,
      text?: true,
      required?: true,
      doc: "The name of the user, as the button and the panel show it."

    prop :label, :string,
      text?: true,
      doc: "The accessible name of the panel. Without it, \"Account: \" and the name."

    prop :src, :string, doc: "A photo of the user. Without it, the avatar shows the initials."

    prop :user_id, :string,
      doc: "The id of the user. When set, the avatar's color comes from it instead of the name."

    slot :detail, doc: "Under the name in the panel, such as the user's role or email."
    slot :inner_block, doc: "The settings, such as `<Preferences inline />`."
    slot :actions, doc: "The account's actions at the end of the panel, such as Sign out."

    messages do
      message :label, "Account: {$name :string}",
        doc: "The name of the panel, when the page gives none."

      message :account, "Account:",
        doc: "Before the name in the button, for assistive technology only."
    end

    template ~PYRO"""
    <div>
      <button
        :part="trigger"
        :concept={control(:ghost, nil, :sm)}
        type="button"
        popovertarget={id_of(:panel)}
        aria-haspopup="dialog"
      >
        <Pyro.Components.Avatar
          :part="avatar"
          name={name}
          src={src}
          user_id={user_id}
          size={:sm}
          decorative
        />
        <span :sr-only>{msg(:account) <> " "}</span>
        <span :part="name">{name}</span>
        <Pyro.Components.Icon :part="chevron" name="chevron-down" size={:sm} />
      </button>
      <div
        :part="panel"
        id={id_of(:panel)}
        popover="auto"
        role="dialog"
        aria-label={label || msg(:label, name: name)}
      >
        <div :part="user">
          <Pyro.Components.Avatar
            :part="user_avatar"
            name={name}
            src={src}
            user_id={user_id}
            decorative
          />
          <div :part="who">
            <h2 :part="user_name">{name}</h2>
            <div :if={slotted?(:detail)} :part="detail"><:slot name="detail" /></div>
          </div>
        </div>
        <div :if={slotted?(:inner_block)} :part="settings"><:slot /></div>
        <div :if={slotted?(:actions)} :part="actions"><:slot name="actions" /></div>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
    }

    [part~="trigger"] {
      --_control-padding-inline: --space(1) --space(2);
      max-inline-size: 16rem;
    }

    [part~="name"] {
      overflow: hidden;
      font-weight: --font-weight(medium);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="chevron"] {
      color: --color(neutral, contrast_muted);
    }

    /* On a phone, the avatar alone; the name stays in the accessible name. */
    @media (width <= 40rem) {
      [part~="name"] {
        position: absolute;
        inline-size: 1px;
        block-size: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }

      [part~="chevron"] {
        display: none;
      }
    }

    /* The panel sits under the button, its implicit anchor, at its end. */
    [part~="panel"] {
      inset: auto;
      position-area: block-end span-inline-start;
      position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline;
      flex-direction: column;
      inline-size: min(20rem, calc(100vw - --space(4)));
      max-block-size: calc(100vh - --space(8));
      margin: --space(1) 0;
      padding: 0;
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

    [part~="user"] {
      display: flex;
      gap: --space(3);
      align-items: center;
      padding: --space(3);
    }

    [part~="who"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
      min-inline-size: 0;
    }

    [part~="user-name"] {
      margin: 0;
      overflow: hidden;
      font-size: --font-size(body);
      font-weight: --font-weight(strong);
      line-height: 1.25;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="detail"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      line-height: 1.25;
    }

    [part~="settings"], [part~="actions"] {
      padding: --space(3);
      border-block-start: solid --border-width(control) --color(neutral, selected);
    }

    [part~="actions"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
      align-items: flex-start;
      padding: --space(2);
    }
    """

    stories do
      story :default do
        description "The button: the avatar and the name."
        props name: "Alex Admin"
        root tag: :div
        part :trigger
        part :avatar
        text :name, "Alex Admin"
        no_part :settings
      end

      story :full do
        description "The user, the role, the preferences in place and Sign out."
        props name: "Alex Admin"

        slots detail: "Role: Admin",
              inner_block: [
                {Pyro.Components.Preferences, [inline: true, shortcuts: true], []}
              ],
              actions: [
                {Pyro.Components.LinkButton,
                 [href: "#sign-out", icon: "log-out", variant: :ghost, size: :sm],
                 [inner_block: "Sign out"]}
              ]

        part :settings
        part :actions
        text :detail, "Role: Admin"
      end

      story :german do
        locale "de"
        props name: "Alex Admin"
        slots detail: "Rolle: Admin"
        part :trigger
      end
    end

    conformance do
      expect "the button is named after the account and opens a dialog" do
        given name: "Alex Admin"
        part :trigger
        part :panel
      end

      behavior "the button opens the panel, a dialog named after the account" do
        story :full
        attrs part: :trigger, aria_haspopup: "dialog"
        click part: :trigger
        open part: :panel
        attrs part: :panel, role: "dialog", aria_label: "Account: Alex Admin"
        visible part: :settings
        press "Escape"
        closed part: :panel
      end
    end
  end
end
