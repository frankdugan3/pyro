// The comments on a record, its activity and the user's notifications:
// the runtime of `:pm-comments`, `:pm-activity` and `:pm-notifications`
// (PyroManiac.Template.Ash.Collab). Each reads through the RPC functions of
// its resource with `createRead`, follows its resource on the component's
// channel (a change reads again; the policies of the read apply), and runs
// the actions of its component's events.
//
//   const commentsL4C9 = createComments({ resource, parent: "batchId", rpc, channel, record });
//   <Comments comments={commentsL4C9.items()} people={commentsL4C9.people()} onPost={commentsL4C9.onPost()}
//     onSearch={commentsL4C9.onSearch()} />

import { createMemo, createSignal, getOwner, onCleanup } from 'solid-js';
import { usePyro } from './context';
import { editStart, editStop, followLive, othersEditing } from './live';
import { createRead, refreshResource } from './read';
import { changeRecord } from './optimistic';
import { errorMessage, type RpcResult } from './rpc';
import { toast } from './pyro';
import { englishMessages, messagesOf, type Messages } from './messages';
import { presentText, usePresenter } from './format';

const RELOAD = { reload: true } as const;

/** A comment as the Comments component shows it. */
export interface CommentItem {
  id: string;
  authorName: string;
  authorId?: string;
  body?: string;
  /** The body as sanitized HTML (the server's Markdown). */
  bodyHtml?: string;
  /** The mentioned people, so an edit keeps them. */
  mentioned?: { id: string; name: string }[];
  insertedAt: string;
  edited?: boolean;
  deleted?: boolean;
  mine?: boolean;
  replyTo?: string;
  /** The files of the comment. */
  attachments?: { id: string; name: string; size?: number; contentType?: string; url?: string }[];
}

/**
 * The files of a comment (an AshStorage `has_many_attached` of the comment
 * resource), by the client names of the attachment (`field`, `id`, `url`,
 * `blob`) and of its blob (`name`, `size`, `type`); the attachment's name,
 * which an upload names (`attachment`), and the create's input of the
 * uploaded blob ids (`input`).
 */
export interface CommentAttachments {
  field: string;
  id: string;
  url: string;
  blob: string;
  name: string;
  size: string;
  type: string;
  attachment?: string;
  input?: string;
}

/** A file of the next post, as the Comments component shows it. */
export interface PendingFile {
  id: string;
  name: string;
  size?: number;
  contentType?: string;
  status: 'uploading' | 'ready' | 'failed';
}

/** A file of the next post: its key in the composer, and its blob once uploaded. */
interface Upload extends PendingFile {
  blob: string | null;
}

/** The files of the next post as the component shows them. */
export function pendingFiles(uploads: Upload[]): PendingFile[] {
  return uploads.map((u) => {
    const file: PendingFile = { id: u.id, name: u.name, status: u.status };
    if (u.size !== undefined) file.size = u.size;
    if (u.contentType) file.contentType = u.contentType;
    return file;
  });
}

/** The blobs of the files that a post names (their keys), uploaded. */
export function postedBlobs(uploads: Upload[], keys: string[]): string[] {
  return uploads.flatMap((u) => (keys.includes(u.id) && u.status === 'ready' && u.blob ? [u.blob] : []));
}

interface CommentRecord {
  id: string;
  body?: string;
  bodyHtml?: string;
  mentionedPeople?: { id: string; name: string }[] | null;
  insertedAt: string;
  editedAt?: string;
  deletedAt?: string;
  authorId?: string;
  authorName?: string;
  parentId?: string;
  [attachments: string]: unknown;
}

export interface CommentsOptions {
  /** The comment resource (`"MyApp.Comment"`). */
  resource: string;
  /** The client name of the comment's foreign key to the record (`"batchId"`). */
  parent: string;
  /**
   * The RPC functions of the comment actions; `people` gives the people
   * that a comment may mention whose name contains a query, ignoring case,
   * 10 at a time.
   */
  rpc: {
    thread: string;
    create: string;
    edit: string;
    delete: string;
    people: string;
  };
  /** The files of the comments, when the comment resource has them. */
  attachments?: CommentAttachments | null;
  /** The channel of the component. */
  channel: string;
  /** The id of the record. */
  record: () => string | null | undefined;
}

