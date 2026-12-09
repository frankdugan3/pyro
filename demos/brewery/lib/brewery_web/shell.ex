defmodule BreweryWeb.Shell do
  @moduledoc """
  The shell around the pages: the menu of `BreweryWeb.Navigation` (the
  pages that the user may open, by each page's `authorize_with`), its
  command palette (`mod+k`, or the header's Command palette button,
  `:pm-palette-toggle`), the brand (G D goes to the dashboard), the
  page's keyboard shortcuts (KeyboardHelp: `?` lists them, and the
  account menu's Keyboard shortcuts opens them to change), the user's
  notifications (a notification about a batch or a shipment opens it;
  Mark all read reads them all), and the account
  menu of the user of the session (`actor`, `actor:` of `BreweryWeb.UI`):
  the user and the role, the preferences (theme, density, contrast,
  language, time zone; kept on the server,
  `Brewery.Accounts.UserPreferences`), and Sign out, a route of the
  server. Without a user, the preferences have their own button. On a
  phone, the menu button opens the menu
  in a drawer, which a link of the menu closes (`:pm-navigation` keeps
  `menu_open`).
  """
  use BreweryWeb.UI, :component

  component :shell do
    slot :inner_block, doc: "The page."

    template ~PYRO"""
    <div>
      <AppShell :pm-navigation={BreweryWeb.Navigation}>
        <:brand>
          <a :part="logo" href="/" aria-label="Brewery, the dashboard" :shortcut="go_dashboard: G D  # Dashboard">
            <span :part="logo_mark" aria-hidden="true"></span>
            <span :part="logo_name">Brewery</span>
          </a>
        </:brand>
        <:header_end>
          <Notifications :if={actor != nil} :pm-notifications={{[batch: BreweryWeb.BatchPage, shipment: BreweryWeb.ShipmentPage], Brewery.Production.Notification}} />
          <IconButton icon="command" label="Command palette" size={:sm} tip :pm-palette-toggle={BreweryWeb.Navigation} />
          <AccountMenu :if={actor != nil} name={if(actor.name != nil, do: actor.name, else: actor.email)}>
            <:detail>Role: {pm_text(actor.role)}</:detail>
            <Preferences inline shortcuts />
            <:actions>
              <LinkButton icon="log-out" variant={:ghost} size={:sm} :pm-to="/sign-out">Sign out</LinkButton>
            </:actions>
          </AccountMenu>
          <Preferences :else shortcuts />
        </:header_end>
        <:slot />
      </AppShell>
      <KeyboardHelp />
    </div>
    """

    style(~CSS"""
    :host {
      display: contents;
    }
    """)
  end
end
