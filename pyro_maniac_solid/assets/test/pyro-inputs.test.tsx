// The inputs group of the brewery port: the generated Pyro components and
// the adapters of `src/pyro/inputs.tsx`.
import { afterAll, afterEach, beforeAll, describe, expect, test } from 'vitest';
import { cleanup, render, fireEvent } from './support/render';
import { createSignal, flush } from 'solid-js';
import { Checkbox, DateInput, FileInput, Listbox, LocaleProvider, Select, TextInput } from '@pyro/solid';
import type { JSX } from '@solidjs/web';
import { inputsComponents as ui, isoDuration, parseDuration } from '../src/pyro/inputs';
import type { ComboboxOption } from '../src/components';

const tick = (ms = 0) => new Promise((resolve) => setTimeout(resolve, ms));
const settle = async () => {
  flush();
  await tick();
  flush();
};
const key = (el: Element, k: string, init: KeyboardEventInit = {}) => fireEvent.keyDown(el, { key: k, ...init });
// The controllers find their roots by id: each test starts with an empty document.
afterEach(cleanup);

// jsdom has no scrollIntoView: a no-op scroll. (The popover API is the
// polyfill of `test/support/popover.ts`.)
const shims: [object, string, unknown][] = [[Element.prototype, 'scrollIntoView', () => {}]];
const saved = shims.map(([target, name]) => Object.getOwnPropertyDescriptor(target, name));
beforeAll(() => {
  for (const [target, name, value] of shims) Object.defineProperty(target, name, { value, configurable: true, writable: true });
});
afterAll(() => {
  shims.forEach(([target, name], i) => {
    const descriptor = saved[i];
    if (descriptor) Object.defineProperty(target, name, descriptor);
    else Reflect.deleteProperty(target, name);
  });
});

const control = (root: Element) => root.querySelector<HTMLInputElement>('[data-part="control"]')!;

describe('TextInput', () => {
  test('the label, the help text, the error and input', async () => {
    const values: string[] = [];
    const { container } = render(() => (
      <TextInput id="name" name="name" label="Name" required errors={['Too short.']} description={<b>Help</b>} onInput={(d) => values.push(d.value)} />
    ));
    await settle();
    const input = container.querySelector('input')!;
    const label = container.querySelector('label')!;
    expect(input.id).toBe('name-control');
    expect(label.getAttribute('for')).toBe('name-control');
    expect(label.textContent).toContain('Name');
    expect(container.querySelector('[data-part="required"]')!.getAttribute('aria-hidden')).toBe('true');
    expect(input.getAttribute('aria-invalid')).toBe('true');
    expect(input.getAttribute('aria-describedby')).toBe('name-control-description name-control-error');
    expect(container.querySelector('[data-part="error"]')!.textContent).toContain('Too short.');
    fireEvent.input(input, { target: { value: 'IPA' } });
    expect(values).toEqual(['IPA']);
  });

  test('the adapter maps the error to errors; aria-describedby follows it', async () => {
    const [error, setError] = createSignal<string | null>(null);
    const { container } = render(() => <ui.TextInput id="x" name="x" label="X" value="" error={error()} onInput={() => {}} />);
    await settle();
    const input = container.querySelector('input')!;
    expect(input.hasAttribute('aria-describedby')).toBe(false);
    expect(input.hasAttribute('aria-invalid')).toBe(false);
    setError('Wrong');
    await settle();
    expect(input.getAttribute('aria-describedby')).toBe('x-control-error');
    expect(container.querySelector('[data-part="error"]')!.textContent).toContain('Wrong');
  });

  test('a password shows and hides its text', async () => {
    const { container } = render(() => <TextInput id="pw" label="Password" type="password" />);
    await settle();
    const input = container.querySelector('input')!;
    const reveal = container.querySelector('[data-part="reveal"]')!;
    expect(input.type).toBe('password');
    expect(input.getAttribute('autocomplete')).toBe('current-password');
    expect(reveal.getAttribute('aria-pressed')).toBe('false');
    fireEvent.click(reveal);
    flush();
    expect(input.type).toBe('text');
    expect(reveal.getAttribute('aria-pressed')).toBe('true');
  });

  test('a number has an input mode; a max length shows a counter', async () => {
    const { container } = render(() => (
      <>
        <TextInput id="n" label="Count" type="number" step="1" />
        <TextInput id="c" label="Code" value="IPA" maxLength={8} />
      </>
    ));
    await settle();
    expect(container.querySelector('#n-control')!.getAttribute('inputmode')).toBe('numeric');
    expect(container.querySelector('[data-part="count"]')!.textContent).toBe('3/8');
  });

  test('the adapter maps onInput, onKeyDown, step, size and hideLabel', async () => {
    const typed: string[] = [];
    const keys: string[] = [];
    const { container } = render(() => (
      <ui.TextInput
        id="q"
        name="q"
        label="Search"
        type="number"
        step={0.5}
        min={1}
        size="code"
        hideLabel
        value=""
        onInput={(v) => typed.push(v)}
        onKeyDown={(e) => keys.push(e.key)}
      />
    ));
    await settle();
    const input = container.querySelector('input')!;
    expect(input.getAttribute('step')).toBe('0.5');
    expect(input.getAttribute('min')).toBe('1');
    expect(input.getAttribute('inputmode')).toBe('decimal');
    expect(container.querySelector('.pyro-text-input')!.getAttribute('data-width')).toBe('code');
    expect(container.querySelector('label')!.hasAttribute('data-pyro-sr-only')).toBe(true);
    fireEvent.input(input, { target: { value: '2' } });
    key(input, 'Enter');
    expect(typed).toEqual(['2']);
    expect(keys).toEqual(['Enter']);
  });

  test('the adapter defaults to a text input', async () => {
    const { container } = render(() => <ui.TextInput id="t" name="t" label="Name" value="A" onInput={() => {}} />);
    await settle();
    expect(container.querySelector('input')!.type).toBe('text');
  });
});

