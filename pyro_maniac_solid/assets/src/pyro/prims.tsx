// The adapters of the prims group: they take the contract props of
// `../components` and render the generated Pyro components. They only map
// names, callbacks and slots; the behavior is in the Pyro components.
//
// `toast()` keeps the toasts in a module-level signal store (the app runs
// only in the browser), and `<ToastHost />` renders them as Pyro Toast
// children of the Pyro Toaster, which shows the newest `max` and dismisses
// the older ones.
// Render one ToastHost in the app.

import { createSignal, For, untrack } from 'solid-js';
import type { JSX } from '@solidjs/web';
import {
  AttachmentBadge as PyroAttachmentBadge,
  Progress as PyroProgress,
  Time as PyroTime,
  Tooltip as PyroTooltip,
  Avatar as PyroAvatar,
  AvatarStack as PyroAvatarStack,
  Badge as PyroBadge,
  Decorated as PyroDecorated,
  EmptyState as PyroEmptyState,
  ErrorState as PyroErrorState,
  Link as PyroLink,
  Notice as PyroNotice,
  Skeleton as PyroSkeleton,
  Toast as PyroToast,
  Toaster as PyroToaster,
} from '@pyro/solid';
import type {
  AttachmentBadgeProps,
  ProgressProps,
  TimeProps,
  TooltipProps,
  AvatarProps,
  AvatarStackProps,
  BadgeProps,
  DecoratedProps,
  EmptyStateProps,
  ErrorStateProps,
  LinkProps,
  NoticeProps,
  PyroComponents,
  SkeletonProps,
  ToastOptions,
} from '../components';
import { variantOf } from './variant';

export function Link(props: LinkProps): JSX.Element {
  return (
    <PyroLink
      href={props.href}
      external={props.external ?? false}
      current={props.current ?? false}
      // The click on the root gives the MouseEvent of the contract.
      onClick={(event: MouseEvent) => {
        if ((event.target as Element | null)?.closest('a')) props.onClick?.(event);
      }}
    >
      {props.children}
    </PyroLink>
  );
}

export function Badge(props: BadgeProps): JSX.Element {
  return (
    <PyroBadge variant={variantOf(props.decoration) ?? 'neutral'} icon={props.icon}>
      {props.children}
    </PyroBadge>
  );
}

export function Decorated(props: DecoratedProps): JSX.Element {
  return <PyroDecorated variant={variantOf(props.decoration)}>{props.children}</PyroDecorated>;
}

export function Avatar(props: AvatarProps): JSX.Element {
  return <PyroAvatar name={props.user.name} initials={props.user.initials} userId={props.user.id} size={props.size ?? 'md'} />;
}

/** The first `max` users as avatars; the stack counts the rest ("+N"). */
export function AvatarStack(props: AvatarStackProps): JSX.Element {
  const shown = () => (props.max === undefined ? props.users : props.users.slice(0, props.max));
  return (
    <PyroAvatarStack label={props.label} more={props.users.length - shown().length} size="sm">
      <For each={shown()}>
        {(user) => <PyroAvatar name={user.name} initials={user.initials} userId={user.id} size="sm" />}
      </For>
    </PyroAvatarStack>
  );
}

export function Skeleton(props: SkeletonProps): JSX.Element {
  return <PyroSkeleton shape={props.variant} rows={props.rows} />;
}

export function EmptyState(props: EmptyStateProps): JSX.Element {
  return <PyroEmptyState title={props.title} description={props.description} icon={props.icon} actions={props.action} />;
}

/** Retry shows when the contract has `onRetry` (the Pyro component tests `handled?(:retry)`). */
export function ErrorState(props: ErrorStateProps): JSX.Element {
  return <PyroErrorState title={props.title} message={props.message} onRetry={props.onRetry ? () => props.onRetry?.() : undefined} />;
}

/** Dismiss shows when the contract has `onDismiss` (`handled?(:dismiss)`). */
export function Notice(props: NoticeProps): JSX.Element {
  return (
    <PyroNotice
      variant={variantOf(props.decoration) ?? 'info'}
      title={props.title}
      onDismiss={props.onDismiss ? () => props.onDismiss?.() : undefined}
      actions={props.actions}
    >
      {props.children}
    </PyroNotice>
  );
}

// Toasts ---------------------------------------------------------------------

interface ToastEntry {
  id: string;
  options: ToastOptions;
}

let counter = 0;
const [entries, setEntries] = createSignal<ToastEntry[]>([]);

/**
 * Shows a toast. Returns its id, for `dismissToast`. A toast with the id of
 * one that shows replaces it.
 */
export function toast(options: ToastOptions): string {
  counter += 1;
  const id = options.id ?? `toast-${counter}`;
  setEntries((list) => [...list.filter((entry) => entry.id !== id), { id, options }]);
  return id;
}

/** Removes a toast. */
export function dismissToast(id: string): void {
  setEntries((list) => list.filter((entry) => entry.id !== id));
}

/** Whether the toast with `id` shows (it was not dismissed, and its time has not run out). */
export function toastShown(id: string): boolean {
  return untrack(entries).some((entry) => entry.id === id);
}

/** The toasts of `toast()`, through the Pyro Toaster. Render it once in the app. */
export function ToastHost(props: { max?: number }): JSX.Element {
  return (
    <PyroToaster
      max={props.max}
      onToastAction={(detail: { id: string }) => entries().find((entry) => entry.id === detail.id)?.options.action?.onClick()}
      onDismiss={(detail: { id: string }) => dismissToast(detail.id)}
    >
      <For each={entries()}>
        {(entry) => (
          <PyroToast
            value={entry.id}
            message={entry.options.message}
            title={entry.options.title}
            variant={variantOf(entry.options.decoration) ?? 'neutral'}
            actionLabel={entry.options.action?.label}
            duration={entry.options.duration}
          />
        )}
      </For>
    </PyroToaster>
  );
}

/** The same names. */
export function Tooltip(props: TooltipProps): JSX.Element {
  return (
    <PyroTooltip text={props.text} label={props.label} placement={props.placement ?? 'top'} onPress={props.onPress ? () => props.onPress?.() : undefined}>
      {props.children}
    </PyroTooltip>
  );
}

/** A decoration is the color of the bar (info, success, warning, danger; else info). `null` value: indeterminate. */
export function Progress(props: ProgressProps): JSX.Element {
  const decoration = () => {
    const variant = variantOf(props.decoration);
    return variant === 'success' || variant === 'warning' || variant === 'danger' ? variant : 'info';
  };
  return (
    <PyroProgress
      label={props.label}
      value={props.value ?? undefined}
      max={props.max ?? 100}
      showValue={props.showValue ?? false}
      hideLabel={props.hideLabel ?? false}
      decoration={decoration()}
      size={props.size ?? 'md'}
    />
  );
}

/** The same names. */
export function Time(props: TimeProps): JSX.Element {
  return <PyroTime value={props.value} display={props.display ?? 'relative'} live={props.live ?? true} />;
}

/** The same names; `null` is no value. */
export function AttachmentBadge(props: AttachmentBadgeProps): JSX.Element {
  return (
    <PyroAttachmentBadge
      name={props.name}
      size={props.size ?? undefined}
      contentType={props.contentType ?? undefined}
      url={props.url ?? undefined}
      download={props.download ?? false}
    />
  );
}

export const primsComponents = {
  Tooltip,
  Progress,
  Time,
  AttachmentBadge,
  Link,
  Badge,
  Decorated,
  Avatar,
  AvatarStack,
  Skeleton,
  EmptyState,
  ErrorState,
  Notice,
  toast,
} satisfies Partial<PyroComponents>;
