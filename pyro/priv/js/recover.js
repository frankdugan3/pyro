const DRAFT_PREFIX = "pyro:form:";
const DRAFT_VERSION = 1;
const DEFAULT_TTL = 24 * 60 * 60;
const SKIPPED_NAMES = /* @__PURE__ */ new Set(["_csrf_token", "_target"]);
const localStore = () => {
  try {
    return globalThis.localStorage ?? void 0;
  } catch {
    return void 0;
  }
};
const fieldsOf = (form) => [...form.elements ?? []];
function clearRecovery(prefix = "", storage = localStore()) {
  if (!storage) return;
  for (const key of Object.keys(storage)) {
    if (key.startsWith(DRAFT_PREFIX + prefix)) storage.removeItem(key);
  }
}
function clearDraft(key, storage = localStore()) {
  try {
    storage?.removeItem(DRAFT_PREFIX + key);
  } catch {
  }
}
function sensitiveNames(form) {
  const names = /* @__PURE__ */ new Set();
  for (const el of fieldsOf(form)) {
    const type = (el.type ?? el.getAttribute?.("type") ?? "").toLowerCase();
    if (type === "password" || type === "file" || el.hasAttribute?.("data-pyro-sensitive")) {
      if (el.name) names.add(el.name);
    }
  }
  return names;
}
function draftFields(form, formData = new FormData(form)) {
  const skip = sensitiveNames(form);
  const fields = {};
  for (const [name, value] of formData.entries()) {
    if (skip.has(name) || SKIPPED_NAMES.has(name) || name.startsWith("_unused_")) continue;
    if (typeof value !== "string") continue;
    if (name in fields) fields[name] = [].concat(fields[name], value);
    else fields[name] = name.endsWith("[]") ? [value] : value;
  }
  return fields;
}
function readDraft(key, ttlSeconds = DEFAULT_TTL, storage = localStore(), now = Date.now()) {
  try {
    const raw = storage?.getItem(DRAFT_PREFIX + key);
    if (!raw || !storage) return null;
    const draft = JSON.parse(raw);
    if (draft?.v !== DRAFT_VERSION || typeof draft.savedAt !== "number") return null;
    if (!draft.fields || typeof draft.fields !== "object" || Array.isArray(draft.fields)) return null;
    if (now - draft.savedAt > ttlSeconds * 1e3) {
      storage.removeItem(DRAFT_PREFIX + key);
      return null;
    }
    return draft;
  } catch {
    return null;
  }
}
function writeDraft(key, fields, version, storage = localStore(), now = Date.now()) {
  const draft = { v: DRAFT_VERSION, savedAt: now, fields, version: version ?? null };
  try {
    storage?.setItem(DRAFT_PREFIX + key, JSON.stringify(draft));
  } catch {
  }
}
function applyFields(form, fields) {
  const changed = [];
  for (const [name, stored] of Object.entries(fields)) {
    const values = [].concat(stored);
    for (const el of fieldsOf(form)) {
      if (el.name !== name) continue;
      const type = (el.type ?? "").toLowerCase();
      if (type === "checkbox" || type === "radio") {
        const checked = values.includes(el.value);
        if (el.checked !== checked) el.checked = checked, changed.push(el);
      } else if (el.localName === "select" && el.multiple) {
        for (const option of el.options) option.selected = values.includes(option.value);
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
class FormRecovery {
  form;
  key;
  ttl;
  version;
  /** The server values, which the discard button puts back. Set by `start`. */
  initial;
  timer;
  save;
  onReset;
  onClick;
  constructor(form) {
    this.form = form;
    this.key = form.getAttribute("data-pyro-recover");
    this.ttl = Number(form.getAttribute("data-pyro-recover-ttl")) || DEFAULT_TTL;
    this.version = form.getAttribute("data-pyro-recover-version");
  }
  /** Restores the draft and starts saving changes. */
  start() {
    this.initial = draftFields(this.form);
    this.save = () => {
      clearTimeout(this.timer);
      this.timer = setTimeout(() => this.persist(), 200);
    };
    this.onReset = () => this.clear();
    this.onClick = (event) => {
      if (event.target?.closest?.("[data-pyro-recover-discard]")) {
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
  stop() {
    clearTimeout(this.timer);
    this.form.removeEventListener("input", this.save);
    this.form.removeEventListener("change", this.save);
    this.form.removeEventListener("reset", this.onReset);
    this.form.removeEventListener("click", this.onClick);
  }
  /** The notice of the form, or null. */
  notice() {
    return this.form.querySelector("[data-pyro-recover-notice]");
  }
  /** Saves the draft, or clears it when the fields hold the server values. */
  persist() {
    const fields = draftFields(this.form);
    if (JSON.stringify(fields) === JSON.stringify(this.initial)) return this.clear();
    writeDraft(this.key, fields, this.version);
  }
  /** Restores the draft into the form. Returns true when a field changed. */
  restore() {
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
    const detail = { key: this.key, savedAt: draft.savedAt, outdated };
    this.form.dispatchEvent(new CustomEvent("pyro:recover:restored", { bubbles: true, detail }));
    return true;
  }
  /** Removes the draft and hides the notice. */
  clear() {
    clearTimeout(this.timer);
    clearDraft(this.key);
    this.form.removeAttribute("data-pyro-recovered");
    this.form.removeAttribute("data-pyro-recover-outdated");
    const notice = this.notice();
    if (notice) notice.hidden = true;
  }
  /** Drops the draft and puts the server values back. */
  discard() {
    this.clear();
    applyFields(this.form, this.initial);
  }
}
async function installRecovery(root = globalThis.document) {
  for (const el of root.querySelectorAll("[data-pyro-recover-clear]")) {
    const key = el.getAttribute("data-pyro-recover-clear");
    if (key) clearDraft(key);
  }
  const forms = [...root.querySelectorAll("form[data-pyro-recover]")];
  const pending = forms.flatMap((form) => [...form.querySelectorAll(":not(:defined)")]);
  await Promise.all(pending.map((el) => globalThis.customElements.whenDefined(el.localName)));
  return forms.map((form) => new FormRecovery(form).start());
}
export {
  DRAFT_PREFIX,
  FormRecovery,
  applyFields,
  clearDraft,
  clearRecovery,
  draftFields,
  installRecovery,
  readDraft,
  sensitiveNames,
  writeDraft
};