describe('Textarea', () => {
  test('rows, input and the adapter', async () => {
    const typed: string[] = [];
    const { container } = render(() => <ui.Textarea id="notes" name="notes" label="Notes" rows={5} value="Hi" onInput={(v) => typed.push(v)} />);
    await settle();
    const area = container.querySelector('textarea')!;
    expect(area.getAttribute('rows')).toBe('5');
    expect(area.value).toBe('Hi');
    expect(container.querySelector('label')!.getAttribute('for')).toBe(area.id);
    fireEvent.input(area, { target: { value: 'Hello' } });
    expect(typed).toEqual(['Hello']);
  });
});

describe('Checkbox', () => {
  test('change with the state; a checkbox has no track', async () => {
    const changes: boolean[] = [];
    const { container } = render(() => <ui.Checkbox id="f" name="f" label="Filtered" checked={false} onChange={(v) => changes.push(v)} />);
    await settle();
    const input = control(container);
    expect(input.hasAttribute('role')).toBe(false);
    expect(container.querySelector('[data-part="track"]')).toBeNull();
    expect(container.querySelector('label')!.getAttribute('for')).toBe(input.id);
    fireEvent.click(input);
    expect(changes).toEqual([true]);
  });

  test('Switch: role switch, a track, change with the state', async () => {
    const changes: boolean[] = [];
    const { container } = render(() => <ui.Switch id="n" name="notify" label="Notify" checked={false} onChange={(v) => changes.push(v)} />);
    await settle();
    const input = control(container);
    expect(input.getAttribute('role')).toBe('switch');
    expect(input.getAttribute('type')).toBe('checkbox');
    expect(container.querySelector('[data-part="track"] [data-part="thumb"]')).toBeTruthy();
    expect(container.querySelector('label')!.getAttribute('for')).toBe(input.id);
    fireEvent.click(input);
    expect(changes).toEqual([true]);
  });

  test('a read-only checkbox keeps its state', async () => {
    const changes: boolean[] = [];
    const { container } = render(() => <Checkbox label="Done" readOnly onChange={(d) => changes.push(d.value)} />);
    await settle();
    const input = control(container);
    expect(input.getAttribute('aria-readonly')).toBe('true');
    fireEvent.click(input);
    expect(input.checked).toBe(false);
    expect(changes).toEqual([]);
  });
});

