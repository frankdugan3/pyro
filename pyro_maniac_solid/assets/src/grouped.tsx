// Grouped numbers, export and import of the Ash directives (PyroManiac.Template.Ash.Grouped):
//
//   const aggregateL4C9 = createAggregate({
//     action: "aggregateReadBatches",
//     resource: "MyApp.Batch",
//     measures: [{ name: "value", kind: "sum", field: "volume_l", rows: "stage" }],
//     filter: () => readL4C9.filter(),
//   });
//   <BarChart data={aggregateL4C9.series("value")} />
//
// One call of the read's aggregate action (`PyroManiac.Aggregate`) gives
// every value; a change of the read's filter or arguments asks again, as
// does an action on the resource (`refreshResource`) and, with `realtime`,
// any change of it.

import { createMemo, createSignal, Show, For } from 'solid-js';
import type { JSX } from '@solidjs/web';
import { usePyro } from './context';
import { usePresenter, type FormatOptions } from './format';
import { unitName } from './meaning';
import { pickedIds } from './list';
import { followLive } from './live';
import { createQuery } from './query';
import { onRefresh, refreshResource, withoutNulls, type Read } from './read';
import { errorMessage, type Rpc, type RpcResult } from './rpc';
import { pyroManiacHref } from './read';
import { toast } from './pyro';

/** A measure of an aggregate call: a kind, its field, and the fields that group it (server names). */
export interface Measure {
  name: string;
  kind: 'count' | 'sum' | 'avg' | 'min' | 'max';
  field?: string | null;
  rows?: string | null;
  columns?: string | null;
  /** Another read of the resource, exposed with `aggregate? true` (a metric's previous period). */
  read?: string | null;
  /** The rows are the last days, weeks or months of the date `rows` (`periods` of them, 12 without it). */
  period?: 'day' | 'week' | 'month' | null;
  periods?: number | null;
  /** A filter of this measure alone, client names (a facet count). */
  filter?: unknown;
}

/** A value of a measure: its row and column (`undefined`: a total). */
export interface AggregatePoint {
  measure: string;
  row?: string;
  rowLabel?: string;
  column?: string;
  columnLabel?: string;
  value?: number;
}

/** What runs the generic actions: the provider's `Rpc`, or a stand-in in tests. */
export type RunCalls = Pick<Rpc, 'run'>;

export interface AggregateOptions {
  /** The RPC function of the read's aggregate action (`aggregateReadBatches`). */
  action: string;
  /** The resource (`"MyApp.Batch"`): an action on it asks again. */
  resource?: string;
  /** The measures, or a function of them (asked again when they change). */
  measures: Measure[] | (() => Measure[]);
  /** The formats of measures by name: a sum of a unit is shown with the unit (ash_localize). */
  formats?: Record<string, FormatOptions>;
  /** The read's filter, client names. */
  filter?: () => unknown;
  /** The read's arguments. */
  input?: () => Record<string, unknown> | undefined;
  /** The call waits while it is false. */
  enabled?: () => boolean;
  /**
   * Keep the groups and the series without a value (`empty="show"`). Without
   * it, a chart leaves out a row or a column whose values are all 0 or none
   * (an empty "None" group too), except the periods of a date.
   */
  keepEmpty?: boolean;
  /** Ask again on each change of the resource, on the component's channel. */
  realtime?: boolean;
  channel?: string;
  calls?: RunCalls;
}

export interface Header {
  id: string;
  label: string;
  href?: string;
}

export interface Pivot {
  rowHeaders: Header[];
  columnHeaders: Header[];
  cells: { row: string; column: string; value?: number; href?: string }[];
  rowTotals: { id: string; value?: number }[];
  columnTotals: { id: string; value?: number }[];
  total?: number;
}

/** A group of a DataTable: its rows' count and the summaries of its columns. */
export interface TableGroup {
  id: string;
  label: string;
  count?: number;
  summaries?: { column: string; value: string }[];
}

