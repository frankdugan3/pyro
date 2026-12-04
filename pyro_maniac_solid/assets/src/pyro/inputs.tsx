// The adapters of the inputs group: each takes the contract props of
// `../components` and renders the generated Pyro component, which has the
// same names. They only turn the event details into the arguments of the
// contract callbacks, and the Combobox `search()` function into the
// `search` event and the `options`, `loading` and `failed` props.
//
// The contract `id` becomes the id of the root; the native control gets
// `<id>-input` (the internal ids of a Pyro component derive from the root id).

import { createSignal } from 'solid-js';
import {
  Checkbox,
  CheckboxGroup,
  Combobox,
  DateInput,
  DatetimeInput,
  DurationInput,
  FileInput,
  Listbox,
  RadioGroup,
  Select,
  Switch,
  Textarea,
  TextInput,
  TimeInput,
  TriState,
} from '@pyro/solid';
import type {
  CheckboxGroupProps,
  CheckboxProps,
  ComboboxOption,
  ComboboxProps,
  DateInputProps,
  DateTimeInputProps,
  DurationInputProps,
  DurationUnit,
  FileInputProps,
  RadioGroupProps,
  InputBase,
  ListboxProps,
  PyroComponents,
  SelectOption,
  SelectProps,
  SwitchProps,
  TextareaProps,
  TextInputProps,
  TimeInputProps,
  TriStateProps,
} from '../components';

/**
 * The props that every input shares, as getters (they stay reactive): the
 * contract `error` is the list `errors`, and `size` is `width`. A Pyro input
 * without one of them (TriState has no `required`, FileInput no `width`)
 * ignores it. A getter of a prop with a default never gives `undefined`:
 * the Pyro components `merge` their defaults, and an `undefined` value
 * would replace the default (`errors.length` of `undefined` throws).
 */
function base(props: InputBase) {
  return {
    get id() {
      return props.id;
    },
    get name() {
      return props.name;
    },
    get label() {
      return props.label;
    },
    get description() {
      return props.description;
    },
    get errors() {
      return props.error ? [props.error] : [];
    },
    get required() {
      return props.required ?? false;
    },
    get disabled() {
      return props.disabled ?? false;
    },
    get readOnly() {
      return props.readOnly ?? false;
    },
    get autofocus() {
      return props.autofocus ?? false;
    },
    get hideLabel() {
      return props.hideLabel ?? false;
    },
    get width() {
      return props.size;
    },
  };
}

// Derived props are plain function calls: the Solid compiler wraps a
// conditional expression in a lazy memo, and the first read of a prop can
// happen in the controller (`onSettled`), where a memo cannot be created.
const numberText = (value: number | 'any' | undefined | null) => (value == null ? undefined : String(value));

/** The options of the contract (a `null` description) as the options of a Pyro input. */
const pyroOptions = (options: SelectOption[]) =>
  options.map((option) => ({ value: option.value, label: option.label, description: option.description ?? undefined }));

/**
 * The Pyro TextInput has no `onKeyDown`: the keydown of the input bubbles
 * to a box around it (`display: contents`).
 */
function TextInputAdapter(props: TextInputProps) {
  return (
    <div style="display: contents" onKeyDown={(event: KeyboardEvent) => props.onKeyDown?.(event)}>
      <TextInput
        {...base(props)}
        type={props.type ?? 'text'}
        value={props.value}
        placeholder={props.placeholder}
        min={numberText(props.min)}
        max={numberText(props.max)}
        step={numberText(props.step)}
        maxLength={props.maxLength}
        onInput={(detail) => props.onInput(detail.value)}
      />
    </div>
  );
}

function TextareaAdapter(props: TextareaProps) {
  return <Textarea {...base(props)} value={props.value} rows={props.rows ?? 3} onInput={(detail) => props.onInput(detail.value)} />;
}

function CheckboxAdapter(props: CheckboxProps) {
  return <Checkbox {...base(props)} checked={props.checked} onChange={(detail) => props.onChange(detail.value)} />;
}

function SwitchAdapter(props: SwitchProps) {
  return <Switch {...base(props)} checked={props.checked} onChange={(detail) => props.onChange(detail.value)} />;
}

function TriStateAdapter(props: TriStateProps) {
  return (
    <TriState
      {...base(props)}
      value={props.value ?? undefined}
      yesLabel={props.labels?.yes}
      noLabel={props.labels?.no}
      anyLabel={props.labels?.any}
      onChange={(detail) => props.onChange(detail.value ?? null)}
    />
  );
}

