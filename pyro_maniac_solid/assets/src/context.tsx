// The provider of the runtime: the components of the application, the RPC
// functions, the router, the companion, the socket, and the guard.

import { createContext, createEffect, createMemo, createSignal, Show, useContext } from 'solid-js';
import type { JSX } from '@solidjs/web';
import type { Socket } from 'phoenix';
import type { PyroComponents } from './components';
import { Companion, csrfHeaders } from './companion';
import { Guard } from './guard';
import { Rpc, type RpcModule } from './rpc';
import { loadMessages, useFormat, useLocale, type Catalog } from '@pyro/solid';
import { createPresenter, presentText, setTextPresenter } from './format';
import { pyroComponents, ToastHost } from './pyro';
import { createTranslate, messagesOf, MessagesProvider, type MessageKey, type Translate } from './messages';
import { ActionHost, isServerHref, setNavigator, setServerGuard } from './action';
import { matchRoute, setAppLocation, type LayerRoute } from './layers';
import { setLive } from './live';
import { followPreferences, type PreferencesConfig } from './preferences';

// The first day of the week of a locale: 0 Sunday, 1 Monday, 6 Saturday.
function weekStartOf(locale: string, firstDay?: number): 0 | 1 | 6 {
  let first = firstDay ?? 1;
  if (firstDay === undefined) {
    try {
      const info = new Intl.Locale(locale) as Intl.Locale & {
        getWeekInfo?: () => { firstDay: number };
        weekInfo?: { firstDay: number };
      };
      first = (info.getWeekInfo?.() ?? info.weekInfo)?.firstDay ?? 1;
    } catch {
      first = 1;
    }
  }
  return first === 7 ? 0 : first === 6 ? 6 : 1;
}

export interface RouterAdapter {
  /** The current location (reactive). */
  location: () => { pathname: string; search: string };
  navigate: (href: string, options?: { replace?: boolean }) => void;
}

export interface PyroManiacConfig {
  /**
   * The components that the runtime renders through. Default: the Pyro
   * components of `@pyro/solid` (`pyroComponents`). Spread them to replace
   * some: `{ ...pyroComponents, Button: MyButton }`.
   */
  components?: PyroComponents;
  /** The module of the generated RPC functions (`import * as rpc from "./generated/ash_rpc"`). */
  rpc: RpcModule;
  router: RouterAdapter;
  /**
   * The pages of the app (`routes` of the generated `routes.tsx`). With
   * them, a path that no page route matches is a route of the server: `go`
   * loads it with a full navigation, not with the router (a LiveView of the
   * same server); `PageAccess` checks the page of the route.
   */
  routes?: LayerRoute[];
  /** The path of the companion endpoints (default `/pyro_maniac`). */
  companionPath?: string;
  /** The path of the upload endpoint of `PyroManiac.Storage.Plug` (default `/pyro_maniac/storage`). */
  storagePath?: string;
  /** The socket of the channel of the pages (realtime and presence): `createSocket`. */
  socket?: Socket | null;
  /** The id of the actor (the key of the drafts). Default: the `id` of `actor`. */
  actorId?: () => string | null;
  /**
   * The user of the session, the actor, which the templates read as `actor`
   * (`actor:` of `PyroManiac.App`): the map of `PyroManiac.App.actor/2`,
   * which the server embeds in the page. Null when no one is signed in.
   */
  actor?: () => Actor | null;
  /**
   * The URL of the translations of the domain `pyro_maniac` for a locale:
   * the locale plug of the Pyro library, such as
   * `(locale) => \`/pyro/locale/${locale}/pyro_maniac.json\``. The labels of
   * the app and the runtime's strings are its `msgid`s
   * (`PyroManiac.Gettext`). Without it, they are English.
   *
   * The locale and the time zone are those of the Pyro `LocaleProvider`
   * around the provider (the app's).
   */
  messages?: string | ((locale: string) => string | undefined);
  /** The first day of the week: 0 Sunday, 1 Monday, 6 Saturday. Default: the `LocaleProvider`'s, else the locale's. */
  weekStartsOn?: 0 | 1 | 6;
  /** Extra headers of each request (an authorization). */
  headers?: () => Record<string, string>;
  /**
   * The user's preferences on the server (`PyroManiac.Preferences`): the
   * RPC function that saves a choice of the Preferences component, and the
   * saved values, which apply at start (`followPreferences`).
   */
  preferences?: PreferencesConfig;
}

