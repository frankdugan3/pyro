// The saved filters of a FilterBar with `:pm-bind` and `:pm-saved-filters`
// (PyroManiac.Template.Ash.Lists):
//
//   :pm-saved-filters="client"                      in the browser, under the component's module and `:pm-bind` name
//   :pm-saved-filters={{:server, MyApp.FilterPreset}} records of a `PyroManiac.FilterPresets` resource, by RPC
//
// On the server, the presets of the list are the records of the preset
// resource's `for_page` read whose `page` is the same key; each user sees
// their own and the shared ones (the resource's policies), and changes those
// that the companion's `presets` says they may.

import { createMemo, createSignal, untrack } from 'solid-js';
import { usePyro } from './context';
import { createRead, refreshResource } from './read';
import { changeRecord } from './optimistic';
import { errorMessage, type RpcResult } from './rpc';
import { toast } from './pyro';
import type { FilterBarValue } from './list';

/** A saved filter: its id (the name, in the browser), its name, its filter, and on the server its sharing and rights. */
export interface FilterPreset {
  id: string;
  name: string;
  value: FilterBarValue;
  /** Shared with every user (server presets). */
  shared?: boolean;
  /** Another user's shared preset: the owner's id (server presets). */
  owner?: string | null;
  /** The user may update, rename, share and delete it. */
  canChange?: boolean;
}

/** The RPC functions of the preset resource's actions (`for_page`, `create`, `update`, `destroy`). */
export interface PresetsRpc {
  read: string;
  create: string;
  update: string;
  destroy: string;
}

export interface PresetsOptions {
  /** `client` (the browser) or `server` (the preset resource). */
  mode?: 'client' | 'server';
  /** The key of the list: the component's module and the `:pm-bind` name (`BreweryWeb.BatchesPage:f`). */
  store?: string;
  /** Server presets: the RPC functions, and the preset resource (`"MyApp.FilterPreset"`). */
  rpc?: PresetsRpc;
  resource?: string;
}

/** A preset as PresetMenu shows it (its `presets` prop). */
export interface PresetMenuItem {
  id: string;
  name: string;
  owner?: string;
  shared: boolean;
  canChange: boolean;
}

/** PresetMenu's events, as `list_value :presets` names them. */
export interface PresetMenuHandlers {
  apply(detail: { id: string }): void;
  save(detail: { name: string; interactive: boolean; shared: boolean }): void;
  update(detail: { id: string }): void;
  rename(detail: { id: string; name: string }): void;
  share(detail: { id: string; shared: boolean }): void;
  delete(detail: { id: string }): void;
}

/** The presets with what a PresetMenu in the FilterBar's `presets` slot shows and sends. */
export interface PresetsMenu extends Presets {
  /** The presets as PresetMenu items. */
  items(): PresetMenuItem[];
  /** The id of the preset applied last (or saved last), while the list has it. */
  active(): string | undefined;
  /** True when the filter changed since the active preset was applied. */
  changed(): boolean;
  /** Whether a preset can be shared: on the server. */
  canShare(): boolean;
  /** The handlers of PresetMenu's events. */
  on(): PresetMenuHandlers;
}

export interface Presets {
  /** The presets: the user's own first, then the shared ones of others. */
  list(): FilterPreset[];
  /** Saves the current filter as a new preset (a name of the user's own replaces it, in the browser). */
  save(name: string, options?: { shared?: boolean; interactive?: boolean }): void;
  /** Applies a preset: its filter becomes the current one. */
  apply(id: string): void;
  /** Saves the current filter into a preset. */
  update(id: string): void;
  rename(id: string, name: string): void;
  share(id: string, shared: boolean): void;
  remove(id: string): void;
}

const storeKey = (store: string) => `pyro_maniac:${store}:presets`;