/** The action whose edit presence says who writes a comment on a record (its `ids`: the record). */
const TYPING_ACTION = 'create';
/** A user who writes says so at most this often. */
const TYPING_EVERY = 2000;
/** A user who stopped writing for this long is no longer typing. */
const TYPING_IDLE = 5000;

const COMMENT_FIELDS = [
  'id',
  'body',
  'insertedAt',
  'editedAt',
  'deletedAt',
  'authorId',
  'authorName',
  'parentId',
];
const THREAD_FIELDS = [...COMMENT_FIELDS, 'bodyHtml', 'mentionedPeople'];

function messages() {
  return usePyro()?.m ?? englishMessages.m;
}

function failed(
  m: ReturnType<typeof messages>,
  result: RpcResult<unknown>,
  title: 'commentFailed' | 'actionFailed' = 'commentFailed',
): boolean {
  if (result.success) return false;
  toast({
    decoration: 'danger',
    title: m(title),
    message: result.errors.length ? errorMessage(result.errors[0]) : '',
  });
  return true;
}

/** The thread of a record as comment items: a reply names the author it answers. */
export function commentItems(
  records: CommentRecord[],
  actorId: string | null,
  attachments: CommentAttachments | null = null,
): CommentItem[] {
  const byId = new Map(records.map((r) => [r.id, r]));
  return records.map((r) => {
    const parent = r.parentId ? byId.get(r.parentId) : undefined;
    const item: CommentItem = {
      id: r.id,
      authorName: r.authorName ?? '',
      insertedAt: r.insertedAt,
    };
    if (r.authorId) item.authorId = r.authorId;
    if (r.deletedAt) item.deleted = true;
    else {
      item.body = r.body ?? '';
      if (r.bodyHtml) item.bodyHtml = r.bodyHtml;
      if (r.mentionedPeople?.length) item.mentioned = r.mentionedPeople;
    }
    if (r.editedAt) item.edited = true;
    if (actorId !== null && r.authorId === actorId) item.mine = true;
    if (r.parentId) item.replyTo = parent?.authorName ?? '';
    const files = attachments && !r.deletedAt ? commentFiles(r[attachments.field], attachments) : [];
    if (files.length) item.attachments = files;
    return item;
  });
}

const text = (value: unknown): string | undefined => (typeof value === 'string' && value !== '' ? value : undefined);

/** The files of a comment as the component shows them: id, name, and the size, type and url that it has. */
function commentFiles(value: unknown, a: CommentAttachments): NonNullable<CommentItem['attachments']> {
  if (!Array.isArray(value)) return [];
  return value.flatMap((entry: unknown) => {
    if (typeof entry !== 'object' || entry === null) return [];
    const file = entry as Record<string, unknown>;
    const blob = (typeof file[a.blob] === 'object' && file[a.blob] !== null ? file[a.blob] : {}) as Record<string, unknown>;
    const id = file[a.id];
    if (typeof id !== 'string') return [];
    const out: NonNullable<CommentItem['attachments']>[number] = { id, name: text(blob[a.name]) ?? id };
    if (typeof blob[a.size] === 'number') out.size = blob[a.size] as number;
    const type = text(blob[a.type]);
    if (type) out.contentType = type;
    const url = text(file[a.url]);
    if (url) out.url = url;
    return [out];
  });
}

/**
 * `:pm-comments`: the thread of a record, the people to mention (read on the
 * server for each `@` query of the composer), and the handlers of the
 * composer.
 */
