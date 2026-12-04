// The layout group of the brewery port: the generated Pyro components and
// the adapters of pyro_maniac_solid.
import { describe, expect, test } from 'vitest';
import { render, fireEvent } from './support/render';
import { createSignal, flush, For } from 'solid-js';
import { Attachment, AttachmentList, FormGrid, FormItem, PageFrame, PageHeader, Pagination, Row, Section, Step, Steps, Tab, Tabs, Toolbar, Value } from '@pyro/solid';
import { layoutComponents as ui } from '../src/pyro/layout';

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));
const settle = async () => {
  flush();
  await tick();
  flush();
  await tick();
};
const key = (el: Element, k: string) => fireEvent.keyDown(el, { key: k });

describe('PageHeader', () => {
  test('the level picks the heading tag; the slots show only with content', () => {
    const { container } = render(() => <PageHeader title="Batches" backHref="#home" backLabel="Home" actions={<button>New</button>} />);
    expect(container.querySelector('h1')!.textContent).toBe('Batches');
    expect(container.querySelector('h2')).toBeNull();
    const back = container.querySelector('a[data-part="back"]')!;
    expect(back.getAttribute('href')).toBe('#home');
    expect(back.textContent).toContain('Home');
    expect(container.querySelector('[data-part="actions"]')).toBeTruthy();
    expect(container.querySelector('[data-part="meta"]')).toBeNull();
    expect(container.querySelector('[data-part="description"]')).toBeNull();
  });

  test('level 2 renders an h2', () => {
    const { container } = render(() => <PageHeader title="B-2026-043" level={2} />);
    expect(container.querySelector('h2')!.textContent).toBe('B-2026-043');
    expect(container.querySelector('h1')).toBeNull();
    expect(container.querySelector('[data-part="back"]')).toBeNull();
  });

  test('the adapter maps title and back', () => {
    const { container } = render(() => <ui.PageHeader title="Recipes" back={{ href: '#list', label: 'All' }} description="Text" />);
    expect(container.querySelector('h1')!.textContent).toBe('Recipes');
    expect(container.querySelector('a')!.getAttribute('href')).toBe('#list');
    expect(container.querySelector('[data-part="description"]')!.textContent).toBe('Text');
  });
});

describe('PageFrame, Row, FormGrid, FormItem', () => {
  test('the width reflects', () => {
    const { container } = render(() => <ui.PageFrame width="form">Body</ui.PageFrame>);
    expect(container.querySelector('.pyro-page-frame')!.getAttribute('data-width')).toBe('form');
    const { container: c2 } = render(() => <PageFrame width="full">Body</PageFrame>);
    expect(c2.querySelector('.pyro-page-frame')!.getAttribute('data-width')).toBe('full');
  });

  test('a row reflects its alignment', () => {
    const { container } = render(() => <Row align="end" justify="between">x</Row>);
    const root = container.querySelector('.pyro-row')!;
    expect(root.getAttribute('data-align')).toBe('end');
    expect(root.getAttribute('data-justify')).toBe('between');
    const { container: c2 } = render(() => <ui.Row>y</ui.Row>);
    expect(c2.querySelector('.pyro-row')!.textContent).toBe('y');
  });

  test('a form grid with a label is a group, with its column cap', () => {
    const { container } = render(() => (
      <FormGrid columns={3} label="Address">
        <FormItem size="code">A</FormItem>
      </FormGrid>
    ));
    const grid = container.querySelector('.pyro-form-grid')!;
    expect(grid.getAttribute('role')).toBe('group');
    expect(grid.getAttribute('aria-label')).toBe('Address');
    expect(grid.getAttribute('data-columns')).toBe('3');
    expect(container.querySelector('.pyro-form-item')!.getAttribute('data-size')).toBe('code');
  });

  test('the adapter maps maxColumns to the column cap; without one it sets nothing', () => {
    const { container } = render(() => (
      <ui.FormGrid maxColumns={2}>
        <ui.FormItem size="name">A</ui.FormItem>
      </ui.FormGrid>
    ));
    expect(container.querySelector('.pyro-form-grid')!.getAttribute('data-columns')).toBe('2');
    expect(container.querySelector('.pyro-form-item')!.getAttribute('data-size')).toBe('name');
    const { container: c2 } = render(() => (
      <ui.FormGrid maxColumns={null}>
        <ui.FormItem size="name">A</ui.FormItem>
      </ui.FormGrid>
    ));
    const grid = c2.querySelector('.pyro-form-grid')!;
    expect(grid.hasAttribute('data-columns')).toBe(false);
    expect(grid.hasAttribute('role')).toBe(false);
  });
});

