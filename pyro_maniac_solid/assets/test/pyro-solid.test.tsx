// The generated Pyro components that the base adapters use: Section,
// Button, IconButton, Icon, Spinner, LiveRegion, Popover and Menu. The
// open and close of the popovers is the browser's (the popover API, which
// jsdom lacks): these tests cover what the components render and send.
import { describe, expect, test, vi } from 'vitest';
import { render, fireEvent } from './support/render';
import { createSignal, flush } from 'solid-js';
import { Button, Icon, IconButton, LiveRegion, Menu, MenuItem, Popover, Section, Spinner } from '@pyro/solid';

describe('generated Pyro components', () => {
  test('a collapsible section toggles its own state', () => {
    const { container } = render(() => (
      <Section title="Recipe" collapsible open={undefined}>
        Body
      </Section>
    ));
    const root = container.querySelector('.pyro-section')!;
    expect(root.getAttribute('aria-label')).toBe('Recipe');
    const button = root.querySelector('[data-part="toggle"]')!;
    const content = root.querySelector('[data-part="content"]')!;
    const before = button.getAttribute('aria-expanded');
    expect(content.hasAttribute('hidden')).toBe(before === 'false');
    fireEvent.click(button);
    flush();
    expect(button.getAttribute('aria-expanded')).toBe(before === 'true' ? 'false' : 'true');
    expect(content.hasAttribute('hidden')).toBe(before === 'true');
  });

  test('a button calls onClick', () => {
    let pressed = 0;
    const { container } = render(() => (
      <Button variant="ghost" onClick={() => pressed++}>
        Save
      </Button>
    ));
    const root = container.querySelector<HTMLButtonElement>('button.pyro-button')!;
    expect(root.getAttribute('data-variant')).toBe('ghost');
    expect(root.textContent).toBe('Save');
    fireEvent.click(root);
    expect(pressed).toBe(1);
  });
});

describe('Icon', () => {
  test('an icon names itself by data-icon, decorative without a label', () => {
    const { container } = render(() => <Icon name="plus" />);
    const icon = container.querySelector('.pyro-icon')!;
    expect(icon.getAttribute('data-icon')).toBe('plus');
    expect(icon.getAttribute('aria-hidden')).toBe('true');
    expect(icon.hasAttribute('role')).toBe(false);
  });

  test('a label gives role="img" and aria-label', () => {
    const { container } = render(() => <Icon name="warning" label="Warning" />);
    const icon = container.querySelector('.pyro-icon')!;
    expect(icon.getAttribute('role')).toBe('img');
    expect(icon.getAttribute('aria-label')).toBe('Warning');
    expect(icon.hasAttribute('aria-hidden')).toBe(false);
  });
});

describe('Spinner, LiveRegion', () => {
  test('a spinner with a label is a status', () => {
    const { container } = render(() => <Spinner label="Loading" />);
    expect(container.querySelector('[role="status"]')!.textContent).toBe('Loading');
  });

  test('a spinner without a label is decorative', () => {
    const { container } = render(() => <Spinner />);
    expect(container.querySelector('[role]')).toBeNull();
    expect(container.querySelector('[data-part="ring"]')!.getAttribute('aria-hidden')).toBe('true');
  });

  test('a live region announces its message, polite or assertive', () => {
    const [message, setMessage] = createSignal('3 results');
    const { container } = render(() => <LiveRegion message={message()} />);
    const region = container.querySelector('[aria-live]')!;
    expect(region.getAttribute('role')).toBe('status');
    expect(region.getAttribute('aria-live')).toBe('polite');
    expect(region.getAttribute('aria-atomic')).toBe('true');
    setMessage('4 results');
    flush();
    expect(region.textContent).toBe('4 results');

    const assertive = render(() => <LiveRegion message="Too large" politeness="assertive" />);
    expect(assertive.container.querySelector('[aria-live]')!.getAttribute('role')).toBe('alert');
  });
});

