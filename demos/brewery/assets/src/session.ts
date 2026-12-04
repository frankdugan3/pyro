// The user of the session: the server writes it into the shell of the app
// (BreweryWeb.PageController.app/2). The data comes from the RPC.

export interface CurrentUser {
  id: string;
  email: string;
  name: string | null;
  role: 'admin' | 'manager' | 'brewer' | 'quality' | 'sales' | 'viewer';
  /** The locale and the time zone of the user (`PyroManiac.Scope.pyro_scope/1`). */
  scope?: { locale: string; time_zone: string };
  /** The saved choices of Preferences (`PyroManiac.Preferences.values/2`). */
  preferences?: Record<string, string>;
}

let cached: CurrentUser | null | undefined;

export function currentUser(): CurrentUser | null {
  if (cached !== undefined) return cached;
  try {
    const el = typeof document !== 'undefined' ? document.getElementById('current-user') : null;
    cached = el?.textContent ? (JSON.parse(el.textContent) as CurrentUser) : null;
  } catch {
    cached = null;
  }
  return cached;
}