export function createComments(options: CommentsOptions) {
  const pyro = usePyro();
  const m = messages();
  const actor = () => pyro?.actorId?.() ?? null;
  const filter = () => {
    const id = options.record();
    return id ? { [options.parent]: { eq: id } } : undefined;
  };

  const files = options.attachments ?? null;
  const thread = createRead<CommentRecord>({
    action: options.rpc.thread,
    resource: options.resource,
    fields: files
      ? [...THREAD_FIELDS, { [files.field]: [files.id, files.url, { [files.blob]: [files.name, files.size, files.type] }] }]
      : THREAD_FIELDS,
    filter,
    sort: () => 'insertedAt',
    enabled: () => Boolean(options.record()),
    realtime: RELOAD,
    channel: options.channel,
  });

  // The people of the latest `@` query; an older answer is dropped.
  const [people, setPeople] = createSignal<{ id: string; name: string }[]>(
    [],
  );
  let latest: string | null = null;
  const search = async (query: string | null) => {
    latest = query;
    if (!query) return setPeople([]);
    const result = (await pyro.calls.run(options.rpc.people, {
      input: { query },
      fields: ['id', 'name'],
    })) as RpcResult<{ id: string; name: string }[]>;
    if (latest === query) setPeople(result.success ? result.data : []);
  };

  // The posts that wait for the server (optimistic): each shows at the end
  // of the thread until the thread has it; a failed one goes, with the error.
  const [posting, setPosting] = createSignal<CommentRecord[]>([]);
  let posts = 0;
  const items = createMemo(() => {
    const rows = thread.rows;
    const ids = new Set(rows.map((r) => r.id));
    const waiting = posting().filter((p) => !ids.has(p.id));
    return commentItems(waiting.length ? [...rows, ...waiting] : rows, actor(), files);
  });

  // Who writes a comment on the record: the edit presence of the comment
  // resource's create, on the record's id. The user says so at most every
  // TYPING_EVERY while typing, and stops after TYPING_IDLE or a post.
  followLive(options.channel, { resource: options.resource, edits: true });
  let said = 0;
  let idle: ReturnType<typeof setTimeout> | undefined;
  const stopTyping = () => {
    if (idle !== undefined) clearTimeout(idle);
    idle = undefined;
    if (said === 0) return;
    said = 0;
    editStop(options.channel, options.resource, TYPING_ACTION);
  };
  const typed = () => {
    const record = options.record();
    if (!record) return;
    const now = Date.now();
    if (now - said >= TYPING_EVERY) {
      said = now;
      editStart(options.channel, options.resource, TYPING_ACTION, [String(record)]);
    }
    if (idle !== undefined) clearTimeout(idle);
    idle = setTimeout(stopTyping, TYPING_IDLE);
  };
  if (getOwner()) onCleanup(stopTyping);

  const typing = createMemo(() => {
    const record = options.record();
    if (!record) return undefined;
    const names = othersEditing(options.resource, TYPING_ACTION)
      .filter((user) => user.ids.includes(String(record)))
      .map((user) => user.name);
    if (names.length === 0) return undefined;
    return names.length === 1 ? m('typingOne', { name: names[0] }) : m('typingMany', { names: names.join(', ') });
  });

  const done = () => refreshResource(options.resource);

  const change = async (
    id: string,
    patch: Record<string, unknown>,
    send: (record: Record<string, unknown> | undefined) => Promise<RpcResult<unknown>>,
  ): Promise<boolean> => {
    const result = await changeRecord({ resource: options.resource, id, patch, send });
    if (failed(m, result)) return false;
    done();
    return true;
  };

  // The files of the next post: each uploads at once (the Storage plug's
  // `upload`, a blob that the create attaches by its id), apart from the post.
  const [uploads, setUploads] = createSignal<Upload[]>([]);
  let uploadKey = 0;
  const setUpload = (key: string, change: Partial<Upload>) =>
    setUploads((list) => list.map((u) => (u.id === key ? { ...u, ...change } : u)));
  // A file removed before the post: its blob is purged (only its uploader
  // may). A failure leaves it to the app's purge of unattached uploads.
  const discard = (blob: string) => {
    if (!files?.attachment) return;
    pyro.companion.discard(options.resource, files.attachment, blob).catch(() => undefined);
  };
  const upload = async (file: File) => {
    if (!files?.attachment) return;
    const key = `upload-${++uploadKey}`;
    const entry: Upload = { id: key, name: file.name, size: file.size, status: 'uploading', blob: null };
    if (file.type) entry.contentType = file.type;
    setUploads((list) => [...list, entry]);
    try {
      const stored = await pyro.companion.upload(options.resource, files.attachment, file);
      // Removed while it uploaded: it goes at once.
      if (!uploads().some((u) => u.id === key)) return discard(stored.id);
      setUpload(key, { status: 'ready', blob: stored.id });
    } catch (error) {
      setUpload(key, { status: 'failed' });
      toast({
        decoration: 'danger',
        title: m('fileNotUploaded', { name: file.name }),
        message: error instanceof Error ? error.message : '',
      });
    }
  };

  return {
    items: () => items(),
    people: () => people().filter((p) => p.id !== actor()),
    /** "Ana is typing…": the others who write a comment on the record. */
    typing: () => typing(),
    busy: () => thread.loading || thread.refreshing,
    /** The files of the next post, uploading, uploaded or failed. */
    pendingFiles: () => pendingFiles(uploads()),
    /** The input of the composer: the user writes. */
    onInput: () => () => typed(),
    onPost:
      () => (detail: { body: string; mentions: string[]; replyTo: string; files?: string[] }) => {
        stopTyping();
        const record = options.record();
        if (!record) return;
        const keys = detail.files ?? [];
        const blobs = postedBlobs(uploads(), keys);
        const input: Record<string, unknown> = {
          body: detail.body,
          mentions: detail.mentions,
          [options.parent]: record,
        };
        if (detail.replyTo) input.parentId = detail.replyTo;
        if (files?.input && blobs.length) input[files.input] = blobs;
        const key = `pyro-post-${++posts}`;
        const author = pyro?.actor?.() ?? null;
        const shown: CommentRecord = { id: key, body: detail.body, insertedAt: new Date().toISOString() };
        if (actor()) shown.authorId = actor() as string;
        if (typeof author?.name === 'string') shown.authorName = author.name;
        if (detail.replyTo) shown.parentId = detail.replyTo;
        setPosting((list) => [...list, shown]);
        void pyro.calls.run<{ id: string }>(options.rpc.create, { input, fields: ['id'] }).then(
          (result) => {
            if (!result.success) {
              failed(m, result);
              setPosting((list) => list.filter((p) => p.id !== key));
              return;
            }
            // The post shows until the thread has it, by its id.
            const id = result.data?.id;
            setPosting((list) => (id ? list.map((p) => (p.id === key ? { ...p, id } : p)) : list.filter((p) => p.id !== key)));
            // The files went with the comment; a failed post keeps them for the next.
            setUploads((list) => list.filter((u) => !keys.includes(u.id)));
            done();
          },
          () => {
            setPosting((list) => list.filter((p) => p.id !== key));
            toast({ decoration: 'danger', title: m('commentFailed'), message: '' });
          },
        );
      },
    onAttach: () => (detail: { files: File[] }) => {
      for (const file of detail.files) void upload(file);
    },
    /** The user removed a file of the next post: an uploaded blob is purged. */
    onRemoveFile: () => (detail: { id: string }) => {
      const removed = uploads().find((u) => u.id === detail.id);
      setUploads((list) => list.filter((u) => u.id !== detail.id));
      if (removed?.blob) discard(removed.blob);
    },
    // An edit and a delete show at once (optimistic), until the answer.
    onEdit: () => (detail: { id: string; body: string; mentions: string[] }) =>
      void change(detail.id, { body: detail.body, bodyHtml: undefined, editedAt: new Date().toISOString() }, () =>
        pyro.calls.run(options.rpc.edit, {
          identity: detail.id,
          input: { body: detail.body, mentions: detail.mentions },
          fields: ['id', 'body', 'bodyHtml', 'editedAt', 'mentionedPeople'],
        }),
      ),
    onDelete: () => (detail: { id: string }) =>
      void change(detail.id, { deletedAt: new Date().toISOString() }, () =>
        pyro.calls.run(options.rpc.delete, { identity: detail.id, fields: ['id', 'deletedAt'] }),
      ),
    onSearch: () => (detail: { query: string }) =>
      void search(detail.query.trim() || null),
  };
}

