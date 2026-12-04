// The prims group of the brewery port: the generated Pyro components and
// the adapters of pyro_maniac_solid (src/pyro/prims.tsx and base.tsx).
import { afterEach, describe, expect, test, vi } from 'vitest';
import { render, fireEvent, cleanup } from './support/render';
import { createSignal, flush, For } from 'solid-js';
import { Avatar, AvatarStack, Badge, Decorated, EmptyState, ErrorState, Link, Notice, Skeleton, Toast, Toaster } from '@pyro/solid';
import { primsComponents as ui, ToastHost, toast, dismissToast } from '../src/pyro/prims';
import { baseComponents as base } from '../src/pyro/base';

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));
// The toaster sees new toasts through a MutationObserver (a microtask).
const observed = async () => {
  flush();
  await Promise.resolve();
  await Promise.resolve();
};
const part = (root: ParentNode, name: string) => root.querySelector<HTMLElement>(`[data-part~="${name}"]`);
const parts = (root: ParentNode, name: string) => Array.from(root.querySelectorAll<HTMLElement>(`[data-part~="${name}"]`));

afterEach(() => {
  cleanup();
  vi.useRealTimers();
});

describe('Link', () => {
  test('a plain link', () => {
    let pressed = 0;
    const { container } = render(() => (
      <Link href="#batches" onClick={() => pressed++}>
        All batches
      </Link>
    ));
    const a = container.querySelector('a')!;
    expect(a.getAttribute('href')).toBe('#batches');
    expect(a.hasAttribute('target')).toBe(false);
    expect(a.hasAttribute('aria-current')).toBe(false);
    expect(a.textContent).toBe('All batches');
    fireEvent.click(a);
    expect(pressed).toBe(1);
  });

  test('current and external', () => {
    const { container } = render(() => (
      <>
        <Link href="#a" current>
          Batches
        </Link>
        <Link href="https://example.com" external>
          Docs
        </Link>
      </>
    ));
    const [current, external] = Array.from(container.querySelectorAll('a'));
    expect(current.getAttribute('aria-current')).toBe('page');
    expect(external.getAttribute('target')).toBe('_blank');
    expect(external.getAttribute('rel')).toBe('noopener noreferrer');
    expect(part(external, 'icon')!.getAttribute('data-icon')).toBe('external');
    expect(part(external, 'note')!.textContent).toBe(' (opens in a new tab)');
  });
});

describe('Badge and Decorated', () => {
  test('a state variant adds its icon and its hidden prefix', () => {
    const { container } = render(() => <Badge variant="warning">Low stock</Badge>);
    const root = container.querySelector('.pyro-badge')!;
    expect(root.getAttribute('data-variant')).toBe('warning');
    expect(part(container, 'prefix')!.textContent).toBe('Warning: ');
    expect(part(container, 'icon')).toBeTruthy();
    expect(part(container, 'label')!.textContent).toBe('Low stock');
  });

  test('a badge without a variant is neutral; icon replaces the status icon', () => {
    const { container } = render(() => (
      <>
        <Badge>Draft</Badge>
        <Badge variant="info" icon="clock">
          Later
        </Badge>
      </>
    ));
    const [plain, info] = Array.from(container.querySelectorAll<HTMLElement>('.pyro-badge'));
    expect(plain.getAttribute('data-variant')).toBe('neutral');
    expect(part(plain, 'prefix')).toBeNull();
    expect(part(plain, 'icon')).toBeNull();
    expect(part(info, 'icon')!.getAttribute('data-icon')).toBe('clock');
  });

  test('decorated: an icon for a state, plain without', () => {
    const [variant, setVariant] = createSignal<'danger' | 'primary' | undefined>('primary');
    const { container } = render(() => <Decorated variant={variant()}>Fermenting</Decorated>);
    const root = container.querySelector<HTMLElement>('.pyro-decorated')!;
    expect(part(container, 'dot')!.getAttribute('aria-hidden')).toBe('true');

    setVariant('danger');
    flush();
    expect(part(container, 'dot')).toBeNull();
    expect(part(container, 'icon')).toBeTruthy();
    expect(part(container, 'prefix')!.textContent).toBe('Danger: ');

    setVariant(undefined);
    flush();
    expect(root.hasAttribute('data-variant')).toBe(false);
    expect(part(container, 'icon')).toBeNull();
    expect(root.textContent).toBe('Fermenting');
  });
});