function readStored(store: string | undefined): FilterPreset[] {
  if (!store || typeof localStorage === 'undefined') return [];
  try {
    const parsed = JSON.parse(localStorage.getItem(storeKey(store)) ?? '[]') as { name: string; value: FilterBarValue }[];
    return Array.isArray(parsed) ? parsed.map((p) => ({ id: p.name, name: p.name, value: p.value, canChange: true })) : [];
  } catch {
    return [];
  }
}

function writeStored(store: string | undefined, presets: FilterPreset[]): void {
  if (!store || typeof localStorage === 'undefined') return;
  try {
    localStorage.setItem(storeKey(store), JSON.stringify(presets.map((p) => ({ name: p.name, value: p.value }))));
  } catch {
    // A full or a disabled store keeps the presets for the page only.
  }
}

/** Presets in the browser: by name, the user's own. */
function clientPresets(store: string | undefined, current: () => FilterBarValue, apply: (v: FilterBarValue) => void): Presets {
  // The presets as last written: a change reads it, not the signal, which
  // gives its new value only after the next flush.
  let saved = readStored(store);
  const [list, setList] = createSignal<FilterPreset[]>(saved);
  const put = (next: FilterPreset[]) => {
    saved = next;
    setList(next);
    writeStored(store, next);
  };
  const others = (id: string) => saved.filter((p) => p.id !== id);
  const find = (id: string) => saved.find((p) => p.id === id);

  return {
    list,
    save: (name) => put([...others(name), { id: name, name, value: untrack(current), canChange: true }]),
    apply: (id) => {
      const preset = find(id);
      if (preset) apply(preset.value);
    },
    update: (id) => put(saved.map((p) => (p.id === id ? { ...p, value: untrack(current) } : p))),
    rename: (id, name) => put(saved.map((p) => (p.id === id ? { ...p, id: name, name } : p))),
    share: () => {},
    remove: (id) => put(others(id)),
  };
}

interface PresetRecord {
  id: string;
  name: string;
  filter: FilterBarValue | null;
  isShared: boolean;
  ownerId?: string | null;
}

/** A stored filter as a FilterBar value; anything else is the empty filter. */
export function presetValue(filter: unknown): FilterBarValue {
  const f = (filter ?? {}) as Partial<FilterBarValue>;
  return {
    conditions: Array.isArray(f.conditions) ? f.conditions : [],
    searches: Array.isArray(f.searches) ? f.searches : [],
  };
}