describe('Toolbar', () => {
  test('Left, Right, Home and End move between the buttons; a text field keeps its keys', () => {
    const { container } = render(() => (
      <Toolbar label="Actions">
        <button>A</button>
        <button>B</button>
        <input aria-label="Search" />
        <button>C</button>
      </Toolbar>
    ));
    const bar = container.querySelector('[role="toolbar"]')!;
    expect(bar.getAttribute('aria-label')).toBe('Actions');
    const [a, b, input, c] = Array.from(container.querySelectorAll<HTMLElement>('button, input'));
    a.focus();
    key(a, 'ArrowRight');
    expect(document.activeElement).toBe(b);
    key(b, 'ArrowRight');
    expect(document.activeElement).toBe(input);
    // The text field keeps its own Left and Right.
    key(input, 'ArrowLeft');
    expect(document.activeElement).toBe(input);
    c.focus();
    key(c, 'ArrowRight');
    expect(document.activeElement).toBe(a);
    key(a, 'ArrowLeft');
    expect(document.activeElement).toBe(c);
    key(c, 'Home');
    expect(document.activeElement).toBe(a);
    key(a, 'End');
    expect(document.activeElement).toBe(c);
    render(() => (
      <ui.Toolbar label="Bulk">
        <button>X</button>
      </ui.Toolbar>
    ));
    expect(document.querySelector('[role="toolbar"][aria-label="Bulk"]')).not.toBeNull();
  });
});

describe('Value', () => {
  test('a value shows its label and content', () => {
    const { container } = render(() => <Value label="Batch" description="Help">B-1</Value>);
    expect(container.querySelector('dt')!.textContent).toBe('Batch');
    expect(container.querySelector('[data-part="value"]')!.textContent).toBe('B-1');
    expect(container.querySelector('[data-part="empty"]')).toBeNull();
    expect(container.querySelector('[data-part="description"]')!.textContent).toBe('Help');
  });

  test('an empty value shows a dash and "None"; the adapter maps hideLabel and size', () => {
    const { container } = render(() => <ui.Value label="Notes" hideLabel size="prose">{null}</ui.Value>);
    const empty = container.querySelector('[data-part="empty"]')!;
    expect(empty.textContent).toBe('—None');
    expect(empty.querySelector('[aria-hidden="true"]')!.textContent).toBe('—');
    expect(container.querySelector('dt')!.hasAttribute('data-pyro-sr-only')).toBe(true);
    expect(container.querySelector('.pyro-value')!.getAttribute('data-width')).toBe('prose');
    expect(container.querySelector('[data-part="description"]')).toBeNull();
  });

  test('the adapter treats an empty string as empty', () => {
    const { container } = render(() => <ui.Value label="Notes">{''}</ui.Value>);
    expect(container.querySelector('[data-part="empty"]')).toBeTruthy();
    expect(container.querySelector('[data-part="value"]')).toBeNull();
  });

  test('a masked value shows dots, and Show calls onReveal', () => {
    const [masked, setMasked] = createSignal(true);
    const { container } = render(() => (
      <ui.Value label="API key" masked={masked()} onReveal={() => setMasked(false)}>
        sk-1
      </ui.Value>
    ));
    const content = container.querySelector('[data-part="content"]')!;
    expect(content.textContent).not.toContain('sk-1');
    expect(content.querySelector('[data-part="dots"]')!.getAttribute('aria-hidden')).toBe('true');
    expect(content.textContent).toContain('Hidden value');
    fireEvent.click(content.querySelector('button[data-part="reveal"]')!);
    flush();
    expect(content.textContent).toBe('sk-1');
  });

  test('a masked value without onReveal has no Show button', () => {
    const { container } = render(() => <ui.Value label="API key" masked>sk-1</ui.Value>);
    expect(container.querySelector('[data-part="reveal"]')).toBeNull();
  });
});