describe('Avatar and AvatarStack', () => {
  test('an avatar is an image with the name; its hue comes from a stable hash', () => {
    const { container } = render(() => (
      <>
        <Avatar name="Ada Lovelace" initials="AL" />
        <Avatar name="Ada Lovelace" initials="AL" size="sm" />
        <Avatar name="Ada Lovelace" initials="AL" decorative />
      </>
    ));
    const [first, second, third] = Array.from(container.querySelectorAll<HTMLElement>('.pyro-avatar'));
    expect(first.getAttribute('role')).toBe('img');
    expect(first.getAttribute('aria-label')).toBe('Ada Lovelace');
    expect(first.getAttribute('title')).toBe('Ada Lovelace');
    expect(part(first, 'initials')!.textContent).toBe('AL');
    expect(first.getAttribute('style')).toMatch(/--_avatar-hue: \d+/);
    expect(second.getAttribute('style')).toBe(first.getAttribute('style'));
    expect(second.getAttribute('data-size')).toBe('sm');
    expect(third.hasAttribute('role')).toBe(false);
    expect(third.getAttribute('aria-hidden')).toBe('true');
  });

  test('without initials, an avatar takes the first letters of the first and the last word', () => {
    const { container } = render(() => (
      <>
        <Avatar name="grace brewster hopper" />
        <Avatar name="Plato" />
      </>
    ));
    const [first, second] = parts(container, 'initials');
    expect(first.textContent).toBe('GH');
    expect(second.textContent).toBe('P');
  });

  test('a stack is one image and ends with +N', () => {
    const { container } = render(() => (
      <AvatarStack label="Viewing: everyone" more={3}>
        <Avatar name="Ana" />
      </AvatarStack>
    ));
    const root = container.querySelector('.pyro-avatar-stack')!;
    expect(root.getAttribute('role')).toBe('img');
    expect(root.getAttribute('aria-label')).toBe('Viewing: everyone');
    expect(part(container, 'more')!.textContent).toBe('+3');
    expect(part(container, 'more')!.getAttribute('aria-hidden')).toBe('true');
  });
});

describe('Skeleton', () => {
  test('a status with a hidden label and hidden shapes', () => {
    const { container } = render(() => <Skeleton />);
    const root = container.querySelector('.pyro-skeleton')!;
    expect(root.getAttribute('role')).toBe('status');
    expect(root.getAttribute('aria-busy')).toBe('true');
    expect(part(container, 'label')!.textContent).toBe('Loading');
    expect(part(container, 'shape')!.getAttribute('aria-hidden')).toBe('true');
  });

  test('the shapes repeat by rows', () => {
    const count = (shape: 'table' | 'cards' | 'form', rows: number | undefined, name: string) => {
      const { container, unmount } = render(() => <Skeleton shape={shape} rows={rows} />);
      const n = parts(container, name).length;
      unmount();
      return n;
    };
    expect(count('table', 2, 'cell-bone')).toBe(10);
    expect(count('table', 2, 'head-bone')).toBe(5);
    expect(count('cards', 3, 'card')).toBe(3);
    expect(count('form', 2, 'field')).toBe(2);
  });
});

