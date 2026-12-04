defmodule Pyro.Components.Preferences do
  @moduledoc "A menu of the user preferences of the design: the theme and each mode."
  use Pyro.Component, design: "design.json"

  component :preferences do
    propagate [:color, :cursor, :font_size]
    description "A menu of the user preferences of the design: the theme and each mode."

    guide """
    Put one in the page header, or set `inline` and put it in an
    AccountMenu, so the user's settings are in one place. The button opens a
    native popover with one choice for each preference of the design, the
    theme and each mode, such as the density. Each choice is a row of icon
    buttons, a radio group named after the preference: each icon has its
    name as its accessible name and its tip, the current one is marked,
    and the arrow keys move in the row and choose. A choice applies to the
    whole page at once and stays in `localStorage`. Put the boot script in
    the page's `<head>`, so the saved choices apply before the first paint:
    `<.preferences_boot />` in LiveView's root layout, `preferencesBoot()`
    before Solid's first render.

    With `shortcuts`, a Keyboard shortcuts button opens the list of the
    page's shortcuts (a `pyro-keyboard-help` event on `window`, which
    KeyboardHelp takes), where the user changes them.

    The Language and Time zone choices follow the browser ("System")
    until the user picks one. A pick stays in `localStorage` and a cookie, and fires a
    `pyro-locale` event on `window`: Solid's `LocaleProvider` takes it at
    once, LiveView reloads the page (the generated `pyroParams()`).

    Every choice also fires `pyro-preference` on `window` with its `key`
    (the attribute, such as `data-theme`, or `pyro-locale`) and its `value`
    (empty for the default), so an app can keep the user's choices on the
    server.
    """

    controller "preferences.ts"

    prop :label, :string,
      text?: true,
      doc: "The text of the button, and the name of the choices. Without it, \"Preferences\"."

    prop :inline, :boolean,
      default: false,
      reflect?: true,
      doc:
        "When true, the choices show in place, a group with no button and no popover, as in an AccountMenu."

    prop :shortcuts, :boolean,
      default: false,
      doc:
        "When true, a Keyboard shortcuts button opens the list of the page's shortcuts, where the user changes them (KeyboardHelp)."

    prop :locales, {:list, {:map, [value: :string, label: :string]}},
      default: [%{value: "en", label: "English"}, %{value: "de", label: "Deutsch"}],
      doc:
        "The choices of the Language select: each locale tag and its name in its own language. The first choice, \"System\", follows the browser."

    prop :time_zones, {:list, :string},
      default: [
        "Etc/UTC",
        "America/Los_Angeles",
        "America/Denver",
        "America/Chicago",
        "America/New_York",
        "America/Sao_Paulo",
        "Europe/London",
        "Europe/Berlin",
        "Europe/Athens",
        "Africa/Johannesburg",
        "Asia/Dubai",
        "Asia/Kolkata",
        "Asia/Shanghai",
        "Asia/Tokyo",
        "Australia/Sydney",
        "Pacific/Auckland"
      ],
      doc:
        "The choices of the Time zone select, IANA names. The first choice, \"System\", follows the browser."

    messages do
      message :label, "Preferences", doc: "The text of the button, when the page gives none."
      message :theme, "Theme", doc: "The label of the theme choice."
      message :light, "Light", doc: "The light theme."
      message :dark, "Dark", doc: "The dark theme."

      message :system, "System",
        doc:
          "The platform's setting: the system's for the theme and the contrast, the browser's for the language and the time zone."

      message :density, "Density", doc: "The label of the density choice."
      message :comfortable, "Comfortable", doc: "The roomy density."
      message :compact, "Compact", doc: "The dense density."
      message :contrast, "Contrast", doc: "The label of the contrast choice."
      message :standard, "Standard", doc: "The standard contrast."
      message :more, "More", doc: "More contrast."
      message :language, "Language", doc: "The label of the language choice."
      message :time_zone, "Time zone", doc: "The label of the time zone choice."

      message :shortcuts, "Shortcuts", doc: "The label of the keyboard shortcuts."

      message :change_shortcuts, "Keyboard shortcuts",
        doc: "The button that opens the list of the shortcuts."
    end

    helper :icon_for do
      arg :value, :string

      returns {:enum,
               [:sun, :moon, :monitor, :"rows-2", :"rows-3", :"circle-half", :contrast, :settings]}

      doc "The icon of a value of a preference; `settings` for a value without one (`iconic` is false)."

      examples [
        {["light"], :sun},
        {["dark"], :moon},
        {["system"], :monitor},
        {["comfortable"], :"rows-2"},
        {["compact"], :"rows-3"},
        {["standard"], :"circle-half"},
        {["more"], :contrast},
        {["sepia"], :settings}
      ]

      body do
        if value == "light",
          do: :sun,
          else:
            if(value == "dark",
              do: :moon,
              else:
                if(value == "system",
                  do: :monitor,
                  else:
                    if(value == "comfortable",
                      do: :"rows-2",
                      else:
                        if(value == "compact",
                          do: :"rows-3",
                          else:
                            if(value == "standard",
                              do: :"circle-half",
                              else: if(value == "more", do: :contrast, else: :settings)
                            )
                        )
                    )
                )
            )
      end
    end

    helper :iconic do
      arg :value, :string
      returns :boolean
      doc "Whether a value of a preference has an icon; one without shows its name."
      examples [{["dark"], true}, {["sepia"], false}]

      body do
        value in ["light", "dark", "system", "comfortable", "compact", "standard", "more"]
      end
    end

    template ~PYRO"""
    <div>
      <Pyro.Components.Button
        :if={not inline}
        :part="trigger"
        variant={:outline}
        label={label || msg(:label)}
        popovertarget={id_of(:menu)}
      />
      <div
        :part="menu"
        id={id_of(:menu)}
        popover={if inline, do: nil, else: "auto"}
        role={if inline, do: "group", else: "dialog"}
        aria-label={label || msg(:label)}
      >
        <div :for={pref <- preferences()} :key={pref.name} :part="field design_field">
          <span :part="field_label design_label" id={id_of(:design_label) <> "-" <> pref.name}>
            {msg(pref.name)}
          </span>
          <div
            :part="choices"
            role="radiogroup"
            aria-labelledby={id_of(:design_label) <> "-" <> pref.name}
            data-preference={pref.name}
          >
            <label :for={value <- pref.values} :key={value} :part="choice" data-value={value}>
              <input
                :part="radio"
                type="radio"
                name={id_of(:menu) <> "-" <> pref.name}
                value={value}
                checked={value == pref.default}
                aria-label={msg(value)}
                data-attribute={pref.attribute}
                data-default={pref.default}
                :on-change={controller(:choose)}
              />
              <Pyro.Components.Icon
                :if={iconic(value)}
                :part="choice_icon"
                name={icon_for(value)}
              />
              <span :else :part="choice_text" aria-hidden="true">{msg(value)}</span>
              <span :part="tip" aria-hidden="true">{msg(value)}</span>
            </label>
          </div>
        </div>
        <label :part="field language_field">
          <span :part="field_label language_label">{msg(:language)}</span>
          <select
            :part="select language_select"
            :concept={field(:standard, nil, :sm)}
            name="language"
            data-key="pyro-locale"
            :on-change={controller(:choose)}
          >
            <option value="">{msg(:system)}</option>
            <option :for={l <- locales} value={l.value}>{l.label}</option>
          </select>
        </label>
        <label :part="field time_zone_field">
          <span :part="field_label time_zone_label">{msg(:time_zone)}</span>
          <select
            :part="select time_zone_select"
            :concept={field(:standard, nil, :sm)}
            name="time_zone"
            data-key="pyro-time-zone"
            :on-change={controller(:choose)}
          >
            <option value="">{msg(:system)}</option>
            <option :for={z <- time_zones} value={z}>{z}</option>
          </select>
        </label>
        <div :if={shortcuts} :part="field shortcuts_field">
          <span :part="field_label shortcuts_label">{msg(:shortcuts)}</span>
          <button
            :part="shortcuts"
            :concept={control(:outline, nil, :sm)}
            type="button"
            :on-click={controller(:shortcuts)}
          >
            {msg(:change_shortcuts)}
          </button>
        </div>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: inline-block;
    }

    /* The menu sits under the button, its implicit anchor. */
    [part~="menu"] {
      inset: auto;
      position-area: block-end span-inline-end;
      position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline;
      margin: --space(1);
      padding: --space(3);
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
    }

    /* In place: no box of its own. */
    :host([data-inline]) {
      display: block;
    }

    :host([data-inline]) [part~="menu"] {
      position: static;
      margin: 0;
      padding: 0;
      border: 0;
      background: none;
      box-shadow: none;
    }

    [part~="field"] {
      display: grid;
      grid-template-columns: 7rem minmax(0, 1fr);
      gap: --space(2);
      align-items: center;
      font-size: --font-size(small);
    }

    [part~="field"] + [part~="field"] {
      margin-block-start: --space(2);
    }

    [part~="field-label"] {
      color: --color(neutral, contrast_muted);
    }

    [part~="select"] {
      min-inline-size: 0;
      font-family: inherit;
    }

    /* A row of icon buttons, one per value; the chosen one is raised. */
    [part~="choices"] {
      display: inline-flex;
      gap: --space(1);
      justify-self: start;
      padding: --border-width(strong);
      border: solid --border-width(control) --color(neutral, selected);
      border-radius: --radius(control);
      background-color: --color(neutral, subtle);
    }

    [part~="choice"] {
      position: relative;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      min-inline-size: --size(control_sm);
      block-size: --size(control_sm);
      padding-inline: --space(2);
      border: solid --border-width(control) transparent;
      border-radius: --radius(small);
      color: --color(neutral, contrast_muted);
      cursor: pointer;
      transition: background-color --duration(fast) --easing(standard);

      &:hover {
        background-color: --color(neutral, hover);
        color: --color(neutral, contrast);
      }

      &:has(:checked) {
        border-color: --color(neutral, accent);
        background-color: --color(neutral, surface);
        color: --color(primary, contrast);
        box-shadow: --shadow(floating);
      }

      &:has(:focus-visible) {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: --border-width(control);
      }
    }

    /* The radio covers its icon: it takes the clicks and the focus, and
       shows nothing itself. */
    [part~="radio"] {
      position: absolute;
      inset: 0;
      margin: 0;
      opacity: 0;
      cursor: pointer;
    }

    [part~="choice-text"] {
      font-weight: --font-weight(medium);
    }

    /* The name of the value: under it, on hover and on keyboard focus. */
    [part~="tip"] {
      position: absolute;
      inset-block-start: calc(100% + --space(1));
      inset-inline-start: 50%;
      z-index: 10;
      display: none;
      padding: --space(1) --space(2);
      border-radius: --radius(small);
      background-color: --color(neutral, contrast);
      color: --color(neutral, surface);
      box-shadow: --shadow(floating);
      font-size: --font-size(caption);
      font-weight: --font-weight(medium);
      line-height: 1.3;
      white-space: nowrap;
      pointer-events: none;
      transform: translateX(-50%);
    }

    [part~="choice"]:hover [part~="tip"], [part~="choice"]:has(:focus-visible) [part~="tip"] {
      display: block;
    }
    """

    stories do
      story :default do
        root tag: :div
        part :trigger
      end

      story :label do
        props label: "Display"
        part :trigger
      end

      story :shortcuts do
        props shortcuts: true
        part :shortcuts
      end

      story :german do
        locale "de"
        part :trigger
      end

      # In place, as in an AccountMenu: the choices without the button.
      story :inline do
        props inline: true, shortcuts: true
        root attrs: [data_inline: true]
        no_part :trigger
        part :choices
        part :radio
        part :choice_icon
        part :tip
      end
    end

    conformance do
      expect "in place, there is no button" do
        given inline: true
        root attrs: [data_inline: true]
        no_part :trigger
        part :choices
      end

      behavior "in place, the choices are a named group, not a popover" do
        story :inline
        attrs part: :menu, role: "group", aria_label: "Preferences", popover: nil
        visible part: :choices
      end

      behavior "the tip of a choice shows on hover" do
        story :inline
        not_visible part: :tip
        hover part: :choice
        visible part: :tip
      end
    end
  end
end
