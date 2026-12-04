// The adapters of the base components (Icon, Button, IconButton, Spinner, VisuallyHidden,
// LiveRegion, Popover, Menu, MenuItem, MenuGroup, MenuSeparator): they take the contract props of `../components`
// and render the generated Pyro components. They only map names and
// callbacks; the behavior is in the Pyro components.

import { createContext, createUniqueId, onCleanup, Show, useContext } from 'solid-js';
import type { JSX } from '@solidjs/web';
import {
  Button as PyroButton,
  Icon as PyroIcon,
  IconButton as PyroIconButton,
  LinkButton as PyroLinkButton,
  LiveRegion as PyroLiveRegion,
  Menu as PyroMenu,
  MenuGroup as PyroMenuGroup,
  MenuItem as PyroMenuItem,
  MenuSeparator as PyroMenuSeparator,
  Popover as PyroPopover,
  Spinner as PyroSpinner,
} from '@pyro/solid';
import type {
  ButtonProps,
  IconButtonProps,
  IconProps,
  LiveRegionProps,
  MenuGroupProps,
  MenuItemProps,
  MenuProps,
  MenuSeparatorProps,
  PopoverProps,
  PyroComponents,
  SpinnerProps,
  VisuallyHiddenProps,
} from '../components';

type Look = { variant: 'solid' | 'outline' | 'ghost'; intent: 'neutral' | 'confirm' | 'destroy' };

/**
 * The contract variants as the variant and the intent of a Pyro button. The
 * intent is always given: an explicit `undefined` would replace the
 * component's default.
 */
const LOOKS: Record<NonNullable<ButtonProps['variant']>, Look> = {
  primary: { variant: 'solid', intent: 'confirm' },
  secondary: { variant: 'outline', intent: 'neutral' },
  ghost: { variant: 'ghost', intent: 'neutral' },
  danger: { variant: 'solid', intent: 'destroy' },
};

export function Icon(props: IconProps): JSX.Element {
  return <PyroIcon name={props.name} label={props.label} />;
}

/** A button with `href` is a Pyro LinkButton (a link that looks like a button). */
export function Button(props: ButtonProps): JSX.Element {
  const look = () => LOOKS[props.variant ?? 'secondary'];
  return (
    <Show
      when={props.href}
      fallback={
        <PyroButton
          label={props.label}
          variant={look().variant}
          intent={look().intent}
          size={props.size ?? 'md'}
          icon={props.icon}
          type={props.type ?? 'button'}
          disabled={props.disabled ?? false}
          busy={props.busy ?? false}
          pressed={props.pressed}
          expanded={props.expanded}
          controls={props.controls}
          shortcut={props.shortcut}
          tooltip={props.title}
          // The click gives the MouseEvent of the contract; a disabled or
          // busy button gets no click.
          onClick={(event: MouseEvent) => {
            const target = (event.target as Element | null)?.closest('button');
            if (target && !target.matches(':disabled')) props.onClick?.(event);
          }}
          // The contract ref is the native control: the root of the Pyro Button is the `<button>`.
          ref={(control: HTMLElement) => props.ref?.(control)}
        />
      }
    >
      {(href) => (
        <PyroLinkButton
          href={href()}
          label={props.label}
          variant={look().variant}
          intent={look().intent}
          size={props.size ?? 'md'}
          icon={props.icon}
          tooltip={props.title}
          onClick={(event: MouseEvent) => props.onClick?.(event)}
          ref={(control: HTMLElement) => props.ref?.(control)}
        />
      )}
    </Show>
  );
}

/** The contract variants as for Button; an icon button is `ghost` unless it says otherwise. */
export function IconButton(props: IconButtonProps): JSX.Element {
  const look = () => LOOKS[props.variant ?? 'ghost'];
  return (
    <PyroIconButton
      icon={props.icon}
      label={props.label}
      variant={look().variant}
      intent={look().intent}
      size={props.size ?? 'md'}
      type={props.type ?? 'button'}
      disabled={props.disabled ?? false}
      busy={props.busy ?? false}
      pressed={props.pressed}
      expanded={props.expanded}
      controls={props.controls}
      tooltip={props.title}
      onClick={(event: MouseEvent) => {
        const target = (event.target as Element | null)?.closest('button');
        if (target && !target.matches(':disabled')) props.onClick?.(event);
      }}
      ref={(control: HTMLElement) => props.ref?.(control)}
    />
  );
}