describe('TriState', () => {
  test('three radios in a fieldset; the value and its change', async () => {
    const changes: (boolean | null)[] = [];
    const [value, setValue] = createSignal<boolean | null>(null);
    const { container } = render(() => (
      <ui.TriState id="t" name="filtered" label="Filtered" value={value()} labels={{ yes: 'On', no: 'Off', any: 'All' }} onChange={(v) => changes.push(v)} />
    ));
    await settle();
    expect(container.querySelector('fieldset legend')!.textContent).toContain('Filtered');
    const radios = Array.from(container.querySelectorAll<HTMLInputElement>('input[type="radio"]'));
    expect(radios.map((r) => r.closest('label')!.textContent)).toEqual(['On', 'Off', 'All']);
    expect(radios[2].checked).toBe(true);
    fireEvent.click(radios[0]);
    expect(changes).toEqual([true]);
    setValue(false);
    await settle();
    expect(radios[1].checked).toBe(true);
    fireEvent.click(radios[2]);
    expect(changes).toEqual([true, null]);
  });
});

describe('Select', () => {
  const options = [
    { value: 'ipa', label: 'IPA' },
    { value: 'stout', label: 'Stout', description: 'Dark' },
  ];

  test('the prompt is nil, a description is the title, an unknown value still shows', async () => {
    const changes: (string | null)[] = [];
    const { container } = render(() => <ui.Select id="s" name="style" label="Style" options={options} value="lager" prompt="Choose…" onChange={(v) => changes.push(v)} />);
    await settle();
    const select = container.querySelector('select')!;
    const texts = Array.from(select.options).map((o) => o.textContent);
    expect(texts).toEqual(['Choose…', 'lager', 'IPA', 'Stout']);
    expect(select.value).toBe('lager');
    expect(select.options[3].title).toBe('Dark');
    select.value = 'stout';
    fireEvent.change(select);
    select.value = '';
    fireEvent.change(select);
    expect(changes).toEqual(['stout', null]);
  });

  test('a null value of the adapter selects the prompt', async () => {
    const { container } = render(() => <ui.Select id="s" name="style" label="Style" options={options} value={null} prompt="Choose…" onChange={() => {}} />);
    await settle();
    expect(container.querySelector('select')!.value).toBe('');
  });

  test('a read-only select ignores keys', async () => {
    const { container } = render(() => <Select label="Style" options={options} value="ipa" readOnly />);
    await settle();
    const select = container.querySelector('select')!;
    const event = new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true });
    select.dispatchEvent(event);
    expect(event.defaultPrevented).toBe(true);
  });
});

describe('CheckboxGroup and Listbox', () => {
  const options = [
    { value: 'citra', label: 'Citra' },
    { value: 'mosaic', label: 'Mosaic', description: 'Fruity' },
    { value: 'saaz', label: 'Saaz' },
  ];

  test('CheckboxGroup: change in the order of the options; it keeps the value', async () => {
    const changes: string[][] = [];
    const { container } = render(() => <ui.CheckboxGroup id="h" name="hops" label="Hops" options={options} value={['saaz']} onChange={(v) => changes.push(v)} />);
    await settle();
    expect(container.querySelector('fieldset legend')!.textContent).toContain('Hops');
    const boxes = Array.from(container.querySelectorAll<HTMLInputElement>('input[type="checkbox"]'));
    expect(boxes.map((b) => b.checked)).toEqual([false, false, true]);
    expect(boxes[0].name).toBe('hops');
    // The description of an option shows in its label.
    expect(boxes[1].closest('label')!.querySelector('[data-part="option-description"]')!.textContent).toBe('Fruity');
    fireEvent.click(boxes[0]);
    await settle();
    fireEvent.click(boxes[1]);
    expect(changes).toEqual([
      ['citra', 'saaz'],
      ['mosaic', 'saaz'],
    ]);
  });

  test('Listbox: the keys, aria-activedescendant and the count', async () => {
    const changes: string[][] = [];
    const { container } = render(() => <Listbox id="l" label="Hops" options={options} value={[]} onChange={(d) => changes.push(d.value)} />);
    await settle();
    const list = container.querySelector('[role="listbox"]')!;
    expect(list.getAttribute('aria-multiselectable')).toBe('true');
    expect(list.getAttribute('aria-labelledby')).toBe('l-list-label');
    expect(container.querySelector('#l-list-label')!.textContent).toContain('Hops');
    expect(container.querySelector('[data-part="count"]')!.textContent).toBe('0 of 3 selected');
    const active = () => list.getAttribute('aria-activedescendant');
    key(list, 'ArrowDown');
    await settle();
    expect(active()).not.toBeNull();
    expect(container.querySelector(`#${active()}`)!.textContent).toContain('Mosaic');
    key(list, ' ');
    await settle();
    expect(changes).toEqual([['mosaic']]);
  });

  test('Listbox: a click toggles; the adapter', async () => {
    const changes: string[][] = [];
    const { container } = render(() => <ui.Listbox id="l" name="hops" label="Hops" options={options} value={['mosaic']} onChange={(v) => changes.push(v)} />);
    await settle();
    const all = container.querySelectorAll('[role="option"]');
    expect(Array.from(all).map((o) => o.getAttribute('aria-selected'))).toEqual(['false', 'true', 'false']);
    expect(container.querySelectorAll('input[type="hidden"]').length).toBe(1);
    fireEvent.click(all[1]);
    expect(changes).toEqual([[]]);
  });
});

