// The live part of the generated components: the channel of each component
// (`pyro_maniac:page:<module>`, PyroManiac.Solid.Channel) that follows the
// resources of its realtime reads (`:pm-realtime`) and of its presence
// (`:pm-presence`), the users on each record, and the users on each page
// (`:pm-presence={:page}`: the view topic of the channel).
//
// A component's channel joins once its setup has run (the reads and the
// presence register in it first), and joins again when a later read needs
// another resource. Two components of the same module (a page and the same
// page in a layer) share it. The channel never pushes a record: a change is
// the resource, the kind and the id, and a read reads the record again
// through RPC (the policies of the read apply).

import { createEffect, createSignal, getOwner, onCleanup, type Accessor, type Setter } from 'solid-js';
import type { Channel, Socket } from 'phoenix';
import type { BulkChange, Change, PresenceUser } from './realtime';
import { englishMessages, type Messages } from './messages';

/** What a part of a component follows on its channel. */
export interface LiveFollower {
  /** The module name of the resource (`"MyApp.Batch"`); none for the page's presence only. */
  resource?: string;
  /** A change of a record of the resource. */
  change?: (change: Change) => void;
  /** A bulk change of the resource (`PyroManiac.Realtime.Bulk`). */
  bulk?: (bulk: BulkChange) => void;
  /** The presence of the users on the records of the resource. */
  presence?: boolean;
  /** The record that the user is on (a record view): its id. */
  on?: () => string | null | undefined;
  /** The edits of the users on records of the resource (a board's moves). */
  edits?: boolean;
  /** The users on the page (the channel's view topic). */
  page?: boolean;
}

let socket: Socket | null | undefined;
let actor: () => string | null = () => null;
let messages: () => Messages = () => englishMessages;

/** The socket, the id of the actor and the messages of the provider (`PyroManiacProvider` sets them). */
export function setLive(options: { socket?: Socket | null; actorId?: () => string | null; messages?: () => Messages }): void {
  socket = options.socket;
  if (options.actorId) actor = options.actorId;
  if (options.messages) messages = options.messages;
}

const RECORD_TOPIC = 'pyro_maniac:presence:record:';

// The users on the records of each resource: the record topic of the
// resource, from any channel that follows it.
const presence = new Map<string, [Accessor<PresenceUser[]>, Setter<PresenceUser[]>]>();

function presenceSignal(resource: string): [Accessor<PresenceUser[]>, Setter<PresenceUser[]>] {
  let signal = presence.get(resource);
  if (!signal) {
    signal = createSignal<PresenceUser[]>([]);
    presence.set(resource, signal);
  }
  return signal;
}

/** Sets the users on the records of a resource (the channel does; tests too). */
export function setRecordPresence(resource: string, users: PresenceUser[]): void {
  presenceSignal(resource)[1](() => users);
}

const PAGE_TOPIC = 'pyro_maniac:presence:page:';

// The users on each page: the view topic of its channel, by the channel's key.
const pages = new Map<string, [Accessor<PresenceUser[]>, Setter<PresenceUser[]>]>();

function pageSignal(key: string): [Accessor<PresenceUser[]>, Setter<PresenceUser[]>] {
  let signal = pages.get(key);
  if (!signal) {
    signal = createSignal<PresenceUser[]>([]);
    pages.set(key, signal);
  }
  return signal;
}

/** Sets the users on a page, by the key of its channel (the channel does; tests too). */
export function setPagePresence(key: string, users: PresenceUser[]): void {
  pageSignal(key)[1](() => users);
}

// Who changed each record last (`<resource>:<id>`), from the change events of
// any channel: an edit conflict, which the failed update reports without a
// name, says who it was. Bounded: the oldest entry goes first.
const changedBy = new Map<string, NonNullable<Change['actor']>>();
const CHANGED_BY_LIMIT = 500;

/** Notes who changed a record (the channel does, on each change; tests too). */
export function noteChange(change: Change): void {
  if (change.id == null) return;
  const key = `${change.resource}:${change.id}`;
  changedBy.delete(key);
  if (!change.actor) return;
  changedBy.set(key, change.actor);
  if (changedBy.size > CHANGED_BY_LIMIT) changedBy.delete(changedBy.keys().next().value!);
}

/** Who changed a record last, as far as the page's channels saw. */
export function lastChangedBy(resource: string, id: string): NonNullable<Change['actor']> | undefined {
  return changedBy.get(`${resource}:${id}`);
}

const EDIT_TOPIC = 'pyro_maniac:presence:edit:';

