// The navigation of the shell (`:pm-navigation` on an AppShell): the items of a
// `PyroManiac.Navigation` that the actor may open (the companion's `nav`,
// which checks each page's `authorize_with`), as a nav menu whose current
// item follows the URL, and its command palette, which lists the pages and
// the commands.

import { createMemo, createSignal, For, onSettled, Show } from 'solid-js';
import { Portal, type JSX } from '@solidjs/web';
import { externalHref, usePyro } from './context';
import { pyroManiacServerRoute } from './action';
import type { IconName } from './components';
import { createNavCounts, type NavCount } from './nav_counts';

/** An entry of the navigation: an item (a link) or a group of entries. */
export interface NavEntry {
  kind: 'item' | 'group';
  name: string;
  label: string;
  /** An item: the route of its page, its path, or an external URL. */
  href?: string | null;
  external?: boolean;
  /** An item: a route of the server (a `module` item), which loads in full. */
  server?: boolean;
  icon?: string | null;
  image?: string | null;
  imageAlt?: string | null;
  decoration?: string | null;
  /** An item: its count badge (the number of records that match its filter). */
  count?: NavCount | null;
  /** A group: open at first. */
  open?: boolean;
  items?: NavEntry[];
}

/** A command of the palette. */
export interface NavCommand {
  name: string;
  label: string;
  description?: string | null;
  group?: string | null;
  keywords?: string[];
  icon?: string | null;
  href?: string | null;
  external?: boolean;
  /** A route of the server (a `module` command), which loads in full. */
  server?: boolean;
}

/** What the companion's `nav` gives: the entries that the actor may open. */
export interface NavData {
  items: string[];
  commands: string[];
  tree: NavEntry[];
  orientation: 'vertical' | 'horizontal';
  palette: { hotkey: string; placeholder: string; navigation: boolean; commands: NavCommand[] } | null;
}

