// The adapters of the overlays group: the contract components of
// `../components` rendered with the generated Pyro components. They map the
// callbacks to events (the names are the contract's); the behavior is in
// the Pyro components.

import { children, createContext, createSignal, For, Show, useContext } from 'solid-js';
import type { JSX } from '@solidjs/web';
import { variantOf } from './variant';
import { AppShell, CommandGroup, CommandItem, CommandPalette, ConfirmDialog, Dialog, Drawer, Fieldset, NavGroup, NavItem, NavMenu } from '@pyro/solid';
import { Button } from './base';
import { useMessages } from '../messages';
import type {
  AppShellProps,
  CommandGroupProps,
  CommandItemProps,
  CommandPaletteProps,
  ConfirmDialogProps,
  ConfirmDismissReason,
  DialogCrumb,
  DialogProps,
  DismissReason,
  DrawerProps,
  ModalProps,
  FieldsetProps,
  NavGroupProps,
  NavItemProps,
  NavMenuProps,
  PyroComponents,
} from '../components';

const REASONS: Record<string, DismissReason> = { close: 'close', escape: 'escape', outside: 'outside', back: 'back' };

/**
 * The trail of a layer, as the `trail` slot: a `nav` of crumbs. The last
 * crumb is the label of the Back button that the component shows in place
 * of × on a narrow screen.
 */
function Trail(props: { trail: DialogCrumb[] }) {
  const messages = useMessages();
  return (
    <nav aria-label={messages.m('trail')}>
      <For each={props.trail}>
        {(crumb, index) => (
          <>
            <Show when={index() > 0}>
              <span aria-hidden="true">{' › '}</span>
            </Show>
            <Button label={crumb.label} variant="ghost" size="sm" onClick={() => crumb.onSelect()} />
          </>
        )}
      </For>
    </nav>
  );
}

/** The props of Dialog and Drawer: `onClose(reason)` is `onDismiss({reason})`; the trail is a slot. */
function modal(props: ModalProps) {
  const trail = () => props.trail ?? [];
  return {
    get open() {
      return props.open;
    },
    get title() {
      return props.title;
    },
    get level() {
      return props.level ?? 0;
    },
    get backLabel() {
      return trail()[trail().length - 1]?.label;
    },
    onDismiss: (detail: { reason: DismissReason }) => props.onClose(REASONS[detail?.reason] ?? 'close'),
    get description() {
      return props.description;
    },
    get meta() {
      return props.meta;
    },
    get trail() {
      return trail().length > 0 ? <Trail trail={trail()} /> : undefined;
    },
    get headerActions() {
      return props.headerActions;
    },
    get footer() {
      return props.footer;
    },
    get children() {
      return props.children;
    },
  };
}

/**
 * The Pyro Dialog and Drawer have no `inert`: a layer below the top one is
 * wrapped in an inert box (`display: contents`, so the layout is the same).
 */
function Inert(props: { inert?: boolean; children: JSX.Element }) {
  return (
    <div style="display: contents" inert={props.inert || undefined}>
      {props.children}
    </div>
  );
}

function DialogAdapter(props: DialogProps) {
  return (
    <Inert inert={props.inert}>
      <Dialog {...modal(props)} size={props.size ?? 'md'} width={props.width} role={props.role ?? 'dialog'} headingLevel={props.headingLevel ?? 2} />
    </Inert>
  );
}

function DrawerAdapter(props: DrawerProps) {
  return (
    <Inert inert={props.inert}>
      <Drawer {...modal(props)} />
    </Inert>
  );
}

/** `onCancel(reason)` is `onDismiss({reason})`; the other names are the same. */
function ConfirmDialogAdapter(props: ConfirmDialogProps) {
  return (
    <ConfirmDialog
      open={props.open}
      title={props.title}
      message={props.message}
      confirmLabel={props.confirmLabel}
      cancelLabel={props.cancelLabel}
      danger={props.danger ?? false}
      busy={props.busy ?? false}
      error={props.error ?? undefined}
      onConfirm={() => props.onConfirm()}
      onDismiss={(detail: { reason: ConfirmDismissReason }) => props.onCancel(CONFIRM_REASONS[detail?.reason ?? ''] ?? 'cancel')}
    />
  );
}

const CONFIRM_REASONS: Record<string, ConfirmDismissReason> = { cancel: 'cancel', close: 'close', escape: 'escape', outside: 'outside' };

/**
 * `onQuery(query)` is `onQuery({query})`, `onRun(id)` is `onRun({id})`,
 * `onClose(reason)` is `onDismiss({reason})`. The Pyro CommandPalette has
 * no place for the content of a command (`content`): it is not shown.
 *
 * The Pyro palette shows its results only with a `count` (the empty state
 * and the status come from it): the adapter counts the options among the
 * rendered children.
 */