describe('EmptyState and ErrorState', () => {
  test('an empty state with its icon, description and actions', () => {
    const { container } = render(() => (
      <EmptyState title="No batches yet" description="Start one." icon="inbox" actions={<button>Create</button>} />
    ));
    expect(part(container, 'title')!.textContent).toBe('No batches yet');
    expect(part(container, 'description')!.textContent).toBe('Start one.');
    expect(part(container, 'icon')!.getAttribute('data-icon')).toBe('inbox');
    expect(part(container, 'actions')!.querySelector('button')!.textContent).toBe('Create');
  });

  test('without actions, no actions part', () => {
    const { container } = render(() => <EmptyState title="Nothing" />);
    expect(part(container, 'actions')).toBeNull();
    expect(part(container, 'description')).toBeNull();
  });

  test('an error state is an alert, and Retry sends retry', () => {
    let retried = 0;
    const { container } = render(() => <ErrorState title="Did not load" message="Offline." onRetry={() => retried++} />);
    expect(container.querySelector('.pyro-error-state')!.getAttribute('role')).toBe('alert');
    expect(part(container, 'title')!.textContent).toBe('Did not load');
    expect(part(container, 'message')!.textContent).toBe('Offline.');
    const retry = container.querySelector<HTMLButtonElement>('button[data-part~="retry"]')!;
    fireEvent.click(retry);
    expect(retried).toBe(1);
  });

  test('without onRetry, no Retry', () => {
    const { container } = render(() => <ErrorState title="Gone" />);
    expect(container.querySelector('button')).toBeNull();
  });
});

describe('Notice', () => {
  test('a danger notice is an alert, with its prefix; Dismiss sends dismiss', () => {
    let dismissed = 0;
    const { container } = render(() => (
      <Notice variant="danger" title="Sync failed" onDismiss={() => dismissed++} actions={<button>Retry</button>}>
        Two readings were lost.
      </Notice>
    ));
    const root = container.querySelector('.pyro-notice')!;
    expect(root.getAttribute('role')).toBe('alert');
    expect(part(container, 'prefix')!.textContent).toBe('Danger: ');
    expect(part(container, 'heading')!.textContent).toBe('Sync failed');
    expect(part(container, 'content')!.textContent).toBe('Two readings were lost.');
    expect(part(container, 'actions')!.textContent).toBe('Retry');
    const dismiss = container.querySelector<HTMLButtonElement>('button[data-part="dismiss"]')!;
    expect(dismiss.getAttribute('aria-label')).toBe('Dismiss');
    fireEvent.click(dismiss);
    expect(dismissed).toBe(1);
  });

  test('the default is not an alert, without Dismiss or actions', () => {
    const { container } = render(() => <Notice title="Draft restored">Your changes are back.</Notice>);
    expect(container.querySelector('.pyro-notice')!.hasAttribute('role')).toBe(false);
    expect(part(container, 'content')!.textContent).toBe('Your changes are back.');
    expect(part(container, 'actions')).toBeNull();
    expect(container.querySelector('[data-part="dismiss"]')).toBeNull();
  });
});

type ToastData = { id: string; message: string; title?: string; variant?: 'info' | 'success' | 'warning' | 'danger'; actionLabel?: string; duration?: number };

const toastsOf = (list: () => ToastData[]) => (
  <For each={list()}>
    {(t) => <Toast value={t.id} message={t.message} title={t.title} variant={t.variant} actionLabel={t.actionLabel} duration={t.duration} />}
  </For>
);

describe('Toaster', () => {
  test('a toast shows and is dismissed when its time runs out', async () => {
    vi.useFakeTimers();
    const dismissed: string[] = [];
    const [toasts, setToasts] = createSignal<ToastData[]>([]);
    const { container } = render(() => (
      <Toaster
        onDismiss={(d: { id: string }) => {
          dismissed.push(d.id);
          setToasts((l) => l.filter((t) => t.id !== d.id));
        }}
      >
        {toastsOf(toasts)}
      </Toaster>
    ));
    expect(container.querySelectorAll('.pyro-toast')).toHaveLength(0);

    setToasts([{ id: 'a', message: 'Saved', variant: 'success', duration: 1000 }]);
    await observed();
    expect(container.querySelector('.pyro-toaster')!.getAttribute('aria-label')).toBe('Notifications');
    expect(container.querySelectorAll('.pyro-toast')).toHaveLength(1);
    expect(part(container, 'message')!.textContent).toBe('Saved');
    expect(container.querySelector('.pyro-toast')!.getAttribute('data-duration')).toBe('1000');

    vi.advanceTimersByTime(1000);
    await observed();
    expect(dismissed).toEqual(['a']);
    expect(container.querySelectorAll('.pyro-toast')).toHaveLength(0);
  });

  test('the action sends toast_action then dismiss', async () => {
    const events: string[] = [];
    const { container } = render(() => (
      <Toaster onToastAction={(d: { id: string }) => events.push(`action:${d.id}`)} onDismiss={(d: { id: string }) => events.push(`dismiss:${d.id}`)}>
        {toastsOf(() => [{ id: 'u', title: 'Archived', message: 'B-41', actionLabel: 'Undo' }])}
      </Toaster>
    ));
    await observed();
    expect(part(container, 'heading')!.textContent).toBe('Archived');
    const action = container.querySelector<HTMLButtonElement>('button[data-part~="action"]')!;
    expect(action.textContent).toContain('Undo');
    fireEvent.click(action);
    expect(events).toEqual(['action:u', 'dismiss:u']);
  });
});