/** The paths of the items and commands of a navigation that are routes of the server. */
export function serverRoutesOf(data: Pick<NavData, 'tree' | 'palette'>): string[] {
  const hrefs = [
    ...navItems(data.tree ?? []).filter((item) => item.server && item.href),
    ...(data.palette?.commands ?? []).filter((command) => command.server && command.href),
  ].map((entry) => entry.href!.split(/[?#]/)[0]);
  return [...new Set(hrefs)];
}

/** The items of entries, groups flattened, in order. */
export function navItems(entries: NavEntry[]): NavEntry[] {
  return entries.flatMap((entry) => (entry.kind === 'group' ? navItems(entry.items ?? []) : [entry]));
}

/**
 * The item of the page that shows: the longest `href` that the path is or
 * starts with (`/batches` for `/batches/b1`); `/` only for itself.
 */
export function currentItem(entries: NavEntry[], pathname: string): string | undefined {
  let best: NavEntry | undefined;
  for (const item of navItems(entries)) {
    const href = item.href;
    if (!href || item.external) continue;
    const match = href === '/' ? pathname === '/' : pathname === href || pathname.startsWith(`${href}/`);
    if (match && (!best || href.length > (best.href ?? '').length)) best = item;
  }
  return best?.name;
}

/** Whether a key press is the hotkey (`"mod+k"`: Cmd on a Mac, Ctrl elsewhere). */
export function isHotkey(event: KeyboardEvent, hotkey: string): boolean {
  const parts = hotkey.toLowerCase().split('+');
  const key = parts.pop();
  const mods = new Set(parts);
  const mod = event.metaKey || event.ctrlKey;
  return (
    event.key.toLowerCase() === key &&
    (mods.has('mod') ? mod : (mods.has('ctrl') === event.ctrlKey && mods.has('meta') === event.metaKey)) &&
    mods.has('shift') === event.shiftKey &&
    mods.has('alt') === event.altKey
  );
}

/** A palette entry: a page of the navigation or a command. */
interface PaletteEntry {
  id: string;
  label: string;
  group: string;
  description?: string | null;
  icon?: string | null;
  href: string;
  external: boolean;
  words: string;
}

/** The element that the app renders into: the top ancestor below `<body>`. */
export function appRoot(el: HTMLElement): HTMLElement {
  let node = el;
  while (node.parentElement && node.parentElement !== document.body) node = node.parentElement;
  return node;
}

/**
 * The entries of the palette that match a query (each word in the label or
 * the keywords), the best first: those that start with the query, then
 * those with a word that starts with each word of the query, then the
 * others, each in their order. The first is the one that Enter runs.
 */
export function matchEntries<T extends { words: string }>(entries: T[], query: string): T[] {
  const text = query.toLowerCase().trim();
  const words = text.split(/\s+/).filter(Boolean);
  const rank = (entry: T): number => {
    if (entry.words.startsWith(text)) return 0;
    const own = entry.words.split(/\s+/);
    return words.every((word) => own.some((w) => w.startsWith(word))) ? 1 : 2;
  };
  return entries
    .filter((entry) => words.every((word) => entry.words.includes(word)))
    .map((entry, i) => ({ entry, i, rank: rank(entry) }))
    .sort((a, b) => a.rank - b.rank || a.i - b.i)
    .map(({ entry }) => entry);
}

export interface PyroManiacNavigationProps {
  /** The module name of the navigation (`"MyAppWeb.Navigation"`). */
  navigation: string;
  /** The accessible name of the menu (default: "Navigation"). */
  label?: string;
}

const empty: NavData = { items: [], commands: [], tree: [], orientation: 'vertical', palette: null };

// The navigation of each module, read once for the page: a shell renders
// its menu twice (the sidebar, and the drawer on a phone).
const loads = new Map<string, Promise<NavData>>();

// The menu of each navigation that renders the palette: one palette (one
// hotkey) for the copies of a menu.
const palettes = new Map<string, symbol>();

// The palette of each navigation that shows, by its module: how to open or
// close it, and its hotkey. A button with `:pm-palette-toggle` reads it.
const [shownPalettes, setShownPalettes] = createSignal<ReadonlyMap<string, { toggle: () => void; hotkey: string }>>(
  new Map(),
);

/** Whether the command palette of a navigation is on the page (`:pm-palette-toggle`). */
export function pyroManiacPaletteReady(navigation: string): boolean {
  return shownPalettes().has(navigation);
}

/** The click handler of a `:pm-palette-toggle` button: opens the palette, or closes it, as its hotkey does. */
export function pyroManiacPaletteToggle(navigation: string): () => void {
  return () => shownPalettes().get(navigation)?.toggle();
}

/** A hotkey as the platform writes it: `"mod+k"` is "⌘ K" on a Mac, "Ctrl K" elsewhere. */
export function paletteKeys(hotkey: string, mac: boolean): string {
  const names: Record<string, string> = mac
    ? { mod: '⌘', meta: '⌘', ctrl: '⌃', alt: '⌥', shift: '⇧' }
    : { mod: 'Ctrl', meta: 'Meta', ctrl: 'Ctrl', alt: 'Alt', shift: 'Shift' };
  return hotkey
    .split('+')
    .map((part) => names[part.toLowerCase()] ?? part.toUpperCase())
    .join(' ');
}

/** The hotkey of a navigation's palette, for the tip of a `:pm-palette-toggle` button. */
export function pyroManiacPaletteKeys(navigation: string): string {
  const hotkey = shownPalettes().get(navigation)?.hotkey ?? 'mod+k';
  const mac = typeof navigator !== 'undefined' && /Mac|iPhone|iPad/.test(navigator.platform);
  return paletteKeys(hotkey, mac);
}

/** The menu of a navigation and its command palette (`:pm-navigation` on an AppShell). */
export function PyroManiacNavigation(props: PyroManiacNavigationProps): JSX.Element {
  const pyro = usePyro();
  const ui = pyro.ui;
  const [data, setData] = createSignal<NavData | null>(null);
  const [opened, setOpened] = createSignal<Record<string, boolean>>({});
  const [palette, setPalette] = createSignal(false);
  const [anchor, setAnchor] = createSignal<HTMLElement | null>(null);
  let marker: HTMLSpanElement | undefined;
  const me = Symbol('menu');
  const counts = createNavCounts(props.navigation);

  onSettled(() => {
    let load = loads.get(props.navigation);
    if (!load) {
      load = pyro.companion.nav(props.navigation).then((loaded) => loaded as NavData, () => empty);
      loads.set(props.navigation, load);
    }
    void load.then((loaded) => {
      // The items and commands of the server's routes load in full, past the router.
      serverRoutesOf(loaded).forEach((href) => pyroManiacServerRoute(href));
      setData(() => loaded);
      counts.start(loaded.tree);
    });
    // A copy of the menu that the shell keeps out of the page owns no palette.
    const name = props.navigation;
    if (!palettes.has(name) && marker?.isConnected) {
      palettes.set(name, me);
      setAnchor(() => marker!);
      setPalette(true);
    }
    return () => {
      if (palettes.get(name) === me) palettes.delete(name);
    };
  });

  const current = createMemo(() => currentItem(data()?.tree ?? [], pyro.router.location().pathname));

  const entry = (e: NavEntry): JSX.Element =>
    e.kind === 'group' ? (
      <ui.NavGroup
        id={e.name}
        label={e.label}
        icon={e.icon as IconName | null}
        image={e.image}
        imageAlt={e.imageAlt}
        decoration={e.decoration as never}
        open={opened()[e.name] ?? e.open ?? true}
        onToggle={(open) => setOpened((all) => ({ ...all, [e.name]: open }))}
      >
        <For each={e.items ?? []}>{(child) => entry(child)}</For>
      </ui.NavGroup>
    ) : (
      <ui.NavItem
        href={e.href ?? '#'}
        external={e.external}
        icon={e.icon as IconName | null}
        image={e.image}
        imageAlt={e.imageAlt}
        decoration={e.decoration as never}
        current={current() === e.name}
        count={e.count ? counts.count(e.name, e.count.showZero) : undefined}
        countLabel={e.count?.label}
        countDecoration={e.count?.decoration}
      >
        {e.label}
      </ui.NavItem>
    );

  return (
    <>
      <ui.NavMenu
        label={props.label ?? pyro.m('navigation')}
        orientation={data()?.orientation ?? 'vertical'}
        onNavigate={(href, event) => {
          // An external item (its own tab, `target="_blank"`) is the browser's to follow.
          if (externalHref(href)) return;
          event.preventDefault();
          void pyro.go(href);
        }}
      >
        <For each={data()?.tree ?? []}>{(e) => entry(e)}</For>
      </ui.NavMenu>
      <span ref={marker} hidden />
      {/* Out of the menu (a copy of it may sit in a closed drawer), at the
          top of the app: Solid delegates events at the root of the app. */}
      <Show when={palette() && data()?.palette && anchor()}>
        <Portal mount={appRoot(anchor()!)}>
          <NavigationPalette navigation={props.navigation} data={data()!} />
        </Portal>
      </Show>
    </>
  );
}

/** The command palette of a navigation: its pages and its commands, opened with the hotkey. */
function NavigationPalette(props: { navigation: string; data: NavData }): JSX.Element {
  const pyro = usePyro();
  const ui = pyro.ui;
  const [open, setOpen] = createSignal(false);
  const [query, setQuery] = createSignal('');

  const entries = createMemo<PaletteEntry[]>(() => {
    const palette = props.data.palette!;
    const pages: PaletteEntry[] = palette.navigation
      ? navItems(props.data.tree)
          .filter((item) => item.href)
          .map((item) => ({
            id: `item:${item.name}`,
            label: item.label,
            group: pyro.m('pages'),
            icon: item.icon,
            href: item.href!,
            external: Boolean(item.external),
            words: item.label.toLowerCase(),
          }))
      : [];
    const commands: PaletteEntry[] = palette.commands
      .filter((command) => command.href)
      .map((command) => ({
        id: `command:${command.name}`,
        label: command.label,
        group: command.group ?? pyro.m('commands'),
        description: command.description,
        icon: command.icon,
        href: command.href!,
        external: Boolean(command.external),
        words: [command.label, ...(command.keywords ?? [])].join(' ').toLowerCase(),
      }));
    return [...pages, ...commands];
  });

  const shown = createMemo(() => matchEntries(entries(), query()));
  const groups = createMemo(() => [...new Set(shown().map((e) => e.group))]);

  const close = () => {
    setOpen(false);
    setQuery('');
  };

  const run = (id: string) => {
    const found = entries().find((e) => e.id === id);
    close();
    if (!found) return;
    if (found.external) window.open(found.href, '_blank', 'noopener');
    else void pyro.go(found.href);
  };

  const toggle = () => {
    if (open()) close();
    else setOpen(true);
  };

  onSettled(() => {
    const onKey = (event: KeyboardEvent) => {
      if (!isHotkey(event, props.data.palette!.hotkey)) return;
      event.preventDefault();
      toggle();
    };
    window.addEventListener('keydown', onKey);
    const name = props.navigation;
    setShownPalettes((all) => new Map(all).set(name, { toggle, hotkey: props.data.palette!.hotkey }));
    return () => {
      window.removeEventListener('keydown', onKey);
      setShownPalettes((all) => {
        const next = new Map(all);
        next.delete(name);
        return next;
      });
    };
  });

  return (
    <ui.CommandPalette
      open={open()}
      label={pyro.m('commandPalette')}
      placeholder={props.data.palette!.placeholder || pyro.m('searchCommands')}
      query={query()}
      onQuery={setQuery}
      onRun={run}
      onClose={close}
    >
      <For each={groups()}>
        {(group) => (
          <ui.CommandGroup label={group}>
            <For each={shown().filter((e) => e.group === group)}>
              {(e) => (
                <ui.CommandItem id={e.id} icon={e.icon as IconName | null} description={e.description} external={e.external}>
                  {e.label}
                </ui.CommandItem>
              )}
            </For>
          </ui.CommandGroup>
        )}
      </For>
    </ui.CommandPalette>
  );
}

/** The phone menu of a shell (`menu_open` of an AppShell with `:pm-navigation`): open on `open_menu`, closed on `close_menu`. */
export interface ShellMenu {
  open(): boolean;
  on(): { open: () => void; close: () => void };
}

/** The state of a shell's phone menu: closed at first. */
export function createShellMenu(): ShellMenu {
  const [open, setOpen] = createSignal(false);
  const handlers = { open: () => setOpen(true), close: () => setOpen(false) };
  return { open, on: () => handlers };
}