export interface Aggregate {
  readonly points: AggregatePoint[];
  readonly loading: boolean;
  readonly error: string | undefined;
  /** Whether the first call runs (a component's `loading`). */
  busy(): boolean;
  /** The total of a measure. */
  value(measure: string): number | undefined;
  /** The total of a measure as text in the page's locale (a column's summary). */
  text(measure: string): string | undefined;
  /** The name of a measure's unit in the page's locale ("l"), when it sums a unit (ash_localize). */
  unit(measure: string): string | undefined;
  /**
   * A measure by its rows, in order: a chart's data. `link` (JSON of the
   * lowering: `{ href, skip }`) gives each point the URL of the filtered
   * list (`pyroManiacHref` of `href` with the row and the column).
   */
  series(measure: string, link?: string): { id: string; label: string; value?: number; href?: string }[];
  rowHeaders(measure: string, link?: string): Header[];
  columnHeaders(measure: string, link?: string): Header[];
  cells(measure: string, link?: string): Pivot['cells'];
  /** The series of several measures by the same rows: a header for each measure, with its label. */
  measureHeaders(measures: string[], labels: string[]): Header[];
  /** The values of several measures by the same rows, a column for each measure. */
  measureCells(measures: string[]): Pivot['cells'];
  rowTotals(measure: string): Pivot['rowTotals'];
  columnTotals(measure: string): Pivot['columnTotals'];
  /**
   * The groups of a DataTable whose rows are grouped (`:pm-group`): those of
   * the read's rows, in the order of the groups, with the whole group's
   * count (the measure `group_count`) and the summaries of the columns (the
   * measures `group_<column>`).
   */
  tableGroups(read: { rows: readonly object[] }): TableGroup[];
  refetch(): void;
}

const messageOf = (error: unknown): string | undefined =>
  error === null || error === undefined ? undefined : error instanceof Error ? error.message : String(error);

function runCalls(given: RunCalls | undefined): RunCalls {
  if (given) return given;
  const pyro = usePyro();
  if (!pyro) throw new Error('PyroManiac.Solid: an aggregate needs the PyroManiacProvider (or `calls`).');
  return pyro.calls;
}

// The page's presenter; without a provider (`calls` given, in a test), the
// number in the browser's locale.
function presenterOrNone(): { present(value: number, options: FormatOptions): string | null } {
  try {
    return usePresenter();
  } catch {
    return { present: (value) => value.toLocaleString() };
  }
}

const POINT_FIELDS = [{ points: ['measure', 'row', 'rowLabel', 'column', 'columnLabel', 'value'] }];

interface Link {
  href: string;
  /** The group keys without a link, by row and column: none (`""`), Other. */
  skip: string[][];
}

const links = new Map<string, Link>();

function linkOf(json: string | undefined): Link | undefined {
  if (!json) return undefined;
  let link = links.get(json);
  if (!link) {
    link = JSON.parse(json) as Link;
    links.set(json, link);
  }
  return link;
}

const specs = new Map<string, number[]>();

// The values of the spec that the point's groups fill: 0 the row, 1 the column.
function slotsOf(href: string): number[] {
  let slots = specs.get(href);
  if (!slots) {
    const spec = JSON.parse(href) as { with: [string, string, string, { $: number }][] };
    slots = spec.with.map(([, , , value]) => value.$);
    specs.set(href, slots);
  }
  return slots;
}

/**
 * The URL of a point of a chart (`link`: the JSON of the lowering): the
 * target with its filter set to the point's row and column. `only` keeps
 * one of them (a header: 0 its row, 1 its column). No URL for a group
 * without a link (none, Other) or a point that sets nothing.
 */
export function pointHref(link: string | undefined, row?: string, column?: string, only?: 0 | 1): string | undefined {
  const parsed = linkOf(link);
  if (!parsed) return undefined;
  const keys = [only === 1 ? undefined : row, only === 0 ? undefined : column];
  const used = slotsOf(parsed.href).filter((i) => only === undefined || i === only);
  if (used.length === 0) return undefined;
  for (const i of used) {
    const key = keys[i];
    if (key === undefined || (parsed.skip[i] ?? []).includes(key)) return undefined;
  }
  return pyroManiacHref(parsed.href, keys[0], keys[1]);
}

const withHref = <T extends object>(item: T, href: string | undefined): T & { href?: string } =>
  href === undefined ? item : { ...item, href };

