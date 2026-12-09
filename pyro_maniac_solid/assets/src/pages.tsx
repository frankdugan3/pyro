// The pages of the app and the routes of the server.
//
// `ServerFallback` is the app router's route of the paths that no page
// matches (`*404`): such a path is a route of the server (a LiveView), which
// loads in full, unless the server already answered it with the app (the
// document's own URL), which is then a page that does not exist.
//
// `PageAccess` checks the page of a route as the navigation checks its item
// (the page's `authorize_with`, the item's `authorizer`, the companion's
// `page`): a page that the navigation hides from the actor does not open by
// its URL either. The policies still protect the data.

import { Show, type ParentProps } from 'solid-js';
import type { JSX } from '@solidjs/web';
import { usePyro } from './context';
import { matchRoute } from './layers';
import { createQuery } from './query';

// The URL that the server answered with the app: the document's own.
const landed = typeof window !== 'undefined' ? window.location.href : '';

/** Whether the current URL is the one that loaded the app (no navigation of the router since). */
export function landedHere(): boolean {
  return typeof window !== 'undefined' && window.location.href === landed;
}

export interface ServerFallbackProps {
  /** What shows for a path of neither the app nor the server (the app's 404 page). */
  fallback: JSX.Element;
}

/**
 * The route of the paths of no page (`{ path: '*404', component: () =>
 * <ServerFallback fallback={<NotFound />} /> }`): a path that the router
 * reached from the app (a link) loads in full, as a route of the server; the
 * URL that loaded the app shows `fallback`.
 */
export function ServerFallback(props: ServerFallbackProps): JSX.Element {
  if (landedHere()) return props.fallback;
  // The router has put the URL in the history already: replace it with the
  // server's page.
  window.location.replace(window.location.href);
  return null;
}

// The answers of the companion, by route, for the life of the page.
const answers = new Map<string, Promise<boolean>>();

/** Forgets the answers of `PageAccess` (the actor changed; tests). */
export function resetPageAccess(): void {
  answers.clear();
}

export interface PageAccessProps extends ParentProps {
  /**
   * The route of the page (`/batches/:id`). Default: the app's page route
   * (`routes` of the provider) that the current location matches.
   */
  route?: string;
}

/**
 * Shows its children, the page of a route, when the actor may open it,
 * else a "not allowed" state. Put it around the routed page in the frame
 * (`<PageAccess>{props.children}</PageAccess>`); `LayerHost` checks its
 * layers too.
 */
export function PageAccess(props: PageAccessProps): JSX.Element {
  const pyro = usePyro();

  const route = () => {
    if (props.route) return props.route;
    const routes = pyro.routes;
    return routes ? (matchRoute(routes, pyro.router.location().pathname)?.route.path ?? null) : null;
  };

  const answer = createQuery(route, (path) => {
    let allowed = answers.get(path);
    if (!allowed) {
      // A failed check opens the page: the policies protect its data.
      allowed = pyro.companion.page(path).then(
        (data) => data.allowed !== false,
        () => true,
      );
      answers.set(path, allowed);
    }
    return allowed.then((ok) => ({ path, ok }));
  });

  // The answer of this route (the query keeps the last one while it asks).
  const allowed = (): boolean | undefined => {
    const path = route();
    if (path === null) return true;
    const data = answer.data();
    return data?.path === path ? data.ok : undefined;
  };

  return (
    <Show
      when={allowed() === true}
      fallback={
        <Show when={allowed() === false}>
          <pyro.ui.ErrorState title={pyro.m('notAllowed')} message={pyro.m('notAllowedPage')} />
        </Show>
      }
    >
      {props.children}
    </Show>
  );
}
