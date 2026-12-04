// The conditions of a FilterBar with `:as` (`filter_editor.tsx`), rendered
// as the lowering writes them: the chips are the bar's FilterChips, and
// `PyroManiacFilterEditor` in its `extra` slot opens the app's Popover with
// its FilterEditor from Filter and from a chip.
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { createSignal, flush, For } from 'solid-js';
import { cleanup, fireEvent, render } from './support/render';
import { FilterBar, FilterChip } from '@pyro/solid';
import { PyroManiacProvider, type RouterAdapter } from '../src/context';
import { createFilterValue, type FilterValue } from '../src/list';
import { PyroManiacFilterEditor } from '../src/filter_editor';

beforeAll(() => {
  if (typeof Element.prototype.scrollIntoView !== 'function') Element.prototype.scrollIntoView = () => {};
});

afterEach(() => cleanup());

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

const fields = {
  stage: {
    client: 'stage',
    kind: 'enum',
    label: 'Stage',
    type: 'enum',
    options: [
      { value: 'planned', label: 'Planned' },
      { value: 'fermenting', label: 'Fermenting' },
    ],
    nullable: false,
  },
  notes: { client: 'notes', kind: 'string', label: 'Notes', type: 'string', nullable: true },
};

function mount(search: string) {
  const router = fakeRouter(search);
  let f: FilterValue | undefined;
  function Page() {
    f = createFilterValue({ key: 'f', fields, searches: {}, router, editor: true });
    return (
      <FilterBar
        value={f.value()}
        onChange={f.on().change}
        onChipRemove={f.on().chipRemove}
        onAdd={f.on().add}
        onChipEdit={f.on().chipEdit}
        extra={<PyroManiacFilterEditor editor={f.editor()} />}
      >
        <For each={f.chips()} keyed={(chip) => chip.id}>
          {(chip) => <FilterChip value={chip().id} label={chip().label} editable={chip().editable} />}
        </For>
      </FilterBar>
    );
  }
  const view = render(() => (
    <PyroManiacProvider rpc={{} as never} router={router}>
      <Page />
    </PyroManiacProvider>
  ));
  return { view, router, f: () => f as FilterValue };
}

const dialogOf = (root: HTMLElement) => root.querySelector<HTMLElement>('[role="dialog"][aria-label="Filter"]') as HTMLElement;

const search = (router: RouterAdapter) => decodeURIComponent(router.location().search);

describe('PyroManiacFilterEditor', () => {
  it('shows a chip of each condition; Filter opens the editor, and Apply adds the condition', async () => {
    const { view, router, f } = mount('?f[stage]=planned');
    await settle();

    expect(view.getByRole('button', { name: "Stage is Planned" })).toBeTruthy();

    fireEvent.click(view.getByRole('button', { name: 'Filter' }));
    await settle();
    expect(f().editor().editing()).toBeDefined();
    const dialog = dialogOf(view.container);
    expect(dialog.querySelector('[data-part~="search"]')).not.toBeNull();

    f().editor().apply({ field: 'notes', operator: 'contains', value: 'dry hop' });
    await settle();
    expect(f().editor().editing()).toBeUndefined();
    expect(search(router)).toBe('?f[stage]=planned&f[notes][contains]=dry+hop');
    expect(view.getByRole('button', { name: "Notes contains dry hop" })).toBeTruthy();
  });

  it('a chip opens the editor on its condition, and Remove drops it', async () => {
    const { view, router, f } = mount('?f[stage]=planned&f[notes][is_nil]=');
    await settle();

    fireEvent.click(view.getByRole('button', { name: "Stage is Planned" }));
    await settle();
    expect(f().editor().current()).toEqual({ field: 'stage', operator: 'eq', value: 'planned' });
    const operator = dialogOf(view.container).querySelector<HTMLSelectElement>('[data-part~="operator"]');
    expect(operator?.value).toBe('eq');

    fireEvent.click(view.getByRole('button', { name: 'Remove filter Notes is empty' }));
    await settle();
    expect(search(router)).toBe('?f[stage]=planned');
  });
});