describe('Section', () => {
  test('the level picks the tag, and the heading names the section', () => {
    const { container } = render(() => <Section title="Recipe" level={3}>Body</Section>);
    const h3 = container.querySelector('h3')!;
    expect(h3.textContent).toBe('Recipe');
    const section = container.querySelector('section')!;
    expect(section.getAttribute('aria-label')).toBe('Recipe');
    expect(container.querySelector('button')).toBeNull();
    expect(container.querySelector('[data-part="content"]')!.hasAttribute('hidden')).toBe(false);
  });

  test('level 4 and the default level 2', () => {
    const { container } = render(() => <Section title="Small" level={4}>Body</Section>);
    expect(container.querySelector('h4')).toBeTruthy();
    const { container: c2 } = render(() => <Section title="Big">Body</Section>);
    expect(c2.querySelector('h2')).toBeTruthy();
  });

  test('an uncontrolled collapsible section keeps its own state', () => {
    const seen: boolean[] = [];
    const { container } = render(() => (
      <Section title="More" collapsible onToggle={(d: { open: boolean }) => seen.push(d.open)}>
        Body
      </Section>
    ));
    const button = container.querySelector('button')!;
    const content = container.querySelector('[data-part="content"]')!;
    expect(button.getAttribute('aria-expanded')).toBe('true');
    expect(button.getAttribute('aria-controls')).toBe(content.id);
    fireEvent.click(button);
    flush();
    expect(button.getAttribute('aria-expanded')).toBe('false');
    expect(content.hasAttribute('hidden')).toBe(true);
    fireEvent.click(button);
    flush();
    expect(button.getAttribute('aria-expanded')).toBe('true');
    expect(seen).toEqual([false, true]);
  });

  test('a controlled section follows open; the adapter maps onToggle', () => {
    const [open, setOpen] = createSignal(false);
    const seen: boolean[] = [];
    const { container } = render(() => (
      <ui.Section title="Ctl" collapsible open={open()} onToggle={(o) => seen.push(o)}>
        Body
      </ui.Section>
    ));
    const button = container.querySelector('button')!;
    expect(button.getAttribute('aria-expanded')).toBe('false');
    fireEvent.click(button);
    flush();
    // The parent did not change `open`, so the section stays closed.
    expect(seen).toEqual([true]);
    expect(button.getAttribute('aria-expanded')).toBe('false');
    setOpen(true);
    flush();
    expect(button.getAttribute('aria-expanded')).toBe('true');
    fireEvent.click(button);
    flush();
    expect(seen).toEqual([true, false]);
  });
});