function SelectAdapter(props: SelectProps) {
  return (
    <Select
      {...base(props)}
      options={pyroOptions(props.options)}
      value={props.value ?? undefined}
      prompt={props.prompt}
      onChange={(detail) => props.onChange(detail.value ?? null)}
    />
  );
}

function CheckboxGroupAdapter(props: CheckboxGroupProps) {
  return (
    <CheckboxGroup {...base(props)} options={pyroOptions(props.options)} value={props.value} onChange={(detail) => props.onChange(detail.value)} />
  );
}

/** The Pyro Listbox has no option descriptions. */
function ListboxAdapter(props: ListboxProps) {
  return (
    <Listbox
      {...base(props)}
      options={props.options.map((option) => ({ value: option.value, label: option.label }))}
      value={props.value}
      onChange={(detail) => props.onChange(detail.value)}
    />
  );
}

function ComboboxAdapter(props: ComboboxProps) {
  const [options, setOptions] = createSignal<ComboboxOption[]>([]);
  const [loading, setLoading] = createSignal(false);
  const [failed, setFailed] = createSignal(false);
  // Only the last search gives its options.
  let sequence = 0;

  const search = (text: string) => {
    const current = ++sequence;
    setLoading(true);
    setFailed(false);
    props.search(text).then(
      (result) => {
        if (current !== sequence) return;
        setOptions(result);
        setLoading(false);
      },
      () => {
        if (current !== sequence) return;
        setOptions([]);
        setFailed(true);
        setLoading(false);
      },
    );
  };

  return (
    <Combobox
      {...base(props)}
      multiple={props.multiple ?? false}
      freeText={props.freeText ?? false}
      selected={props.selected}
      placeholder={props.placeholder}
      options={options()}
      loading={loading()}
      failed={failed()}
      onSearch={(detail) => search(detail.text)}
      onChange={(detail) => props.onChange(detail.value.map((o) => ({ value: o.value, label: o.label || o.value })))}
    />
  );
}

function DateInputAdapter(props: DateInputProps) {
  return <DateInput {...base(props)} value={props.value} min={props.min} max={props.max} onInput={(detail) => props.onInput(detail.value)} />;
}

function TimeInputAdapter(props: TimeInputProps) {
  return <TimeInput {...base(props)} value={props.value} min={props.min} max={props.max} onInput={(detail) => props.onInput(detail.value)} />;
}

/**
 * The Pyro DatetimeInput carries the value under `name` in a hidden input
 * (UTC, or naive): the native control shows its wall time in the zone.
 */
function DateTimeInputAdapter(props: DateTimeInputProps) {
  return (
    <DatetimeInput
      {...base(props)}
      value={props.value}
      kind={props.kind ?? 'instant'}
      timeZone={props.timeZone}
      min={props.min}
      max={props.max}
      onInput={(detail) => props.onInput(detail.value)}
    />
  );
}

/** The Pyro FileInput keeps the chosen files in its native input: `files` is not passed. */
function FileInputAdapter(props: FileInputProps) {
  return (
    <FileInput
      {...base(props)}
      multiple={props.multiple ?? false}
      accept={props.accept}
      onChange={(detail) => props.onChange(detail.files)}
    />
  );
}

/** `onChange(value)` is `onChange({value})`; `orientation: horizontal` is `horizontal`. */
function RadioGroupAdapter(props: RadioGroupProps) {
  return (
    <RadioGroup
      {...base(props)}
      options={pyroOptions(props.options)}
      value={props.value ?? undefined}
      horizontal={props.orientation === 'horizontal'}
      onChange={(detail) => props.onChange(detail.value)}
    />
  );
}

const ISO_UNITS: Record<DurationUnit, { time: boolean; letter: string }> = {
  minute: { time: true, letter: 'M' },
  hour: { time: true, letter: 'H' },
  day: { time: false, letter: 'D' },
  week: { time: false, letter: 'W' },
  month: { time: false, letter: 'M' },
  year: { time: false, letter: 'Y' },
};

/**
 * An amount and a unit as an ISO 8601 duration (`PT90M`, `P3D`, `PT-30M`),
 * the form that `Ash.Type.Duration` casts (`Duration.from_iso8601/1`).
 */
export function isoDuration(amount: number, unit: DurationUnit): string {
  const { time, letter } = ISO_UNITS[unit];
  return `P${time ? 'T' : ''}${amount}${letter}`;
}