/** An event of a Timeline. */
export interface CommentEvent {
  id: string;
  date: string;
  label: string;
  decoration?: 'neutral' | 'info' | 'success' | 'warning' | 'danger';
}

export interface CommentEventsOptions {
  /** The comment resource (`"MyApp.Comment"`). */
  resource: string;
  /** The client name of the comment's foreign key to the record (`"batchId"`). */
  parent: string;
  /** The RPC function of the comment resource's `thread`. */
  rpc: string;
  channel: string;
  record: () => string | null | undefined;
}

const excerpt = (text: string) =>
  text.length > 80 ? `${text.slice(0, 79)}…` : text;

/** The comments of a record as the events of a Timeline, oldest first. */
export function commentEvents(
  records: CommentRecord[],
  m: ReturnType<typeof messages>,
): CommentEvent[] {
  return records
    .map<CommentEvent>((c) => ({
      id: c.id,
      date: c.insertedAt,
      label: c.deletedAt
        ? m('commentDeleted', { user: c.authorName ?? m('someone') })
        : m('commented', {
            user: c.authorName ?? m('someone'),
            text: excerpt((c.body ?? '').replace(/\s+/g, ' ').trim()),
          }),
      decoration: 'info',
    }))
    .sort((a, b) => a.date.localeCompare(b.date));
}