/** The grouped numbers of a read, in one call of its aggregate action. */
export function createAggregate(options: AggregateOptions): Aggregate {
  const calls = runCalls(options.calls);
  const presenter = presenterOrNone();
  const pyro = usePyro();

  const measures = () => (typeof options.measures === 'function' ? options.measures() : options.measures);

  const key = createMemo(() => {
    if (options.enabled && !options.enabled()) return null;
    const own = typeof options.measures === 'function' ? options.measures() : undefined;
    return JSON.stringify({ input: options.input?.(), filter: options.filter?.(), measures: own });
  });

  const query = createQuery<string, AggregatePoint[]>(key, async (text) => {
    const { input, filter, measures: own } = JSON.parse(text) as {
      input?: Record<string, unknown>;
      filter?: unknown;
      measures?: Measure[];
    };
    const call: Record<string, unknown> = { measures: own ?? measures() };
    if (input && Object.keys(input).length) call.input = input;
    if (filter) call.filter = filter;
    const result = (await calls.run(options.action, { input: call, fields: POINT_FIELDS })) as RpcResult<{ points: AggregatePoint[] }>;
    if (!result.success) throw new Error(result.errors.length ? errorMessage(result.errors[0]) : 'The aggregate failed.');
    return withoutNulls(result.data.points);
  });

  if (options.resource) {
    onRefresh(options.resource, () => query.refetch());
    if (options.realtime) {
      let timer: ReturnType<typeof setTimeout> | undefined;
      const reload = () => {
        clearTimeout(timer);
        timer = setTimeout(() => query.refetch(), 50);
      };
      followLive(options.channel ?? 'app', { resource: options.resource, change: reload, bulk: reload });
    }
  }

  const of = (measure: string) => (query.data() ?? []).filter((p) => p.measure === measure);
  const total = (measure: string) => of(measure).find((p) => p.row === undefined && p.column === undefined)?.value;
  const headers = (points: AggregatePoint[], key: 'row' | 'column'): Header[] => {
    const seen = new Map<string, string>();
    for (const p of points) {
      const id = p[key];
      if (id === undefined || seen.has(id)) continue;
      seen.set(id, (key === 'row' ? p.rowLabel : p.columnLabel) ?? id);
    }
    return [...seen].map(([id, label]) => ({ id, label }));
  };
  // The groups of a measure that have a value; all of them for a measure of
  // periods (a week without a value is a gap) or with `keepEmpty`.
  const kept = (measure: string, key: 'row' | 'column'): ((id: string) => boolean) => {
    const periodic = key === 'row' && !!measures().find((m) => m.name === measure)?.period;
    if (options.keepEmpty || periodic) return () => true;
    const filled = new Set<string>();
    for (const p of of(measure)) {
      const id = p[key];
      if (id !== undefined && p.value !== undefined && p.value !== 0) filled.add(id);
    }
    return (id) => filled.has(id);
  };
  const text = (value: number | undefined, measure?: string) =>
    value === undefined
      ? undefined
      : (presenter.present(value, (measure && options.formats?.[measure]) || { type: 'float' }) ?? undefined);

  return {
    get points() {
      return query.data() ?? [];
    },
    get loading() {
      return query.loading();
    },
    get error() {
      return messageOf(query.error());
    },
    busy: () => query.loading(),
    value: total,
    text: (measure) => text(total(measure), measure),
    unit: (measure) => {
      const format = options.formats?.[measure];
      if (format?.type !== 'unit' || !format.unit) return undefined;
      const locale = pyro?.locale?.() ?? (typeof navigator === 'undefined' ? 'en' : navigator.language);
      return unitName(format.unit, locale);
    },
    series: (measure, link) => {
      const keep = kept(measure, 'row');
      return of(measure)
        .filter((p) => p.row !== undefined && p.column === undefined && keep(p.row))
        .map((p) => withHref({ id: p.row!, label: p.rowLabel ?? p.row!, value: p.value }, pointHref(link, p.row)));
    },
    rowHeaders: (measure, link) => {
      const keep = kept(measure, 'row');
      return headers(of(measure), 'row')
        .filter((h) => keep(h.id))
        .map((h) => withHref(h, pointHref(link, h.id, undefined, 0)));
    },
    columnHeaders: (measure, link) => {
      const keep = kept(measure, 'column');
      return headers(of(measure), 'column')
        .filter((h) => keep(h.id))
        .map((h) => withHref(h, pointHref(link, undefined, h.id, 1)));
    },
    cells: (measure, link) =>
      of(measure)
        .filter((p) => p.row !== undefined && p.column !== undefined)
        // A cell without records (0 or none) links nowhere.
        .map((p) => withHref({ row: p.row!, column: p.column!, value: p.value }, p.value ? pointHref(link, p.row, p.column) : undefined)),
    measureHeaders: (names, labels) => names.map((id, i) => ({ id, label: labels[i] ?? id })),
    measureCells: (names) =>
      names.flatMap((name) =>
        of(name)
          .filter((p) => p.row !== undefined && p.column === undefined)
          .map((p) => ({ row: p.row!, column: name, value: p.value })),
      ),
    rowTotals: (measure) =>
      of(measure)
        .filter((p) => p.row !== undefined && p.column === undefined)
        .map((p) => ({ id: p.row!, value: p.value })),
    columnTotals: (measure) =>
      of(measure)
        .filter((p) => p.row === undefined && p.column !== undefined)
        .map((p) => ({ id: p.column!, value: p.value })),
    tableGroups: (read) => {
      const count = 'group_count';
      const present = new Set(read.rows.map((r) => (r as { group?: string }).group ?? ''));
      const summaries = [...new Set((query.data() ?? []).map((p) => p.measure))]
        .filter((m) => m.startsWith('group_') && m !== count)
        .map((m) => [m.slice('group_'.length), m] as const);
      const byRow = (measure: string, id: string) => of(measure).find((p) => p.row === id && p.column === undefined)?.value;
      return headers(of(count), 'row')
        .filter((g) => present.has(g.id))
        .map((g) => ({
          id: g.id,
          label: g.label,
          count: (() => {
            const n = byRow(count, g.id);
            return n === undefined ? undefined : Math.round(n);
          })(),
          summaries: summaries.flatMap(([column, measure]) => {
            const value = text(byRow(measure, g.id), measure);
            return value === undefined ? [] : [{ column, value }];
          }),
        }));
    },
    refetch: () => query.refetch(),
  };
}