/** Presets on the server: the records of the preset resource for the list. */
function serverPresets(options: PresetsOptions, current: () => FilterBarValue, apply: (v: FilterBarValue) => void): Presets {
  const pyro = usePyro();
  const rpc = options.rpc as PresetsRpc;
  const resource = options.resource ?? 'FilterPreset';
  const actor = () => (pyro.actorId?.() ?? pyro.actor?.()?.id ?? null) as string | null;

  const read = createRead<PresetRecord>({
    action: rpc.read,
    resource,
    fields: ['id', 'name', 'filter', 'isShared', 'ownerId'],
    input: () => ({ page: options.store ?? '' }),
    sort: () => 'name',
  });

  const [rights, setRights] = createSignal<Record<string, { update: boolean; destroy: boolean }>>({});
  let asked = '';
  const ask = (ids: string[]) => {
    const key = ids.join(',');
    if (key === asked) return;
    asked = key;
    void pyro.companion
      .presets(resource, ids)
      .then((r) => {
        if (asked === key) setRights(r);
      })
      .catch(() => {});
  };

  const list = createMemo(() => {
    const me = actor();
    const records = read.rows.map((r): FilterPreset => {
      const own = !r.ownerId || r.ownerId === me;
      return {
        id: r.id,
        name: r.name,
        value: presetValue(r.filter),
        shared: r.isShared,
        owner: own ? null : r.ownerId,
        canChange: Boolean(rights()[r.id]?.update),
      };
    });
    ask(records.map((p) => p.id));
    return [...records.filter((p) => !p.owner), ...records.filter((p) => p.owner)];
  });

  // A change of a preset shows at once (optimistic), until the answer; a
  // new preset shows once the server has it.
  const run = async (name: string, args: { input?: Record<string, unknown>; identity?: string }, remove = false) => {
    const fields = !args.input ? undefined : args.identity !== undefined ? ['id', ...Object.keys(args.input)] : ['id'];
    const send = () => pyro.calls.run(name, { ...args, fields }) as Promise<RpcResult<unknown>>;
    const result =
      args.identity !== undefined
        ? await changeRecord({ resource, id: args.identity, patch: remove ? null : (args.input ?? null), remove, send })
        : await send();
    if (!result.success) {
      toast({ decoration: 'danger', title: pyro.m('actionFailed'), message: result.errors.length ? errorMessage(result.errors[0]) : '' });
      return;
    }
    refreshResource(resource);
  };
  const find = (id: string) => untrack(list).find((p) => p.id === id);

  return {
    list,
    save: (name, opts) =>
      void run(rpc.create, {
        input: {
          name,
          page: options.store ?? '',
          filter: untrack(current),
          isShared: Boolean(opts?.shared),
          isInteractive: Boolean(opts?.interactive),
        },
      }),
    apply: (id) => {
      const preset = find(id);
      if (preset) apply(preset.value);
    },
    update: (id) => void run(rpc.update, { identity: id, input: { filter: untrack(current) } }),
    rename: (id, name) => void run(rpc.update, { identity: id, input: { name } }),
    share: (id, shared) => void run(rpc.update, { identity: id, input: { isShared: shared } }),
    remove: (id) => void run(rpc.destroy, { identity: id }, true),
  };
}

const sameFilter = (a: FilterBarValue, b: FilterBarValue) => JSON.stringify(a) === JSON.stringify(b);

/** The saved filters of a filter: none, in the browser, or on the server; with what a PresetMenu shows. */
export function createPresets(options: PresetsOptions, current: () => FilterBarValue, apply: (v: FilterBarValue) => void): PresetsMenu {
  const server = options.mode === 'server' && Boolean(options.rpc);
  const presets = server
    ? serverPresets(options, current, apply)
    : clientPresets(options.mode === 'client' ? options.store : undefined, current, apply);

  // The active preset: by its id, or by the name of one just saved, which
  // the server gives an id only once its list has it again.
  const [chosen, setChosen] = createSignal<{ id?: string; name?: string } | undefined>(undefined);
  const active = createMemo((): FilterPreset | undefined => {
    const c = chosen();
    if (!c) return undefined;
    const list = presets.list();
    return c.id !== undefined ? list.find((p) => p.id === c.id) : list.find((p) => !p.owner && p.name === c.name);
  });

  const handlers: PresetMenuHandlers = {
    apply: ({ id }) => {
      presets.apply(id);
      setChosen({ id });
    },
    save: ({ name, interactive, shared }) => {
      presets.save(name, { shared: server && shared, interactive });
      setChosen({ name });
    },
    update: ({ id }) => {
      presets.update(id);
      setChosen({ id });
    },
    rename: ({ id, name }) => {
      presets.rename(id, name);
      // In the browser, a preset's id is its name.
      if (!server && untrack(chosen)?.id === id) setChosen({ id: name });
    },
    share: ({ id, shared }) => presets.share(id, shared),
    delete: ({ id }) => {
      presets.remove(id);
      if (untrack(active)?.id === id) setChosen(undefined);
    },
  };

  return {
    ...presets,
    items: () =>
      presets.list().map((p) => ({
        id: p.id,
        name: p.name,
        ...(p.owner ? { owner: p.owner } : {}),
        shared: Boolean(p.shared),
        canChange: p.canChange !== false,
      })),
    active: () => active()?.id,
    changed: () => {
      const a = active();
      return a !== undefined && !sameFilter(a.value, current());
    },
    canShare: () => server,
    on: () => handlers,
  };
}