describe('Combobox', () => {
  const all: ComboboxOption[] = [
    { value: 'h1', label: 'Hop Farm' },
    { value: 'h2', label: 'Hop Valley' },
    { value: 'm1', label: 'Malt House' },
  ];
  const searcher = (calls: string[]) => (text: string) => {
    calls.push(text);
    return Promise.resolve(all.filter((o) => o.label.toLowerCase().includes(text.toLowerCase())));
  };

  test('single: Down opens and searches, Enter chooses, the input shows the label', async () => {
    const calls: string[] = [];
    const changes: ComboboxOption[][] = [];
    const { container } = render(() => <ui.Combobox id="c" name="supplier" label="Supplier" selected={[]} search={searcher(calls)} onChange={(v) => changes.push(v)} />);
    await settle();
    const input = container.querySelector<HTMLInputElement>('input[role="combobox"]')!;
    expect(input.getAttribute('aria-expanded')).toBe('false');
    expect(input.getAttribute('aria-controls')).toBe('c-listbox');
    key(input, 'ArrowDown');
    await settle();
    await settle();
    expect(calls).toEqual(['']);
    expect(input.getAttribute('aria-expanded')).toBe('true');
    expect(container.querySelectorAll('[role="option"]').length).toBe(3);
    expect(container.querySelector('[data-part="status"]')!.textContent).toBe('3 suggestions');
    key(input, 'ArrowDown');
    await settle();
    expect(input.getAttribute('aria-activedescendant')).toBe('c-listbox-2');
    key(input, 'Enter');
    await settle();
    expect(changes).toEqual([[{ value: 'h2', label: 'Hop Valley' }]]);
    expect(input.value).toBe('Hop Valley');
    expect(input.getAttribute('aria-expanded')).toBe('false');
  });

  test('typing debounces the search', async () => {
    const calls: string[] = [];
    const { container } = render(() => <ui.Combobox id="c" name="s" label="Supplier" selected={[]} search={searcher(calls)} onChange={() => {}} />);
    await settle();
    const input = container.querySelector<HTMLInputElement>('input[role="combobox"]')!;
    fireEvent.input(input, { target: { value: 'h' } });
    fireEvent.input(input, { target: { value: 'ho' } });
    fireEvent.input(input, { target: { value: 'hop' } });
    await settle();
    // The open searches at once; the typing after it waits.
    expect(calls).toEqual(['h']);
    await tick(250);
    await settle();
    expect(calls).toEqual(['h', 'hop']);
    expect(container.querySelectorAll('[role="option"]').length).toBe(2);
  });

  test('a failed search shows a message', async () => {
    const { container } = render(() => <ui.Combobox id="c" name="s" label="Supplier" selected={[]} search={() => Promise.reject(new Error('down'))} onChange={() => {}} />);
    await settle();
    const input = container.querySelector<HTMLInputElement>('input[role="combobox"]')!;
    key(input, 'ArrowDown');
    await settle();
    await settle();
    expect(container.querySelector('[data-part="status"]')!.textContent).toBe('The search failed.');
  });

  test('multiple: chips, the listbox stays open, Backspace removes the last chip', async () => {
    const calls: string[] = [];
    const changes: ComboboxOption[][] = [];
    const [selected, setSelected] = createSignal<ComboboxOption[]>([{ value: 'h1', label: 'Hop Farm' }]);
    const { container } = render(() => (
      <ui.Combobox
        id="m"
        name="tags"
        label="Tags"
        multiple
        selected={selected()}
        search={searcher(calls)}
        onChange={(v) => {
          changes.push(v);
          setSelected(v);
        }}
      />
    ));
    await settle();
    const input = container.querySelector<HTMLInputElement>('input[role="combobox"]')!;
    key(input, 'ArrowDown');
    await settle();
    await settle();
    expect(container.querySelector('[role="listbox"]')!.getAttribute('aria-multiselectable')).toBe('true');
    expect(container.querySelectorAll('[role="option"]')[0].getAttribute('aria-selected')).toBe('true');
    fireEvent.click(container.querySelectorAll('[role="option"]')[2]);
    await settle();
    expect(changes.at(-1)).toEqual([
      { value: 'h1', label: 'Hop Farm' },
      { value: 'm1', label: 'Malt House' },
    ]);
    expect(input.getAttribute('aria-expanded')).toBe('true');
    expect(container.querySelectorAll('[data-part="chip"]').length).toBe(2);
    key(input, 'Backspace');
    await settle();
    expect(changes.at(-1)).toEqual([{ value: 'h1', label: 'Hop Farm' }]);
    fireEvent.click(container.querySelector('[data-part="chip-remove"]')!);
    await settle();
    expect(changes.at(-1)).toEqual([]);
  });

  test('multiple free text: Enter adds the typed text', async () => {
    const changes: ComboboxOption[][] = [];
    const { container } = render(() => (
      <ui.Combobox id="f" name="tags" label="Tags" multiple freeText selected={[]} search={() => Promise.resolve([])} onChange={(v) => changes.push(v)} />
    ));
    await settle();
    const input = container.querySelector<HTMLInputElement>('input[role="combobox"]')!;
    fireEvent.input(input, { target: { value: 'seasonal' } });
    await settle();
    expect(container.querySelector('[data-part="hint"]')!.textContent).toBe('Press Enter to add the text.');
    key(input, 'Enter');
    await settle();
    expect(changes).toEqual([[{ value: 'seasonal', label: 'seasonal' }]]);
    expect(input.value).toBe('');
  });
});