// Export ------------------------------------------------------------------------------

export interface ExportOptions {
  /** The RPC function of the read's export action (`exportReadBatches`). */
  action: string;
  format: 'csv' | 'xlsx';
  /** The `:pm-column` columns of the components of the read (server names) and their labels. */
  columns: { field: string; label: string }[];
  /** The read (its filter, sort and arguments). */
  read: () => Read<unknown> | undefined;
  calls?: RunCalls;
}

/** Saves a file in the browser (a download). */
export function saveFile(filename: string, type: string, base64: string): void {
  const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
  const url = URL.createObjectURL(new Blob([bytes], { type }));
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  link.style.display = 'none';
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

/**
 * `:pm-run={export(batches, :csv)}`: the records of the read, with its filter
 * and sort, as a file. The rows picked in its table download at once; a
 * full export is a job when the app has an export file resource
 * (`PyroManiac.Exports`): a toast says so, and a notification when it is ready.
 */
export function createExport(options: ExportOptions): { handler(): () => void; busy(): boolean } {
  const calls = runCalls(options.calls);
  const pyro = usePyro();
  const [busy, setBusy] = createSignal(false);

  const run = async () => {
    if (busy()) return;
    setBusy(true);
    try {
      const read = options.read();
      const call: Record<string, unknown> = { format: options.format, columns: options.columns };
      const input = read?.input();
      const filter = read?.filter();
      const sort = read?.sort();
      const ids = pickedIds(read);
      if (input && Object.keys(input).length) call.input = input;
      if (filter) call.filter = filter;
      if (sort) call.sort = sort;
      if (ids.length) call.ids = ids;
      const result = (await calls.run(options.action, {
        input: call,
        fields: ['filename', 'contentType', 'data', 'queued'],
      })) as RpcResult<{ filename: string | null; contentType: string | null; data: string | null; queued: boolean }>;
      if (!result.success) throw new Error(result.errors.length ? errorMessage(result.errors[0]) : 'The export failed.');
      if (result.data.queued) toast({ message: pyro.m('exportQueued'), decoration: 'info' });
      else if (result.data.data) saveFile(result.data.filename ?? 'export', result.data.contentType ?? 'application/octet-stream', result.data.data);
    } catch (error) {
      toast({ title: pyro.m('exportFailed'), message: messageOf(error) ?? '', decoration: 'danger' });
    } finally {
      setBusy(false);
    }
  };

  return { handler: () => () => void run(), busy };
}

// Import ------------------------------------------------------------------------------

/** An input of the create action of an import: its server name, label, and whether it is required. */
export interface ImportInput {
  name: string;
  label: string;
  required: boolean;
}

export interface ImportOptions {
  /** The RPC function of the import action (`importCreateIngredients`). */
  action: string;
  resource: string;
  /** The title of the dialog ("Import ingredients"). */
  title: string;
  inputs: ImportInput[];
  /**
   * The import may update the records that its rows name (`import_upsert`
   * of the `expose`): the dialog has "Update existing records", off until
   * the user checks it.
   */
  upsert?: boolean;
  calls?: RunCalls;
}

export interface ImportResult {
  total: number;
  ok: number;
  errors: { row: number; message: string }[];
}

/**
 * The rows of a CSV text (RFC 4180: quotes, `""`, CRLF or LF; a comma or a
 * semicolon, whichever the header has more of), without empty lines.
 */
export function parseCsv(text: string): string[][] {
  const source = text.replace(/^﻿/, '');
  const firstLine = source.split(/\r?\n/, 1)[0] ?? '';
  const delimiter = (firstLine.match(/;/g)?.length ?? 0) > (firstLine.match(/,/g)?.length ?? 0) ? ';' : ',';
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = '';
  let quoted = false;

  for (let i = 0; i < source.length; i++) {
    const c = source[i];
    if (quoted) {
      if (c === '"' && source[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (c === '"') quoted = false;
      else cell += c;
    } else if (c === '"' && cell === '') quoted = true;
    else if (c === delimiter) {
      row.push(cell);
      cell = '';
    } else if (c === '\n' || c === '\r') {
      if (c === '\r' && source[i + 1] === '\n') i++;
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else cell += c;
  }
  if (cell !== '' || row.length) {
    row.push(cell);
    rows.push(row);
  }
  return rows.filter((r) => r.some((value) => value.trim() !== ''));
}

const XLSX_TYPE = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/** Whether a chosen file is an XLSX workbook (by its type or its name). */
export function isXlsx(file: { name: string; type: string }): boolean {
  return file.type === XLSX_TYPE || /\.xlsx$/i.test(file.name);
}

/** The bytes of a file in Base64. */
async function base64Of(file: Blob): Promise<string> {
  const bytes = new Uint8Array(await file.arrayBuffer());
  let binary = '';
  for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(binary);
}

const normal = (text: string) => text.trim().toLowerCase().replace(/[\s_-]+/g, '');

/**
 * The column of each header (`null`: not an input): by the input's name
 * (`stock_kg`, `stockKg`) or its label (`Stock kg`), in any case.
 */
export function matchColumns(header: string[], inputs: ImportInput[]): (ImportInput | null)[] {
  return header.map((h) => inputs.find((i) => normal(i.name) === normal(h) || normal(i.label) === normal(h)) ?? null);
}

/** The rows of a CSV as the inputs of the action, by server name. */
export function importRows(rows: string[][], inputs: ImportInput[]): Record<string, string>[] {
  const [header = [], ...body] = rows;
  const columns = matchColumns(header, inputs);
  return body.map((row) => {
    const out: Record<string, string> = {};
    columns.forEach((input, i) => {
      if (input && row[i] !== undefined && row[i].trim() !== '') out[input.name] = row[i].trim();
    });
    return out;
  });
}

interface ImportRequest {
  options: ImportOptions;
  calls: RunCalls;
}

const [importRequest, setImportRequest] = createSignal<ImportRequest | null>(null);

/** `:pm-run={import(create, ingredients)}`: opens the import's dialog. */
export function createImport(options: ImportOptions): { handler(): () => void } {
  const calls = runCalls(options.calls);
  return { handler: () => () => setImportRequest({ options, calls }) };
}

/** The dialog of an import: render it once, in the provider (`ActionHost` does). */
export function ImportHost(): JSX.Element {
  const pyro = usePyro();
  const ui = pyro.components;
  const [rows, setRows] = createSignal<string[][]>([]);
  const [preview, setPreview] = createSignal<ImportResult | null>(null);
  const [busy, setBusy] = createSignal(false);
  const [failure, setFailure] = createSignal<string | null>(null);
  // "Update existing records": off until the user checks it.
  const [upsert, setUpsert] = createSignal(false);

  const close = () => {
    setImportRequest(null);
    setRows([]);
    setPreview(null);
    setFailure(null);
    setUpsert(false);
  };

  // `data`: the rows of the file (a signal set in the same tick reads its old value).
  const call = async (mode: 'preview' | 'run', data: string[][] = rows()): Promise<ImportResult | null> => {
    const request = importRequest();
    if (!request) return null;
    setBusy(true);
    setFailure(null);
    try {
      const result = (await request.calls.run(request.options.action, {
        input: {
          rows: importRows(data, request.options.inputs),
          mode,
          ...(mode === 'run' && request.options.upsert && upsert() ? { upsert: true } : {}),
        },
        fields: ['total', 'ok', { errors: ['row', 'message'] }],
      })) as RpcResult<ImportResult>;
      if (!result.success) throw new Error(result.errors.length ? errorMessage(result.errors[0]) : 'The import failed.');
      return result.data;
    } catch (error) {
      setFailure(messageOf(error) ?? pyro.m('importFailed'));
      return null;
    } finally {
      setBusy(false);
    }
  };

  // An XLSX is read on the server (its first sheet, as text); a CSV here.
  const cellsOf = async (file: File): Promise<string[][] | null> => {
    if (!isXlsx(file)) return parseCsv(await file.text());
    const request = importRequest();
    if (!request) return null;
    setBusy(true);
    setFailure(null);
    try {
      const result = (await request.calls.run(request.options.action, {
        input: { mode: 'read', file: await base64Of(file) },
        fields: ['cells'],
      })) as RpcResult<{ cells: string[][] | null }>;
      if (!result.success) throw new Error(result.errors.length ? errorMessage(result.errors[0]) : 'The import failed.');
      return result.data.cells ?? [];
    } catch (error) {
      setFailure(messageOf(error) ?? pyro.m('importFailed'));
      return null;
    } finally {
      setBusy(false);
    }
  };

  const choose = async (chosen: File[]) => {
    setPreview(null);
    const file = chosen[0];
    const parsed = file ? await cellsOf(file) : [];
    setRows(parsed ?? []);
    if (file && parsed) setPreview(await call('preview', parsed));
  };

  const run = async () => {
    const request = importRequest();
    const result = await call('run');
    if (!request || !result) return;
    refreshResource(request.options.resource);
    toast({
      message: pyro.m('imported', { count: result.ok }) + (result.errors.length ? ". " + pyro.m('importSkipped', { count: result.errors.length }) : ""),
      decoration: result.errors.length ? 'warning' : 'success',
    });
    close();
  };

  const columns = () => {
    const request = importRequest();
    return request ? matchColumns(rows()[0] ?? [], request.options.inputs) : [];
  };

  return (
    <Show when={importRequest()}>
      {(request) => (
        <ui.Dialog
          open
          title={request().options.title}
          width="form"
          onClose={close}
          footer={
            <>
              <ui.Button label={pyro.m('cancel')} onClick={close} />
              <ui.Button
                label={pyro.m('importRows', { count: preview()?.ok ?? 0 })}
                variant="primary"
                busy={busy()}
                disabled={!preview() || preview()!.ok === 0}
                onClick={() => void run()}
              />
            </>
          }
        >
          <div data-part="import">
            <ui.FileInput
              id="pyro-maniac-import-file"
              name="file"
              label={pyro.m('importFile')}
              accept={`.csv,text/csv,.xlsx,${XLSX_TYPE}`}
              files={[]}
              // The component gives `{ files }` (the registry's type says the list).
              onChange={(chosen: File[] | { files: File[] }) => void choose(Array.isArray(chosen) ? chosen : chosen.files)}
            />
            <p data-part="import-help">
              {pyro.m('importColumns', { columns: request().options.inputs.map((i) => i.label).join(', ') })}
            </p>
            <Show when={request().options.upsert}>
              <ui.Checkbox
                id="pyro-maniac-import-upsert"
                name="upsert"
                label={pyro.m('importUpsert')}
                checked={upsert()}
                onChange={(checked: boolean) => setUpsert(checked)}
              />
            </Show>
            <Show when={rows().length > 0}>
              <p data-part="import-matched">
                {pyro.m('importMatched', {
                  columns:
                    columns()
                      .filter((c): c is ImportInput => c !== null)
                      .map((c) => c.label)
                      .join(', ') || '—',
                })}
              </p>
            </Show>
            <Show when={failure()}>{(message) => <p data-part="import-error">{message()}</p>}</Show>
            <Show when={preview()}>
              {(result) => (
                <>
                  <p data-part="import-summary">{pyro.m('importPreview', { ok: result().ok, total: result().total })}</p>
                  <Show when={result().errors.length > 0}>
                    <ul data-part="import-errors" aria-label={pyro.m('importErrors')}>
                      <For each={result().errors}>
                        {(error) => <li>{pyro.m('importRowError', { row: error.row, message: error.message })}</li>}
                      </For>
                    </ul>
                  </Show>
                </>
              )}
            </Show>
          </div>
        </ui.Dialog>
      )}
    </Show>
  );
}