describe('Tabs', () => {
  const tabs = [
    { id: 'a', label: 'Alpha' },
    { id: 'b', label: 'Beta', count: 3 },
    { id: 'c', label: 'Gamma', errors: 2 },
  ];

  // The contract's tabs, as `Tab` children of the adapter.
  const contractTabs = () => <For each={tabs}>{(t) => <ui.Tab id={t.id} count={t.count} errors={t.errors}>{t.label}</ui.Tab>}</For>;

  test('ids, ARIA and the panel', async () => {
    const { container } = render(() => (
      <Tabs label="Views" selected="b" panel="Panel">
        <Tab value="a">Alpha</Tab>
        <Tab value="b" count={3}>
          Beta
        </Tab>
        <Tab value="c" errors={2}>
          Gamma
        </Tab>
      </Tabs>
    ));
    await settle();
    const list = container.querySelector('[role="tablist"]')!;
    expect(list.getAttribute('aria-label')).toBe('Views');
    const all = Array.from(container.querySelectorAll<HTMLElement>('[role="tab"]'));
    expect(all.map((t) => t.getAttribute('aria-selected'))).toEqual(['false', 'true', 'false']);
    expect(all.map((t) => t.tabIndex)).toEqual([-1, 0, -1]);
    expect(all[1].id).toBe(`${list.id}-b`);
    const panel = container.querySelector('[role="tabpanel"]')!;
    expect(panel.getAttribute('aria-labelledby')).toBe(all[1].id);
    expect(all[0].getAttribute('aria-controls')).toBe(panel.id);
    expect(all[1].querySelector('[data-part="count"]')!.textContent).toBe('3');
    expect(all[2].textContent).toContain('2 errors');
  });

  test('the arrows move and select, wrapping; the adapter maps onSelect', async () => {
    const selected: string[] = [];
    const [current, setCurrent] = createSignal('a');
    const { container } = render(() => (
      <ui.Tabs
        label="Views"
        selected={current()}
        onSelect={(id) => {
          selected.push(id);
          setCurrent(id);
        }}
      >
        {contractTabs()}
      </ui.Tabs>
    ));
    await settle();
    expect(container.querySelector('[role="tabpanel"]')).toBeNull();
    const all = () => Array.from(container.querySelectorAll<HTMLElement>('[role="tab"]'));
    all()[0].focus();
    key(all()[0], 'ArrowRight');
    flush();
    expect(document.activeElement).toBe(all()[1]);
    key(all()[1], 'End');
    flush();
    expect(document.activeElement).toBe(all()[2]);
    key(all()[2], 'ArrowRight');
    flush();
    expect(document.activeElement).toBe(all()[0]);
    key(all()[0], 'ArrowLeft');
    flush();
    expect(selected).toEqual(['b', 'c', 'a', 'c']);
    expect(all()[2].tabIndex).toBe(0);
    fireEvent.click(all()[1]);
    expect(selected.at(-1)).toBe('b');
  });

  test('vertical tabs use Up and Down; a link tab only moves the focus', async () => {
    const selected: string[] = [];
    const { container } = render(() => (
      <Tabs
        label="Settings"
        orientation="vertical"
        selected="a"
        onSelect={(d: { id: string }) => selected.push(d.id)}
      >
        <Tab value="a">A</Tab>
        <Tab value="l" href="#l">
          Link
        </Tab>
      </Tabs>
    ));
    await settle();
    const all = Array.from(container.querySelectorAll<HTMLElement>('[role="tab"]'));
    expect(container.querySelector('[role="tablist"]')!.getAttribute('aria-orientation')).toBe('vertical');
    expect(all[1].tagName).toBe('A');
    all[0].focus();
    key(all[0], 'ArrowRight');
    expect(document.activeElement).toBe(all[0]);
    key(all[0], 'ArrowDown');
    expect(document.activeElement).toBe(all[1]);
    expect(selected).toEqual([]);
  });
});

describe('Steps', () => {
  const steps = [
    { id: 'one', label: 'Details', status: 'complete' as const },
    { id: 'two', label: 'Items', status: 'current' as const },
    { id: 'three', label: 'Review', status: 'upcoming' as const },
  ];

  // The contract's steps, as `Step` children of the adapter.
  const contractSteps = () => <For each={steps}>{(s) => <ui.Step id={s.id} status={s.status}>{s.label}</ui.Step>}</For>;

  test('statuses in text, aria-current, and no buttons without onSelect', () => {
    const { container } = render(() => <ui.Steps label="Progress">{contractSteps()}</ui.Steps>);
    expect(container.querySelector('nav')!.getAttribute('aria-label')).toBe('Progress');
    const items = Array.from(container.querySelectorAll('li'));
    // The numbers are a CSS counter of the list.
    expect(items[0].textContent).toBe('Details, completed');
    expect(items[1].getAttribute('aria-current')).toBe('step');
    expect(items[2].textContent).toBe('Review, not started');
    expect(container.querySelector('ol')!.querySelectorAll('li').length).toBe(3);
    expect(container.querySelector('button')).toBeNull();
  });

  test('the adapter shows a step\'s description and that it is optional', () => {
    const { container } = render(() => (
      <ui.Steps label="Progress">
        <ui.Step id="one" status="current" description="The name and the style" optional>
          Details
        </ui.Step>
        <ui.Step id="two" status="upcoming">
          Review
        </ui.Step>
      </ui.Steps>
    ));
    const items = Array.from(container.querySelectorAll('li'));
    expect(items[0].textContent).toContain('The name and the style');
    expect(items[0].textContent).toContain('Optional');
    expect(items[1].textContent).not.toContain('Optional');
  });

  test('a complete step is a button with onSelect', async () => {
    const seen: string[] = [];
    const { container } = render(() => (
      <ui.Steps label="Progress" onSelect={(id) => seen.push(id)}>
        {contractSteps()}
      </ui.Steps>
    ));
    await settle();
    const buttons = container.querySelectorAll('button');
    expect(buttons.length).toBe(1);
    fireEvent.click(buttons[0]);
    expect(seen).toEqual(['one']);
    render(() => (
      <Steps label="x" orientation="vertical">
        <Step value="v">V</Step>
      </Steps>
    ));
    expect(document.querySelector('.pyro-steps[data-orientation="vertical"] nav[aria-label="x"]')).not.toBeNull();
  });
});

