// The overlays group: Dialog, Drawer, ConfirmDialog, CommandPalette, NavMenu,
// Fieldset, and their adapters for pyro_maniac_solid.
//
// jsdom has no `showModal`: a stub opens the dialog with the `open`
// attribute. Escape is the native `cancel` event of the dialog. The top
// layer, `::backdrop` and the focus trap of the browser are not testable here.
import { afterEach, beforeAll, describe, expect, test } from 'vitest';
import { cleanup, fireEvent, render } from './support/render';
import { createSignal, flush } from 'solid-js';
import { CommandGroup, CommandItem, CommandPalette, ConfirmDialog, Dialog, Fieldset, NavMenu } from '@pyro/solid';
import { overlaysComponents } from '../src/pyro/overlays';
import { createTranslate, messagesOf, MessagesProvider } from '../src/messages';

beforeAll(() => {
  const proto = HTMLDialogElement.prototype as HTMLDialogElement & { showModal?: () => void; close?: () => void };
  if (!('showModal' in proto) || typeof proto.showModal !== 'function') {
    proto.showModal = function (this: HTMLDialogElement) {
      this.setAttribute('open', '');
    };
  }
  if (typeof proto.close !== 'function') {
    proto.close = function (this: HTMLDialogElement) {
      this.removeAttribute('open');
    };
  }
});

afterEach(cleanup);

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));
const settle = async () => {
  flush();
  await tick();
  flush();
};

const key = (el: Element, k: string, init: KeyboardEventInit = {}) =>
  el.dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true, ...init }));

/** Escape on a modal dialog: the browser's `cancel`. */
const escape = (dialog: Element) => dialog.dispatchEvent(new Event('cancel', { cancelable: true }));

