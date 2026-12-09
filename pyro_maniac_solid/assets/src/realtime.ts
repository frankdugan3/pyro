// The channel of a page (PyroManiac.Solid.Channel): the realtime changes of
// the resources that the page joins, and the presence. The page key only
// names the topic (the presence of the page).

import { Socket, type Channel } from 'phoenix';
import type { UserSummary } from './components';

/** A record of a resource of the page changed (every notification). */
export interface Change {
  /** The module name of the resource (`"Brewery.Production.Batch"`). */
  resource: string;
  type: 'create' | 'update' | 'destroy' | string | null;
  id: string | null;
  /** Who made the change, when the action had an actor. */
  actor?: { id: string; name: string; initials: string } | null;
  /** A board (`PyroManiac.KanBan`): the name of the action of the change. */
  actionName?: string;
  /** A board: the lane value of the record after the change. */
  lane?: unknown;
  /** A board, an update: the lane value of the record before the change. */
  previousLane?: unknown;
  /** A board: the rank of the record after the change. */
  rank?: string | null;
}

export interface BulkChange {
  resource: string;
  event: string | null;
  type: string | null;
}

/**
 * Where a user would drop what they move: a card of a board (its `lane`,
 * `target`, `position` and `row`), a lane (`target` and `position`, no
 * `lane`), or an item of a time axis (its new `start` and `end`).
 */
export interface RemoteDrop {
  lane?: string | null;
  target?: string | null;
  position?: 'before' | 'after' | 'last' | null;
  /** The row of the lane (a board's swimlanes). */
  row?: string | null;
  start?: string | null;
  end?: string | null;
}

export interface PresenceUser extends UserSummary {
  /** The ids of the records that the user edits (an edit topic). */
  ids: string[];
  /** The move of a card, a lane or an item: its drop target now, when it is over one. */
  drop?: RemoteDrop | null;
  /** The edit of a Card: when it started (milliseconds since the epoch). */
  since?: number | null;
}

export interface PageChannel {
  onChange(handler: (change: Change) => void): () => void;
  onBulk(handler: (bulk: BulkChange) => void): () => void;
  onPresence(handler: (topic: string, users: PresenceUser[]) => void): () => void;
  /** The user edits records (`drop`: the drop target of a card that the user moves). */
  editStart(resource: string, action: string, ids: string[], drop?: RemoteDrop | null): void;
  editStop(resource: string, action: string): void;
  leave(): void;
}

/**
 * A shared socket: one connection for the pages of the app. The CSRF token
 * of the page (`<meta name="csrf-token">`) is a param: Phoenix needs it to
 * give the session to the socket (`connect_info: [session: ...]`).
 */
export function createSocket(path: string, params?: () => Record<string, unknown>): Socket {
  const token = typeof document !== "undefined" ? document.querySelector<HTMLMetaElement>("meta[name=\"csrf-token\"]")?.content : null;
  const socket = new Socket(path, { params: () => ({ ...(token ? { _csrf_token: token } : {}), ...(params?.() ?? {}) }) });
  socket.connect();
  return socket;
}

export interface JoinOptions {
  /** The module names of the resources whose changes the page gets. */
  resources: string[];
  /** Track the presence of the user on the page. */
  presence?: boolean;
}

/** Joins the channel of a page (`pyro_maniac:page:<key>`, any key of the page). */
export function joinPage(socket: Socket, page: string, options: JoinOptions): PageChannel {
  const payload: Record<string, unknown> = { resources: options.resources };
  if (options.presence !== undefined) payload.presence = options.presence;
  const channel: Channel = socket.channel(`pyro_maniac:page:${page}`, payload);
  const changes = new Set<(change: Change) => void>();
  const bulks = new Set<(bulk: BulkChange) => void>();
  const presences = new Set<(topic: string, users: PresenceUser[]) => void>();
  const last = new Map<string, PresenceUser[]>();

  channel.on('change', (payload: Change) => changes.forEach((handler) => handler(payload)));
  channel.on('bulk', (payload: BulkChange) => bulks.forEach((handler) => handler(payload)));
  channel.on('presence', (payload: { topic: string; users: PresenceUser[] }) => {
    last.set(payload.topic, payload.users);
    presences.forEach((handler) => handler(payload.topic, payload.users));
  });
  channel.join();

  const subscribe = <T>(set: Set<T>, handler: T) => {
    set.add(handler);
    return () => set.delete(handler);
  };

  return {
    onChange: (handler) => subscribe(changes, handler),
    onBulk: (handler) => subscribe(bulks, handler),
    onPresence: (handler) => {
      last.forEach((users, topic) => handler(topic, users));
      return subscribe(presences, handler);
    },
    editStart: (resource, action, ids, drop) => channel.push('edit:start', { resource, action, ids, ...(drop ? { drop } : {}) }),
    editStop: (resource, action) => channel.push('edit:stop', { resource, action }),
    leave: () => channel.leave(),
  };
}

/** A channel that does nothing, without a socket. */
export const noChannel: PageChannel = {
  onChange: () => () => {},
  onBulk: () => () => {},
  onPresence: () => () => {},
  editStart: () => {},
  editStop: () => {},
  leave: () => {},
};