describe('Pagination', () => {
  test('the window of pages, the labels and the current page', async () => {
    const { container } = render(() => (
      <Pagination info="26–50 of 312" page={6} pageCount={13} hasPrevious hasNext pageSizes={[10, 25]} pageSize={25} />
    ));
    await settle();
    const pages = Array.from(container.querySelectorAll<HTMLButtonElement>('[data-part="page"]'));
    expect(pages.map((b) => b.textContent)).toEqual(['1', '5', '6', '7', '13']);
    expect(container.querySelectorAll('[data-part="gap"]').length).toBe(2);
    expect(pages[2].getAttribute('aria-current')).toBe('page');
    expect(pages[2].getAttribute('aria-label')).toBe('Page 6');
    expect(container.querySelector('[data-part="compact"]')!.textContent).toBe('Page 6 of 13');
    expect(container.querySelector('[data-part="info"]')!.textContent).toBe('26–50 of 312');
  });

  test('the adapter maps the callbacks', async () => {
    const calls: string[] = [];
    const { container } = render(() => (
      <ui.Pagination
        info="1–25 of 112"
        page={1}
        pageCount={5}
        hasPrevious={false}
        hasNext
        onPrevious={() => calls.push('previous')}
        onNext={() => calls.push('next')}
        onPage={(p) => calls.push(`page ${p}`)}
        pageSize={25}
        pageSizes={[10, 25, 50]}
        onPageSize={(s) => calls.push(`size ${s}`)}
      />
    ));
    await settle();
    const pages = Array.from(container.querySelectorAll<HTMLButtonElement>('[data-part="page"]'));
    expect(pages.map((b) => b.textContent)).toEqual(['1', '2', '5']);
    expect(pages[0].getAttribute('aria-label')).toBe('Page 1');
    fireEvent.click(pages[1]);
    const previous = container.querySelector('button[data-part="previous"]') as HTMLButtonElement;
    expect(previous.disabled).toBe(true);
    expect(previous.getAttribute('title')).toBe('Previous page');
    fireEvent.click(container.querySelector('button[data-part="next"]')!);
    const select = container.querySelector('select')!;
    expect(select.value).toBe('25');
    expect(container.querySelector('label')!.getAttribute('for')).toBe(select.id);
    select.value = '50';
    fireEvent.change(select);
    expect(calls).toEqual(['page 2', 'next', 'size 50']);
  });

  test('one page size offers no choice; an unknown count shows the page', async () => {
    const { container } = render(() => (
      <ui.Pagination info="x" page={2} pageCount={3} hasPrevious hasNext onPrevious={() => {}} onNext={() => {}} pageSize={25} pageSizes={[25]} onPageSize={() => {}} />
    ));
    await settle();
    expect(container.querySelectorAll('[data-part="page"]').length).toBe(3);
    expect(container.querySelector('select')).toBeNull();
    const { container: c2 } = render(() => <ui.Pagination info="51–75" page={3} pageCount={null} hasPrevious hasNext onPrevious={() => {}} onNext={() => {}} pageSize={25} pageSizes={[25]} onPageSize={() => {}} />);
    await settle();
    expect(c2.querySelector('[data-part="list"]')).toBeNull();
    expect(c2.querySelector('[data-part="current"]')!.textContent).toBe('Page 3');
  });

  test('load more replaces the page controls', async () => {
    let next = 0;
    const { container } = render(() => <Pagination info="25 of 112" loadMore hasNext onNext={() => next++} />);
    await settle();
    expect(container.querySelector('[data-part="pages"]')).toBeNull();
    const more = container.querySelector('button[data-part="more"]')!;
    expect(more.textContent).toContain('Load more');
    fireEvent.click(more);
    expect(next).toBe(1);
  });
});

