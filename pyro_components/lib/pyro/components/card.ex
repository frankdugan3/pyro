defmodule Pyro.Components.Card do
  @moduledoc "A record on a card: its heading, its actions and its fields, which it shows and edits in place."
  use Pyro.Component, design: "design.json"

  component :card do
    propagate [:color, :font_size, :line_height, :text_align]

    description "A record on a card: its heading, its actions and its fields, which it shows and edits in place."

    guide """
    Set `title` and `level` (2, 3 or 4) for the heading, put buttons in the
    `actions` slot and the fields in the default slot. A card that edits
    its record has two modes in the same place, so Edit moves nothing: in
    view mode its inputs show their values (`view` on each input, as
    `view={not editing}`), and Edit shows when the caller handles `edit`.
    The caller holds `editing`: Edit sends `edit`, and the caller sets
    `editing` when the user may edit. The content is in a form, which
    renders it once, so the inputs stay as the mode changes; in edit mode
    it has Save (its submit, which sends `save`) and Cancel (which sends
    `cancel`, as Escape does); the caller saves and sets `editing` back to
    false. Set `busy` while it saves, and `errors` for the errors of the
    whole form, which show at the top. The focus moves to the first input
    on Edit, and back to Edit after Save or Cancel. `E` presses Edit from
    anywhere on the page (a command of KeyboardHelp; of several Cards, the
    one nearest the focus). A `notice` shows at the
    top, such as a change that someone else made, with Reload when the
    caller handles `reload`.

    With `presence`, the card shows the others who edit the record
    (`editors`), and blocks Edit while there are any: Edit gets
    `aria-disabled` and a description that names the editor. It sends
    `start_edit` on Edit and `stop_edit` on Save and Cancel, which the
    caller passes to the other users.
    """

    prop :title, :string, text?: true, doc: "The heading of the card."

    prop :level, :integer,
      default: 2,
      reflect?: true,
      doc: "The heading level: 2, 3 or 4. Any other level is 2."

    prop :editing, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the card edits its record: its content is a form. The caller's."

    prop :busy, :boolean, default: false, doc: "When true, a save is running: Save shows it."
    prop :errors, {:list, :string}, default: [], doc: "The errors of the whole form, at the top."

    prop :notice, :string,
      text?: true,
      doc: "A notice at the top, such as \"Ada changed the batch.\". Nil shows none."

    prop :presence, :boolean,
      default: false,
      doc: "When true, the card shows the others who edit the record and sends its own edits."

    prop :editors, {:list, {:map, [id: :string, name: :string, initials: :string]}},
      default: [],
      doc: "The other users who edit the record. While there are any, Edit is blocked."

    slot :actions, doc: "The actions of the record, such as a menu."
    slot :inner_block, doc: "The fields of the record."

    event :edit, doc: "The user pressed Edit. Set `editing` when they may edit."
    event :save, doc: "The user pressed Save (the form's submit). Save, then clear `editing`."
    event :cancel, doc: "The user pressed Cancel or Escape. Clear `editing`."
    event :start_edit, doc: "With `presence`: the user started editing."
    event :stop_edit, doc: "With `presence`: the user stopped editing (a save or a cancel)."
    event :reload, doc: "The user pressed Reload on the notice."

    editable :editing do
      edit :edit
      save :save
      cancel :cancel
      busy :busy
      errors :errors
      notice :notice
      reload :reload

      presence :presence do
        editors :editors
        start :start_edit
        stop :stop_edit
      end
    end

    messages do
      message :edit, "Edit", doc: "The button that edits the record."
      message :save, "Save", doc: "The button that saves the changes."
      message :cancel, "Cancel", doc: "The button that leaves the changes."

      message :reload, "Reload",
        doc: "The button of the notice that shows the record as it is now."

      message :editing_by, "{$name :string} is editing",
        doc: "Why Edit is blocked: the name of the other user who edits the record."

      message :editing, "Editing", doc: "The text beside the avatars of the others who edit."
    end

    action :edit do
      guard not (presence and not Enum.empty?(editors))
      emit :edit
      focus :fields, first: true
      guard presence
      emit :start_edit
    end

    action :save do
      guard editing
      emit :save
      guard presence
      emit :stop_edit
    end

    action :cancel do
      guard editing
      emit :cancel
      focus :edit
      guard presence
      emit :stop_edit
    end

    action :reload do
      emit :reload
    end

    helper :heading do
      arg :level, :integer
      returns :string
      doc "The tag of the heading of a level: h3, h4, else h2."
      examples [{[2], "h2"}, {[3], "h3"}, {[4], "h4"}, {[1], "h2"}]

      body do: if(level == 3, do: "h3", else: if(level == 4, do: "h4", else: "h2"))
    end

    template ~PYRO"""
    <section aria-labelledby={title != nil and id_of(:title)}>
      <div :part="header">
        <h2 :if={title != nil} :part="title" id={id_of(:title)} :tag={heading(level)}>{title}</h2>
        <div :if={presence and not Enum.empty?(editors)} :part="editors">
          <Pyro.Components.AvatarStack label={msg(:editing)} size={:sm}>
            <Pyro.Components.Avatar
              :for={e <- editors}
              :key={e.id}
              name={e.name}
              initials={e.initials}
              user_id={e.id}
              size={:sm}
            />
          </Pyro.Components.AvatarStack>
          <span :part="editing">{msg(:editing)}</span>
        </div>
        <div :if={slotted?(:actions) or (not editing and handled?(:edit))} :part="buttons">
          <:slot name="actions" />
          <button
            :if={not editing and handled?(:edit)}
            type="button"
            :part="edit"
            :concept={control(:outline, nil, :sm)}
            aria-disabled={presence and not Enum.empty?(editors) and "true"}
            aria-describedby={presence and not Enum.empty?(editors) and id_of(:locked)}
            :shortcut="edit: E"
            :on-click={edit()}
          >
            {msg(:edit)}
          </button>
          <span
            :if={not editing and presence and not Enum.empty?(editors)}
            :part="locked"
            id={id_of(:locked)}
            hidden
          >
            {msg(:editing_by, name: join(Enum.map(editors, fn e -> e.name end), ", "))}
          </span>
        </div>
      </div>
      <div :if={notice != nil} :part="notice" role="status">
        <Pyro.Components.Notice variant={:warning}>
          <span :part="notice_text">{notice}</span>
          <:actions :if={handled?(:reload)}>
            <button
              type="button"
              :part="reload"
              :concept={control(:outline, nil, :sm)}
              :on-click={reload()}
            >
              {msg(:reload)}
            </button>
          </:actions>
        </Pyro.Components.Notice>
      </div>
      <form
        :part="form"
        aria-busy={busy and "true"}
        :on-submit={save()}
        :keys="Escape -> cancel()  # Leave the changes"
      >
        <div :if={editing and not Enum.empty?(errors)} :part="errors">
          <Pyro.Components.Notice variant={:danger}>
            <p :for={error <- errors} :part="error">{error}</p>
          </Pyro.Components.Notice>
        </div>
        <div :part="fields"><:slot /></div>
        <div :if={editing} :part="footer">
          <Pyro.Components.Button
            :part="save"
            type={:submit}
            variant={:solid}
            busy={busy}
            label={msg(:save)}
          />
          <button
            type="button"
            :part="cancel"
            :concept={control(:ghost, nil, :md)}
            disabled={busy}
            :on-click={cancel()}
          >
            {msg(:cancel)}
          </button>
        </div>
      </form>
    </section>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(4);
      padding: --space(4);
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
    }

    [part~="header"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2) --space(4);
      align-items: center;
      justify-content: space-between;
      min-block-size: --size(control);
    }

    [part~="title"] {
      flex: 1 1 auto;
      min-inline-size: 0;
      margin: 0;
      color: --color(neutral, contrast);
      font-size: --font-size(heading_xs);
      font-weight: --font-weight(heading);
      line-height: 1.25;
    }

    :host([data-level="3"]) [part~="title"] {
      font-size: --font-size(body);
    }

    :host([data-level="4"]) [part~="title"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="editors"] {
      display: inline-flex;
      gap: --space(2);
      align-items: center;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="buttons"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
    }

    [part~="form"] {
      display: flex;
      flex-direction: column;
      gap: --space(4);
      margin: 0;
    }

    [part~="error"] {
      margin: 0;
    }

    [part~="footer"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
    }
    """

    stories do
      story :default do
        props title: "Batch B-2026-043"
        handles [:edit, :save, :cancel]
        slots inner_block: "The fields"
        part :edit
        part :fields
        no_part :footer
      end

      story :editing do
        props title: "Batch B-2026-043", editing: true
        handles [:edit, :save, :cancel]
        slots inner_block: "The fields"
        root attrs: [data_editing: true]
        part :form
        part :save
        part :cancel
        no_part :edit
        no_part :errors
      end

      story :errors do
        props title: "Batch B-2026-043",
              editing: true,
              errors: ["The batch changed since you opened it."]

        handles [:edit, :save, :cancel]
        slots inner_block: "The fields"
        text :error, "The batch changed since you opened it."
      end

      story :busy do
        props title: "Batch B-2026-043", editing: true, busy: true
        handles [:edit, :save, :cancel]
        slots inner_block: "The fields"
        part :form
      end

      story :locked do
        props title: "Batch B-2026-043",
              presence: true,
              editors: [%{id: "u1", name: "Ada Lovelace", initials: "AL"}]

        handles [:edit, :save, :cancel, :start_edit, :stop_edit]
        slots inner_block: "The fields"
        part :editors
        part :edit
        text :locked, "Ada Lovelace is editing"
      end

      story :notice do
        props title: "Batch B-2026-043", editing: true, notice: "Ada changed the batch."
        handles [:edit, :save, :cancel, :reload]
        slots inner_block: "The fields"
        text :notice_text, "Ada changed the batch."
        part :reload
      end

      story :view_only do
        props title: "Supplier"
        slots inner_block: "The fields"
        no_part :edit
      end

      story :german do
        locale "de"
        props title: "Sud", editing: true
        handles [:edit, :save, :cancel]
        slots inner_block: "Die Felder"
        text :save, "Speichern"
      end
    end

    conformance do
      behavior "Edit sends edit" do
        story :default
        click part: :edit
        emitted :edit
      end

      behavior "Edit is the E command of the page" do
        story :default
        attrs part: :edit, data_shortcut_keys: "E", aria_keyshortcuts: "E"
      end

      behavior "Escape in the form sends cancel" do
        story :editing
        focus part: :cancel
        press "Escape"
        emitted :cancel
      end

      behavior "a save in flight marks the form busy" do
        story :busy
        attrs part: :form, aria_busy: "true"
      end

      behavior "a blocked Edit says who edits, and sends nothing" do
        story :locked
        attrs part: :edit, aria_disabled: "true"
        click part: :edit
        not_emitted :edit
      end
    end
  end
end
