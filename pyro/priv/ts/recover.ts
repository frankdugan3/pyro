// Pyro form recovery for pages with no framework, such as server-rendered
// forms with the Pyro elements.
//
//   import { installRecovery } from "@pyro/elements/recover.js";
//   installRecovery();
//
// A form opts in with an explicit key:
//
//   <form id="beer-form" data-pyro-recover="beer:new" data-pyro-recover-version="3">
//     <div data-pyro-recover-notice hidden>
//       Restored your changes from <time data-pyro-recover-time></time>.
//       <button type="button" data-pyro-recover-discard>Discard</button>
//     </div>
//     ...
//   </form>
//
// The draft is `localStorage["pyro:form:<key>"] = {v: 1, savedAt, fields,
// version}`, the format of `pyro-live.js`, so a draft that one framework
// saved restores in another. A draft never holds passwords, files or
// fields marked `data-pyro-sensitive`, and it expires after
// `data-pyro-recover-ttl` seconds (one day by default).
//
// On load, the form gets its draft back and shows its notice, and the form
// fires `pyro:recover:restored` (detail `{key, savedAt, outdated}`), so a page
// can show a form that is out of sight, such as one in a dialog. The server
// says that a save succeeded with an element `data-pyro-recover-clear="<key>"`
// on the next page; the draft is cleared then. A form reset and the notice's
// discard button clear it too, and `clearRecovery()` clears every draft, such
// as on logout.
//
// A framework form keeps its typed values (numbers, lists, nested records)
// in the same store: `readDraft<T>`, `writeDraft<T>` and `clearDraft` take
// any JSON object as the fields, under the same key and envelope, so
// `clearRecovery()` clears those drafts too.
//
//   writeDraft<BeerForm>("beer:new", { name: "Hazy", abv: 6.5 });
//   readDraft<BeerForm>("beer:new")?.fields; // { name: "Hazy", abv: 6.5 }

/** The prefix of the keys of the drafts in the storage. */
export const DRAFT_PREFIX = "pyro:form:";
const DRAFT_VERSION = 1;
const DEFAULT_TTL = 24 * 60 * 60;
const SKIPPED_NAMES = new Set(["_csrf_token", "_target"]);

/** The fields of a draft of an HTML form: a value, or a list of values, by field name. */
export type DraftFields = Record<string, string | string[]>;

/**
 * A stored draft: the fields (of an HTML form, `DraftFields`, or the typed
 * values of a framework form), when it was saved, and the version of the
 * form.
 */
export interface Draft<F extends object = DraftFields> {
  v: number;
  savedAt: number;
  fields: F;
  version: string | null;
}

/** The storage that drafts go in. `localStorage` by default. */
export type DraftStorage = Pick<Storage, "getItem" | "setItem" | "removeItem">;

// `localStorage`, or undefined where reading it throws (a sandboxed frame,
// storage disabled).
const localStore = (): DraftStorage | undefined => {
  try {
    return globalThis.localStorage ?? undefined;
  } catch {
    return undefined;
  }
};

/** The detail of the `pyro:recover:restored` event. */
export interface RestoredDetail {
  key: string;
  savedAt: number;
  outdated: boolean;
}

// The members of a form control that recovery reads. Native controls and
// form-associated custom elements have some of them.
type Field = Element & {
  name?: string;
  type?: string;
  value?: string;
  checked?: boolean;
  multiple?: boolean;
  options?: HTMLOptionsCollection;
  formStateRestoreCallback?: (state: unknown, mode: string) => void;
};

const fieldsOf = (form: HTMLFormElement): Field[] => [...(form.elements ?? [])] as Field[];

/** Removes every Pyro form draft, or the drafts whose key starts with `prefix`. */
export function clearRecovery(prefix = "", storage: DraftStorage | undefined = localStore()): void {
  if (!storage) return;
  for (const key of Object.keys(storage)) {
    if (key.startsWith(DRAFT_PREFIX + prefix)) storage.removeItem(key);
  }
}

/** Removes one draft. */
export function clearDraft(key: string, storage: DraftStorage | undefined = localStore()): void {
  try {
    storage?.removeItem(DRAFT_PREFIX + key);
  } catch {
    // The storage is not available: there is no draft.
  }
}