describe('AttachmentList', () => {
  const files = [
    { id: '1', name: 'recipe.pdf', size: 482133, contentType: 'application/pdf', url: 'https://x.test/r' },
    { id: '2', name: 'gravity.csv', size: 640, contentType: 'text/csv' },
    { id: '3', name: 'label.png', size: 3355443 },
  ];

  test('names, links, types and human sizes', async () => {
    const { container } = render(() => (
      <AttachmentList label="Files">
        {files.map((f) => (
          <Attachment value={f.id} name={f.name} size={f.size} contentType={f.contentType} url={f.url} />
        ))}
      </AttachmentList>
    ));
    await settle();
    expect(container.querySelector('ul')!.getAttribute('aria-label')).toBe('Files');
    const items = Array.from(container.querySelectorAll('li'));
    expect(items.length).toBe(3);
    expect(items.map((li) => li.getAttribute('data-value'))).toEqual(['1', '2', '3']);
    const link = items[0].querySelector('a')!;
    expect(link.getAttribute('href')).toBe('https://x.test/r');
    expect(link.getAttribute('target')).toBe('_blank');
    expect(link.textContent).toBe('recipe.pdf (opens in a new tab)');
    expect(items[1].querySelector('a')).toBeNull();
    expect(items[1].querySelector('[data-part="name"]')!.textContent).toBe('gravity.csv');
    for (const item of items) expect(item.querySelector('[data-part="size"]')!.textContent).not.toBe('');
    expect(items[0].querySelector('[data-part="icon"] .pyro-icon')).toBeTruthy();
    expect(container.querySelector('button')).toBeNull();
  });

  test('the empty text, and the adapter maps the files', () => {
    const { container } = render(() => <ui.AttachmentList label="Files" files={[]} emptyText="No files" />);
    expect(container.querySelector('[data-part="empty"]')!.textContent).toBe('No files');
    expect(container.querySelectorAll('li').length).toBe(0);
    const { container: c2 } = render(() => <ui.AttachmentList label="Files" files={files} />);
    expect(c2.querySelector('[data-part="empty"]')!.textContent).toBe('No files.');
    expect(Array.from(c2.querySelectorAll('li')).map((li) => li.getAttribute('data-value'))).toEqual(['1', '2', '3']);
    expect(c2.querySelector('li a')!.getAttribute('href')).toBe('https://x.test/r');
  });

  test('Remove calls onRemove; the focus goes to the next file, then to the list', async () => {
    const [list, setList] = createSignal(files);
    const removed: string[] = [];
    const { container } = render(() => (
      <ui.AttachmentList
        label="Files"
        files={list()}
        onRemove={(id) => {
          removed.push(id);
          setList(list().filter((f) => f.id !== id));
        }}
      />
    ));
    await settle();
    const removes = () => Array.from(container.querySelectorAll<HTMLButtonElement>('button[data-part="remove"]'));
    expect(removes().length).toBe(3);
    expect(removes()[0].getAttribute('title')).toBe('Remove recipe.pdf');
    removes()[1].focus();
    fireEvent.click(removes()[1]);
    await settle();
    expect(removed).toEqual(['2']);
    expect(removes().length).toBe(2);
    expect(document.activeElement).toBe(removes()[1]);
    fireEvent.click(removes()[1]);
    await settle();
    expect(document.activeElement).toBe(removes()[0]);
    fireEvent.click(removes()[0]);
    await settle();
    expect(removed).toEqual(['2', '3', '1']);
    expect(document.activeElement).toBe(container.querySelector('.pyro-attachment-list [data-part="list"]'));
  });
});
