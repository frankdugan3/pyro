// The companion endpoints of the server (PyroManiac.Solid.Plug): what only
// the server knows, for the actor of the request. A resource is its module
// name (`"Brewery.Production.Batch"`).

export interface ChipData {
  id: number;
  label: string;
  kind: 'predicate' | 'group' | 'search' | string;
  path: string[] | null;
  operator: string | null;
  value: unknown;
  valueLabel: string | null;
  filter: Record<string, unknown> | null;
}

/** A check of `can`: an action of the resource, on a record (`id`) or not. */
export interface CanCheck {
  action: string;
  id?: string | null;
}

/** The answers of `can`, keyed `"<action>"` (no id) or `"<action>:<id>"`. */
export type CanResult = Record<string, boolean>;

/** The key of a check in a `CanResult`. */
export function canKey(check: CanCheck): string {
  return check.id === null || check.id === undefined ? check.action : `${check.action}:${check.id}`;
}

export interface LaneData {
  value: unknown;
  label: string;
  decoration: string | null;
  /** The limit of cards of the lane (a work-in-progress limit), or none. */
  limit?: number | null;
  can: { update: boolean; destroy: boolean; move: boolean } | null;
}

export interface OptionData {
  label: string;
  value: unknown;
}

/** A file that `upload` stored: its blob's id, and its name, size and type. */
export interface UploadedFile {
  id: string;
  name: string;
  size: number | null;
  content_type: string | null;
}

export class CompanionError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}

export class Companion {
  constructor(
    private base: string,
    private headers: () => Record<string, string>,
    private storage: string = `${base}/storage`,
  ) {}

  private async post<T>(path: string, body: Record<string, unknown>): Promise<T> {
    const response = await fetch(`${this.base}/${path}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', accept: 'application/json', ...this.headers() },
      credentials: 'same-origin',
      body: JSON.stringify(body),
    });
    const data = await response.json().catch(() => ({ error: response.statusText }));
    if (!response.ok) throw new CompanionError(response.status, data?.error ?? response.statusText);
    return data as T;
  }

  /** Whether the actor can run actions of a resource (on records). */
  can(resource: string, checks: CanCheck[]) {
    if (checks.length === 0) return Promise.resolve({} as CanResult);
    return this.post<CanResult>('can', { resource, checks: checks.map((check) => ({ action: check.action, id: check.id ?? null })) });
  }

  /** The chips of a filter of a read action of a resource. */
  chips(resource: string, action: string, filter: unknown) {
    return this.post<{ chips: ChipData[] }>('chips', { resource, action, filter });
  }

  nav(navigation: string) {
    return this.post<{ items: string[]; commands: string[] }>('nav', { navigation });
  }

  /** Whether the actor may open the page of a route (`/batches/:id`): its `authorize_with` and its items' authorizers. */
  page(route: string) {
    return this.post<{ allowed: boolean }>('page', { route });
  }

  /** The numbers of the count badges of a navigation, by item name. */
  navCounts(navigation: string) {
    return this.post<{ counts: Record<string, number> }>('nav_counts', { navigation });
  }

  /** The lanes of a board (`PyroManiac.KanBan`) of a resource, in a scope. */
  lanes(resource: string, scope?: Record<string, unknown> | null) {
    return this.post<{ lanes: LaneData[]; canCreate: boolean }>('lanes', { resource, scope: scope ?? null });
  }

  /** The options of a filter combobox on a `belongs_to` foreign key `field` of a resource. */
  options(resource: string, field: string, body: { text?: string; values?: unknown[] } = {}) {
    return this.post<OptionData[]>('options', { resource, field, ...body });
  }

  /** What the actor can do with filter presets (`resource`: the storage resource of the presets). */
  presets(resource: string, ids: string[]) {
    if (ids.length === 0) return Promise.resolve({} as Record<string, { update: boolean; destroy: boolean }>);
    return this.post<Record<string, { update: boolean; destroy: boolean }>>('presets', { resource, ids });
  }

  /** Uploads a file to an attachment of a record: `PyroManiac.Storage.Plug` (multipart). */
  async attach(resource: string, id: string, attachment: string, file: File): Promise<{ ok: true }> {
    const body = new FormData();
    body.set('resource', resource);
    body.set('id', id);
    body.set('attachment', attachment);
    body.set('file', file, file.name);
    const response = await fetch(`${this.storage}/attach`, { method: 'POST', headers: { accept: 'application/json', ...this.headers() }, credentials: 'same-origin', body });
    const data = await response.json().catch(() => ({ error: response.statusText }));
    if (!response.ok) throw new CompanionError(response.status, data?.error ?? response.statusText);
    return data;
  }

  /** Detaches a file (by its blob) from an attachment of a record: `PyroManiac.Storage.Plug`. */
  async detach(resource: string, id: string, attachment: string, blobId: string): Promise<{ ok: true }> {
    const body = new FormData();
    body.set('resource', resource);
    body.set('id', id);
    body.set('attachment', attachment);
    body.set('blob_id', blobId);
    const response = await fetch(`${this.storage}/detach`, { method: 'POST', headers: { accept: 'application/json', ...this.headers() }, credentials: 'same-origin', body });
    const data = await response.json().catch(() => ({ error: response.statusText }));
    if (!response.ok) throw new CompanionError(response.status, data?.error ?? response.statusText);
    return data;
  }

  /**
   * Uploads a file for a record that does not exist yet (a comment being
   * written): `PyroManiac.Storage.Plug`'s `upload` keeps it as a blob of the
   * attachment, which the record's create attaches by its `id`.
   */
  async upload(resource: string, attachment: string, file: File): Promise<UploadedFile> {
    const body = new FormData();
    body.set('resource', resource);
    body.set('attachment', attachment);
    body.set('file', file, file.name);
    const response = await fetch(`${this.storage}/upload`, { method: 'POST', headers: { accept: 'application/json', ...this.headers() }, credentials: 'same-origin', body });
    const data = await response.json().catch(() => ({ error: response.statusText }));
    if (!response.ok) throw new CompanionError(response.status, data?.error ?? response.statusText);
    return data;
  }

  /**
   * Purges a file that `upload` stored and no record has (the user removed
   * it before posting): `PyroManiac.Storage.Plug`'s `discard`, only for who
   * uploaded it.
   */
  async discard(resource: string, attachment: string, blobId: string): Promise<{ ok: true }> {
    const body = new FormData();
    body.set('resource', resource);
    body.set('attachment', attachment);
    body.set('blob_id', blobId);
    const response = await fetch(`${this.storage}/discard`, { method: 'POST', headers: { accept: 'application/json', ...this.headers() }, credentials: 'same-origin', body });
    const data = await response.json().catch(() => ({ error: response.statusText }));
    if (!response.ok) throw new CompanionError(response.status, data?.error ?? response.statusText);
    return data;
  }

  /** The HTML of a Markdown preview. */
  preview(text: string) {
    return this.post<{ html: string | null }>('preview', { text });
  }
}

/** The CSRF token of the page (`<meta name="csrf-token">`). */
export function csrfHeaders(): Record<string, string> {
  const token = typeof document !== 'undefined' ? document.querySelector<HTMLMetaElement>('meta[name="csrf-token"]')?.content : null;
  return token ? { 'x-csrf-token': token } : {};
}