/** The user of the session, by the client names of its resource's public fields. */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type Actor = Record<string, any>;

declare global {
  /** `actor` of the templates: `actor` of the provider. */
  // eslint-disable-next-line no-var
  var pyroManiacActor: () => Actor | null;
  /** A literal text of the templates (a `msgid` of the domain `pyro_maniac`) in the locale of the page. */
  // eslint-disable-next-line no-var
  var pyroManiacT: (msgid: string) => string;
}

globalThis.pyroManiacActor ??= () => null;
globalThis.pyroManiacT ??= (msgid) => msgid;

export interface PyroManiacContextValue extends PyroManiacConfig {
  components: PyroComponents;
  ui: PyroComponents;
  calls: Rpc;
  companion: Companion;
  guard: Guard;
  weekStart: 0 | 1 | 6;
  /** The locale of the page (the `LocaleProvider`'s). */
  locale: () => string;
  /** The translation of a `msgid` (a text of the app) in the locale of the page. */
  t: Translate;
  /** A string of the runtime, by its key, in the locale of the page. */
  m: (key: MessageKey, values?: Record<string, string | number>) => string;
  /** The catalog of the locale, once it has loaded (`{}` without `messages`); a new object for each locale. */
  catalog: () => Catalog | undefined;
  /** Navigates, after the unsaved-changes guard. */
  go: (href: string, options?: { replace?: boolean; skipGuard?: boolean }) => Promise<void>;
  /** Asks "Discard the changes to …?" (the guard). */
  ask: (name: string) => Promise<boolean>;
}

const Context = createContext<PyroManiacContextValue>();

/**
 * Whether `href` is a route of the server, which the app's router does not
 * open: a route that a link or the navigation names as the server's
 * (`pyroManiacServerRoute`), or, given the app's pages, a path that none of
 * them matches.
 */
export function serverHref(href: string, routes?: LayerRoute[]): boolean {
  if (isServerHref(href)) return true;
  if (routes === undefined) return false;
  let path = href;
  try {
    path = new URL(href, typeof document !== 'undefined' ? document.baseURI : 'http://localhost/').pathname;
  } catch {
    // Not a URL: matched as written.
  }
  return matchRoute(routes, path) === null;
}

/** Whether `href` leaves the app: an absolute URL of another origin (`https://…`, `mailto:`). */
export function externalHref(href: string): boolean {
  if (typeof window === 'undefined') return /^[a-z][a-z\d+.-]*:/i.test(href) || href.startsWith('//');
  try {
    return new URL(href, window.location.href).origin !== window.location.origin;
  } catch {
    return false;
  }
}

export function usePyro(): PyroManiacContextValue {
  return useContext(Context);
}

/**
 * Gives a subtree a router of its own, with the rest of the provider: a
 * layer's list values (a tab, a sort) read and write the layer's own URL
 * (`LayerHost`).
 */
export function RouterScope(props: { router: RouterAdapter; children: JSX.Element }) {
  const parent = usePyro();
  const value = Object.create(parent, { router: { get: () => props.router } }) as PyroManiacContextValue;
  return <Context value={value}>{props.children}</Context>;
}