describe('Dialog', () => {
  test('closed: no content, no open attribute', () => {
    const { container } = render(() => <Dialog open={false} title="Edit">Body</Dialog>);
    const dialog = container.querySelector('dialog')!;
    expect(dialog.hasAttribute('open')).toBe(false);
    expect(container.querySelector('[data-part="surface"]')).toBeNull();
  });

  test('open: the ARIA names and the slots', async () => {
    const { container } = render(() => (
      <Dialog open title="Edit batch" description={<span>The batch starts Monday.</span>} footer={<button>Save</button>}>
        <input data-testid="name" />
      </Dialog>
    ));
    await settle();
    const dialog = container.querySelector('dialog')!;
    expect(dialog.hasAttribute('open')).toBe(true);
    expect(container.querySelector(`#${dialog.getAttribute('aria-labelledby')}`)!.textContent).toBe('Edit batch');
    expect(container.querySelector(`#${dialog.getAttribute('aria-describedby')}`)!.textContent).toBe('The batch starts Monday.');
    expect(container.querySelector('[data-part="footer"]')!.textContent).toBe('Save');
    expect(container.querySelector('[data-part="meta"]')).toBeNull();
  });

  test('the adapter maps the contract: role, size, width, level, slots, inert and onClose', async () => {
    const reasons: string[] = [];
    const [inert, setInert] = createSignal(false);
    const { container } = render(() => (
      <overlaysComponents.Dialog
        open
        title="Delete?"
        role="alertdialog"
        size="lg"
        width="form"
        level={2}
        inert={inert()}
        onClose={(reason) => reasons.push(reason)}
        headerActions={<button data-testid="more">More</button>}
        meta={<span>Draft</span>}
      >
        Body
      </overlaysComponents.Dialog>
    ));
    await settle();
    const root = container.querySelector<HTMLElement>('.pyro-dialog')!;
    const dialog = container.querySelector('dialog')!;
    expect(dialog.getAttribute('role')).toBe('alertdialog');
    expect(root.getAttribute('data-size')).toBe('lg');
    expect(root.getAttribute('data-width')).toBe('form');
    expect(root.getAttribute('style')).toContain('--_dialog-level: 2');
    expect(container.querySelector('[data-part="meta"]')!.textContent).toBe('Draft');
    expect(container.querySelector('[data-part="header-actions"] [data-testid="more"]')).toBeTruthy();
    expect(container.querySelector('[data-part="body"]')!.textContent).toBe('Body');
    // The library has no `inert`: the adapter wraps the dialog in an inert box.
    expect(root.closest('[inert]')).toBeNull();
    setInert(true);
    flush();
    expect(root.closest('[inert]')).toBeTruthy();

    escape(dialog);
    fireEvent.click(container.querySelector('button[data-part="close"]')!);
    expect(reasons).toEqual(['escape', 'close']);
    // The parent owns `open`: the dialog stays open.
    expect(dialog.hasAttribute('open')).toBe(true);
  });

  test('the adapter renders the trail in its slot, and Back is the last crumb', async () => {
    const calls: string[] = [];
    const { container } = render(() => (
      <overlaysComponents.Dialog
        open
        title="Recipe IPA"
        trail={[
          { label: 'Batches', onSelect: () => calls.push('batches') },
          { label: 'Batch B-12', onSelect: () => calls.push('batch') },
        ]}
        onClose={(reason) => calls.push(reason)}
      />
    ));
    await settle();
    const trail = container.querySelector('[data-part="trail"]')!;
    expect(trail.querySelector('nav')!.getAttribute('aria-label')).toBe('Trail');
    const crumbs = Array.from(trail.querySelectorAll('button'));
    expect(crumbs.map((b) => b.textContent)).toEqual(['Batches', 'Batch B-12']);
    fireEvent.click(crumbs[0]);
    const back = container.querySelector<HTMLButtonElement>('button[data-part="back"]')!;
    expect(back.textContent).toBe('Batch B-12');
    expect(back.getAttribute('aria-label')).toBe('Back to Batch B-12');
    fireEvent.click(back);
    fireEvent.click(container.querySelector('button[data-part="close"]')!);
    expect(calls).toEqual(['batches', 'back', 'close']);
  });

  test('the trail is named in the locale of the messages around it (English without them)', async () => {
    const german = messagesOf(createTranslate({ '': { Trail: 'Pfad' } }));
    const { container } = render(() => (
      <MessagesProvider value={german}>
        <overlaysComponents.Dialog open title="Rezept" trail={[{ label: 'Sude', onSelect: () => {} }]} onClose={() => {}} />
      </MessagesProvider>
    ));
    await settle();
    expect(container.querySelector('[data-part="trail"] nav')!.getAttribute('aria-label')).toBe('Pfad');
  });

  test('the adapter passes the heading level of the title (2 by default)', async () => {
    const { container } = render(() => (
      <>
        <overlaysComponents.Dialog open title="Edit" onClose={() => {}} />
        <overlaysComponents.Dialog open title="Batch" headingLevel={1} onClose={() => {}} />
      </>
    ));
    await settle();
    expect(container.querySelector('h2')!.textContent).toBe('Edit');
    expect(container.querySelector('h1')!.textContent).toBe('Batch');
  });

  test('without a trail: no trail part and no Back button', async () => {
    const { container } = render(() => <overlaysComponents.Dialog open title="Edit" onClose={() => {}} />);
    await settle();
    expect(container.querySelector('[data-part="trail"]')).toBeNull();
    expect(container.querySelector('[data-part="back"]')).toBeNull();
  });
});

describe('Drawer', () => {
  test('the adapter maps the slots and onClose', async () => {
    const reasons: string[] = [];
    const { container } = render(() => (
      <overlaysComponents.Drawer
        open
        title="Batch"
        description={<span>Brewed Monday.</span>}
        footer={<button>Save</button>}
        onClose={(reason) => reasons.push(reason)}
      >
        Body
      </overlaysComponents.Drawer>
    ));
    await settle();
    const dialog = container.querySelector('dialog')!;
    expect(container.querySelector('.pyro-drawer')).toBeTruthy();
    expect(container.querySelector(`#${dialog.getAttribute('aria-labelledby')}`)!.textContent).toBe('Batch');
    expect(container.querySelector(`#${dialog.getAttribute('aria-describedby')}`)!.textContent).toBe('Brewed Monday.');
    expect(container.querySelector('[data-part="body"]')!.textContent).toBe('Body');
    expect(container.querySelector('[data-part="footer"]')!.textContent).toBe('Save');
    fireEvent.click(container.querySelector('button[data-part="close"]')!);
    escape(dialog);
    expect(reasons).toEqual(['close', 'escape']);
  });
});