/** The names of the fields that a draft must not hold. */
export function sensitiveNames(form: HTMLFormElement): Set<string> {
  const names = new Set<string>();

  for (const el of fieldsOf(form)) {
    const type = (el.type ?? el.getAttribute?.("type") ?? "").toLowerCase();
    if (type === "password" || type === "file" || el.hasAttribute?.("data-pyro-sensitive")) {
      if (el.name) names.add(el.name);
    }
  }

  return names;
}

/** The fields of a form, as `{name: value | [values]}`, without sensitive fields. */
export function draftFields(form: HTMLFormElement, formData: FormData = new FormData(form)): DraftFields {
  const skip = sensitiveNames(form);
  const fields: DraftFields = {};

  for (const [name, value] of formData.entries()) {
    if (skip.has(name) || SKIPPED_NAMES.has(name) || name.startsWith("_unused_")) continue;
    if (typeof value !== "string") continue;

    if (name in fields) fields[name] = ([] as string[]).concat(fields[name]!, value);
    else fields[name] = name.endsWith("[]") ? [value] : value;
  }

  return fields;
}

/**
 * Reads a draft, or null when it is missing, invalid or expired (an expired
 * draft is removed). `F` is the type of its fields: `DraftFields` for an
 * HTML form, the values of the form for a framework form. The envelope is
 * checked; the fields are what `writeDraft` stored under the key.
 */
export function readDraft<F extends object = DraftFields>(
  key: string,
  ttlSeconds: number = DEFAULT_TTL,
  storage: DraftStorage | undefined = localStore(),
  now: number = Date.now()
): Draft<F> | null {
  try {
    const raw = storage?.getItem(DRAFT_PREFIX + key);
    if (!raw || !storage) return null;

    const draft = JSON.parse(raw) as Draft<F> | null;
    if (draft?.v !== DRAFT_VERSION || typeof draft.savedAt !== "number") return null;
    if (!draft.fields || typeof draft.fields !== "object" || Array.isArray(draft.fields)) return null;

    if (now - draft.savedAt > ttlSeconds * 1000) {
      storage.removeItem(DRAFT_PREFIX + key);
      return null;
    }

    return draft;
  } catch {
    return null;
  }
}

/**
 * Writes a draft: the fields (any JSON object) in the envelope. A storage
 * that is full or not available keeps no draft.
 */
export function writeDraft<F extends object = DraftFields>(
  key: string,
  fields: F,
  version?: string | null,
  storage: DraftStorage | undefined = localStore(),
  now: number = Date.now()
): void {
  const draft: Draft<F> = { v: DRAFT_VERSION, savedAt: now, fields, version: version ?? null };

  try {
    storage?.setItem(DRAFT_PREFIX + key, JSON.stringify(draft));
  } catch {
    // The storage is full or not available: no draft.
  }
}

/**
 * Sets the fields of a form from a draft. Native inputs get their value or
 * checked state; a form-associated element restores through
 * `formStateRestoreCallback`, as after back/forward navigation. Returns the
 * elements it changed.
 */
export function applyFields(form: HTMLFormElement, fields: DraftFields): Element[] {
  const changed: Element[] = [];

  for (const [name, stored] of Object.entries(fields)) {
    const values = ([] as string[]).concat(stored);

    for (const el of fieldsOf(form)) {
      if (el.name !== name) continue;
      const type = (el.type ?? "").toLowerCase();

      if (type === "checkbox" || type === "radio") {
        const checked = values.includes(el.value!);
        if (el.checked !== checked) (el.checked = checked), changed.push(el);
      } else if (el.localName === "select" && el.multiple) {
        for (const option of el.options!) option.selected = values.includes(option.value);
        changed.push(el);
      } else if (typeof el.formStateRestoreCallback === "function") {
        if (el.value !== values[0]) {
          el.formStateRestoreCallback(values.length > 1 ? values : values[0], "restore");
          changed.push(el);
        }
      } else if ("value" in el && el.value !== values[0]) {
        el.value = values[0];
        changed.push(el);
      }
    }
  }

  return changed;
}

/** The recovery of one form. `installRecovery` makes one per opted-in form. */
export class FormRecovery {
  readonly form: HTMLFormElement;
  readonly key: string;
  readonly ttl: number;
  readonly version: string | null;
  /** The server values, which the discard button puts back. Set by `start`. */
  initial!: DraftFields;
  timer: ReturnType<typeof setTimeout> | undefined;
  save!: () => void;
  onReset!: () => void;
  onClick!: (event: Event) => void;