function CommandPaletteAdapter(props: CommandPaletteProps) {
  const resolved = children(() => props.children);
  const count = () =>
    resolved
      .toArray()
      .reduce<number>(
        (n, node) => n + (node instanceof Element ? (node.matches('[role="option"]') ? 1 : node.querySelectorAll('[role="option"]').length) : 0),
        0,
      );
  return (
    <CommandPalette
      open={props.open}
      label={props.label}
      placeholder={props.placeholder}
      query={props.query}
      count={count()}
      onQuery={(detail) => props.onQuery(detail.query)}
      onRun={(detail) => props.onRun(detail.id)}
      onDismiss={(detail) => props.onClose(detail?.reason === 'outside' ? 'outside' : 'escape')}
    >
      {resolved()}
    </CommandPalette>
  );
}

/** The same names. */
function CommandGroupAdapter(props: CommandGroupProps) {
  return <CommandGroup label={props.label}>{props.children}</CommandGroup>;
}

/** `id` is the item's `value`. */
function CommandItemAdapter(props: CommandItemProps) {
  return (
    <CommandItem value={props.id} description={props.description ?? undefined} icon={props.icon ?? undefined} external={props.external ?? false}>
      {props.children}
    </CommandItem>
  );
}

/** The navigation of the menu around a nav item: its `onNavigate`, the bar orientation, and the last click. */
interface NavContextValue {
  navigate: (href: string) => void;
  bar: () => boolean;
}
const NavContext = createContext<NavContextValue | null>(null);

/**
 * `onNavigate` gets the click: the adapter keeps the click event of the
 * link (a capture listener on the root), so the app can call
 * `preventDefault` to route it. Each Pyro NavItem sends its own
 * `navigate`; the items reach the menu's handler through a context.
 */
function NavMenuAdapter(props: NavMenuProps) {
  let click: MouseEvent | undefined;
  const capture = (el: HTMLElement) =>
    el.addEventListener(
      'click',
      (event) => {
        click = event;
      },
      true,
    );
  const nav: NavContextValue = {
    navigate: (href) => {
      if (click) props.onNavigate?.(href, click);
      click = undefined;
    },
    bar: () => props.orientation === 'horizontal',
  };

  return (
    <NavMenu ref={capture} label={props.label} orientation={props.orientation ?? 'vertical'}>
      <NavContext value={nav}>{props.children}</NavContext>
    </NavMenu>
  );
}

/**
 * A decoration shows as the status dot of the item, a count after the label
 * in its own decoration. The Pyro NavItem has no image: `image` is not shown.
 */
function NavItemAdapter(props: NavItemProps) {
  const nav = useContext(NavContext);
  return (
    <NavItem
      href={props.href}
      current={props.current ?? false}
      external={props.external ?? false}
      icon={props.icon ?? undefined}
      dot={variantOf(props.decoration) !== undefined}
      variant={variantOf(props.count != null ? props.countDecoration : props.decoration) ?? 'neutral'}
      count={props.count ?? undefined}
      countLabel={props.countLabel ?? undefined}
      onNavigate={(detail: { href: string }) => nav?.navigate(detail.href)}
    >
      {props.children}
    </NavItem>
  );
}

/**
 * `onToggle(open)` is `onToggle({open})`, sent when the user opens or
 * closes the group in a sidebar. It has no image nor decoration.
 */
function NavGroupAdapter(props: NavGroupProps) {
  const nav = useContext(NavContext);
  return (
    <NavGroup
      label={props.label}
      open={props.open}
      icon={props.icon ?? undefined}
      bar={nav?.bar() ?? false}
      onToggle={(detail: { open: boolean }) => props.onToggle(detail.open)}
    >
      {props.children}
    </NavGroup>
  );
}

/**
 * The adapter owns `menu_open` of the Pyro AppShell: `open_menu` opens the
 * phone's drawer, and `close_menu` (any reason) closes it.
 */
function AppShellAdapter(props: AppShellProps) {
  const [menuOpen, setMenuOpen] = createSignal(false);
  return (
    <AppShell
      layout={props.layout ?? 'sidebar'}
      menuOpen={menuOpen()}
      onOpenMenu={() => setMenuOpen(true)}
      onCloseMenu={() => setMenuOpen(false)}
      brand={props.brand}
      nav={props.nav}
      headerStart={props.headerStart}
      headerEnd={props.headerEnd}
    >
      {props.children}
    </AppShell>
  );
}

/** The same names; `description` is a slot. */
function FieldsetAdapter(props: FieldsetProps) {
  return (
    <Fieldset legend={props.legend} hideLegend={props.hideLegend ?? false} errors={props.errors ?? []} description={props.description}>
      {props.children}
    </Fieldset>
  );
}

export const overlaysComponents = {
  Dialog: DialogAdapter,
  Drawer: DrawerAdapter,
  ConfirmDialog: ConfirmDialogAdapter,
  CommandPalette: CommandPaletteAdapter,
  CommandGroup: CommandGroupAdapter,
  CommandItem: CommandItemAdapter,
  NavMenu: NavMenuAdapter,
  NavItem: NavItemAdapter,
  NavGroup: NavGroupAdapter,
  AppShell: AppShellAdapter,
  Fieldset: FieldsetAdapter,
} satisfies Partial<PyroComponents>;