/** `:pm-comments` on a Timeline: the comments of a record as events. */
export function createCommentEvents(options: CommentEventsOptions) {
  const m = messages();

  const comments = createRead<CommentRecord>({
    action: options.rpc,
    resource: options.resource,
    fields: COMMENT_FIELDS,
    filter: () => {
      const id = options.record();
      return id ? { [options.parent]: { eq: id } } : undefined;
    },
    sort: () => 'insertedAt',
    enabled: () => Boolean(options.record()),
    realtime: RELOAD,
    channel: options.channel,
  });

  const items = createMemo(() => commentEvents(comments.rows, m));

  return {
    items: () => items(),
    busy: () => comments.loading || comments.refreshing,
  };
}

/** A tracked field of a versioned resource: its label, and how its values show (`pm_text(value)`). */
export interface ActivityField {
  label: string;
  /** The kind of `pm_text(value)` (`enum`, `date`, `unit`, ...); `ref` names the field without its value (a `belongs_to` key). */
  kind: string;
  labels: string[];
}

/** The versions of a record (AshPaperTrail), as `PyroManiac.Template.Ash.Collab` describes them. */
export interface ActivityVersions {
  /** The version resource (`"MyApp.Batch.Version"`). */
  resource: string;
  /** The RPC function of its read. */
  rpc: string;
  /** The client name of the version's source id (`"versionSourceId"`). */
  source: string;
  /** Whether a version stores its action's name (`store_action_name?`). */
  named: boolean;
  /** The `change_tracking_mode`: `snapshot`, `changes_only`, `full_diff` or `previous_values`. */
  mode: string;
  /** The relationship to the actor and the field that names them, or null. */
  actor: { field: string; label: string } | null;
  /** The tracked fields by their name in `changes` (`brew_date`). */
  fields: Record<string, ActivityField>;
  /** The labels of the actions by name. */
  actions: Record<string, string>;
}

/** An attachment of a record (AshStorage), by the client names of the attachment and of its blob. */
export interface ActivityFile {
  /** The attachment on the record (`photos`). */
  field: string;
  id: string;
  /** The attachment's `inserted_at`. */
  at: string;
  blob: string;
  /** The blob's file name. */
  name: string;
  /** The blob's metadata: its mark (`pyro_maniac_uploader`) is the id of who uploaded it. */
  metadata?: string;
}

/**
 * Who uploaded the files: the app's actor resource, read by the ids of the
 * marks through its RPC read (`rpc`), with the field that names them.
 */
export interface ActivityUploader {
  /** The key of the mark in the blob's metadata, as stored and as the client may format it. */
  keys: string[];
  rpc: string;
  id: string;
  label: string;
}

/** The files of a record, read through the read of its resource (`rpc`), by its `id`. */
export interface ActivityFiles {
  rpc: string;
  id: string;
  files: ActivityFile[];
  /** Null: the files show without who attached them. */
  uploader?: ActivityUploader | null;
}

/** A file attached to a record. */
export interface FileRecord {
  id: string;
  date: string;
  name: string;
  /** The id of who uploaded it (the blob's mark), if it has one. */
  uploader?: string;
}

export interface ActivityOptions {
  /** The record's resource: a change of it (realtime, `refreshResource`) reads the versions and the files again. */
  resource: string;
  versions: ActivityVersions | null;
  files?: ActivityFiles | null;
  comments: { resource: string; parent: string; rpc: string } | null;
  channel: string;
  record: () => string | null | undefined;
}

/** A version as read. */
export interface VersionRecord {
  id: string;
  versionActionType?: string;
  versionActionName?: string;
  versionInsertedAt: string;
  changes?: Record<string, unknown> | null;
  [actor: string]: unknown;
}

/** How the events of an activity show a value: `presentText` of the page's presenter. */
export type ShowValue = (value: unknown, field: ActivityField) => string;

const snake = (key: string) => key.replace(/[A-Z]/g, (c) => `_${c.toLowerCase()}`);