export function Spinner(props: SpinnerProps): JSX.Element {
  return <PyroSpinner label={props.label} />;
}

/** The library has no VisuallyHidden: a span that only assistive technology reads. */
const VISUALLY_HIDDEN =
  'position:absolute;width:1px;height:1px;padding:0;margin:-1px;overflow:hidden;clip:rect(0,0,0,0);white-space:nowrap;border:0';

export function VisuallyHidden(props: VisuallyHiddenProps): JSX.Element {
  return (
    <span data-pyro-sr-only style={VISUALLY_HIDDEN}>
      {props.children}
    </span>
  );
}

export function LiveRegion(props: LiveRegionProps): JSX.Element {
  return <PyroLiveRegion message={props.message} politeness={props.politeness ?? 'polite'} />;
}

/** The anchor element of the contract becomes an id; an anchor without one gets one. */
export function Popover(props: PopoverProps): JSX.Element {
  const fallback = createUniqueId();
  const anchorId = () => {
    const anchor = props.anchor;
    if (!anchor) return undefined;
    if (!anchor.id) anchor.id = `pyro-anchor-${fallback}`;
    return anchor.id;
  };
  // A compound expression in a JSX prop compiles to a memo that is created
  // when it is read. The controller reads `open` in an effect callback,
  // where Solid forbids that (PRIMITIVE_IN_EFFECT_CALLBACK), so it is a
  // function. Still needed with the current `@pyro/solid` (Dec 2026): the
  // Popover test of `pyro-prims.test.tsx` fails without it.
  const open = () => props.open && props.anchor !== undefined;
  return (
    <PyroPopover open={open()} anchor={anchorId()} label={props.label} onClose={() => props.onClose()}>
      {props.children}
    </PyroPopover>
  );
}

/** The `onSelect` of each item of a menu, by id: the items register in it. */
const MenuItems = createContext<Map<string, () => void> | null>(null);

/** The menu sends one `select` with the value of the item: it calls the `onSelect` of that item. */
export function Menu(props: MenuProps): JSX.Element {
  const handlers = new Map<string, () => void>();
  return (
    <PyroMenu
      label={props.label}
      icon={props.icon}
      iconOnly={!props.showLabel}
      onSelect={(detail: { id: string }) => handlers.get(detail.id)?.()}
    >
      <MenuItems value={handlers}>{props.children}</MenuItems>
    </PyroMenu>
  );
}

/** `id` is the value of the Pyro item; its `onSelect` registers with the menu around it. */
export function MenuItem(props: MenuItemProps): JSX.Element {
  const handlers = useContext(MenuItems);
  const id = props.id;
  handlers?.set(id, () => props.onSelect?.());
  onCleanup(() => {
    if (handlers?.get(id)) handlers.delete(id);
  });
  return (
    <PyroMenuItem
      value={props.id}
      icon={props.icon}
      danger={props.danger ?? false}
      disabled={props.disabled ?? false}
      href={props.href}
      kind={props.kind ?? 'action'}
      checked={props.checked ?? false}
    >
      {props.children}
    </PyroMenuItem>
  );
}

/** The same names. */
export function MenuGroup(props: MenuGroupProps): JSX.Element {
  return <PyroMenuGroup label={props.label}>{props.children}</PyroMenuGroup>;
}

export function MenuSeparator(_props: MenuSeparatorProps): JSX.Element {
  return <PyroMenuSeparator />;
}

export const baseComponents = {
  Icon,
  Button,
  IconButton,
  Spinner,
  VisuallyHidden,
  LiveRegion,
  Popover,
  Menu,
  MenuItem,
  MenuGroup,
  MenuSeparator,
} satisfies Partial<PyroComponents>;