describe('ConfirmDialog', () => {
  test('an alert dialog: the message describes it; busy and the error', async () => {
    const [error, setError] = createSignal<string | undefined>(undefined);
    const { container } = render(() => (
      <ConfirmDialog open title="Delete the batch?" message="It goes away." confirmLabel="Delete" danger busy error={error()} />
    ));
    await settle();
    const dialog = container.querySelector('dialog')!;
    expect(dialog.getAttribute('role')).toBe('alertdialog');
    expect(container.querySelector(`#${dialog.getAttribute('aria-describedby')}`)!.textContent).toBe('It goes away.');
    const cancel = container.querySelector<HTMLButtonElement>('[data-part="cancel"]')!;
    const confirm = container.querySelector<HTMLButtonElement>('[data-part="confirm"]')!;
    expect(cancel.textContent).toContain('Cancel');
    expect(confirm.textContent).toContain('Delete');
    expect(confirm.getAttribute('data-intent')).toBe('destroy');
    expect(confirm.getAttribute('aria-busy')).toBe('true');
    expect(container.querySelector('[role="alert"]')).toBeNull();
    setError('The batch is in a tank.');
    flush();
    expect(container.querySelector('[role="alert"]')!.textContent).toContain('The batch is in a tank.');
  });

  test('the adapter maps onConfirm and onCancel with the reason; a null error shows none', async () => {
    const calls: string[] = [];
    const { container } = render(() => (
      <overlaysComponents.ConfirmDialog
        open
        title="Delete?"
        message="It goes away."
        confirmLabel="Delete"
        cancelLabel="Keep"
        error={null}
        onConfirm={() => calls.push('confirm')}
        onCancel={(reason) => calls.push(reason)}
      />
    ));
    await settle();
    expect(container.querySelector('[role="alert"]')).toBeNull();
    expect(container.querySelector('[data-part="cancel"]')!.textContent).toContain('Keep');
    fireEvent.click(container.querySelector('[data-part="confirm"]')!);
    fireEvent.click(container.querySelector('[data-part="cancel"]')!);
    fireEvent.click(container.querySelector('button[data-part="close"]')!);
    escape(container.querySelector('dialog')!);
    expect(calls).toEqual(['confirm', 'cancel', 'close', 'escape']);
  });
});

describe('CommandPalette', () => {
  test('the results show with a count; Enter runs the active item', async () => {
    const runs: string[] = [];
    const { container } = render(() => (
      <CommandPalette open label="Commands" placeholder="Search" count={2} onRun={(d: { id: string }) => runs.push(d.id)}>
        <CommandGroup label="Pages">
          <CommandItem value="batches" description="Every batch">
            Batches
          </CommandItem>
          <CommandItem value="tanks" icon="package">
            Tanks
          </CommandItem>
        </CommandGroup>
      </CommandPalette>
    ));
    await settle();
    const input = container.querySelector<HTMLInputElement>('input[role="combobox"]')!;
    const listbox = container.querySelector('[role="listbox"]')!;
    expect(input.getAttribute('aria-controls')).toBe(listbox.id);
    expect(input.placeholder).toBe('Search');
    expect(container.querySelector('[role="group"]')!.getAttribute('aria-label')).toBe('Pages');
    expect(container.querySelectorAll('[role="option"]').length).toBe(2);
    key(input, 'Enter');
    expect(runs).toEqual(['batches']);
  });

  test('without results: the empty state', async () => {
    const { container } = render(() => <CommandPalette open label="Commands" query="ta" count={0} />);
    await settle();
    expect(container.querySelector('[role="listbox"]')).toBeNull();
    expect(container.querySelector('[data-part="empty"]')!.textContent).toContain('ta');
  });

  test('the adapters map onQuery, onRun, onClose, the members, and count the options', async () => {
    const calls: string[] = [];
    const { container } = render(() => (
      <overlaysComponents.CommandPalette
        open
        label="Commands"
        placeholder="Search"
        query=""
        onQuery={(q) => calls.push(`query:${q}`)}
        onRun={(id) => calls.push(`run:${id}`)}
        onClose={(reason) => calls.push(`close:${reason}`)}
      >
        <overlaysComponents.CommandGroup label="Pages">
          <overlaysComponents.CommandItem id="batches" description="Every batch" icon="flask">
            Batches
          </overlaysComponents.CommandItem>
          <overlaysComponents.CommandItem id="docs" description={null} icon={null} external>
            Docs
          </overlaysComponents.CommandItem>
        </overlaysComponents.CommandGroup>
      </overlaysComponents.CommandPalette>
    ));
    await settle();
    const options = container.querySelectorAll('[role="option"]');
    expect(options.length).toBe(2);
    expect(options[0].getAttribute('data-value')).toBe('batches');
    expect(options[0].querySelector('[data-part="description"]')!.textContent).toBe('Every batch');
    expect(options[1].querySelector('[data-part="description"]')).toBeNull();
    expect(options[1].querySelector('[data-part="external"]')).toBeTruthy();
    const input = container.querySelector<HTMLInputElement>('input')!;
    input.value = 'b';
    fireEvent.input(input);
    key(input, 'Enter');
    escape(container.querySelector('dialog')!);
    expect(calls).toEqual(['query:b', 'run:batches', 'close:escape']);
  });
});