const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/**
 * The changed fields of each version, by the change tracking mode: the
 * new values (`changes_only`; `full_diff`'s `to`; a `snapshot`'s fields
 * that differ from the version before), or only the fields
 * (`previous_values`, which keeps the old values).
 */
export function versionChanges(
  versions: VersionRecord[],
  mode: string,
): { field: string; value?: unknown }[][] {
  let before: Record<string, unknown> | null = null;
  return versions.map((version) => {
    const changes = version.changes ?? {};
    const out: { field: string; value?: unknown }[] = [];
    for (const [key, value] of Object.entries(changes)) {
      const field = snake(key);
      if (mode === 'previous_values') out.push({ field });
      else if (mode === 'full_diff') {
        if (value && typeof value === 'object' && 'to' in value) out.push({ field, value: (value as { to: unknown }).to });
      } else if (mode === 'snapshot') {
        if (before && !same(before[key], value)) out.push({ field, value });
      } else out.push({ field, value });
    }
    before = changes;
    return out;
  });
}

/** The name of the actor of a version, or undefined. */
function versionUser(version: VersionRecord, actor: ActivityVersions['actor']): string | undefined {
  if (!actor) return undefined;
  const record = version[actor.field] as Record<string, unknown> | null | undefined;
  const name = record?.[actor.label];
  return typeof name === 'string' && name !== '' ? name : undefined;
}

/** The text of a version: who ran which action, and what changed (labelled, the values as text). */
export function versionLabel(
  version: VersionRecord,
  changed: { field: string; value?: unknown }[],
  options: Pick<ActivityVersions, 'fields' | 'actions' | 'actor'>,
  m: Messages,
  show: ShowValue,
): string {
  const user = versionUser(version, options.actor) ?? m.m('someone');
  const type = version.versionActionType;
  if (type === 'create') return m.m('versionCreated', { user });
  if (type === 'destroy') return m.m('versionDeleted', { user });

  const changes = changed
    .filter((c) => options.fields[c.field])
    .map((c) => {
      const field = options.fields[c.field];
      const label = m.t(field.label);
      if (field.kind === 'ref' || !('value' in c)) return label;
      if (c.value === null || c.value === undefined || c.value === '') return m.m('changeCleared', { field: label });
      return m.m('changeTo', { field: label, value: excerpt(show(c.value, field).replace(/\s+/g, ' ').trim()) });
    })
    .join(', ');

  const action = version.versionActionName;
  if (action && action !== 'update' && options.actions[action]) {
    const label = m.t(options.actions[action]);
    return changes ? m.m('versionRan', { user, action: label, changes }) : m.m('versionRanAlone', { user, action: label });
  }
  return changes ? m.m('versionChanged', { user, changes }) : m.m('versionUpdated', { user });
}

/** The mark of a blob's metadata under one of `keys`: the id of who uploaded it, or undefined. */
function uploaderOf(metadata: unknown, keys: string[]): string | undefined {
  if (typeof metadata !== 'object' || metadata === null) return undefined;
  for (const key of keys) {
    const id = (metadata as Record<string, unknown>)[key];
    if (typeof id === 'string' && id !== '') return id;
  }
  return undefined;
}

/**
 * The files of a record as read (its attachments, each with its blob),
 * oldest first; each with who uploaded it when its blob has the mark
 * under one of `keys`.
 */
export function recordFiles(
  record: Record<string, unknown> | undefined,
  files: ActivityFile[],
  keys: string[] = [],
): FileRecord[] {
  if (!record) return [];
  return files
    .flatMap((f) => {
      const value = record[f.field];
      const list = Array.isArray(value) ? value : value ? [value] : [];
      return list.flatMap((entry: unknown) => {
        if (typeof entry !== 'object' || entry === null) return [];
        const file = entry as Record<string, unknown>;
        const blob = (typeof file[f.blob] === 'object' && file[f.blob] !== null ? file[f.blob] : {}) as Record<string, unknown>;
        const id = file[f.id];
        const date = file[f.at];
        if (typeof id !== 'string' || typeof date !== 'string') return [];
        const out: FileRecord = { id, date, name: text(blob[f.name]) ?? id };
        const uploader = f.metadata ? uploaderOf(blob[f.metadata], keys) : undefined;
        if (uploader) out.uploader = uploader;
        return [out];
      });
    })
    .sort((a, b) => a.date.localeCompare(b.date));
}

