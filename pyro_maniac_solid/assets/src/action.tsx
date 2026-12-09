// The actions of the Ash directives (`:pm-run`, `:pm-if-can`, `:pm-confirm`, `:pm-to` on
// an event): what a generated component runs on an event, with its
// confirmation, its busy state, its errors and its form.
//
//   const runL12C9 = createAction({
//     resource: "MyApp.Batch", action: "advance", rpc: "batchAdvance", kind: "update", can: true,
//   });
//   <Show when={runL12C9.allowed(b)}>
//     <Button onClick={runL12C9.handler(b, { confirm: "Move the batch?" })} busy={runL12C9.busy(b)}>Next</Button>
//   </Show>

import { createSignal, For, Show, untrack } from 'solid-js';
import type { JSX } from '@solidjs/web';
import { usePyro } from './context';
import { canRun, invalidateCan } from './can';
import { createForm, DefaultFields, formOf, type FieldSpec, type FormFamily, type FormValues } from './form';
import { pyroManiacHref, refreshResource } from './read';
import { errorMessage, type BulkSelection, type RpcResult } from './rpc';
import type { AttachmentFile } from './components';
import type { SelectionInput } from './list';
import { toast } from './pyro';
import { useLayers } from './layers';
import { englishMessages, type MessageKey } from './messages';
import { ImportHost } from './grouped';
import { COMMANDS, commandRef, shownKeys } from './shortcuts';
import { runOnRecord } from './change';
import type { Prediction } from './optimistic';

export interface ActionOptions {
  /** The resource (`"MyApp.Batch"`): its reads read again after the action. */
  resource: string;
  /** The action's name, for `can`. */
  action: string;
  /** The AshTypescript RPC function. */
  rpc: string;
  kind: 'create' | 'update' | 'destroy' | 'action' | 'bulk';
  /** Hide what the actor cannot run (the companion's `can`). */
  can?: boolean;
  /** The inputs of an action that opens a form: its fields, by client name. */
  fields?: Record<string, FieldSpec>;
  /** The form's title (the action, humanized). */
  title?: string;
  /** The inputs of the form: a form fragment; without it, the default form. */
  render?: (form: FormValues) => JSX.Element;
  /** `drawer` opens the form in a Drawer; `modal` and `page` in a Dialog. Neither is in the URL. */
  open?: 'page' | 'modal' | 'drawer';
  draft?: 'recover' | 'guard' | 'discard';
  /** The key of the drafts (the component and the action). */
  key?: string;
  /** The read of an update's record (an RPC function), for its form. */
  read?: string;
  /** The client name of the version attribute (`conflicts version:`). */
  version?: string;
  /** `clone(b)`: the create's form starts with the values of the record (read with `read`). */
  clone?: boolean;
  /** The selection of a bulk action (`table.selectionInput()`). */
  selection?: () => SelectionInput;
  /** The read action of a bulk selection. */
  readAction?: string;
  /** The name of the records, for messages ("Batch"). */
  name?: string;
  /** The AshStorage attachments of the record, in the default form: a create's files attach after it, an update's at once. */
  attachments?: AttachmentSpec[];
  /** What an update sets (`Prediction`): it shows at once in the reads of the resource, until the action answers. */
  prediction?: Prediction;
}

/** An attachment of the default form (`has_many_attached :photos`). */
export interface AttachmentSpec {
  /** The attachment's name (`photos`), for the Storage plug. */
  name: string;
  label: string;
  multiple: boolean;
  /** How an update's read selects the current files (client names); without it, only new files. */
  files?: { field: string; url: string; blob: string; id: string; filename: string; size: string; type: string };
}

export interface RunOptions {
  /** The question to ask first; nothing (or an empty text) runs at once. */
  confirm?: string | null;
  /** Fixed inputs (`create(QualityTest, batch_id: b.id)`). */
  input?: Record<string, unknown>;
}