const MINUTES: Record<'week' | 'day' | 'hour', number> = { week: 10080, day: 1440, hour: 60 };

/**
 * An ISO 8601 duration as an amount and a unit. The server sends
 * `Duration.to_iso8601/1` (AshTypescript's encoding of `Ash.Type.Duration`):
 * `PT1H30M`, `P1DT2H`, `P2WT120M`, `PT0S`, `PT-30M`, `P1DT-5H`,
 * `PT1.500000S`; each part has its own sign. One part stays as it is;
 * years and months become months; weeks down to seconds become the largest
 * unit that holds them whole, when they are whole minutes. `null` for an
 * empty value, a mix of months and days (a month has no fixed length), or
 * seconds that are not whole minutes (the input has no seconds).
 */
export function parseDuration(value: string): { amount: number; unit: DurationUnit } | null {
  const text = value.trim();
  const match = /^(-)?P(?:(-?\d+)Y)?(?:(-?\d+)M)?(?:(-?\d+)W)?(?:(-?\d+)D)?(?:T(?:(-?\d+)H)?(?:(-?\d+)M)?(?:(-?\d+(?:\.\d+)?)S)?)?$/.exec(text);
  if (!match || /^-?PT?$/.test(text)) return null;
  const sign = match[1] ? -1 : 1;
  const [years, months, weeks, days, hours, minutes, seconds] = match.slice(2).map((part) => (part === undefined ? null : sign * Number(part)));
  const parts: [DurationUnit, number | null][] = [
    ['year', years],
    ['month', months],
    ['week', weeks],
    ['day', days],
    ['hour', hours],
    ['minute', minutes],
  ];
  const given = parts.filter(([, n]) => n !== null);
  if (given.length === 1 && !seconds) return { amount: given[0][1]!, unit: given[0][0] };
  if (years !== null || months !== null) {
    if (weeks || days || hours || minutes || seconds) return null;
    return { amount: (years ?? 0) * 12 + (months ?? 0), unit: 'month' };
  }
  if ((seconds ?? 0) % 60 !== 0) return null;
  const total = (weeks ?? 0) * MINUTES.week + (days ?? 0) * MINUTES.day + (hours ?? 0) * MINUTES.hour + (minutes ?? 0) + (seconds ?? 0) / 60;
  const unit = (['week', 'day', 'hour'] as const).find((u) => total !== 0 && total % MINUTES[u] === 0);
  return unit ? { amount: total / MINUTES[unit], unit } : { amount: total, unit: 'minute' };
}

const DEFAULT_UNITS: DurationUnit[] = ['minute', 'hour', 'day'];

/**
 * The contract value is an ISO 8601 duration; the Pyro DurationInput takes
 * an amount and a unit. The adapter keeps the unit while the number is
 * empty, and adds the value's unit to `units` when it is not there.
 */
function DurationInputAdapter(props: DurationInputProps) {
  const parsed = () => parseDuration(props.value);
  const [unit, setUnit] = createSignal<DurationUnit>(parseDuration(props.value)?.unit ?? 'hour');
  const current = (): DurationUnit => parsed()?.unit ?? unit();
  const units = (): DurationUnit[] => {
    const list = props.units ?? DEFAULT_UNITS;
    return list.includes(current()) ? list : [...list, current()];
  };
  return (
    <DurationInput
      {...base(props)}
      amount={parsed()?.amount}
      unit={current()}
      units={units()}
      onChange={(detail) => {
        const next = (Object.keys(ISO_UNITS) as DurationUnit[]).find((u) => u === detail.unit) ?? current();
        setUnit(next);
        props.onChange(detail.amount === undefined || Number.isNaN(detail.amount) ? '' : isoDuration(detail.amount, next));
      }}
    />
  );
}

export const inputsComponents = {
  RadioGroup: RadioGroupAdapter,
  DurationInput: DurationInputAdapter,
  TextInput: TextInputAdapter,
  Textarea: TextareaAdapter,
  Checkbox: CheckboxAdapter,
  Switch: SwitchAdapter,
  TriState: TriStateAdapter,
  Select: SelectAdapter,
  CheckboxGroup: CheckboxGroupAdapter,
  Listbox: ListboxAdapter,
  Combobox: ComboboxAdapter,
  DateInput: DateInputAdapter,
  TimeInput: TimeInputAdapter,
  DateTimeInput: DateTimeInputAdapter,
  FileInput: FileInputAdapter,
} satisfies Partial<PyroComponents>;
