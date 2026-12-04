// The comments on a record, its activity and the user's notifications:
// the runtime of `:comments`, `:activity` and `:notifications`
// (PyroManiac.Template.Ash.Collab). Each reads through the RPC functions of
// its resource with `createRead`, follows its resource on the component's
// channel (a change reads again; the policies of the read apply), and runs
// the actions of its component's events.
//
//   const commentsL4C9 = createComments({ resource, parent: "batchId", rpc, channel, record });
//   <Comments comments={commentsL4C9.items()} people={commentsL4C9.people()} onPost={commentsL4C9.onPost()}
//     onSearch={commentsL4C9.onSearch()} />

import { createMemo, createSignal } from 'solid-js';
import { usePyro } from './context';
import { createRead, refreshResource } from './read';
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
  /** The channel of the component. */
  channel: string;
  /** The id of the record. */
  record: () => string | null | undefined;
}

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
    return item;
  });
}

/**
 * `:comments`: the thread of a record, the people to mention (read on the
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

  const thread = createRead<CommentRecord>({
    action: options.rpc.thread,
    resource: options.resource,
    fields: THREAD_FIELDS,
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

  const items = createMemo(() => commentItems(thread.rows, actor()));

  const done = () => refreshResource(options.resource);

  const run = async (
    name: string,
    args: { input?: Record<string, unknown>; identity?: unknown },
  ) => {
    const result = await pyro.calls.run(name, { ...args, fields: ['id'] });
    if (!failed(m, result)) done();
  };

  return {
    items: () => items(),
    people: () => people().filter((p) => p.id !== actor()),
    busy: () => thread.loading || thread.refreshing,
    onPost:
      () => (detail: { body: string; mentions: string[]; replyTo: string }) => {
        const record = options.record();
        if (!record) return;
        const input: Record<string, unknown> = {
          body: detail.body,
          mentions: detail.mentions,
          [options.parent]: record,
        };
        if (detail.replyTo) input.parentId = detail.replyTo;
        void run(options.rpc.create, { input });
      },
    onEdit: () => (detail: { id: string; body: string; mentions: string[] }) =>
      void run(options.rpc.edit, {
        identity: detail.id,
        input: { body: detail.body, mentions: detail.mentions },
      }),
    onDelete: () => (detail: { id: string }) =>
      void run(options.rpc.delete, { identity: detail.id }),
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

/** `:comments` on a Timeline: the comments of a record as events. */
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

/** A tracked field of a versioned resource: its label, and how its values show (`text(value)`). */
export interface ActivityField {
  label: string;
  /** The kind of `text(value)` (`enum`, `date`, `unit`, ...); `ref` names the field without its value (a `belongs_to` key). */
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

export interface ActivityOptions {
  /** The record's resource: a change of it (realtime, `refreshResource`) reads the versions again. */
  resource: string;
  versions: ActivityVersions | null;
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

/** The text of a version: who ran which action, and what changed (labelled, the values as text). */
export function versionLabel(
  version: VersionRecord,
  changed: { field: string; value?: unknown }[],
  options: Pick<ActivityVersions, 'fields' | 'actions' | 'actor'>,
  m: Messages,
  show: ShowValue,
): string {
  const actor = options.actor ? (version[options.actor.field] as Record<string, unknown> | undefined) : undefined;
  const name = actor?.[options.actor!.label];
  const user = typeof name === 'string' && name !== '' ? name : m.m('someone');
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

/** The activity of a record as the events of a Timeline: its versions and its comments, oldest first. */
export function activityEvents(
  versions: VersionRecord[],
  comments: CommentRecord[],
  options: Pick<ActivityVersions, 'fields' | 'actions' | 'actor' | 'mode'> | null,
  m: Messages,
  show: ShowValue,
): CommentEvent[] {
  const changes = options ? versionChanges(versions, options.mode) : [];
  const events = options
    ? versions.map<CommentEvent>((v, i) => ({
        id: `version-${v.id}`,
        date: v.versionInsertedAt,
        label: versionLabel(v, changes[i], options, m, show),
        decoration: v.versionActionType === 'create' ? 'success' : v.versionActionType === 'destroy' ? 'danger' : 'neutral',
      }))
    : [];
  return [...events, ...commentEvents(comments, m.m)].sort((a, b) => a.date.localeCompare(b.date));
}

/** `:activity` on a Timeline: the versions (AshPaperTrail) and the comments of a record as events. */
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

  const items = createMemo(() => activityEvents(versions?.rows ?? [], comments?.rows ?? [], v, m, show));

  return {
    items: () => items(),
    busy: () => Boolean(versions?.loading || versions?.refreshing || comments?.loading || comments?.refreshing),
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

/** `:notifications`: the user's unread notifications, newest first. */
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

  return {
    items: (): NotificationItem[] =>
      unread.rows.map((n) => ({ id: n.id, text: n.text, at: n.insertedAt })),
    busy: () => unread.loading,
    onRead: () => async (detail: { id: string }) => {
      const record = unread.rows.find((n) => n.id === detail.id);
      const result = await pyro.calls.run(options.rpc.mark_read, {
        identity: detail.id,
        fields: ['id'],
      });
      if (!failed(m, result, 'actionFailed')) done();
      // A file (an export that is ready) downloads; a subject opens its page.
      const url = record ? notificationUrl(record) : null;
      const href = record ? notificationHref(record, options.subjects) : null;
      if (url) window.location.assign(url);
      else if (href) void pyro.go(href);
    },
    onReadAll: () => async () => {
      const result = await pyro.calls.run(options.rpc.mark_all_read, {});
      if (!failed(m, result, 'actionFailed')) done();
    },
  };
}