export interface Action {
  /** The handler of an event: runs the action on `record`. */
  handler(record?: { id?: string } | null, options?: RunOptions): (event?: unknown) => void;
  run(record?: { id?: string } | null, options?: RunOptions): Promise<void>;
  busy(record?: { id?: string } | null): boolean;
  /** The actor may run it (`undefined` while unknown is false). */
  allowed(record?: { id?: string } | null): boolean;
  /**
   * The handler of a component's event that runs the action on the record
   * whose id is the detail's `id` field, with inputs from the detail's
   * fields (`{ brewDate: "start" }`) and fixed ones:
   * `:on-move={pm_run(schedule(detail(:id)), brew_date: detail(:start))}`.
   */
  fromDetail(id: string, fromDetail: Record<string, string>, fixed?: Record<string, unknown>): (detail: any) => void;
}

// The host: the confirmation and the forms of the actions -------------------------

interface ConfirmRequest {
  title: string;
  danger: boolean;
  resolve: (ok: boolean) => void;
}

interface FormLayer {
  id: number;
  title: string;
  form: FormValues;
  render?: (form: FormValues) => JSX.Element;
  open?: 'page' | 'modal' | 'drawer';
  close: () => void;
  /** The default form's files: an update's record (`recordId`), or a create's chosen files. */
  files?: LayerFiles;
}

interface LayerFiles {
  resource: string;
  read?: string;
  specs: AttachmentSpec[];
  recordId: string | null;
  /** A create's chosen files, by attachment, attached after the create. */
  pending: () => Record<string, File[]>;
  setPending: (name: string, files: File[]) => void;
}

const [confirmRequest, setConfirmRequest] = createSignal<ConfirmRequest | null>(null);
const [layers, setLayers] = createSignal<FormLayer[]>([]);
let layerCounter = 0;

/** Asks a yes-or-no question in the ConfirmDialog of the host. */
export function askConfirm(title: string, danger = false): Promise<boolean> {
  return new Promise((resolve) => setConfirmRequest({ title, danger, resolve }));
}

let fileFieldCounter = 0;

/**
 * An attachment in the default form: an update's current files (Remove
 * detaches at once) and a FileInput whose files upload at once, apart from
 * Save; a create's FileInput keeps the files, which attach after the create.
 */