describe('Button', () => {
  test('label, icon and shortcut', () => {
    const { container } = render(() => <Button label="Search" icon="search" shortcut="⌘K" variant="outline" />);
    const button = container.querySelector('button')!;
    expect(button.textContent).toContain('Search');
    expect(button.querySelector('[data-part="icon"] .pyro-icon')!.getAttribute('data-icon')).toBe('search');
    expect(button.querySelector('kbd')!.textContent).toBe('⌘K');
    expect(button.hasAttribute('aria-pressed')).toBe(false);
    expect(button.hasAttribute('aria-expanded')).toBe(false);
  });

  test('busy: a spinner, disabled, aria-busy, no icon', () => {
    const { container } = render(() => <Button label="Save" icon="check" busy />);
    const button = container.querySelector('button')!;
    expect(button.disabled).toBe(true);
    expect(button.getAttribute('aria-busy')).toBe('true');
    expect(button.querySelector('.pyro-spinner')).toBeTruthy();
    expect(button.querySelector('[data-part="icon"]')).toBeNull();
  });

  test('pressed and expanded are tri-state', () => {
    const { container } = render(() => (
      <>
        <Button label="Bold" pressed={false} />
        <Button label="More" expanded controls="panel-1" />
      </>
    ));
    const [bold, more] = Array.from(container.querySelectorAll('button'));
    expect(bold.getAttribute('aria-pressed')).toBe('false');
    expect(more.getAttribute('aria-expanded')).toBe('true');
    expect(more.getAttribute('aria-controls')).toBe('panel-1');
  });

  test('an icon button: the label is the name and the tooltip', () => {
    let pressed = 0;
    const { container } = render(() => <IconButton label="Edit" icon="edit" onClick={() => pressed++} />);
    const button = container.querySelector('button')!;
    expect(button.getAttribute('aria-label')).toBe('Edit');
    expect(button.getAttribute('title')).toBe('Edit');
    expect(button.querySelector('.pyro-icon')!.getAttribute('data-icon')).toBe('edit');
    expect(button.getAttribute('data-variant')).toBe('ghost');
    fireEvent.click(button);
    expect(pressed).toBe(1);
  });

  test('the default slot wins over label', () => {
    const { container } = render(() => (
      <>
        <Button label="Ignored">Slotted</Button>
        <Button label="Save" />
      </>
    ));
    const [a, b] = Array.from(container.querySelectorAll('button'));
    expect(a.textContent).toBe('Slotted');
    expect(b.textContent).toBe('Save');
  });
});

describe('Popover', () => {
  test('a dialog named by its label, anchored to an element by id', () => {
    const { container } = render(() => (
      <div>
        <button id="pop-anchor">Open</button>
        <Popover open={false} anchor="pop-anchor" label="Filter" onClose={() => {}}>
          <input aria-label="Name" />
        </Popover>
      </div>
    ));
    const panel = container.querySelector<HTMLElement>('.pyro-popover')!;
    expect(panel.getAttribute('role')).toBe('dialog');
    expect(panel.getAttribute('aria-label')).toBe('Filter');
    expect(panel.getAttribute('popover')).toBe('auto');
    expect(container.querySelector('#pop-anchor')!.getAttribute('style') ?? '').toContain('anchor-name: --pyro-anchor-pop-anchor');
  });
});

describe('Menu', () => {
  // The items are MenuItem children: their label is their content.
  const items = () => (
    <>
      <MenuItem value="edit" icon="edit">
        Edit
      </MenuItem>
      <MenuItem value="copy" icon="copy">
        Duplicate
      </MenuItem>
      <MenuItem value="archive" disabled>
        Archive
      </MenuItem>
      <MenuItem value="delete" icon="trash" danger>
        Delete
      </MenuItem>
    </>
  );

  test('the trigger, and select with the value of the item', () => {
    const selected: string[] = [];
    const { container } = render(() => (
      <Menu label="Actions" iconOnly onSelect={(d: { id: string }) => selected.push(d.id)}>
        {items()}
      </Menu>
    ));
    const trigger = container.querySelector<HTMLButtonElement>('[data-part~="trigger"]')!;
    const menu = container.querySelector<HTMLElement>('[role="menu"]')!;
    expect(trigger.getAttribute('aria-haspopup')).toBe('menu');
    // The browser derives the expanded state from `popovertarget`: no
    // `aria-expanded` that could go stale.
    expect(trigger.hasAttribute('aria-expanded')).toBe(false);
    expect(trigger.getAttribute('aria-label')).toBe('Actions');
    expect(trigger.getAttribute('popovertarget')).toBe(menu.id);

    const menuItems = Array.from(menu.querySelectorAll<HTMLElement>('[role="menuitem"]'));
    expect(menuItems.map((i) => i.textContent?.trim())).toEqual(['Edit', 'Duplicate', 'Archive', 'Delete']);
    // The arrow keys move the focus in the open menu (a popover, which the
    // browser shows; jsdom does not focus into a closed one).
    expect(menu.getAttribute('aria-orientation')).toBe('vertical');

    // A disabled item does nothing.
    fireEvent.click(menuItems[2]);
    expect(selected).toEqual([]);
    expect(menuItems[3].hasAttribute('data-danger')).toBe(true);
    fireEvent.click(menuItems[3]);
    expect(selected).toEqual(['delete']);
  });

  test('a link item renders an anchor, and sends no select', () => {
    const onSelect = vi.fn();
    const { container } = render(() => (
      <Menu label="Export" onSelect={onSelect}>
        <MenuItem value="docs" href="#docs">
          Docs
        </MenuItem>
      </Menu>
    ));
    const link = container.querySelector<HTMLAnchorElement>('a[role="menuitem"]')!;
    expect(link.getAttribute('href')).toBe('#docs');
    expect(container.querySelector('[data-part~="trigger"]')!.textContent).toContain('Export');
    fireEvent.click(link);
    expect(onSelect).not.toHaveBeenCalled();
  });
});