describe('Tooltip, Progress, Time and AttachmentBadge adapters', () => {
  test('Tooltip: the trigger, its hint, and onPress', () => {
    const onPress = vi.fn();
    const { container } = render(() => (
      <ui.Tooltip text="Original gravity" placement="bottom" onPress={onPress}>
        OG
      </ui.Tooltip>
    ));
    const trigger = container.querySelector('button')!;
    expect(trigger.textContent).toContain('OG');
    expect(container.textContent).toContain('Original gravity');
    fireEvent.click(trigger);
    expect(onPress).toHaveBeenCalledTimes(1);
  });

  test('Progress: the value, and a decoration as its color; no value is indeterminate', () => {
    const { container } = render(() => <ui.Progress label="Fill" value={40} decoration="danger" showValue />);
    const bar = container.querySelector('[role="progressbar"]')!;
    expect(bar.getAttribute('aria-valuenow')).toBe('40');
    expect(container.querySelector('.pyro-progress')!.outerHTML).toContain('danger');
    const { container: c2 } = render(() => <ui.Progress label="Import" value={null} />);
    expect(c2.querySelector('[role="progressbar"]')!.hasAttribute('aria-valuenow')).toBe(false);
  });

  test('Time: a <time> with its value', () => {
    const { container } = render(() => <ui.Time value="2026-11-12T08:15:00Z" display="date" live={false} />);
    expect(container.querySelector('time')!.getAttribute('datetime')).toBe('2026-11-12T08:15:00Z');
  });

  test('AttachmentBadge: the name, and a link with a url', () => {
    const { container } = render(() => <ui.AttachmentBadge name="recipe.pdf" size={2048} contentType="application/pdf" url="/files/1" />);
    expect(container.textContent).toContain('recipe.pdf');
    expect(container.querySelector('a')!.getAttribute('href')).toBe('/files/1');
  });
});

