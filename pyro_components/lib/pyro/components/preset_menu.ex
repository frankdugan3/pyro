defmodule Pyro.Components.PresetMenu do
  @moduledoc "The presets of a list: apply one, and save, update, rename, share or delete them."
  use Pyro.Component, design: "design.json"

  @preset {:map,
           [
             id: :string,
             name: :string,
             owner: {:optional, :string},
             shared: :boolean,
             can_change: :boolean
           ]}

  component :preset_menu do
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

    description "The presets of a list: apply one, and save, update, rename, share or delete them."

    guide """
    The Presets button shows the active preset (`active`, its id), with
    "(changed)" when the filter changed since it was applied (`changed`),
    and opens a native popover. `presets` is the list of presets,
    `%{id, name, owner, shared, can_change}`: a preset without an `owner`
    is the user's own, under My presets; one with an `owner` is another
    user's shared preset, under Shared. A press on a preset sends `apply`
    with its id, closes the panel and gives the focus back to the button.

    A preset with `can_change` has a Manage button with the actions whose
    events you handle: Update (`update`), Rename (`rename`, in place;
    Enter renames), Share or Unshare (`share`, with `can_share`) and
    Delete (`delete`; with `delete_confirm`, its question first). One
    preset shows its actions at a time, and Escape goes back one step.
    However the panel closes (the button, a press outside, Escape), it
    opens again on its list.

    When you handle `save`, the panel has Save…: a form with the name,
    Interactive (applying the preset opens its search inputs first) and,
    with `can_share`, Share. The name must be new among the user's own
    presets, whatever its case.
    """

    # Whole: the menu groups the presets, the user's own first.
    collection :presets do
      doc "The presets: `id`, `name`, `owner` (none for the user's own), `shared` and `can_change`."
      shape @preset
      whole true
    end

    prop :active, :string, doc: "The id of the active preset, which the button shows."

    prop :changed, :boolean,
      default: false,
      doc: "True when the filter changed since the active preset was applied."

    prop :delete_confirm, :string,
      text?: true,
      doc:
        "The question before a delete, such as \"Delete this preset?\". Without it, Delete deletes at once."

    prop :can_share, :boolean,
      default: false,
      doc:
        "When true, the user may share presets: Save offers Share, and Manage Share or Unshare."

    event :apply, detail: [id: :string], doc: "The user chose a preset."

    event :save,
      detail: [name: :string, interactive: :boolean, shared: :boolean],
      doc: "The user saved the current filter as a new preset."

    event :update,
      detail: [id: :string],
      doc: "The user saved the current filter and sort into a preset."

    event :rename, detail: [id: :string, name: :string], doc: "The user renamed a preset."

    event :share,
      detail: [id: :string, shared: :boolean],
      doc: "The user shared a preset (`shared` true) or stopped sharing it."

    event :delete,
      detail: [id: :string],
      doc: "The user deleted a preset (and confirmed it, with `delete_confirm`)."

    list_value :presets,
      prop: :presets,
      event: :apply,
      events: [:save, :update, :rename, :share, :delete],
      doc:
        "The saved filters of a list: the caller applies, saves, updates, renames, shares and deletes them."

    # What is the user's while they work, one step at a time: the preset
    # whose actions show (Manage) and its mode (the actions, Rename or the
    # question of Delete), the Save form, and the problems of a name.
    state :managed, :string, default: "", doc: "The id of the preset whose actions show."

    state :mode, {:enum, [:actions, :rename, :confirm]},
      default: :actions,
      doc: "What the managed preset shows: its actions, Rename or the question of Delete."

    state :rename_problem, :boolean, default: false, doc: "Whether the new name is empty."
    state :saving, :boolean, default: false, doc: "Whether the Save form shows."

    state :save_problem, {:enum, [:none, :required, :taken]},
      default: :none,
      doc: "The problem of the name in the Save form."

    # The panel opens again on its list: its closing (by the trigger, a
    # chosen preset, a press outside or Escape) closes what was open.
    action :toggled do
      arg :open, :boolean
      guard not open
      set :managed, ""
      set :mode, :actions
      set :rename_problem, false
      set :saving, false
      set :save_problem, :none
    end

    action :choose do
      arg :key, :string
      emit :apply, id: key
    end

    action :manage do
      arg :key, :string
      set :mode, :actions
      set :rename_problem, false
      set :managed, if(managed == key, do: "", else: key)
      focus([:update, :rename, :share_toggle, :delete], key, when: managed != "")
    end

    # Back one step: from Rename or the question to the actions.
    action :step_back do
      set :rename_problem, false
      focus(:rename, managed, when: mode == :rename)
      focus(:delete, managed, when: mode == :confirm)
      set :mode, :actions
    end

    # From the actions to the closed row.
    action :close_row do
      focus :manage, managed
      set :managed, ""
      set :mode, :actions
    end

    action :update_preset do
      arg :key, :string
      emit :update, id: key
      set :managed, ""
      focus :apply, key
    end

    action :start_rename do
      arg :key, :string
      arg :name, :string
      set :mode, :rename
      set :rename_problem, false
      set_value(:rename_input, name, key: key)
      select :rename_input, key
    end

    action :rename_preset do
      arg :key, :string
      set :rename_problem, String.trim(value_of(:rename_input, key)) == ""
      focus :rename_input, key
      guard not rename_problem
      emit :rename, id: key, name: String.trim(value_of(:rename_input, key))
      set :managed, ""
      set :mode, :actions
      focus :apply, key
    end

    action :share_preset do
      arg :key, :string
      arg :shared, :boolean
      emit :share, id: key, shared: not shared
    end

    # Without the question of `delete_confirm`, the delete runs at once;
    # the focus goes to Save…, else another preset, else the trigger.
    action :delete_preset do
      arg :key, :string
      set :mode, if(delete_confirm != nil, do: :confirm, else: :actions)
      focus :cancel_delete, key
      guard delete_confirm == nil
      emit :delete, id: key
      set :managed, ""
      focus [:save_open, :apply, :trigger]
    end

    action :confirm_delete do
      arg :key, :string
      emit :delete, id: key
      set :managed, ""
      set :mode, :actions
      focus [:save_open, :apply, :trigger]
    end

    action :start_save do
      set :managed, ""
      set :mode, :actions
      set :saving, true
      set :save_problem, :none
      set_value(:name_input, "")
      set_checked(:interactive_input, true)
      set_checked(:share_input, false)
      focus :name_input
    end

    action :cancel_save do
      set :saving, false
      set :save_problem, :none
      focus :save_open
    end

    # The name must be new among the user's own presets, whatever its case.
    action :save_preset do
      set :save_problem,
          if(String.trim(value_of(:name_input)) == "",
            do: :required,
            else:
              if(
                Enum.any?(
                  presets,
                  &(&1.owner == nil and
                      downcase(String.trim(&1.name)) ==
                        downcase(String.trim(value_of(:name_input))))
                ),
                do: :taken,
                else: :none
              )
          )

      focus :name_input
      guard save_problem == :none

      emit :save,
        name: String.trim(value_of(:name_input)),
        interactive: checked_of(:interactive_input),
        shared: can_share and checked_of(:share_input)

      set :saving, false
      focus :save_open
    end

    # Typing in a name hides its problem.
    action :clear_problems do
      set :rename_problem, false
      set :save_problem, :none
    end

    fragment :row,
             ~PYRO"""
             <li :part="row" data-preset={preset.id}>
               <div :part="row_main">
                 <button
                   :part="apply"
                   type="button"
                   data-key={preset.id}
                   popovertarget={id_of(:panel)}
                   popovertargetaction="hide"
                   aria-current={preset.id == active and "true"}
                   :on-click={choose(preset.id)}
                 >
                   <span :part="mark" aria-hidden="true">
                     <Pyro.Components.Icon :if={preset.id == active} name="check" size={:sm} />
                   </span>
                   <span :part="name">{preset.name}</span>
                   <span :if={preset.id == active and changed} :part="changed">
                     {msg(:changed)}
                   </span>
                   <span :if={preset.owner != nil} :part="owner">
                     {msg(:by, owner: preset.owner)}
                   </span>
                   <span :if={preset.owner == nil and preset.shared} :part="badge">
                     {msg(:shared)}
                   </span>
                 </button>
                 <button
                   :if={preset.can_change and
                     (handled?(:update) or handled?(:rename) or handled?(:delete) or
                        (can_share and handled?(:share)))}
                   :part="manage"
                   :concept={control(:ghost, nil, :sm)}
                   type="button"
                   data-key={preset.id}
                   title={msg(:manage, name: preset.name)}
                   aria-expanded={managed == preset.id}
                   aria-controls={id_of(:row_panel) <> "-" <> preset.id}
                   :on-click={manage(preset.id)}
                 >
                   <Pyro.Components.Icon name="more" size={:sm} />
                   <span :sr-only>{msg(:manage, name: preset.name)}</span>
                 </button>
               </div>
               <div
                 :if={preset.can_change and
                   (handled?(:update) or handled?(:rename) or handled?(:delete) or
                      (can_share and handled?(:share)))}
                 :part="row_panel"
                 id={id_of(:row_panel) <> "-" <> preset.id}
                 hidden={managed != preset.id}
               >
                 <div
                   :part="actions"
                   role="group"
                   aria-label={msg(:actions, name: preset.name)}
                   hidden={mode != :actions}
                 >
                   <button
                     :if={handled?(:update)}
                     :part="update"
                     :concept={control(:outline, nil, :sm)}
                     type="button"
                     data-key={preset.id}
                     title={msg(:update_title)}
                     :on-click={update_preset(preset.id)}
                   >
                     <Pyro.Components.Icon name="refresh" size={:sm} />
                     {msg(:update)}
                   </button>
                   <button
                     :if={handled?(:rename)}
                     :part="rename"
                     :concept={control(:outline, nil, :sm)}
                     type="button"
                     data-key={preset.id}
                     :on-click={start_rename(preset.id, preset.name)}
                   >
                     <Pyro.Components.Icon name="edit" size={:sm} />
                     {msg(:rename)}
                   </button>
                   <button
                     :if={can_share and handled?(:share)}
                     :part="share_toggle"
                     :concept={control(:outline, nil, :sm)}
                     type="button"
                     data-key={preset.id}
                     :on-click={share_preset(preset.id, preset.shared)}
                   >
                     <Pyro.Components.Icon name="users" size={:sm} />
                     {if preset.shared, do: msg(:unshare), else: msg(:share)}
                   </button>
                   <button
                     :if={handled?(:delete)}
                     :part="delete"
                     :concept={control(:outline, :destroy, :sm)}
                     type="button"
                     data-key={preset.id}
                     :on-click={delete_preset(preset.id)}
                   >
                     <Pyro.Components.Icon name="trash" size={:sm} />
                     {msg(:delete)}
                   </button>
                 </div>
                 <div :if={handled?(:rename)} :part="rename_form" hidden={mode != :rename}>
                   <label :part="rename_label" for={id_of(:rename_input) <> "-" <> preset.id}>
                     {msg(:new_name, name: preset.name)}
                   </label>
                   <input
                     :part="rename_input"
                     :concept={field(:standard, nil, :sm)}
                     id={id_of(:rename_input) <> "-" <> preset.id}
                     type="text"
                     autocomplete="off"
                     required
                     data-key={preset.id}
                     aria-invalid={rename_problem and "true"}
                     aria-describedby={rename_problem and id_of(:rename_error) <> "-" <> preset.id}
                     :on-input={clear_problems()}
                     :keys="Enter -> rename_preset(preset.id)  # Rename the preset"
                   />
                   <p
                     :part="rename_error"
                     id={id_of(:rename_error) <> "-" <> preset.id}
                     hidden={not rename_problem}
                   >
                     <Pyro.Components.Icon name="alert" size={:sm} />
                     {msg(:name_required)}
                   </p>
                   <div :part="rename_buttons">
                     <button
                       :part="cancel_rename"
                       :concept={control(:ghost, nil, :sm)}
                       type="button"
                       :on-click={step_back()}
                     >
                       {msg(:cancel)}
                     </button>
                     <button
                       :part="confirm_rename"
                       :concept={control(:solid, :confirm, :sm)}
                       type="button"
                       :on-click={rename_preset(preset.id)}
                     >
                       {msg(:rename)}
                     </button>
                   </div>
                 </div>
                 <div
                   :if={handled?(:delete) and delete_confirm != nil}
                   :part="confirm"
                   role="group"
                   aria-labelledby={id_of(:confirm_text) <> "-" <> preset.id}
                   hidden={mode != :confirm}
                 >
                   <p :part="confirm_text" id={id_of(:confirm_text) <> "-" <> preset.id}>
                     <Pyro.Components.Icon name="warning" size={:sm} />
                     {delete_confirm}
                   </p>
                   <div :part="confirm_buttons">
                     <button
                       :part="cancel_delete"
                       :concept={control(:outline, nil, :sm)}
                       type="button"
                       data-key={preset.id}
                       :on-click={step_back()}
                     >
                       {msg(:cancel)}
                     </button>
                     <button
                       :part="confirm_delete"
                       :concept={control(:solid, :destroy, :sm)}
                       type="button"
                       :on-click={confirm_delete(preset.id)}
                     >
                       {msg(:delete)}
                     </button>
                   </div>
                 </div>
               </div>
             </li>
             """,
             args: [preset: @preset]

    # The user's own presets (`mine`), then the ones that others share.
    fragment :group,
             ~PYRO"""
             <section
               :part="group"
               data-kind={if mine, do: "mine", else: "shared"}
               aria-labelledby={id_of(:heading) <> "-" <> if(mine, do: "mine", else: "shared")}
             >
               <h3 :part="heading" id={id_of(:heading) <> "-" <> if(mine, do: "mine", else: "shared")}>
                 {if mine, do: msg(:mine), else: msg(:shared)}
               </h3>
               <ul :if={Enum.any?(presets, &(&1.owner == nil == mine))} :part="list">
                 <.row
                   :for={item <- Enum.filter(presets, &(&1.owner == nil == mine))}
                   preset={item}
                 />
               </ul>
               <p :if={not Enum.any?(presets, &(&1.owner == nil == mine))} :part="empty">
                 {if mine, do: msg(:no_mine), else: msg(:no_shared)}
               </p>
             </section>
             """,
             args: [mine: :boolean]

    template ~PYRO"""
    <span>
      <button
        :part="trigger"
        :concept={control(:outline, nil, :sm)}
        type="button"
        popovertarget={id_of(:panel)}
        aria-haspopup="dialog"
      >
        <Pyro.Components.Icon name="star" size={:sm} />
        <span :part="trigger_label">{msg(:presets)}</span>
        <span :for={current <- Enum.filter(presets, &(&1.id == active))} :part="summary">
          {" " <> current.name}
          <span :if={changed} :part="summary_changed">{" " <> msg(:changed)}</span>
        </span>
        <Pyro.Components.Icon name="chevron-down" size={:sm} />
      </button>
      <div
        :part="panel"
        id={id_of(:panel)}
        popover="auto"
        role="dialog"
        aria-label={msg(:presets)}
        :on-toggle={toggled(detail(:open))}
        :keys='
          Escape when managed != "" and mode != :actions -> step_back()    # Back to the actions
          Escape when managed != "" and mode == :actions -> close_row()    # Close the actions
          Escape when saving                             -> cancel_save()  # Close the form
        '
      >
        <.group :for={i <- 0..1} mine={i == 0} />
        <div :if={handled?(:save)} :part="save">
          <button
            :part="save_open"
            :concept={control(:outline, nil, :sm)}
            type="button"
            hidden={saving}
            aria-expanded={saving}
            aria-controls={id_of(:save_form)}
            :on-click={start_save()}
          >
            <Pyro.Components.Icon name="plus" size={:sm} />
            {msg(:save_open)}
          </button>
          <div
            :part="save_form"
            id={id_of(:save_form)}
            role="group"
            aria-labelledby={id_of(:save_title)}
            hidden={not saving}
          >
            <h3 :part="save_title" id={id_of(:save_title)}>{msg(:save_title)}</h3>
            <label :part="name_label" for={id_of(:name_input)}>{msg(:name)}</label>
            <input
              :part="name_input"
              :concept={field(:standard, nil, :sm)}
              id={id_of(:name_input)}
              type="text"
              autocomplete="off"
              required
              placeholder={msg(:name_example)}
              aria-invalid={save_problem != :none and "true"}
              aria-describedby={if save_problem == :required,
                do: id_of(:name_required),
                else: if(save_problem == :taken, do: id_of(:name_taken), else: nil)}
              :on-input={clear_problems()}
              :keys="Enter -> save_preset()  # Save the preset"
            />
            <p :part="name_required" id={id_of(:name_required)} hidden={save_problem != :required}>
              <Pyro.Components.Icon name="alert" size={:sm} />
              {msg(:name_required)}
            </p>
            <p :part="name_taken" id={id_of(:name_taken)} hidden={save_problem != :taken}>
              <Pyro.Components.Icon name="alert" size={:sm} />
              {msg(:name_taken)}
            </p>
            <label :part="interactive">
              <input
                :part="interactive_input"
                type="checkbox"
                checked
                aria-describedby={id_of(:interactive_help)}
              />
              <span :part="interactive_text">{msg(:interactive)}</span>
            </label>
            <p :part="interactive_help" id={id_of(:interactive_help)}>{msg(:interactive_help)}</p>
            <label :if={can_share} :part="share">
              <input :part="share_input" type="checkbox" aria-describedby={id_of(:share_help)} />
              <span :part="share_text">{msg(:share)}</span>
            </label>
            <p :if={can_share} :part="share_help" id={id_of(:share_help)}>{msg(:share_help)}</p>
            <div :part="save_buttons">
              <button
                :part="cancel_save"
                :concept={control(:ghost, nil, :sm)}
                type="button"
                :on-click={cancel_save()}
              >
                {msg(:cancel)}
              </button>
              <button
                :part="save_button"
                :concept={control(:solid, :confirm, :sm)}
                type="button"
                :on-click={save_preset()}
              >
                {msg(:save)}
              </button>
            </div>
          </div>
        </div>
      </div>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
    }

    [part~="summary"] {
      max-inline-size: --size(track_term);
      padding-inline-start: --space(1);
      overflow: hidden;
      border-inline-start: solid --border-width(control) --color(neutral, muted);
      color: --color(primary, contrast);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="summary-changed"], [part~="changed"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(regular);
    }

    /* The panel sits under the button, its implicit anchor. */
    [part~="panel"] {
      inset: auto;
      position-area: block-end span-inline-start;
      position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline;
      flex-direction: column;
      gap: --space(3);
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

    [part~="group"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
    }

    [part~="heading"], [part~="save-title"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      letter-spacing: 0.06em;
      text-transform: uppercase;
    }

    [part~="empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="list"] {
      display: flex;
      flex-direction: column;
      gap: 1px;
      margin: 0;
      padding: 0;
      list-style: none;
    }

    [part~="row"] {
      display: flex;
      flex-direction: column;
      border-radius: --radius(control);
    }

    [part~="row"]:has([aria-current="true"]) {
      background-color: --color(primary, subtle);
    }

    [part~="row-main"] {
      display: flex;
      align-items: stretch;
    }

    /* A menu item: it fills the row, and its text starts at the start. */
    [part~="apply"] {
      display: flex;
      flex: 1;
      gap: --space(2);
      align-items: center;
      min-inline-size: 0;
      min-block-size: --size(control_sm);
      padding-inline: --space(2);
      border: 0;
      border-radius: --radius(small);
      outline: none;
      background-color: transparent;
      color: --color(neutral, contrast);
      font: inherit;
      font-size: --font-size(control);
      text-align: start;
      cursor: pointer;
    }

    [part~="apply"]:hover, [part~="apply"]:focus-visible {
      background-color: --color(neutral, hover);
    }

    [part~="apply"]:focus-visible {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: calc(-1 * --border-width(strong));
    }

    [part~="mark"] {
      display: inline-flex;
      flex: none;
      inline-size: --size(icon_sm);
      color: --color(primary, contrast);
    }

    [part~="name"] {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="owner"] {
      margin-inline-start: auto;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      white-space: nowrap;
    }

    [part~="badge"] {
      margin-inline-start: auto;
      padding-inline: --space(1);
      border-radius: --radius(small);
      background-color: --color(info, subtle);
      color: --color(info, contrast);
      font-size: --font-size(caption);
    }

    [part~="row-panel"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      padding-block: --space(1) --space(2);
      padding-inline: --space(2);
    }

    [part~="actions"], [part~="rename-buttons"], [part~="confirm-buttons"], [part~="save-buttons"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(1);
    }

    [part~="rename-buttons"], [part~="confirm-buttons"], [part~="save-buttons"] {
      justify-content: flex-end;
    }

    [part~="rename-form"], [part~="confirm"], [part~="save-form"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
    }

    [part~="row-panel"]:is([hidden]), [part~="actions"]:is([hidden]), [part~="rename-form"]:is([hidden]), [part~="confirm"]:is([hidden]), [part~="save-form"]:is([hidden]), [part~="rename-error"]:is([hidden]), [part~="name-required"]:is([hidden]), [part~="name-taken"]:is([hidden]) {
      display: none;
    }

    [part~="confirm-text"] {
      display: flex;
      gap: --space(1);
      align-items: flex-start;
      margin: 0;
      color: --color(warning, contrast);
      font-size: --font-size(small);
    }

    [part~="rename-label"], [part~="name-label"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="rename-input"], [part~="name-input"] {
      padding-block: 0;
      font-family: inherit;
    }

    [part~="rename-error"], [part~="name-required"], [part~="name-taken"] {
      display: flex;
      gap: --space(1);
      align-items: center;
      margin: 0;
      color: --color(danger, contrast);
      font-size: --font-size(caption);
    }

    [part~="save"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      padding-block-start: --space(3);
      border-block-start: solid --border-width(control) --color(neutral, muted);
    }

    [part~="interactive"], [part~="share"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      font-size: --font-size(small);
      cursor: pointer;
    }

    [part~="interactive-input"], [part~="share-input"] {
      inline-size: --size(icon_sm);
      block-size: --size(icon_sm);
      margin: 0;
      accent-color: --color(primary, accent);
    }

    [part~="interactive-help"], [part~="share-help"] {
      margin: 0;
      margin-block-start: calc(-1 * --space(1));
      padding-inline-start: calc(--size(icon_sm) + --space(2));
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
    }
    """

    messages do
      message :presets, "Presets", doc: "The text of the button and the name of the panel."

      message :changed, "(changed)",
        doc: "After the name of the active preset, when the filter changed since it was applied."

      message :mine, "My presets", doc: "The heading of the user's own presets."

      message :shared, "Shared",
        doc: "The heading of the presets that others share, and the badge of a shared own preset."

      message :no_mine, "No saved presets yet.", doc: "The text when the user has no presets."
      message :no_shared, "No shared presets.", doc: "The text when nobody shares a preset."
      message :by, "by {$owner :string}", doc: "The owner of another user's shared preset."
      message :manage, "Manage {$name :string}", doc: "The button that shows a preset's actions."

      message :actions, "Actions of {$name :string}",
        doc: "The name of the group of a preset's actions."

      message :update, "Update", doc: "The button that saves the current filter into a preset."

      message :update_title, "Save the current filter and sort into this preset",
        doc: "The tooltip of Update."

      message :rename, "Rename", doc: "The button that renames a preset."
      message :new_name, "New name of {$name :string}", doc: "The label of the rename input."
      message :share, "Share", doc: "The button and the option that share a preset."
      message :unshare, "Unshare", doc: "The button that stops sharing a preset."
      message :delete, "Delete", doc: "The button that deletes a preset."
      message :cancel, "Cancel", doc: "The button that closes a form without a change."
      message :name_required, "Enter a name.", doc: "The problem of an empty name."

      message :name_taken, "A preset with this name exists. Choose another name, or Update it.",
        doc: "The problem of a new name that one of the user's presets has."

      message :save_open, "Save…", doc: "The button that opens the save form."
      message :save_title, "Save the current filter", doc: "The title of the save form."
      message :name, "Name", doc: "The label of the name of a new preset."

      message :name_example, "Fermenting IPAs",
        doc: "The placeholder of the name of a new preset: an example name."

      message :interactive, "Interactive", doc: "The option that makes a preset interactive."

      message :interactive_help, "Applying it opens its search inputs first.",
        doc: "What an interactive preset does."

      message :share_help, "Other users see it in Shared.", doc: "What sharing a preset does."
      message :save, "Save", doc: "The button that saves a new preset."
    end

    stories do
      story :default do
        description "The user's presets, one of them active and changed, and a shared one."

        props presets: [
                %{id: "p1", name: "Fermenting IPAs", shared: false, can_change: true},
                %{id: "p2", name: "Late", shared: true, can_change: true},
                %{id: "p3", name: "This week", owner: "Ada", shared: true, can_change: false}
              ],
              active: "p1",
              changed: true,
              can_share: true,
              delete_confirm: "Delete this preset?"

        handles [:apply, :save, :update, :rename, :share, :delete]
        part :trigger
        part :list
        part :manage
        text :summary, "Fermenting IPAs (changed)"
      end

      story :empty do
        description "No presets yet."

        handles [:apply, :save]
        part :empty
        no_part :list
        part :save_open
        no_part :summary
        no_part :manage
      end

      story :apply_only do
        description "Presets without actions: nobody handles save or the Manage actions."

        props presets: [%{id: "p1", name: "Fermenting IPAs", shared: false, can_change: true}]
        handles [:apply]
        no_part :manage
        no_part :save
      end

      story :german do
        locale "de"

        props presets: [
                %{id: "p1", name: "Gärende IPAs", shared: true, can_change: true},
                %{id: "p2", name: "Diese Woche", owner: "Ada", shared: true, can_change: false}
              ],
              active: "p1"

        handles [:apply, :save, :rename]
        text :trigger_label, "Vorlagen"
      end
    end

    conformance do
      behavior "a preset sends apply and closes the panel" do
        story :default
        click part: :trigger
        open part: :panel
        click text: "Late"
        emitted :apply, id: "p2"
        closed part: :panel
        focused part: :trigger
      end

      behavior "Manage, then Rename, sends rename with the new name" do
        story :default
        click part: :trigger
        click part: :manage
        attrs part: :manage, aria_expanded: "true"
        click part: :rename
        focused part: :rename_input
        press "End"
        press "2"
        press "Enter"
        emitted :rename, id: "p1", name: "Fermenting IPAs2"
      end

      behavior "Delete asks first, then sends delete" do
        story :default
        click part: :trigger
        click part: :manage
        click part: :delete
        focused part: :cancel_delete
        not_emitted :delete
        click part: :confirm_delete
        emitted :delete, id: "p1"
      end

      behavior "Escape goes back one step" do
        story :default
        click part: :trigger
        click part: :manage
        click part: :rename
        press "Escape"
        focused part: :rename
        press "Escape"
        focused part: :manage
        attrs part: :manage, aria_expanded: "false"
        open part: :panel
      end

      behavior "the panel opens again on its list after a press outside closed it" do
        story :default
        click part: :trigger
        click part: :manage
        attrs part: :manage, aria_expanded: "true"
        click part: :panel, outside: true
        closed part: :panel
        attrs part: :manage, aria_expanded: "false"
        click part: :trigger
        open part: :panel
        attrs part: :manage, aria_expanded: "false"
      end

      behavior "Save with a taken name shows the problem and sends no save" do
        story :default
        click part: :trigger
        click part: :save_open
        focused part: :name_input
        press "l"
        press "a"
        press "t"
        press "e"
        press "Enter"
        attrs part: :name_taken, hidden: nil
        not_emitted :save
      end
    end
  end
end