/** The ids of who uploaded the files, once each. */
export function fileUploaders(files: FileRecord[]): string[] {
  return [...new Set(files.flatMap((f) => (f.uploader ? [f.uploader] : [])))].sort();
}

/**
 * The activity of a record as the events of a Timeline, oldest first: its
 * versions, its files ("Ana attached recipe.pdf": `names` of who uploaded
 * it, the blob's mark; without a name, "recipe.pdf attached") and its
 * comments.
 */
export function activityEvents(
  versions: VersionRecord[],
  comments: CommentRecord[],
  options: Pick<ActivityVersions, 'fields' | 'actions' | 'actor' | 'mode'> | null,
  m: Messages,
  show: ShowValue,
  files: FileRecord[] = [],
  names: Record<string, string> = {},
): CommentEvent[] {
  const fileEvents = files.map<CommentEvent>((f) => {
    const user = f.uploader ? names[f.uploader] : undefined;
    return {
      id: `file-${f.id}`,
      date: f.date,
      label: user ? m.m('fileAttached', { user, name: f.name }) : m.m('fileAttachedAlone', { name: f.name }),
      decoration: 'neutral',
    };
  });
  const changes = options ? versionChanges(versions, options.mode) : [];
  const events = options
    ? versions.map<CommentEvent>((v, i) => ({
        id: `version-${v.id}`,
        date: v.versionInsertedAt,
        label: versionLabel(v, changes[i], options, m, show),
        decoration: v.versionActionType === 'create' ? 'success' : v.versionActionType === 'destroy' ? 'danger' : 'neutral',
      }))
    : [];
  return [...events, ...fileEvents, ...commentEvents(comments, m.m)].sort((a, b) => a.date.localeCompare(b.date));
}

/** `:pm-activity` on a Timeline: the versions (AshPaperTrail), the files (AshStorage) and the comments of a record as events. */
export function createActivity(options: ActivityOptions) {
  const pyro = usePyro();
  const m = pyro ? messagesOf((msgid, values) => pyro.t(msgid, values)) : englishMessages;
  const presenter = usePresenter();
  const show: ShowValue = (value, field) => presentText(presenter, m.t, value, field.kind, field.labels);
  const enabled = () => Boolean(options.record());
  const v = options.versions;

  const versions = v
    ? createRead<VersionRecord>({
        action: v.rpc,
        // The record's resource: its changes make the versions.
        resource: options.resource,
        fields: [
          'id',
          'versionActionType',
          ...(v.named ? ['versionActionName'] : []),
          'versionInsertedAt',
          'changes',
          ...(v.actor ? [{ [v.actor.field]: [v.actor.label] }] : []),
        ],
        filter: () => {
          const id = options.record();
          return id ? { [v.source]: { eq: id } } : undefined;
        },
        sort: () => 'versionInsertedAt',
        enabled,
        realtime: RELOAD,
        channel: options.channel,
      })
    : null;

  const c = options.comments;
  const comments = c
    ? createRead<CommentRecord>({
        action: c.rpc,
        resource: c.resource,
        fields: COMMENT_FIELDS,
        filter: () => {
          const id = options.record();
          return id ? { [c.parent]: { eq: id } } : undefined;
        },
        sort: () => 'insertedAt',
        enabled,
        realtime: RELOAD,
        channel: options.channel,
      })
    : null;

  const f = options.files ?? null;
  const u = f?.uploader ?? null;
  const record = f
    ? createRead<Record<string, unknown> & { id: string }>({
        action: f.rpc,
        resource: options.resource,
        fields: [
          f.id,
          ...f.files.map((file) => ({
            [file.field]: [file.id, file.at, { [file.blob]: [file.name, ...(u && file.metadata ? [file.metadata] : [])] }],
          })),
        ],
        filter: () => {
          const id = options.record();
          return id ? { [f.id]: { eq: id } } : undefined;
        },
        enabled,
        realtime: RELOAD,
        channel: options.channel,
      })
    : null;

  const files = createMemo(() => (f ? recordFiles(record?.rows[0], f.files, u?.keys ?? []) : []));

  // Who uploaded the files: the app's actor resource, by the ids of the marks.
  // As text: the same ids do not read again.
  const uploaders = createMemo(() => fileUploaders(files()).join(','));
  const people = u
    ? createRead<Record<string, unknown>>({
        action: u.rpc,
        fields: [u.id, u.label],
        filter: () => (uploaders() ? { [u.id]: { in: uploaders().split(',') } } : undefined),
        enabled: () => uploaders() !== '',
      })
    : null;
  const names = createMemo(() => {
    const out: Record<string, string> = {};
    if (!u) return out;
    for (const person of people?.rows ?? []) {
      const id = person[u.id];
      const name = text(person[u.label]);
      if (typeof id === 'string' && name) out[id] = name;
    }
    return out;
  });

  const items = createMemo(() =>
    activityEvents(versions?.rows ?? [], comments?.rows ?? [], v, m, show, files(), names()),
  );

  return {
    items: () => items(),
    busy: () =>
      Boolean(
        versions?.loading ||
          versions?.refreshing ||
          record?.loading ||
          record?.refreshing ||
          comments?.loading ||
          comments?.refreshing,
      ),
  };
}