describe('DateInput, TimeInput and DateTimeInput', () => {
  test('a date and time: a UTC instant shown in the page zone, the step and the adapter', async () => {
    const typed: string[] = [];
    const { container } = render(() => <ui.DateTimeInput id="d" name="at" label="Starts" value="2026-11-22T08:30:00Z" onInput={(v) => typed.push(v)} />, {
      wrapper: (props: { children?: JSX.Element }) => (
        <LocaleProvider locale="en" timeZone="Europe/Berlin">
          {props.children}
        </LocaleProvider>
      ),
    });
    await settle();
    const input = container.querySelector<HTMLInputElement>('input[type="datetime-local"]')!;
    expect(input.getAttribute('step')).toBe('60');
    expect(input.value).toBe('2026-11-22T09:30');
    expect(container.querySelector('label')!.getAttribute('for')).toBe(input.id);
    // The form submits the canonical value (UTC) under the name.
    const hidden = container.querySelector<HTMLInputElement>('input[type="hidden"]')!;
    expect(hidden.name).toBe('at');
    expect(hidden.value).toBe('2026-11-22T08:30:00Z');
    fireEvent.input(input, { target: { value: '2026-11-23T10:00' } });
    expect(typed).toEqual(['2026-11-23T09:00:00Z']);
  });

  test('a naive date and time is shown and sent as written', async () => {
    const typed: string[] = [];
    const { container } = render(() => <ui.DateTimeInput id="n" name="at" label="Starts" kind="naive" value="2026-11-22T09:30:00" onInput={(v) => typed.push(v)} />);
    await settle();
    const input = container.querySelector<HTMLInputElement>('input[type="datetime-local"]')!;
    expect(input.value).toBe('2026-11-22T09:30');
    fireEvent.input(input, { target: { value: '2026-11-23T10:00' } });
    expect(typed).toEqual(['2026-11-23T10:00:00']);
  });

  test('a date has no step; the adapter maps min and max', async () => {
    const { container } = render(() => <DateInput label="Day" value="2026-11-22" />);
    await settle();
    expect(container.querySelector('input')!.getAttribute('type')).toBe('date');
    expect(container.querySelector('input')!.hasAttribute('step')).toBe(false);
    const { container: c2 } = render(() => <ui.DateInput id="d2" name="day" label="Day" value="" min="2026-01-01" max="2026-12-31" onInput={() => {}} />);
    await settle();
    const input = c2.querySelector('input')!;
    expect(input.getAttribute('min')).toBe('2026-01-01');
    expect(input.getAttribute('max')).toBe('2026-12-31');
  });

  test('a time: the type, the step', async () => {
    const typed: string[] = [];
    const { container } = render(() => <ui.TimeInput id="t" name="time" label="Time" value="09:30" onInput={(v) => typed.push(v)} />);
    await settle();
    const input = container.querySelector('input')!;
    expect(input.getAttribute('type')).toBe('time');
    expect(input.getAttribute('step')).toBe('60');
    fireEvent.input(input, { target: { value: '10:15' } });
    expect(typed).toEqual(['10:15']);
  });
});