// The users who edit records of a resource with an action (a board's moves:
// the card and its drop target), by `<resource>:<action>`.
const edits = new Map<string, [Accessor<PresenceUser[]>, Setter<PresenceUser[]>]>();

function editSignal(key: string): [Accessor<PresenceUser[]>, Setter<PresenceUser[]>] {
  let signal = edits.get(key);
  if (!signal) {
    signal = createSignal<PresenceUser[]>([]);
    edits.set(key, signal);
  }
  return signal;
}

/** Sets the users who edit records of a resource with an action (the channel does; tests too). */
export function setEditPresence(resource: string, action: string, users: PresenceUser[]): void {
  editSignal(`${resource}:${action}`)[1](() => users);
}

/** The other users (not the actor) who edit records of a resource with an action. */
export function othersEditing(resource: string, action: string): PresenceUser[] {
  const me = actor();
  return editSignal(`${resource}:${action}`)[0]().filter((user) => user.id !== me);
}

class LiveChannel {
  followers = new Set<LiveFollower>();
  private channel: Channel | null = null;
  private joined = '';
  private scheduled = false;
  private sent = new Map<string, string>();
  private ready = false;

  constructor(
    readonly key: string,
    private readonly drop: () => void,
  ) {}

  add(follower: LiveFollower): () => void {
    this.followers.add(follower);
    this.schedule();
    return () => {
      this.followers.delete(follower);
      this.schedule();
    };
  }

  /** Joins (or joins again) after the setup that registered, in one go. */
  schedule(): void {
    if (this.scheduled) return;
    this.scheduled = true;
    queueMicrotask(() => {
      this.scheduled = false;
      this.sync();
    });
  }

  private sync(): void {
    if (this.followers.size === 0) {
      this.leave();
      this.drop();
      return;
    }
    const resources = [...new Set([...this.followers].flatMap((f) => (f.resource ? [f.resource] : [])))].sort();
    const wantsPresence = [...this.followers].some((f) => f.presence || f.on || f.edits || f.page);
    const key = JSON.stringify([resources, wantsPresence]);
    if (key !== this.joined) this.join(resources, wantsPresence, key);
    else this.views();
  }

  private join(resources: string[], wantsPresence: boolean, key: string): void {
    this.leave();
    this.joined = key;
    if (!socket) return;
    const channel = socket.channel(`pyro_maniac:page:${this.key}`, { resources, presence: wantsPresence });
    this.channel = channel;
    channel.on('change', (change: Change) => {
      noteChange(change);
      for (const f of this.followers) if (f.resource === change.resource) f.change?.(change);
    });
    channel.on('bulk', (bulk: BulkChange) => {
      for (const f of this.followers) if (f.resource === bulk.resource) f.bulk?.(bulk);
    });
    channel.on('presence', (payload: { topic: string; users: PresenceUser[] }) => {
      if (payload.topic.startsWith(RECORD_TOPIC)) setRecordPresence(payload.topic.slice(RECORD_TOPIC.length), payload.users);
      else if (payload.topic.startsWith(EDIT_TOPIC)) editSignal(payload.topic.slice(EDIT_TOPIC.length))[1](() => payload.users);
      else if (payload.topic === PAGE_TOPIC + this.key) setPagePresence(this.key, payload.users);
    });
    channel.join().receive('ok', () => {
      if (this.channel !== channel) return;
      this.ready = true;
      this.sent.clear();
      this.views();
    });
  }

  /**
   * Sends an event, once the channel has joined (a presence step is dropped
   * before); `reply` gets the payload of an `ok` reply.
   */
  push(event: string, payload: object, reply?: (response: Record<string, unknown>) => void): void {
    if (!this.ready) return;
    const push = this.channel?.push(event, payload);
    if (reply) push?.receive('ok', reply);
  }

  private leave(): void {
    if (this.channel) setPagePresence(this.key, []);
    this.channel?.leave();
    this.channel = null;
    this.ready = false;
    this.joined = '';
    this.sent.clear();
  }

  /** Tells the channel the records that the user is on, by resource, when they change. */
  views(): void {
    if (!this.channel) return;
    const on = new Map<string, Set<string>>();
    for (const f of this.followers) {
      if (!f.on || !f.resource) continue;
      const ids = on.get(f.resource) ?? new Set<string>();
      const id = f.on();
      if (id) ids.add(String(id));
      on.set(f.resource, ids);
    }
    for (const resource of new Set([...on.keys(), ...this.sent.keys()])) {
      const ids = [...(on.get(resource) ?? [])].sort();
      const text = JSON.stringify(ids);
      if (this.sent.get(resource) === text) continue;
      if (ids.length) {
        this.channel.push('view:start', { resource, ids });
        this.sent.set(resource, text);
      } else {
        this.channel.push('view:stop', { resource });
        this.sent.delete(resource);
      }
    }
  }
}