/** A notification as the Notifications component shows it. */
export interface NotificationItem {
  id: string;
  text: string;
  at: string;
}

export interface NotificationsOptions {
  resource: string;
  rpc: { unread: string; mark_read: string; mark_all_read: string };
  /** The subjects that open a page: the foreign key and the page's route (`/batches/:id`). */
  subjects: { field: string; route: string }[];
  channel: string;
}

/** The page of a notification's subject: the first route whose subject it has. */
export function notificationHref(
  record: Record<string, unknown>,
  subjects: NotificationsOptions['subjects'],
): string | null {
  for (const subject of subjects) {
    const id = record[subject.field];
    if (typeof id === 'string' && id !== '')
      return subject.route.replace(/:[a-z_][a-z0-9_]*/, encodeURIComponent(id));
  }
  return null;
}

/** The file of a notification (its values' `url`: an export's download, `PyroManiac.Exports`), or null. */
export function notificationUrl(
  record: Record<string, unknown>,
): string | null {
  const values = record.values as Record<string, unknown> | null | undefined;
  const url = values?.url;
  return typeof url === 'string' && url.startsWith('/') ? url : null;
}

/** `:pm-notifications`: the user's unread notifications, newest first. */
export function createNotifications(options: NotificationsOptions) {
  const pyro = usePyro();
  const m = messages();

  const unread = createRead<
    Record<string, unknown> & { id: string; text: string; insertedAt: string }
  >({
    action: options.rpc.unread,
    resource: options.resource,
    fields: [
      'id',
      'text',
      'values',
      'insertedAt',
      ...options.subjects.map((s) => s.field),
    ],
    enabled: () => Boolean(pyro?.actorId?.()),
    realtime: RELOAD,
    channel: options.channel,
  });

  const done = () => refreshResource(options.resource);
  // The notifications that Mark all read hides until the server answers.
  const [hidden, setHidden] = createSignal<string[]>([]);

  return {
    items: (): NotificationItem[] =>
      unread.rows.filter((n) => !hidden().includes(n.id)).map((n) => ({ id: n.id, text: n.text, at: n.insertedAt })),
    busy: () => unread.loading,
    // A notification read goes from the list at once (optimistic), and comes
    // back, with the error, when the action fails.
    onRead: () => async (detail: { id: string }) => {
      const record = unread.rows.find((n) => n.id === detail.id);
      const result = await changeRecord({
        resource: options.resource,
        id: detail.id,
        remove: true,
        send: () => pyro.calls.run(options.rpc.mark_read, { identity: detail.id, fields: ['id'] }),
      });
      if (!failed(m, result, 'actionFailed')) done();
      // A file (an export that is ready) downloads; a subject opens its page.
      const url = record ? notificationUrl(record) : null;
      const href = record ? notificationHref(record, options.subjects) : null;
      if (url) window.location.assign(url);
      else if (href) void pyro.go(href);
    },
    onReadAll: () => async () => {
      const ids = unread.rows.map((n) => n.id);
      setHidden((list) => [...list, ...ids]);
      const result = await pyro.calls.run(options.rpc.mark_all_read, {}).catch((error: unknown) => ({
        success: false as const,
        errors: [{ type: 'network', message: error instanceof Error ? error.message : '', fields: [], path: [] }],
      }));
      if (failed(m, result, 'actionFailed')) setHidden((list) => list.filter((id) => !ids.includes(id)));
      else done();
    },
  };
}
