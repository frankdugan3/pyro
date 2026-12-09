// The built-in commands (`shortcuts.ts`): Next view and Previous view on
// the tabs of a `:pm-bind` switcher, Save on an action's
// form; and the user's keys (`pyro-shortcuts`) applied from the server.
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { createRoot, createSignal, flush } from 'solid-js';
import { cleanup, render } from './support/render';
import { PyroManiacProvider, type RouterAdapter } from '../src/context';
import { createAction } from '../src/action';
import { createChoiceValue } from '../src/list';
import { applyPreferences } from '../src/preferences';
import { COMMANDS, formSaveCommand, shownKeys } from '../src/shortcuts';

beforeAll(() => {
  const proto = HTMLDialogElement.prototype as HTMLDialogElement & { showModal?: () => void; close?: () => void };
  if (typeof proto.showModal !== 'function') {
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

afterEach(() => {
  cleanup();
  localStorage.clear();
});

const settle = async () => {
  flush();
  await new Promise((resolve) => setTimeout(resolve, 0));
  flush();
};

function fakeRouter(search = '') {
  const [location, setLocation] = createSignal({ pathname: '/batches', search });
  const navigate = vi.fn((href: string) => {
    const at = href.indexOf('?');
    setLocation({ pathname: at < 0 ? href : href.slice(0, at), search: at < 0 ? '' : href.slice(at) });
  });
  const router: RouterAdapter = { location, navigate };
  return router;
}

describe('the built-in commands', () => {
  it('Next view is on the tab after the chosen one, Previous view on the one before, around the ends', async () => {
    const router = fakeRouter('?view=board');
    const view = createRoot(() => createChoiceValue({ key: 'view', initial: 'table', values: ['table', 'board', 'calendar'], router }));

    expect(view.shortcut('calendar')).toEqual({ id: 'PyroManiac:view_next', keys: 'V', aria: 'V', label: 'Next view' });
    expect(view.shortcut('table')).toEqual({ id: 'PyroManiac:view_previous', keys: 'Shift+V', aria: 'Shift+V', label: 'Previous view' });
    expect(view.shortcut('board')).toEqual({});

    view.from('id')({ id: 'calendar' });
    await settle();
    expect(view.shortcut('table').id).toBe('PyroManiac:view_next');
    expect(view.shortcut('board').id).toBe('PyroManiac:view_previous');
  });

  it('two views have Next view only; one has none', () => {
    const two = createRoot(() => createChoiceValue({ key: 'tab', initial: 'one', values: ['one', 'two'], router: null }));
    expect(two.shortcut('two').id).toBe('PyroManiac:view_next');
    expect(two.shortcut('one')).toEqual({});

    const one = createRoot(() => createChoiceValue({ key: 'tab', initial: 'one', values: ['one'], router: null }));
    expect(one.shortcut('one')).toEqual({});
  });

  it("Save of an action's form is the command Mod+S, shown as Ctrl+S", async () => {
    expect(shownKeys(COMMANDS.save)).toBe('Ctrl+S');
    let action: ReturnType<typeof createAction> | undefined;
    function Page() {
      action = createAction({
        resource: 'App.Batch',
        action: 'create',
        rpc: 'createBatch',
        kind: 'create',
        title: 'New batch',
        fields: { name: { name: 'name', kind: 'string', label: 'Name' } },
      });
      return null;
    }
    render(() => (
      <PyroManiacProvider rpc={{} as never} router={fakeRouter()}>
        <Page />
      </PyroManiacProvider>
    ));
    await settle();
    void action!.run(null);
    await settle();

    const save = document.querySelector<HTMLElement>('[data-shortcut="PyroManiac:save"]');
    expect(save).not.toBeNull();
    expect(save!.textContent).toContain('Save');
    expect(save!.getAttribute('data-shortcut-keys')).toBe('Mod+S');
    expect(save!.getAttribute('aria-keyshortcuts')).toBe('Control+S');
    expect(save!.querySelector('[data-part~="shortcut"]')!.textContent).toBe('Ctrl+S');
  });

  it("a template form's submit is Save while the focus is in the form, and only that form's", () => {
    const forms = [0, 1].map(() => {
      const form = document.createElement('form');
      form.innerHTML = '<input name="fg"><button type="submit">Save</button>';
      document.body.append(form);
      formSaveCommand(form);
      return form;
    });
    const saves = () => [...document.querySelectorAll('[data-shortcut="PyroManiac:save"]')];
    expect(saves()).toEqual([]);

    forms[0].querySelector('input')!.focus();
    expect(saves()).toEqual([forms[0].querySelector('button')]);
    expect(saves()[0].getAttribute('data-shortcut-keys')).toBe('Mod+S');

    forms[1].querySelector('input')!.focus();
    expect(saves()).toEqual([forms[1].querySelector('button')]);

    (document.activeElement as HTMLElement).blur();
    expect(saves()).toEqual([]);
    for (const form of forms) form.remove();
  });
});

describe("the user's keys from the server", () => {
  it('writes `pyro-shortcuts` and announces it with a `storage` event', () => {
    const keys = JSON.stringify({ 'PyroManiac:record_next': 'N' });
    const events: (string | null)[] = [];
    const listener = (event: StorageEvent) => events.push(event.key);
    window.addEventListener('storage', listener);
    applyPreferences({ 'pyro-shortcuts': keys, 'data-theme': 'dark' });
    // The same value again: nothing changes, no event.
    applyPreferences({ 'pyro-shortcuts': keys });
    window.removeEventListener('storage', listener);

    expect(localStorage.getItem('pyro-shortcuts')).toBe(keys);
    expect(events).toEqual(['pyro-shortcuts']);
  });
});