describe('RadioGroup', () => {
  test('the adapter maps the options, the value and onChange', () => {
    const changes: string[] = [];
    const { container } = render(() => (
      <ui.RadioGroup
        id="kind"
        name="kind"
        label="Kind"
        options={[
          { value: 'ale', label: 'Ale' },
          { value: 'lager', label: 'Lager', description: 'Cold' },
        ]}
        value="ale"
        orientation="horizontal"
        onChange={(value) => changes.push(value)}
      />
    ));
    const radios = Array.from(container.querySelectorAll<HTMLInputElement>('input[type="radio"]'));
    expect(radios.map((r) => r.checked)).toEqual([true, false]);
    expect(container.textContent).toContain('Cold');
    fireEvent.change(radios[1], { target: { checked: true } });
    expect(changes).toEqual(['lager']);
  });
});

describe('DurationInput', () => {
  test('parseDuration and isoDuration', () => {
    expect(parseDuration('PT90M')).toEqual({ amount: 90, unit: 'minute' });
    expect(parseDuration('P3D')).toEqual({ amount: 3, unit: 'day' });
    expect(parseDuration('P1DT12H')).toEqual({ amount: 36, unit: 'hour' });
    expect(parseDuration('P2M')).toEqual({ amount: 2, unit: 'month' });
    expect(parseDuration('')).toBeNull();
    expect(isoDuration(90, 'minute')).toBe('PT90M');
    expect(isoDuration(2, 'week')).toBe('P2W');
  });

  // The server's form: `Duration.to_iso8601/1`, which AshTypescript sends for
  // an `Ash.Type.Duration` (checked in `hsm_test.exs`).
  test('parseDuration reads what the server sends', () => {
    expect(parseDuration('PT1H30M')).toEqual({ amount: 90, unit: 'minute' });
    expect(parseDuration('P1DT2H')).toEqual({ amount: 26, unit: 'hour' });
    expect(parseDuration('P2WT120M')).toEqual({ amount: 338, unit: 'hour' });
    expect(parseDuration('P2WT0S')).toEqual({ amount: 2, unit: 'week' });
    expect(parseDuration('PT0S')).toEqual({ amount: 0, unit: 'minute' });
    expect(parseDuration('PT120S')).toEqual({ amount: 2, unit: 'minute' });
    expect(parseDuration('PT-30M')).toEqual({ amount: -30, unit: 'minute' });
    expect(parseDuration('-PT30M')).toEqual({ amount: -30, unit: 'minute' });
    expect(parseDuration('P1DT-5H')).toEqual({ amount: 19, unit: 'hour' });
    expect(parseDuration('P1Y2M')).toEqual({ amount: 14, unit: 'month' });
    expect(parseDuration('P1Y')).toEqual({ amount: 1, unit: 'year' });
    // The input has no seconds, and a month has no fixed number of days.
    expect(parseDuration('PT1.500000S')).toBeNull();
    expect(parseDuration('PT90S')).toBeNull();
    expect(parseDuration('P1MT2H')).toBeNull();
    expect(parseDuration('P')).toBeNull();
    expect(parseDuration('PT')).toBeNull();
    expect(parseDuration('90 minutes')).toBeNull();
    // What the adapter writes, the server casts (`Duration.from_iso8601/1`).
    expect(isoDuration(-30, 'minute')).toBe('PT-30M');
    expect(isoDuration(14, 'month')).toBe('P14M');
  });

  test('the adapter shows the ISO value as an amount and a unit, and sends ISO', () => {
    const changes: string[] = [];
    const { container } = render(() => <ui.DurationInput id="lager" name="lager" label="Lagering" value="P2W" onChange={(v) => changes.push(v)} />);
    const amount = container.querySelector<HTMLInputElement>('input[data-part="amount"]')!;
    const unit = container.querySelector<HTMLSelectElement>('select[data-part="unit"]')!;
    expect(amount.value).toBe('2');
    expect(unit.value).toBe('week');
    // The value's unit joins the default units.
    expect(Array.from(unit.options).map((o) => o.value)).toEqual(['minute', 'hour', 'day', 'week']);
    fireEvent.change(amount, { target: { value: '3' } });
    fireEvent.change(amount, { target: { value: '' } });
    expect(changes).toEqual(['P3W', '']);
  });
});

