// The controller of Pyro.Components.Preferences. A choice of the design (a
// radio of a preference's row of icons) sets its attribute on `<html>` and
// saves it in `localStorage` under the attribute's name; the default removes
// both, so the design's default applies. The boot script
// (`preferences_boot`, `preferencesBoot()`) sets the saved values before the
// first paint.
//
// The Language and Time zone choices (`data-key`) save the locale or the
// zone under their key, and in a cookie for LiveView's first render; the
// empty value ("System", the browser's) removes them. Each fires `pyro-locale` on
// `window`, which the page's locale context takes.
//
// Every choice also fires `pyro-preference` on `window`, with the key (the
// attribute or the `data-key`) and the value ("" for the default), so an
// app can keep the choices of the user on the server.
//
// The choices show what applies, also when something else changes it (an
// app that applies the user's saved values, another Preferences, another
// tab): the controller follows `<html>`'s attributes, `pyro-locale` and
// `storage`.

function announce(key: string, value: string): void {
  window.dispatchEvent(new CustomEvent("pyro-preference", { detail: { key, value } }));
}

const COOKIES: Record<string, string> = {
  "pyro-locale": "pyro_locale",
  "pyro-time-zone": "pyro_time_zone",
};

export function choose(input: HTMLInputElement | HTMLSelectElement, _event: Event): void {
  const key = input.dataset.key;
  if (key) {
    chooseLocale(key, input.value);
    announce(key, input.value);
    return;
  }

  const attribute = input.dataset.attribute;
  if (!attribute) return;
  if (input instanceof HTMLInputElement && !input.checked) return;
  const html = document.documentElement;

  if (input.value === input.dataset.default) {
    html.removeAttribute(attribute);
    try {
      localStorage.removeItem(attribute);
    } catch {}
  } else {
    html.setAttribute(attribute, input.value);
    try {
      localStorage.setItem(attribute, input.value);
    } catch {}
  }
  announce(attribute, input.value === input.dataset.default ? "" : input.value);
}

function chooseLocale(key: string, value: string): void {
  try {
    if (value === "") localStorage.removeItem(key);
    else localStorage.setItem(key, value);
  } catch {}

  const cookie = COOKIES[key];
  if (cookie) {
    const browser =
      key === "pyro-locale"
        ? (navigator.languages ?? [navigator.language]).join(".")
        : Intl.DateTimeFormat().resolvedOptions().timeZone;
    document.cookie = `${cookie}=${encodeURIComponent(value || browser)}; path=/; max-age=31536000; samesite=lax`;
  }

  window.dispatchEvent(new CustomEvent("pyro-locale", { detail: { key, value } }));
}

// Keyboard shortcuts: KeyboardHelp opens its list.
export function shortcuts(button: HTMLElement, _event: MouseEvent): void {
  button.closest<HTMLElement>("[popover]")?.hidePopover();
  window.dispatchEvent(new CustomEvent("pyro-keyboard-help"));
}

function stored(key: string): string {
  try {
    return localStorage.getItem(key) ?? "";
  } catch {
    return "";
  }
}

// Each row checks the value on `<html>`, or its default; each select shows
// the value in `localStorage`.
export function update(root: HTMLElement): void {
  const html = document.documentElement;
  for (const radio of root.querySelectorAll<HTMLInputElement>("input[data-attribute]")) {
    const current = html.getAttribute(radio.dataset.attribute ?? "") ?? radio.dataset.default ?? "";
    radio.checked = radio.value === current;
  }

  for (const select of root.querySelectorAll<HTMLSelectElement>("select[data-key]")) {
    select.value = stored(select.dataset.key ?? "");
  }
}

interface Follow {
  observer: MutationObserver;
  listener: () => void;
}

const follows = new WeakMap<HTMLElement, Follow>();

export function mount(root: HTMLElement): void {
  const attributes = [
    ...new Set(
      Array.from(root.querySelectorAll<HTMLInputElement>("input[data-attribute]"), (r) => r.dataset.attribute ?? ""),
    ),
  ].filter((a) => a !== "");
  const listener = (): void => update(root);
  const observer = new MutationObserver(listener);
  if (attributes.length > 0) observer.observe(document.documentElement, { attributes: true, attributeFilter: attributes });
  window.addEventListener("pyro-locale", listener);
  window.addEventListener("storage", listener);
  follows.set(root, { observer, listener });
  update(root);
  // Again after the first render's effects, which set each radio's
  // `checked` from the default.
  requestAnimationFrame(() => {
    if (follows.has(root)) update(root);
  });
}

export function unmount(root: HTMLElement): void {
  const follow = follows.get(root);
  if (!follow) return;
  follow.observer.disconnect();
  window.removeEventListener("pyro-locale", follow.listener);
  window.removeEventListener("storage", follow.listener);
  follows.delete(root);
}