describe('the prims adapters', () => {
  test('Link maps the contract and gives the MouseEvent', () => {
    const onClick = vi.fn();
    const { container } = render(() => (
      <ui.Link href="#x" current onClick={onClick}>
        Here
      </ui.Link>
    ));
    const a = container.querySelector('a')!;
    expect(a.getAttribute('aria-current')).toBe('page');
    fireEvent.click(a);
    expect(onClick).toHaveBeenCalledTimes(1);
    expect(onClick.mock.calls[0][0]).toBeInstanceOf(MouseEvent);
  });

  test('Badge, Decorated, Avatar, AvatarStack, Skeleton', () => {
    const user = { id: 'u1', name: 'Ana Lima', initials: 'AL' };
    const { container } = render(() => (
      <>
        <ui.Badge decoration="success">Done</ui.Badge>
        <ui.Badge decoration="brewing">Custom</ui.Badge>
        <ui.Decorated decoration={null}>Plain</ui.Decorated>
        <ui.Avatar user={user} size="sm" />
        <ui.AvatarStack users={[user, { ...user, id: 'u2' }, { ...user, id: 'u3' }]} label="Viewing: Ana" max={1} />
        <ui.Skeleton variant="form" rows={2} />
      </>
    ));
    const [success, custom] = Array.from(container.querySelectorAll('.pyro-badge'));
    expect(success.getAttribute('data-variant')).toBe('success');
    expect(success.querySelector('[data-part="prefix"]')!.textContent).toBe('Success: ');
    // An unknown decoration has no variant: the badge is neutral.
    expect(custom.getAttribute('data-variant')).toBe('neutral');
    const decorated = container.querySelector('.pyro-decorated')!;
    expect(decorated.hasAttribute('data-variant')).toBe(false);
    expect(decorated.textContent).toBe('Plain');
    const avatar = container.querySelector('.pyro-avatar')!;
    expect(avatar.getAttribute('data-size')).toBe('sm');
    expect(avatar.getAttribute('aria-label')).toBe('Ana Lima');
    const stack = container.querySelector('.pyro-avatar-stack')!;
    expect(stack.getAttribute('aria-label')).toBe('Viewing: Ana');
    expect(stack.querySelectorAll('.pyro-avatar')).toHaveLength(1);
    expect(stack.querySelector('[data-part="more"]')!.textContent).toBe('+2');
    expect(container.querySelector('.pyro-skeleton')!.getAttribute('data-shape')).toBe('form');
    expect(parts(container, 'field')).toHaveLength(2);
  });

  test('EmptyState and ErrorState: title, icon, action and onRetry', () => {
    const onRetry = vi.fn();
    const { container } = render(() => (
      <>
        <ui.EmptyState title="No results" icon="filter" action={<button>Clear the filter</button>} />
        <ui.ErrorState title="Failed" onRetry={onRetry} />
        <ui.ErrorState title="Gone" />
      </>
    ));
    expect(container.querySelector('.pyro-empty-state [data-part="title"]')!.textContent).toBe('No results');
    expect(container.querySelector('.pyro-empty-state [data-part="icon"]')!.getAttribute('data-icon')).toBe('filter');
    expect(container.querySelector('.pyro-empty-state [data-part="actions"]')!.textContent).toBe('Clear the filter');
    const [failed, gone] = Array.from(container.querySelectorAll('.pyro-error-state'));
    fireEvent.click(failed.querySelector('button')!);
    expect(onRetry).toHaveBeenCalledTimes(1);
    expect(gone.querySelector('button')).toBeNull();
  });

  test('Notice: decoration, title, actions and onDismiss', () => {
    const onDismiss = vi.fn();
    const { container } = render(() => (
      <>
        <ui.Notice decoration="warning" title="Careful" onDismiss={onDismiss} actions={<button>Undo</button>}>
          Body
        </ui.Notice>
        <ui.Notice title="Info" />
      </>
    ));
    const [first, second] = Array.from(container.querySelectorAll('.pyro-notice'));
    expect(first.getAttribute('data-variant')).toBe('warning');
    expect(first.querySelector('[data-part="heading"]')!.textContent).toBe('Careful');
    expect(first.querySelector('[data-part="actions"]')!.textContent).toBe('Undo');
    fireEvent.click(first.querySelector('button[data-part="dismiss"]')!);
    expect(onDismiss).toHaveBeenCalledTimes(1);
    expect(second.querySelector('[data-part="dismiss"]')).toBeNull();
  });

  test('toast() and ToastHost: show, act, dismiss, and keep the last four', async () => {
    vi.useFakeTimers();
    const onClick = vi.fn();
    const { container } = render(() => <ToastHost />);
    ui.toast({ message: 'Saved', decoration: 'success' });
    const undo = toast({ title: 'Archived', message: 'B-41', action: { label: 'Undo', onClick } });
    await observed();
    expect(container.querySelectorAll('.pyro-toast')).toHaveLength(2);
    expect(parts(container, 'message').map((m) => m.textContent)).toEqual(['Saved', 'B-41']);
    expect(container.querySelector('.pyro-toast')!.getAttribute('data-variant')).toBe('success');

    fireEvent.click(container.querySelector('button[data-part~="action"]')!);
    await observed();
    expect(onClick).toHaveBeenCalledTimes(1);
    expect(container.querySelectorAll('.pyro-toast')).toHaveLength(1);
    expect(undo).toMatch(/^toast-/);

    for (let i = 0; i < 5; i += 1) toast({ message: `m${i}` });
    await observed();
    await observed();
    expect(parts(container, 'message').map((m) => m.textContent)).toEqual(['m1', 'm2', 'm3', 'm4']);

    vi.advanceTimersByTime(20000);
    await observed();
    expect(container.querySelectorAll('.pyro-toast')).toHaveLength(0);
    dismissToast('none');
  });
});