function AttachmentField(props: { files: LayerFiles; spec: AttachmentSpec }): JSX.Element {
  const pyro = usePyro();
  const ui = pyro.components;
  fileFieldCounter += 1;
  const id = `pyro-files-${fileFieldCounter}`;
  const [current, setCurrent] = createSignal<AttachmentFile[]>([]);
  const [busy, setBusy] = createSignal(false);
  const recordId = props.files.recordId;

  const load = async () => {
    const f = props.spec.files;
    if (!f || recordId === null || !props.files.read) return;
    const result = await pyro.calls.read<Record<string, unknown>>(props.files.read, {
      fields: ['id', { [f.field]: [f.url, { [f.blob]: [f.id, f.filename, f.size, f.type] }] }],
      filter: { id: { eq: recordId } },
      page: { limit: 1 },
    });
    if (!result.success) return;
    const value = result.data.results[0]?.[f.field];
    const rows = Array.isArray(value) ? value : value ? [value] : [];
    setCurrent(
      rows.flatMap((row: Record<string, unknown>) => {
        const blob = row[f.blob] as Record<string, unknown> | null | undefined;
        if (!blob) return [];
        const url = row[f.url];
        const size = blob[f.size];
        const type = blob[f.type];
        return [
          {
            id: String(blob[f.id]),
            name: String(blob[f.filename] ?? ''),
            size: typeof size === 'number' ? size : null,
            contentType: typeof type === 'string' ? type : null,
            url: typeof url === 'string' ? url : null,
          },
        ];
      }),
    );
  };
  if (recordId !== null) void load();

  const failed = (name: string, error: unknown) =>
    toast({ decoration: 'danger', title: pyro.m('fileFailed', { name }), message: error instanceof Error ? error.message : pyro.m('actionFailed') });

  // Optimistic: a file shows in the list at once while it uploads (a
  // failed one goes, with the error); the files as stored come after.
  let uploads = 0;
  const upload = async (files: File[]) => {
    if (recordId === null) return props.files.setPending(props.spec.name, files);
    const shown = files.map((file) => ({
      id: `pyro-upload-${++uploads}`,
      name: file.name,
      size: file.size,
      contentType: file.type || null,
      url: null,
    }));
    if (props.spec.files) setCurrent((list) => [...(props.spec.multiple ? list : []), ...shown]);
    setBusy(true);
    for (const [i, file] of files.entries()) {
      try {
        await pyro.companion.attach(props.files.resource, recordId, props.spec.name, file);
      } catch (error) {
        setCurrent((list) => list.filter((entry) => entry.id !== shown[i].id));
        failed(file.name, error);
      }
    }
    setBusy(false);
    refreshResource(props.files.resource);
    await load();
  };

  // Optimistic: a removed file goes at once, and comes back, with the
  // error, when the detach fails.
  const remove = async (blobId: string) => {
    if (recordId === null) return;
    const before = current();
    const name = before.find((file) => file.id === blobId)?.name ?? '';
    setCurrent((files) => files.filter((file) => file.id !== blobId));
    try {
      await pyro.companion.detach(props.files.resource, recordId, props.spec.name, blobId);
      refreshResource(props.files.resource);
    } catch (error) {
      setCurrent((files) => (files.some((file) => file.id === blobId) ? files : before.filter((file) => file.id === blobId || files.some((f) => f.id === file.id))));
      failed(name, error);
    }
  };

  return (
    <div data-part="attachment" aria-busy={busy() ? 'true' : undefined}>
      <Show when={props.spec.files && recordId !== null}>
        <ui.AttachmentList label={props.spec.label} files={current()} onRemove={(blobId) => void remove(blobId)} />
      </Show>
      <ui.FileInput
        id={id}
        name={props.spec.name}
        label={recordId !== null && props.spec.files ? pyro.m('addFilesTo', { label: props.spec.label }) : props.spec.label}
        multiple={props.spec.multiple}
        disabled={busy()}
        files={recordId === null ? (props.files.pending()[props.spec.name] ?? []) : []}
        onChange={(files) => void upload(files)}
      />
    </div>
  );
}

/** The dialogs of the actions: render it once, in the provider (`PyroManiacProvider` does). */
export function ActionHost(): JSX.Element {
  const pyro = usePyro();
  const ui = pyro.components;
  const stack = useLayers();
  const answer = (ok: boolean) => {
    const current = confirmRequest();
    setConfirmRequest(null);
    current?.resolve(ok);
  };

  return (
    <>
      <ui.ConfirmDialog
        open={confirmRequest() !== null}
        title={confirmRequest()?.title ?? ''}
        message=""
        confirmLabel={pyro.m('confirm')}
        cancelLabel={pyro.m('cancel')}
        danger={confirmRequest()?.danger ?? false}
        onConfirm={() => answer(true)}
        onCancel={() => answer(false)}
      />
      <For each={layers()}>
        {(layer, index) => {
          const handle = formOf(layer.form);
          // A form stacks over the layers of the page and the forms below it.
          const level = () => stack.count() + index();
          const footer = (
            <>
              <ui.Button label={pyro.m('cancel')} onClick={() => layer.close()} />
              {/* In steps, Save shows on the last step; before it, the step's Next goes on. */}
              <Show when={handle.submittable()}>
                <ui.Button
                  label={pyro.m('save')}
                  variant="primary"
                  busy={handle.busy()}
                  shortcut={shownKeys(COMMANDS.save)}
                  onClick={() => void handle.submit()}
                  ref={commandRef(COMMANDS.save)}
                />
              </Show>
            </>
          );
          const content = (
            <form data-part="action-form" onSubmit={handle.onSubmit()}>
              {handle.notice()}
              {layer.render ? layer.render(layer.form) : <DefaultFields form={layer.form} />}
              <Show when={!layer.render && layer.files}>
                {(files) => <For each={files().specs}>{(spec) => <AttachmentField files={files()} spec={spec} />}</For>}
              </Show>
              <button type="submit" hidden tabindex={-1} aria-hidden="true" />
            </form>
          );
          return layer.open === 'drawer' ? (
            <ui.Drawer open title={layer.title} level={level()} onClose={() => layer.close()} footer={footer}>
              {content}
            </ui.Drawer>
          ) : (
            <ui.Dialog open title={layer.title} width="form" level={level()} onClose={() => layer.close()} footer={footer}>
              {content}
            </ui.Dialog>
          );
        }}
      </For>
      <ImportHost />
    </>
  );
}