  constructor(form: HTMLFormElement) {
    this.form = form;
    this.key = form.getAttribute("data-pyro-recover")!;
    this.ttl = Number(form.getAttribute("data-pyro-recover-ttl")) || DEFAULT_TTL;
    this.version = form.getAttribute("data-pyro-recover-version");
  }

  /** Restores the draft and starts saving changes. */
  start(): this {
    // The server values, which the discard button puts back.
    this.initial = draftFields(this.form);

    this.save = () => {
      clearTimeout(this.timer);
      this.timer = setTimeout(() => this.persist(), 200);
    };

    this.onReset = () => this.clear();

    this.onClick = (event) => {
      if ((event.target as Partial<Element> | null)?.closest?.("[data-pyro-recover-discard]")) {
        event.preventDefault();
        this.discard();
      }
    };

    this.form.addEventListener("input", this.save);
    this.form.addEventListener("change", this.save);
    this.form.addEventListener("reset", this.onReset);
    this.form.addEventListener("click", this.onClick);
    this.restore();
    return this;
  }

  /** Stops saving changes. */
  stop(): void {
    clearTimeout(this.timer);
    this.form.removeEventListener("input", this.save);
    this.form.removeEventListener("change", this.save);
    this.form.removeEventListener("reset", this.onReset);
    this.form.removeEventListener("click", this.onClick);
  }

  /** The notice of the form, or null. */
  notice(): HTMLElement | null {
    return this.form.querySelector<HTMLElement>("[data-pyro-recover-notice]");
  }

  /** Saves the draft, or clears it when the fields hold the server values. */
  persist(): void {
    const fields = draftFields(this.form);
    if (JSON.stringify(fields) === JSON.stringify(this.initial)) return this.clear();
    writeDraft(this.key, fields, this.version);
  }

  /** Restores the draft into the form. Returns true when a field changed. */
  restore(): boolean {
    const draft = readDraft(this.key, this.ttl);
    if (!draft) return false;
    if (applyFields(this.form, draft.fields).length === 0) return false;

    const outdated = Boolean(this.version && draft.version && this.version !== draft.version);
    this.form.toggleAttribute("data-pyro-recovered", true);
    this.form.toggleAttribute("data-pyro-recover-outdated", outdated);

    const notice = this.notice();
    if (notice) {
      const time = notice.querySelector("[data-pyro-recover-time]");
      if (time) {
        time.setAttribute("datetime", new Date(draft.savedAt).toISOString());
        time.textContent = new Date(draft.savedAt).toLocaleString();
      }
      notice.toggleAttribute("data-pyro-recover-outdated", outdated);
      notice.hidden = false;
    }

    const detail: RestoredDetail = { key: this.key, savedAt: draft.savedAt, outdated };
    this.form.dispatchEvent(new CustomEvent("pyro:recover:restored", { bubbles: true, detail }));
    return true;
  }

  /** Removes the draft and hides the notice. */
  clear(): void {
    clearTimeout(this.timer);
    clearDraft(this.key);
    this.form.removeAttribute("data-pyro-recovered");
    this.form.removeAttribute("data-pyro-recover-outdated");
    const notice = this.notice();
    if (notice) notice.hidden = true;
  }

  /** Drops the draft and puts the server values back. */
  discard(): void {
    this.clear();
    applyFields(this.form, this.initial);
  }
}

/**
 * Clears the drafts that the page marks as saved, then starts the recovery
 * of every opted-in form in `root`. It waits for the custom elements in the
 * forms, so their values take part. Returns the `FormRecovery` of each form.
 */
export async function installRecovery(root: ParentNode = globalThis.document): Promise<FormRecovery[]> {
  for (const el of root.querySelectorAll("[data-pyro-recover-clear]")) {
    const key = el.getAttribute("data-pyro-recover-clear");
    if (key) clearDraft(key);
  }

  const forms = [...root.querySelectorAll<HTMLFormElement>("form[data-pyro-recover]")];
  const pending = forms.flatMap((form) => [...form.querySelectorAll(":not(:defined)")]);
  await Promise.all(pending.map((el) => globalThis.customElements.whenDefined(el.localName)));

  return forms.map((form) => new FormRecovery(form).start());
}
