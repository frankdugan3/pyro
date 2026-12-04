// The Solid interface of the brewery: the shell (BreweryWeb.Shell: the menu
// of BreweryWeb.Navigation, the command palette, the header with the brand,
// the settings and the account menu), the router of the pages, the layers
// over them (a batch opened as a modal, its comments in a drawer:
// `LayerHost`), and the provider of PyroManiac.Solid, which gives the
// templates the user of the session (`actor`) and keeps the choices of
// Preferences on the server (Brewery.Accounts.UserPreferences).

import { createRouter, useBeforeLeave, useLocation, useNavigate, type RouteDefinition } from '@solidjs/router';
import { createSocket, LayerHost, PyroManiacProvider, usePyro, type RouterAdapter } from 'pyro-maniac-solid';
import * as rpc from '~/generated/ash_rpc';
import { LocaleProvider } from '@pyro/solid';
import { currentUser } from '~/session';
import NotFound from '~/pages/NotFound';
import { routes as pages } from '~/pyro_maniac/routes';
import { Shell as AppFrame } from '~/pyro_maniac/shell';

// The pages of BreweryWeb.UI (`~/pyro_maniac/routes`, written by `mix
// compile`; the dashboard is BreweryWeb.DashboardPage, at `/`), then the 404.
const routes: RouteDefinition[] = [
  ...pages.map((page) => ({ path: page.path, component: page.component })),
  { path: '*404', component: NotFound },
];

export const Router = createRouter({ routes });

// One socket for the channels of the pages (realtime and presence).
const socket = typeof window !== 'undefined' ? createSocket('/pyro_maniac/socket') : null;

export default function App() {
  return <Router>{(props) => <Root>{props.children}</Root>}</Router>;
}

function Root(props: { children: any }) {
  const location = useLocation();
  const navigate = useNavigate();
  const router: RouterAdapter = {
    location: () => ({ pathname: location.pathname, search: location.search }),
    navigate: (href, options) => navigate(href, { replace: options?.replace }),
  };

  // The locale and the time zone are the user's choice in Preferences, else
  // the browser's. The texts of PyroManiac are the domain `pyro_maniac` of
  // BreweryWeb.Gettext, served by the locale plug (router.ex).
  return (
    <LocaleProvider>
      <PyroManiacProvider
        rpc={rpc}
        router={router}
        socket={socket}
        actor={currentUser}
        preferences={{ save: 'saveUserPreferences', values: currentUser()?.preferences }}
        messages={(locale) => `/pyro/locale/${locale}/pyro_maniac.json`}
      >
        <Shell>{props.children}</Shell>
      </PyroManiacProvider>
    </LocaleProvider>
  );
}

function Shell(props: { children: any }) {
  const pyro = usePyro();

  // Back, Forward, and the links that the router follows ask the guard of an
  // open form with unsaved changes.
  useBeforeLeave((event) => {
    if (event.defaultPrevented || !pyro.guard.dirty()) return;
    event.preventDefault();
    void pyro.guard.confirmLeave().then((ok) => ok && event.retry(true));
  });

  // BreweryWeb.Shell: the AppShell with the menu of BreweryWeb.Navigation
  // (the pages that the user may open), its command palette (Ctrl+K), the
  // brand, the settings and the account menu.
  return (
    <AppFrame>
      {props.children}
      {/* The pages stacked over the page: `layer=` in the URL. */}
      <LayerHost routes={pages} />
    </AppFrame>
  );
}