// Navigation -------------------------------------------------------------------------

let navigate: ((href: string) => void) | null = null;

/** Sets how `pyroManiacGo` navigates (the provider sets it to `go`, after the guard). */
export function setNavigator(go: (href: string) => void): void {
  navigate = go;
}

/** The handler of a `:pm-to` on an event (a Button's `click`): goes to the link's URL. */
export function pyroManiacGo(spec: string, ...values: unknown[]): () => void {
  return () => {
    // The URL at the click: a layer stacks on the layers open then.
    const href = untrack(() => pyroManiacHref(spec, ...values));
    if (navigate) navigate(href);
    else if (typeof window !== 'undefined') window.location.assign(href);
  };
}

// The routes of the server (`:pm-to="/sign-out"`): a link to one loads it in
// full, past the app's router, after the guard of an open form.
// The routes, with their params (`/interfaces/:id`) as patterns.
const serverRoutes = new Map<string, RegExp>();
let serverClicks = false;

const routePattern = (route: string): RegExp =>
  new RegExp(
    '^' +
      route
        .split(/(:[a-z_][a-z0-9_]*)/)
        .map((part) => (part.startsWith(':') ? '[^/]+' : part.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')))
        .join('') +
      '/?$',
  );

const isServerRoute = (path: string): boolean => {
  for (const pattern of serverRoutes.values()) if (pattern.test(path)) return true;
  return false;
};

const pathOfHref = (href: string): string => {
  try {
    return new URL(href, typeof document !== 'undefined' ? document.baseURI : 'http://localhost/').pathname;
  } catch {
    return href;
  }
};

/** Whether `href` is a route of the server that a link or the navigation named (`pyroManiacServerRoute`). */
export function isServerHref(href: string): boolean {
  return isServerRoute(pathOfHref(href));
}

/** Loads a route of the server in full (`window.location`), after the guard (`setNavigator`'s `go`). */
function loadServerRoute(path: string): void {
  if (typeof window === 'undefined') return;
  void Promise.resolve(confirmLeave ? confirmLeave() : true).then((ok) => ok && window.location.assign(path));
}

let confirmLeave: (() => Promise<boolean>) | null = null;

/** Sets what asks before a route of the server unloads the app (the provider sets the guard's). */
export function setServerGuard(ask: (() => Promise<boolean>) | null): void {
  confirmLeave = ask;
}

/**
 * Makes a link to `path`, a route of the server, load it in full: a click
 * on an `<a>` to it (a MenuItem's) goes past the app's router, which would
 * look for it among the app's pages.
 */
export function pyroManiacServerRoute(path: string): void {
  if (!serverRoutes.has(path)) serverRoutes.set(path, routePattern(path));
  if (serverClicks || typeof document === 'undefined') return;
  serverClicks = true;
  // Capture: before the router's listener on the document.
  document.addEventListener(
    'click',
    (event) => {
      if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      const a = event.composedPath().find((el): el is HTMLAnchorElement => el instanceof HTMLAnchorElement);
      const href = a?.getAttribute('href');
      if (!href || !isServerRoute(pathOfHref(href))) return;
      event.preventDefault();
      event.stopPropagation();
      loadServerRoute(href);
    },
    true,
  );
}

/** The handler of a `:pm-to` to a route of the server on an event (a Button's `click`). */
export function pyroManiacGoServer(path: string): () => void {
  return () => loadServerRoute(path);
}

/**
 * The handler of a `:pm-to` to a route module of the server with params
 * (`use PyroManiac.ServerRoute`) on an event: the path that `spec` fills.
 */
export function pyroManiacGoServerHref(spec: string, ...values: unknown[]): () => void {
  return () => loadServerRoute(untrack(() => pyroManiacHref(spec, ...values)));
}

// The action ---------------------------------------------------------------------------

/** An action of a resource on an event. Call it in a component's setup. */
export function createAction(options: ActionOptions): Action {
  const pyro = usePyro();
  const calls = pyro.calls;
  const m = (key: MessageKey, values?: Record<string, string | number>) => (pyro?.m ?? englishMessages.m)(key, values);
  const [running, setRunning] = createSignal<Record<string, boolean>>({});
  const keyOf = (record?: { id?: string } | null) => record?.id ?? '';
  // The open form of each record (`new` for a create): its layer closes once it is saved.
  const closers = new Map<string, () => void>();
  // A create's chosen files, attached to the new record after the create.
  const [pending, setPending] = createSignal<Record<string, File[]>>({});
  const attachPending = async (saved: Record<string, unknown> | undefined) => {
    const files = untrack(pending);
    setPending({});
    const id = saved?.id;
    if (typeof id !== 'string' && typeof id !== 'number') return;
    let attached = false;
    for (const [name, list] of Object.entries(files)) {
      for (const file of list) {
        try {
          await pyro.companion.attach(options.resource, String(id), name, file);
          attached = true;
        } catch (error) {
          toast({ decoration: 'danger', title: m('fileFailed', { name: file.name }), message: error instanceof Error ? error.message : m('actionFailed') });
        }
      }
    }
    if (attached) refreshResource(options.resource);
  };
  const forms: FormFamily | null =
    options.fields && Object.keys(options.fields).length > 0
      ? createForm({
          resource: options.resource,
          action: options.action,
          rpc: options.rpc,
          kind: options.kind === 'update' ? 'update' : options.kind === 'create' ? 'create' : 'action',
          fields: options.fields,
          read: options.read,
          version: options.version,
          prediction: options.prediction,
          clone: options.clone,
          draft: options.draft,
          key: options.key,
          name: options.name,
          onDone: (saved, id) => {
            closers.get(id ?? 'new')?.();
            if (options.kind === 'create') void attachPending(saved);
          },
        })
      : null;

  const failed = (result: RpcResult<unknown>) => {
    if (result.success) return;
    toast({
      decoration: 'danger',
      title: m('actionNamedFailed', { action: options.title ?? options.action }),
      message: result.errors.length ? errorMessage(result.errors[0]) : m('actionFailed'),
    });
  };

  const done = () => {
    refreshResource(options.resource);
    invalidateCan(options.resource);
  };

  const openForm = (record: { id?: string } | null | undefined, input: Record<string, unknown>) => {
    if (!forms) return;
    layerCounter += 1;
    const id = layerCounter;
    const form = forms.at(record, input);
    const close = async () => {
      if (options.draft === 'guard' && formOf(form).dirty() && !(await pyro.guard.confirmLeave({ name: options.title ?? '', dirty: () => true }))) return;
      setLayers((list) => list.filter((layer) => layer.id !== id));
      // A recovered form keeps its draft; another one starts again next time.
      if (options.draft !== 'recover') forms.drop(record);
    };
    // A create (and a clone) is done with the id `null`: its key is `new`.
    closers.set(options.kind === 'create' ? 'new' : (record?.id ?? 'new'), () => {
      setLayers((list) => list.filter((layer) => layer.id !== id));
      forms.drop(record);
    });
    const files: LayerFiles | undefined =
      options.attachments?.length && (options.kind === 'create' || options.kind === 'update')
        ? {
            resource: options.resource,
            read: options.read,
            specs: options.attachments,
            recordId: options.kind === 'update' ? (record?.id ?? null) : null,
            pending,
            setPending: (name, chosen) => setPending((all) => ({ ...all, [name]: chosen })),
          }
        : undefined;
    if (options.kind === 'create') setPending({});
    setLayers((list) => [...list, { id, title: options.title ?? options.action, form, render: options.render, open: options.open, close: () => void close(), files }]);
  };

  const run = async (record?: { id?: string } | null, run: RunOptions = {}) => {
    if (run.confirm && !(await askConfirm(run.confirm, options.kind === 'destroy'))) return;
    if (forms) {
      openForm(record, run.input ?? {});
      return;
    }
    const key = keyOf(record);
    if (untrack(running)[key]) return;
    setRunning((current) => ({ ...current, [key]: true }));
    try {
      if (options.kind === 'bulk') {
        const selection = (options.selection?.() ?? { ids: [] }) as BulkSelection;
        const result = await calls.bulk(options.rpc, { selection, readAction: options.readAction ?? null, input: run.input });
        if (!result.success) failed(result);
        else {
          const data = result.data;
          toast({
            decoration: data.errors.length ? 'warning' : 'success',
            message: data.errors.length
              ? m('failedOf', { failed: data.total - data.ok, total: data.total, error: data.errors[0]?.message ?? '' })
              : m('done', { label: options.title ?? options.action }),
          });
          done();
        }
        return;
      }
      // An update or a destroy of a record: optimistic, with its version.
      if ((options.kind === 'update' || options.kind === 'destroy') && record?.id !== undefined && record.id !== null) {
        await runOnRecord(pyro, {
          resource: options.resource,
          rpc: options.rpc,
          kind: options.kind,
          id: String(record.id),
          input: run.input,
          prediction: options.prediction,
          version: options.version,
          read: options.read,
          failed: m('actionNamedFailed', { action: options.title ?? options.action }),
        });
        return;
      }
      const args: { input?: Record<string, unknown>; identity?: unknown; fields?: string[] } = {};
      if (run.input && Object.keys(run.input).length) args.input = run.input;
      if (options.kind === 'update' || options.kind === 'destroy') args.identity = record?.id;
      if (options.kind !== 'destroy') args.fields = ['id'];
      const result = await calls.run(options.rpc, args);
      if (!result.success) failed(result);
      else done();
    } finally {
      setRunning((current) => ({ ...current, [key]: false }));
    }
  };

  return {
    handler: (record, opts) => () => void run(record, opts),
    fromDetail: (id, fromDetail, fixed = {}) => (detail) => {
      const values = (detail ?? {}) as Record<string, unknown>;
      const input: Record<string, unknown> = { ...fixed };
      for (const [name, key] of Object.entries(fromDetail)) input[name] = values[key];
      void run({ id: String(values[id]) }, { input });
    },
    run,
    busy: (record) => running()[keyOf(record)] === true,
    allowed: (record) => {
      if (!options.can) return true;
      const id = options.kind === 'update' || options.kind === 'destroy' ? (record?.id ?? null) : null;
      return canRun(pyro.companion, options.resource, options.action, id) === true;
    },
  };
}

/** Whether the actor may run an action (`:pm-if-can`), without running it. */
export function createCan(options: { resource: string; action: string; kind: ActionOptions['kind'] }): {
  allowed(record?: { id?: string } | null): boolean;
} {
  const pyro = usePyro();
  return {
    allowed: (record) => {
      const id = options.kind === 'update' || options.kind === 'destroy' ? (record?.id ?? null) : null;
      return canRun(pyro.companion, options.resource, options.action, id) === true;
    },
  };
}