const channels = new Map<string, LiveChannel>();

/**
 * Follows a resource on the channel of a component (its module name), until
 * the owner (the component) is gone, or the returned function is called.
 */
export function followLive(key: string, follower: LiveFollower): () => void {
  let channel = channels.get(key);
  if (!channel) {
    channel = new LiveChannel(key, () => channels.delete(key));
    channels.set(key, channel);
  }
  const stop = channel.add(follower);
  if (getOwner()) onCleanup(stop);
  return stop;
}

/**
 * The user edits records of a resource with an action (`edit:start`; `drop`:
 * where the card that the user moves would drop). `locked`: a Card's edit;
 * the server stamps when it started, in its own time, and gives the stamp to
 * `locked`, so that of two who overlap the first keeps editing.
 */
export function editStart(
  key: string,
  resource: string,
  action: string,
  ids: string[],
  drop?: Record<string, unknown> | null,
  locked?: (since: number) => void,
): void {
  const payload = { resource, action, ids, ...(drop ? { drop } : {}), ...(locked ? { lock: true } : {}) };
  const reply = locked
    ? (response: Record<string, unknown>) => {
        if (typeof response.since === 'number') locked(response.since);
      }
    : undefined;
  channels.get(key)?.push('edit:start', payload, reply);
}

/** The user no longer edits records of a resource with an action (`edit:stop`). */
export function editStop(key: string, resource: string, action: string): void {
  channels.get(key)?.push('edit:stop', { resource, action });
}

/** Sends the records that the user is on again (a record of `on` changed). */
function viewsChanged(key: string): void {
  channels.get(key)?.views();
}

/** The setup of `:pm-presence` on a row: the users on the records of `resource`. */
export function followPresence(key: string, resource: string): void {
  followLive(key, { resource, presence: true });
}

/** The setup of `:pm-presence` on the record of a `:pm-get`: the user is on it too. */
export function trackPresence(key: string, resource: string, id: () => string | null | undefined): void {
  followLive(key, { resource, presence: true, on: id });
  if (getOwner()) createEffect(id, () => viewsChanged(key));
}

/** The other users on a record of a resource (not the actor). */
export function othersOn(resource: string, id: string | null | undefined): { id: string; name: string; initials: string }[] {
  if (id === null || id === undefined) return [];
  const me = actor();
  return presenceSignal(resource)[0]()
    .filter((user) => user.id !== me && user.ids.includes(String(id)))
    .map((user) => ({ id: user.id, name: user.name, initials: user.initials }));
}

/** `:pm-presence`: the other users on a record, and the label that names them ("Viewing: Ana, Ben"). */
export function pyroManiacPresence(
  _key: string,
  resource: string,
  id: string | null | undefined,
): { users: { id: string; name: string; initials: string }[]; label: string } {
  const users = othersOn(resource, id);
  return { users, label: messages().m('viewing', { names: users.map((u) => u.name).join(', ') }) };
}

/** `:pm-presence`: whether another user is on the record (an empty stack does not render). */
export function pyroManiacPresent(_key: string, resource: string, id: string | null | undefined): boolean {
  return othersOn(resource, id).length > 0;
}

/** The setup of `:pm-presence={:page}`: the user is on the page (the component's channel), and sees the others. */
export function followPage(key: string): void {
  followLive(key, { page: true });
}

/** The other users on a page (not the actor), by the key of its channel. */
export function othersOnPage(key: string): { id: string; name: string; initials: string }[] {
  const me = actor();
  return pageSignal(key)[0]()
    .filter((user) => user.id !== me)
    .map((user) => ({ id: user.id, name: user.name, initials: user.initials }));
}

/** `:pm-presence={:page}`: the other users on the page, and the label that names them ("Viewing: Ana, Ben"). */
export function pyroManiacPagePresence(key: string): { users: { id: string; name: string; initials: string }[]; label: string } {
  const users = othersOnPage(key);
  return { users, label: messages().m('viewing', { names: users.map((u) => u.name).join(', ') }) };
}

/** `:pm-presence={:page}`: whether another user is on the page (an empty stack does not render). */
export function pyroManiacPagePresent(key: string): boolean {
  return othersOnPage(key).length > 0;
}