describe('the base adapters', () => {
  test('Button maps variant, title and onClick, and gives the native control as ref', () => {
    const onClick = vi.fn();
    let ref: HTMLElement | undefined;
    const { container } = render(() => (
      <>
        <base.Button label="Delete" variant="danger" title="Delete the batch" onClick={onClick} ref={(el) => (ref = el)} />
        <base.Button label="Save" variant="primary" />
        <base.Button label="Cancel" />
        <base.Button label="Off" disabled onClick={onClick} />
      </>
    ));
    const roots = Array.from(container.querySelectorAll<HTMLButtonElement>('.pyro-button'));
    expect(roots.map((r) => [r.getAttribute('data-variant'), r.getAttribute('data-intent')])).toEqual([
      ['solid', 'destroy'],
      ['solid', 'confirm'],
      ['outline', 'neutral'],
      ['outline', 'neutral'],
    ]);
    const button = roots[0];
    expect(button.getAttribute('title')).toBe('Delete the batch');
    fireEvent.click(button);
    expect(onClick).toHaveBeenCalledTimes(1);
    expect(onClick.mock.calls[0][0]).toBeInstanceOf(MouseEvent);
    expect(ref).toBe(button);
    fireEvent.click(roots[3]);
    expect(onClick).toHaveBeenCalledTimes(1);
  });

  test('Button with href is a link button', () => {
    const onClick = vi.fn();
    const { container } = render(() => <base.Button label="Open" href="#batches" icon="external" onClick={onClick} />);
    const a = container.querySelector<HTMLAnchorElement>('a.pyro-link-button')!;
    expect(a.getAttribute('href')).toBe('#batches');
    expect(a.textContent).toContain('Open');
    fireEvent.click(a);
    expect(onClick).toHaveBeenCalledTimes(1);
  });

  test('IconButton is ghost by default, maps variant and onClick, and names itself by its label', () => {
    const onClick = vi.fn();
    let ref: HTMLElement | undefined;
    const { container } = render(() => (
      <>
        <base.IconButton icon="x" label="Close" onClick={onClick} ref={(el) => (ref = el)} />
        <base.IconButton icon="trash" label="Delete" variant="danger" title="Delete the batch" />
        <base.IconButton icon="x" label="Off" disabled onClick={onClick} />
      </>
    ));
    const roots = Array.from(container.querySelectorAll<HTMLButtonElement>('.pyro-icon-button'));
    expect(roots.map((r) => [r.getAttribute('data-variant'), r.getAttribute('data-intent')])).toEqual([
      ['ghost', 'neutral'],
      ['solid', 'destroy'],
      ['ghost', 'neutral'],
    ]);
    const close = roots[0];
    expect(close.getAttribute('aria-label')).toBe('Close');
    expect(close.getAttribute('title')).toBe('Close');
    expect(roots[1].getAttribute('title')).toBe('Delete the batch');
    fireEvent.click(close);
    expect(onClick).toHaveBeenCalledTimes(1);
    expect(ref).toBe(close);
    fireEvent.click(roots[2]);
    expect(onClick).toHaveBeenCalledTimes(1);
  });

  test('Icon, Spinner, VisuallyHidden, LiveRegion', () => {
    const { container } = render(() => (
      <>
        <base.Icon name="plus" label="Add" />
        <base.Spinner label="Loading" />
        <base.VisuallyHidden>Hidden</base.VisuallyHidden>
        <base.LiveRegion message="3 results" politeness="assertive" />
      </>
    ));
    const icon = container.querySelector('.pyro-icon')!;
    expect(icon.getAttribute('aria-label')).toBe('Add');
    expect(icon.getAttribute('data-icon')).toBe('plus');
    expect(container.querySelector('.pyro-spinner')!.getAttribute('role')).toBe('status');
    expect(container.querySelector('.pyro-spinner [data-part="label"]')!.textContent).toBe('Loading');
    const hidden = container.querySelector<HTMLElement>('[data-pyro-sr-only]:not(.pyro-live-region)')!;
    expect(hidden.textContent).toBe('Hidden');
    expect(hidden.style.position).toBe('absolute');
    const live = container.querySelector('.pyro-live-region')!;
    expect(live.getAttribute('role')).toBe('alert');
    expect(live.textContent).toBe('3 results');
  });

  test('Popover: the anchor element gets an id, which is the anchor of the panel', async () => {
    const anchor = document.createElement('button');
    document.body.append(anchor);
    const { container } = render(() => (
      <base.Popover open={false} anchor={anchor} label="Filter" onClose={() => {}}>
        <input aria-label="Name" />
      </base.Popover>
    ));
    await tick();
    flush();
    expect(anchor.id).toMatch(/^pyro-anchor-/);
    const panel = container.querySelector('.pyro-popover')!;
    expect(panel.getAttribute('aria-label')).toBe('Filter');
    expect(panel.getAttribute('style') ?? '').toContain(`position-anchor: --pyro-anchor-${anchor.id}`);
    anchor.remove();
  });

  test('Menu: the select of the menu calls the onSelect of the item', () => {
    const onEdit = vi.fn();
    const onCopy = vi.fn();
    const { container } = render(() => (
      <base.Menu label="Actions">
        <base.MenuItem id="edit" onSelect={onEdit}>
          Edit
        </base.MenuItem>
        <base.MenuItem id="copy" onSelect={onCopy}>
          Copy
        </base.MenuItem>
        <base.MenuItem id="gone" disabled>
          Gone
        </base.MenuItem>
      </base.Menu>
    ));
    // Without showLabel, the trigger is an icon button named by the label.
    const trigger = container.querySelector('[data-part~="trigger"]')!;
    expect(trigger.classList.contains('pyro-icon-button')).toBe(true);
    expect(trigger.getAttribute('aria-label')).toBe('Actions');
    const items = container.querySelectorAll<HTMLElement>('[role="menuitem"]');
    expect(items.length).toBe(3);
    fireEvent.click(items[1]);
    expect(onCopy).toHaveBeenCalledTimes(1);
    expect(onEdit).not.toHaveBeenCalled();
    fireEvent.click(items[2]);
    expect(onCopy).toHaveBeenCalledTimes(1);
  });

  test('Menu: a group, a separator, and checkable items', () => {
    const [wrap, setWrap] = createSignal(false);
    const onDelete = vi.fn();
    const { container } = render(() => (
      <base.Menu label="View">
        <base.MenuGroup label="Density">
          <base.MenuItem id="comfortable" kind="radio" checked>
            Comfortable
          </base.MenuItem>
          <base.MenuItem id="compact" kind="radio" checked={false}>
            Compact
          </base.MenuItem>
        </base.MenuGroup>
        <base.MenuItem id="wrap" kind="checkbox" checked={wrap()} onSelect={() => setWrap(!wrap())}>
          Wrap
        </base.MenuItem>
        <base.MenuSeparator />
        <base.MenuItem id="delete" danger onSelect={onDelete}>
          Delete
        </base.MenuItem>
      </base.Menu>
    ));
    const group = container.querySelector('[role="group"]')!;
    expect(group.getAttribute('aria-label')).toBe('Density');
    const radios = group.querySelectorAll('[role="menuitemradio"]');
    expect(Array.from(radios).map((r) => r.getAttribute('aria-checked'))).toEqual(['true', 'false']);
    const check = container.querySelector<HTMLElement>('[role="menuitemcheckbox"]')!;
    expect(check.getAttribute('aria-checked')).toBe('false');
    fireEvent.click(check);
    flush();
    expect(check.getAttribute('aria-checked')).toBe('true');
    expect(container.querySelector('[role="separator"]')).toBeTruthy();
    fireEvent.click(container.querySelector<HTMLElement>('[role="menuitem"]')!);
    expect(onDelete).toHaveBeenCalledTimes(1);
  });

  test('Menu with showLabel shows the label in a button', () => {
    const { container } = render(() => (
      <base.Menu label="More" showLabel>
        <base.MenuItem id="a">A</base.MenuItem>
      </base.Menu>
    ));
    const trigger = container.querySelector('[data-part~="trigger"]')!;
    expect(trigger.classList.contains('pyro-button')).toBe(true);
    expect(trigger.textContent).toContain('More');
  });
});