describe('NavMenu', () => {
  test('a nav landmark with its label and orientation', () => {
    const { container } = render(() => <NavMenu label="Main" orientation="horizontal">{[]}</NavMenu>);
    const landmark = container.querySelector('nav')!;
    expect(landmark.getAttribute('aria-label')).toBe('Main');
    expect(landmark.getAttribute('data-orientation')).toBe('horizontal');
  });

  test('the adapters: items, a decoration as a dot, onToggle of a group, onNavigate with the click', async () => {
    const toggles: boolean[] = [];
    const navs: string[] = [];
    const { container } = render(() => (
      <overlaysComponents.NavMenu
        label="Main"
        onNavigate={(href, event) => {
          navs.push(href);
          event.preventDefault();
        }}
      >
        <overlaysComponents.NavItem href="/home" icon="home" current>
          Home
        </overlaysComponents.NavItem>
        <overlaysComponents.NavGroup id="production" label="Production" open={false} onToggle={(open) => toggles.push(open)}>
          <overlaysComponents.NavItem href="/batches" decoration="warning">
            Batches
          </overlaysComponents.NavItem>
        </overlaysComponents.NavGroup>
        <overlaysComponents.NavItem href="https://example.com" external>
          Docs
        </overlaysComponents.NavItem>
      </overlaysComponents.NavMenu>
    ));
    await settle();
    const links = Array.from(container.querySelectorAll('a'));
    expect(links[0].getAttribute('aria-current')).toBe('page');
    const batches = links.find((a) => a.textContent!.includes('Batches'))!;
    expect(batches.querySelector('[data-part="dot"]')).toBeTruthy();
    expect(batches.closest('.pyro-nav-item')!.getAttribute('data-variant')).toBe('warning');
    expect(links[0].querySelector('[data-part="dot"]')).toBeNull();
    const docs = links.find((a) => a.textContent!.includes('Docs'))!;
    expect(docs.getAttribute('target')).toBe('_blank');

    // The group's `onToggle({open})` gives onToggle(open).
    const details = container.querySelector<HTMLDetailsElement>('details')!;
    expect(details.open).toBe(false);
    details.open = true;
    details.dispatchEvent(new Event('toggle'));
    expect(toggles).toEqual([true]);

    const click = new MouseEvent('click', { bubbles: true, cancelable: true });
    links[0].dispatchEvent(click);
    expect(navs).toEqual(['/home']);
    expect(click.defaultPrevented).toBe(true);
  });

  test('a horizontal menu makes its groups bars', () => {
    const { container } = render(() => (
      <overlaysComponents.NavMenu label="Main" orientation="horizontal">
        <overlaysComponents.NavGroup id="production" label="Production" open={false} onToggle={() => {}}>
          <overlaysComponents.NavItem href="/batches">Batches</overlaysComponents.NavItem>
        </overlaysComponents.NavGroup>
      </overlaysComponents.NavMenu>
    ));
    expect(container.querySelector('[data-part="bar"]')).toBeTruthy();
    expect(container.querySelector('details')).toBeNull();
  });
});

