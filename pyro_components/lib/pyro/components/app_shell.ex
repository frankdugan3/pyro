defmodule Pyro.Components.AppShell do
  @moduledoc "The frame of an app: a skip link, a sidebar or a top bar, a header and the main content."
  use Pyro.Component, design: "design.json"

  component :app_shell do
    composite? true
    propagate [:color, :font, :font_family, :font_size, :line_height]

    description "The frame of an app: a skip link, a sidebar or a top bar, a header and the main content."

    guide """
    Use one app shell around every page of an app. Put the logo or the name
    of the app in the `brand` slot, the app's menu (a nav menu) in the `nav`
    slot, the content of the header in `header_start` (such as a search or
    the page's title) and `header_end` (such as the user's menu), and the
    page in the default slot, which is the `<main>` of the page.

    With `layout` sidebar (the default), the brand and the menu are a
    column at the start side; with `top_bar`, they are a bar above the
    header (give the nav menu a horizontal orientation too). The header
    stays at the top while the page scrolls. A "Skip to content" link, the
    first stop of the Tab key, moves the focus to the main content.

    On a phone (up to 40rem wide), the sidebar or the top bar is a menu
    button in the header, which opens a drawer at the start side with the
    brand and the menu. The caller owns `menu_open`: the menu button sends
    `open_menu`, and the drawer's close button, Escape, a press on the
    backdrop, the Back button, a link of the menu and a window that grows
    wider than a phone send `close_menu` with the reason. The drawer makes
    the page inert, and gives the focus back to the menu button when it
    closes.

    A `collapsible` sidebar has a button at its end that collapses it to a
    rail of icons and expands it again (its name follows the state,
    "Collapse sidebar" or "Expand sidebar", and `aria-expanded` says
    whether the sidebar is full): the nav items and groups then show
    only their icons (give each one an icon), and their labels stay for
    assistive technology. Without `collapsed`, the shell keeps its own
    state, expanded at the start. With `collapsed`, the app owns it: the
    button sends `toggle_sidebar` with the next value, and the app sets
    `collapsed` to it and remembers it, such as in the user's settings, so
    the next page opens the same way. A phone always has the drawer.
    """

    controller "app_shell.ts", emits: [:close_menu]

    prop :layout, {:enum, [:sidebar, :top_bar]},
      default: :sidebar,
      reflect?: true,
      doc: "Where the brand and the menu are: a sidebar at the start side, or a bar at the top."

    prop :menu_open, :boolean,
      default: false,
      doc:
        "When true, the menu shows as a drawer, on a phone. The caller sets it to true on `open_menu` and to false on `close_menu`."

    prop :collapsible, :boolean,
      default: false,
      doc:
        "When true, the sidebar has a button that collapses it to a rail of icons. Only with `layout` sidebar."

    prop :collapsed, :boolean,
      doc:
        "Whether a collapsible sidebar is collapsed to icons. Without a value, the shell keeps its own state, expanded at the start."

    slot :brand, doc: "The logo or the name of the app, at the top of the sidebar or the top bar."
    slot :nav, doc: "The menu of the app, such as a nav menu."
    slot :header_start, doc: "The start of the header, such as a search or the title of the page."
    slot :header_end, doc: "The end of the header, such as the user's menu."
    slot :inner_block, doc: "The page: the content of `<main>`."

    event :open_menu, doc: "The user pressed the menu button on a phone. Set `menu_open` to true."

    event :close_menu,
      detail: [reason: {:enum, [:close, :escape, :outside, :back, :navigate, :resize]}],
      doc:
        "The phone menu should close: the drawer's close button (`close`), Escape (`escape`), a press on the backdrop (`outside`), the Back button (`back`), a link of the menu (`navigate`), or a window wider than a phone (`resize`). Set `menu_open` to false."

    event :toggle_sidebar,
      detail: [collapsed: :boolean],
      doc:
        "The user collapsed or expanded a collapsible sidebar. The detail holds the next value: set `collapsed` to it, and remember it."

    state :own_collapsed, :boolean,
      default: false,
      doc: "Whether the sidebar is collapsed, without `collapsed`."

    action :toggle_sidebar do
      set :own_collapsed, not if(collapsed == nil, do: own_collapsed, else: collapsed)
      emit :toggle_sidebar, collapsed: own_collapsed
    end

    messages do
      message :collapse_sidebar, "Collapse sidebar",
        doc: "The accessible name of the button that collapses the full sidebar to icons."

      message :expand_sidebar, "Expand sidebar",
        doc: "The accessible name of the button that expands the sidebar from its icons."

      message :skip, "Skip to content", doc: "The link that moves the focus to the main content."

      message :open_menu, "Open the menu",
        doc: "The accessible name of the menu button on a phone."

      message :menu, "Menu", doc: "The title of the drawer of the menu on a phone."
    end

    template ~PYRO"""
    <div>
      <a
        :part="skip"
        :concept={control(:solid, nil, :md)}
        href={"#" <> id_of(:main)}
        :on-click={controller(:skip)}
      >
        {msg(:skip)}
      </a>
      <div
        :part="sidebar"
        data-rail={collapsible and layout == :sidebar and
          if(collapsed == nil, do: own_collapsed, else: collapsed) and ""}
      >
        <div :if={slotted?(:brand)} :part="brand"><:slot name="brand" /></div>
        <div :if={slotted?(:nav) and not menu_open} :part="nav"><:slot name="nav" /></div>
        <div :if={collapsible and layout == :sidebar} :part="rail">
          <button
            type="button"
            :part="collapse"
            :concept={control(:ghost, nil, :sm)}
            aria-label={if(if(collapsed == nil, do: own_collapsed, else: collapsed),
              do: msg(:expand_sidebar),
              else: msg(:collapse_sidebar)
            )}
            aria-expanded={not if(collapsed == nil, do: own_collapsed, else: collapsed)}
            :on-click={toggle_sidebar()}
          >
            <Pyro.Components.Icon name="chevrons-left" size={:sm} />
          </button>
        </div>
      </div>
      <div :part="page">
        <header :part="page_header">
          <span :if={slotted?(:nav)} :part="menu_box">
            <Pyro.Components.IconButton
              :part="menu"
              label={msg(:open_menu)}
              icon="menu"
              variant={:ghost}
              expanded={menu_open}
              controls={id_of(:drawer)}
              :on-click={emit(:open_menu)}
            />
          </span>
          <div :part="start"><:slot name="header_start" /></div>
          <div :part="end"><:slot name="header_end" /></div>
        </header>
        <main :part="main" id={id_of(:main)} tabindex="-1">
          <:slot />
        </main>
      </div>
      <Pyro.Components.Drawer
        :if={slotted?(:nav)}
        :part="drawer"
        id={id_of(:drawer)}
        open={menu_open}
        side={:start}
        title={msg(:menu)}
        :on-dismiss={emit(:close_menu)}
      >
        <:meta :if={slotted?(:brand)}><:slot name="brand" /></:meta>
        <div :part="drawer_nav" :on-click={controller(:nav_click)}><:slot name="nav" /></div>
      </Pyro.Components.Drawer>
    </div>
    """

    style ~CSS"""
    /* The sidebar's column is as wide as the sidebar: a rail when it is
       collapsed. */
    :host {
      display: grid;
      grid-template-columns: auto minmax(0, 1fr);
      min-block-size: 100dvh;
    }

    /* Skip to content: out of sight until it has the focus. */
    [part~="skip"] {
      position: fixed;
      inset-block-start: --space(2);
      inset-inline-start: --space(2);
      z-index: --z(popover);
      translate: 0 calc(-100% - --space(4));
    }

    [part~="skip"]:focus {
      translate: none;
    }

    /* The sidebar is the container `app-sidebar`: a nav item or group in it
       shows only its icon once it is a rail. */
    [part~="sidebar"] {
      position: sticky;
      inset-block-start: 0;
      display: flex;
      container: app-sidebar / inline-size;
      flex-direction: column;
      inline-size: --width(sidebar);
      block-size: 100dvh;
      border-inline-end: solid --border-width(control) --color(neutral, muted);
      background-color: --color(neutral, subtle);
    }

    /* Collapsed: a rail of icons. */
    [part~="sidebar"]:is([data-rail]) {
      inline-size: calc(--size(control) + 4 * --space(2));
    }

    [part~="sidebar"]:is([data-rail]) [part~="brand"] {
      justify-content: center;
      padding-inline: --space(1);
      overflow: hidden;
    }

    [part~="sidebar"]:is([data-rail]) [part~="nav"] {
      padding-inline: --space(1);
    }

    [part~="rail"] {
      display: flex;
      flex: none;
      justify-content: flex-end;
      padding: --space(2);
      border-block-start: solid --border-width(control) --color(neutral, muted);
    }

    [part~="sidebar"]:is([data-rail]) [part~="rail"] {
      justify-content: center;
    }

    /* The chevrons point to where the sidebar goes: to the start side to
       collapse, to the end side to expand. */
    [part~="sidebar"]:is([data-rail]) [part~="collapse"], [part~="collapse"]:dir(rtl) {
      scale: -1 1;
    }

    [part~="sidebar"]:is([data-rail]) [part~="collapse"]:dir(rtl) {
      scale: none;
    }

    [part~="brand"] {
      display: flex;
      flex: none;
      gap: --space(2);
      align-items: center;
      min-inline-size: 0;
      block-size: --size(app_header);
      padding-inline: --space(4);
      border-block-end: solid --border-width(control) --color(neutral, muted);
    }

    [part~="nav"] {
      flex: 1;
      min-block-size: 0;
      padding: --space(3) --space(2) --space(6);
      overflow-y: auto;
      overscroll-behavior: contain;
    }

    [part~="page"] {
      display: flex;
      flex-direction: column;
      min-inline-size: 0;
    }

    [part~="page-header"] {
      position: sticky;
      inset-block-start: 0;
      z-index: --z(sticky);
      display: flex;
      gap: --space(3);
      align-items: center;
      block-size: --size(app_header);
      padding-inline: --space(6);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      background-color: --color(neutral, surface);
    }

    [part~="menu-box"] {
      display: none;
    }

    [part~="start"] {
      display: flex;
      flex: 1;
      gap: --space(3);
      align-items: center;
      min-inline-size: 0;
    }

    [part~="end"] {
      display: flex;
      flex: none;
      gap: --space(2);
      align-items: center;
    }

    /* The page fills the main area; a page frame sets a narrower width. */
    [part~="main"] {
      flex: 1;
      min-inline-size: 0;
      padding: --space(6) --space(6) --space(12);
      scroll-margin-block: --size(app_header) 0;
      outline: none;
    }

    [part~="drawer-nav"] {
      margin-inline: calc(-1 * --space(2));
    }

    /* A tablet: a tighter frame. */
    @media (width <= 64rem) {
      [part~="page-header"] {
        padding-inline: --space(4);
      }

      [part~="main"] {
        padding: --space(5) --space(4) --space(12);
      }
    }

    /* The top bar: the brand and the menu above the header, wider than a
       phone. */
    @media (width > 40rem) {
      :host([data-layout="top_bar"]) {
        grid-template-columns: minmax(0, 1fr);
      }

      :host([data-layout="top_bar"]) [part~="sidebar"] {
        z-index: --z(sticky_top);
        flex-direction: row;
        gap: --space(4);
        align-items: center;
        inline-size: auto;
        block-size: --size(app_header);
        padding-inline-end: --space(6);
        border-inline-end: 0;
        border-block-end: solid --border-width(control) --color(neutral, muted);
      }

      :host([data-layout="top_bar"]) [part~="brand"] {
        border-block-end: 0;
      }

      :host([data-layout="top_bar"]) [part~="nav"] {
        flex: 1;
        min-inline-size: 0;
        padding: 0;
        overflow: visible;
      }

      :host([data-layout="top_bar"]) [part~="page-header"] {
        inset-block-start: --size(app_header);
      }

      :host([data-layout="top_bar"]) [part~="main"] {
        scroll-margin-block: calc(2 * --size(app_header)) 0;
      }
    }

    /* A phone: the menu button opens the drawer. */
    @media (width <= 40rem) {
      :host {
        grid-template-columns: minmax(0, 1fr);
      }

      [part~="sidebar"] {
        display: none;
      }

      [part~="menu-box"] {
        display: inline-flex;
      }

      [part~="page-header"] {
        gap: --space(2);
        padding-inline: --space(2);
      }

      [part~="main"] {
        padding: --space(4) --space(3) --space(12);
      }
    }
    """

    stories do
      story :default do
        slots brand: "Brewery",
              nav: "Batches · Recipes · Tanks",
              header_start: "Batches",
              header_end: "Ada",
              inner_block: {:lorem, 24}

        handles [:open_menu, :close_menu]
        root tag: :div, attrs: [data_layout: "sidebar"]
        part :skip
        part :sidebar
        part :brand
        part :nav
        part :page_header
        part :menu
        part :main
        text :skip, "Skip to content"
        text :start, "Batches"
        text :end, "Ada"
      end

      story :top_bar do
        props layout: :top_bar

        slots brand: "Brewery",
              nav: "Batches · Recipes · Tanks",
              header_start: "Batches",
              inner_block: {:lorem, 24}

        handles [:open_menu, :close_menu]
        root attrs: [data_layout: "top_bar"]
      end

      story :menu_open do
        props menu_open: true

        slots brand: "Brewery",
              nav: "Batches · Recipes · Tanks",
              header_start: "Batches",
              inner_block: {:lorem, 12}

        handles [:open_menu, :close_menu]
        no_part :nav
        part :drawer_nav
        text :drawer_nav, "Batches · Recipes · Tanks"
      end

      story :german do
        locale "de"
        slots nav: "Chargen · Rezepte", inner_block: {:lorem, 12}
        handles [:open_menu, :close_menu]
        text :skip, "Zum Inhalt springen"
      end

      story :collapsible do
        description "A sidebar that collapses to a rail of icons, with its own state."
        props collapsible: true

        slots brand: "B",
              nav: [
                {Pyro.Components.NavMenu, [label: "Main"],
                 [
                   inner_block: [
                     {Pyro.Components.NavItem,
                      [navigate: "#batches", icon: "flask", current: true],
                      [inner_block: "Batches"]},
                     {Pyro.Components.NavItem, [navigate: "#recipes", icon: "book"],
                      [inner_block: "Recipes"]}
                   ]
                 ]}
              ],
              header_start: "Batches",
              inner_block: {:lorem, 12}

        handles [:open_menu, :close_menu, :toggle_sidebar]
        part :rail
        part :collapse
      end

      story :collapsed do
        description "The app owns the state: the sidebar is a rail of icons."
        props collapsible: true, collapsed: true

        slots brand: "B",
              nav: [
                {Pyro.Components.NavMenu, [label: "Main"],
                 [
                   inner_block: [
                     {Pyro.Components.NavItem,
                      [navigate: "#batches", icon: "flask", current: true],
                      [inner_block: "Batches"]},
                     {Pyro.Components.NavItem,
                      [navigate: "#recipes", icon: "book", count: 3, count_label: "late"],
                      [inner_block: "Recipes"]}
                   ]
                 ]}
              ],
              header_start: "Batches",
              inner_block: {:lorem, 12}

        handles [:open_menu, :close_menu, :toggle_sidebar]
        part :rail
        part :collapse
      end
    end

    conformance do
      expect "without a menu there is no menu button and no drawer" do
        slots inner_block: "The page."
        no_part :menu
        no_part :drawer
        no_part :brand
      end

      behavior "the skip link moves the focus to the main content" do
        story :default
        focus part: :skip
        press "Enter"
        focused part: :main
      end

      behavior "a wide screen shows the sidebar, not the menu button" do
        story :default
        visible part: :nav
        not_visible part: :menu
      end

      behavior "on a phone the menu button opens the menu" do
        story :default
        viewport {390, 844}
        not_visible part: :nav
        visible part: :menu
        click part: :menu
        emitted :open_menu
      end

      behavior "the rail button collapses and expands the sidebar" do
        story :collapsible
        attrs part: :collapse, aria_label: "Collapse sidebar", aria_expanded: "true"
        click part: :collapse
        emitted :toggle_sidebar, collapsed: true
        attrs part: :collapse, aria_label: "Expand sidebar", aria_expanded: "false"
        click part: :collapse
        emitted :toggle_sidebar, collapsed: false
        attrs part: :collapse, aria_label: "Collapse sidebar", aria_expanded: "true"
      end

      behavior "on a phone Escape closes the open menu" do
        story :menu_open
        viewport {390, 844}
        visible part: :drawer_nav
        press "Escape"
        emitted :close_menu, reason: "escape"
      end
    end
  end
end
