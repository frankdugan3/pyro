// The user's preferences on the server (PyroManiac.Preferences): the
// choices of the Pyro Preferences component (the theme, each mode, the
// language and the time zone) and the user's keys of KeyboardHelp
// (`pyro-shortcuts`) follow the user from browser to browser.
//
// The page embeds the saved values (`PyroManiac.Preferences.values/2`) and
// gives them to the provider with the RPC function that saves a choice
// (`preferences={{ save: "saveUserPreferences", values }}`). At start the
// saved values apply over the browser's; then each choice
// (`pyro-preference` on `window`) is saved. A value that only lives in
// `localStorage` (`pyro-shortcuts`) is announced with a `storage` event on
// `window`, as another tab's change is, so a component that read it
// already (KeyboardHelp) reads it again.

import { onCleanup, onSettled } from 'solid-js';
import type { Rpc } from './rpc';

export interface PreferencesConfig {
  /** The RPC function of the save action (`PyroManiac.Preferences`, `:save`). */
  save: string;
  /** The saved values, by key (`data-theme`, `pyro-locale`, `pyro-time-zone`, `pyro-shortcuts`). */
  values?: Record<string, string> | null;
}

const COOKIES: Record<string, string> = {
  'pyro-locale': 'pyro_locale',
  'pyro-time-zone': 'pyro_time_zone',
};

function stored(key: string): string {
  try {
    return localStorage.getItem(key) ?? '';
  } catch {
    return '';
  }
}

function store(key: string, value: string): void {
  try {
    if (value === '') localStorage.removeItem(key);
    else localStorage.setItem(key, value);
  } catch {
    // Storage is off: the value applies to this page only.
  }
}

/**
 * Applies saved values as the Preferences component and KeyboardHelp would:
 * html attributes, storage, cookies, `pyro-locale`, and a `storage` event
 * for the others (`pyro-shortcuts`).
 */
export function applyPreferences(values: Record<string, string>): void {
  for (const [key, value] of Object.entries(values)) {
    if (typeof value !== 'string') continue;
    const old = stored(key);
    if (old === value) continue;
    store(key, value);
    if (key in COOKIES) {
      document.cookie = `${COOKIES[key]}=${encodeURIComponent(value)}; path=/; max-age=31536000; samesite=lax`;
      window.dispatchEvent(new CustomEvent('pyro-locale', { detail: { key, value } }));
    } else if (key.startsWith('data-')) {
      document.documentElement.setAttribute(key, value);
    } else {
      window.dispatchEvent(new StorageEvent('storage', { key, oldValue: old || null, newValue: value || null }));
    }
  }
}

/** Applies the saved values, and saves each choice, while the owner lives. */
export function followPreferences(config: () => PreferencesConfig | undefined, calls: Rpc): void {
  onSettled(() => {
    const values = config()?.values;
    if (values) applyPreferences(values);
  });

  const listener = (event: Event) => {
    const save = config()?.save;
    const detail = (event as CustomEvent<{ key?: string; value?: string }>).detail;
    if (!save || !detail?.key) return;
    void calls.run(save, { input: { values: { [detail.key]: detail.value ?? '' } }, fields: ['id'] });
  };
  window.addEventListener('pyro-preference', listener);
  onCleanup(() => window.removeEventListener('pyro-preference', listener));
}