describe('AppShell', () => {
  test('the adapter maps the layout and the slots, and owns the menu drawer', async () => {
    const { container } = render(() => (
      <overlaysComponents.AppShell
        layout="top_bar"
        brand={<span>Brewery</span>}
        nav={
          <nav aria-label="Main">
            <a href="#batches">Batches</a>
          </nav>
        }
        headerStart={<span>Search</span>}
        headerEnd={<span>Account</span>}
      >
        <p>Content</p>
      </overlaysComponents.AppShell>
    ));
    await settle();
    const root = container.querySelector('.pyro-app-shell')!;
    expect(root.getAttribute('data-layout')).toBe('top_bar');
    expect(container.querySelector('[data-part="brand"]')!.textContent).toBe('Brewery');
    expect(container.querySelector('[data-part="start"]')!.textContent).toBe('Search');
    expect(container.querySelector('[data-part="end"]')!.textContent).toBe('Account');
    expect(container.querySelector('main')!.textContent).toBe('Content');
    expect(container.querySelector('a[data-part="skip"]')!.textContent).toBe('Skip to content');

    // The menu button opens the drawer; the sidebar gives it the nav.
    const open = container.querySelector<HTMLButtonElement>('[data-part~="menu"]')!;
    expect(open.getAttribute('aria-expanded')).toBe('false');
    fireEvent.click(open);
    await settle();
    expect(open.getAttribute('aria-expanded')).toBe('true');
    expect(container.querySelector('[data-part="sidebar"] nav')).toBeNull();
    const drawer = container.querySelector('[data-part~="drawer"] dialog')!;
    expect(drawer.querySelector('nav[aria-label="Main"]')).toBeTruthy();

    // A link of the menu closes it.
    fireEvent.click(drawer.querySelector('a')!);
    await settle();
    expect(open.getAttribute('aria-expanded')).toBe('false');
    expect(container.querySelector('[data-part="sidebar"] nav')).toBeTruthy();

    // Escape closes it too.
    fireEvent.click(open);
    await settle();
    escape(container.querySelector('[data-part~="drawer"] dialog')!);
    await settle();
    expect(open.getAttribute('aria-expanded')).toBe('false');
  });

  test('a sidebar by default', () => {
    const { container } = render(() => (
      <overlaysComponents.AppShell nav={<nav aria-label="Main" />}>
        <p>Content</p>
      </overlaysComponents.AppShell>
    ));
    expect(container.querySelector('.pyro-app-shell')!.getAttribute('data-layout')).toBe('sidebar');
  });
});

describe('Fieldset', () => {
  test('a legend, the help text and the errors', () => {
    const { container } = render(() => (
      <Fieldset legend="Address" description={<span>Where it goes.</span>} errors={['Enter a city.', 'Enter a postal code.']}>
        <input />
      </Fieldset>
    ));
    const fieldset = container.querySelector('fieldset')!;
    expect(fieldset.querySelector('legend')!.textContent).toContain('Address');
    expect(container.querySelector('[data-part="description"]')!.textContent).toBe('Where it goes.');
    expect(container.querySelectorAll('[data-part="error"]').length).toBe(2);
    expect(container.querySelector('[data-part="content"] input')).toBeTruthy();
  });

  test('the adapter passes the contract through', () => {
    const { container } = render(() => (
      <overlaysComponents.Fieldset legend="Address" errors={['Enter a city.']} description="Help">
        <input />
      </overlaysComponents.Fieldset>
    ));
    expect(container.querySelector('legend')!.textContent).toContain('Address');
    expect(container.querySelector('[data-part="errors"]')!.textContent).toContain('Enter a city.');
    expect(container.querySelector('[data-part="description"]')!.textContent).toBe('Help');
  });
});