describe('FileInput', () => {
  const file = (name: string, type: string, size = 2048) => new File([new Uint8Array(size)], name, { type });

  test('the adapter sends the chosen files', async () => {
    const changes: File[][] = [];
    const { container } = render(() => <ui.FileInput id="f" name="image" label="Image" accept="image/*" multiple files={[]} onChange={(v) => changes.push(v)} />);
    await settle();
    const native = container.querySelector<HTMLInputElement>('input[type="file"]')!;
    expect(native.id).toBe('f-control');
    expect(native.multiple).toBe(true);
    expect(native.accept).toBe('image/*');
    expect(container.querySelector('[data-part="hint"]')!.textContent).toBe('Allowed: image/*');
    const png = file('a.png', 'image/png');
    Object.defineProperty(native, 'files', { value: [png], configurable: true });
    fireEvent.change(native);
    await settle();
    expect(changes).toEqual([[png]]);
  });

  test('a drop keeps the accepted files; a refused file shows a message', async () => {
    const png = file('a.png', 'image/png');
    const changes: File[][] = [];
    const { container } = render(() => <FileInput label="Image" accept="image/*" multiple onChange={(d) => changes.push(d.files)} />);
    await settle();
    const zone = container.querySelector('[data-part="zone"]')!;
    fireEvent.dragOver(zone);
    expect(zone.hasAttribute('data-over')).toBe(true);
    fireEvent.drop(zone, { dataTransfer: { files: [png, file('b.pdf', 'application/pdf')] } });
    await settle();
    expect(zone.hasAttribute('data-over')).toBe(false);
    expect(changes).toEqual([[png]]);
    expect(container.querySelector('[data-part="refused"]')!.hasAttribute('hidden')).toBe(false);
  });

  test('one file replaces the other on a drop', async () => {
    const a = file('a.png', 'image/png');
    const b = file('b.png', 'image/png');
    const changes: File[][] = [];
    const { container } = render(() => <FileInput label="Image" onChange={(d) => changes.push(d.files)} />);
    await settle();
    fireEvent.drop(container.querySelector('[data-part="zone"]')!, { dataTransfer: { files: [a, b] } });
    await settle();
    expect(changes).toEqual([[a]]);
  });

  test('with a LiveView upload, the zone leaves the files to LiveView', async () => {
    const changes: File[][] = [];
    const { container } = render(() => <FileInput label="Image" multiple onChange={(d) => changes.push(d.files)} />);
    await settle();
    const native = container.querySelector<HTMLInputElement>('input[type="file"]')!;
    native.setAttribute('data-phx-upload-ref', 'phx-1');
    fireEvent.drop(container.querySelector('[data-part="zone"]')!, { dataTransfer: { files: [file('new.png', 'image/png')] } });
    await settle();
    expect(changes).toEqual([]);
  });
});