export function PyroManiacProvider(props: PyroManiacConfig & { children: JSX.Element }) {
  const page = useLocale();
  // The catalog of the locale; the last one stays until the next has loaded.
  const [catalog, setCatalog] = createSignal<Catalog | undefined>(undefined);
  createEffect(
    () => (typeof props.messages === 'function' ? props.messages(page.locale()) : props.messages) ?? null,
    (url) => {
      let current = true;
      if (url === null) setCatalog({});
      else void loadMessages(url).then((loaded) => current && setCatalog({ ...loaded }));
      return () => {
        current = false;
      };
    },
  );
  const translate = createMemo(() => createTranslate(catalog()));
  const t: Translate = (msgid, values) => translate()(msgid, values);
  const messages = messagesOf(t);
  // The companion builds some texts on the server (errors): in the locale of the page.
  const headers = () => ({ ...csrfHeaders(), 'x-pyro-locale': page.locale(), ...(props.headers?.() ?? {}) });
  const guard = new Guard((name) => messages.m('discardChanges', { name }));
  const [question, setQuestion] = createSignal<{ name: string; resolve: (ok: boolean) => void } | null>(null);

  const ask = (name: string) =>
    new Promise<boolean>((resolve) => {
      setQuestion({ name, resolve });
    });
  guard.setAsker(ask);

  const value: PyroManiacContextValue = {
    get components() {
      return props.components ?? pyroComponents;
    },
    get ui() {
      return props.components ?? pyroComponents;
    },
    get rpc() {
      return props.rpc;
    },
    get routes() {
      return props.routes;
    },
    get router() {
      return props.router;
    },
    get socket() {
      return props.socket;
    },
    get messages() {
      return props.messages;
    },
    get actorId() {
      return props.actorId ?? (() => (props.actor?.()?.id as string | undefined) ?? null);
    },
    get actor() {
      return props.actor;
    },
    // The locale of the page: the server formats and translates in it (`x-pyro-locale`).
    calls: new Rpc(props.rpc, () => ({ 'x-pyro-locale': page.locale(), ...(props.headers?.() ?? {}) })),
    companion: new Companion(props.companionPath ?? '/pyro_maniac', headers, props.storagePath ?? '/pyro_maniac/storage'),
    guard,
    get weekStart() {
      return props.weekStartsOn ?? weekStartOf(page.locale(), page.firstDay());
    },
    locale: () => page.locale(),
    t,
    m: messages.m,
    catalog,
    ask,
    go: async (href, options) => {
      if (!options?.skipGuard && !(await guard.confirmLeave())) return;
      // The app's router knows only its own paths: another origin, a route
      // of the server, and a path of no page of the app load in full.
      if (externalHref(href) || serverHref(href, props.routes)) {
        if (options?.replace) window.location.replace(href);
        else window.location.assign(href);
      } else props.router.navigate(href, options);
    },
  };

  setNavigator((href) => void value.go(href));
  setServerGuard(() => guard.confirmLeave());
  // The channels of the components (`:pm-realtime`, `:pm-presence`).
  setLive({ socket: props.socket, actorId: () => value.actorId?.() ?? null, messages: () => messages });
  globalThis.pyroManiacActor = () => props.actor?.() ?? null;
  globalThis.pyroManiacT = (msgid) => t(msgid);
  // The links of `:pm-to` read the URL of the app (the layers over the page).
  setAppLocation(() => props.router.location());
  // `pm_text(value)` of the templates, in the locale of the page.
  const presenter = createPresenter(useFormat(), t);
  setTextPresenter((v, kind, labels) => presentText(presenter, t, v, kind, labels));

  // The user's choices of the Preferences component, kept on the server.
  followPreferences(() => props.preferences, value.calls);

  const answer = (ok: boolean) => {
    const current = question();
    setQuestion(null);
    current?.resolve(ok);
  };

  return (
    <Context value={value}>
      <MessagesProvider value={messages}>
      {props.children}
      {/* The toasts of the default `toast` (`pyroComponents.toast`). */}
      <Show when={(props.components ?? pyroComponents).toast === pyroComponents.toast}>
        <ToastHost />
      </Show>
      <value.ui.ConfirmDialog
        open={question() !== null}
        title={value.m('unsavedChanges')}
        message={value.m('discardChanges', { name: question()?.name ?? value.m('theForm') })}
        confirmLabel={value.m('discard')}
        cancelLabel={value.m('keepEditing')}
        danger
        onConfirm={() => answer(true)}
        onCancel={() => answer(false)}
      />
      {/* The confirmations and the forms of the actions (`:pm-run`). */}
      <ActionHost />
      </MessagesProvider>
    </Context>
  );
}
