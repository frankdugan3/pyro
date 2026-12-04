// The links to the routes of the app (`link_to "/path?x={field}"`): the
// template, filled from the record, opens with the router, or with a page load
// for a route of the server.

/** A route of the app: a path template filled from a record. */
export interface Route {
  template: string;
  /** The fields of the template: its name to the client field of the record. */
  fields: Record<string, string>;
  /** A route of the server (not a Solid page): a page load, not the router. */
  server: boolean;
}

/** The path of a route for a record: each `{name}` is the field of the record, encoded. */
export function fillRoute(route: Route, record: Record<string, unknown> | null | undefined): string {
  return route.template.replace(/\{([a-z_][a-zA-Z0-9_?!]*)\}/g, (_, name: string) => {
    const client = route.fields[name] ?? name;
    const value = record?.[client];
    return value === null || value === undefined ? '' : encodeURIComponent(String(value));
  });
}

/** Opens a route: the router (`go`), or a page load for a route of the server (a LiveView). */
export function openRoute(
  route: Route,
  record: Record<string, unknown> | null | undefined,
  go: (href: string) => unknown,
  assign: (href: string) => void = (href) => window.location.assign(href),
): void {
  const href = fillRoute(route, record);
  if (route.server) assign(href);
  else void go(href);
}
