// The unsaved-changes guard (`state :guard`) and the drafts of the forms
// (`state :recover`).

import { clearDraft, clearRecovery, readDraft as readStoredDraft, writeDraft as writeStoredDraft } from '@pyro/recover';
import { englishMessages } from './messages';

export interface GuardEntry {
  /** The name of the form ("B-2026-043", "New batch"). */
  name: string;
  dirty: () => boolean;
}

/**
 * The open forms with `state :guard`. Every way of leaving one (a link, a
 * tab, a change of the card, Back, the palette, closing it) asks
 * `confirmLeave` first; the browser unload has `beforeunload`.
 */
export class Guard {
  private entries = new Set<GuardEntry>();
  private asker: ((name: string) => Promise<boolean>) | null = null;

  /**
   * `question` is the text of the browser's confirmation, the fallback
   * without an asker: "Discard the changes to …?" in the locale of the page
   * (`PyroManiacProvider` gives it), English by default.
   */
  private question: (name: string) => string;

  constructor(question: (name: string) => string = (name) => englishMessages.m('discardChanges', { name })) {
    this.question = question;
    if (typeof window !== 'undefined') {
      window.addEventListener('beforeunload', (event) => {
        if (this.dirty()) {
          event.preventDefault();
          event.returnValue = '';
        }
      });
    }
  }

  register(entry: GuardEntry): () => void {
    this.entries.add(entry);
    return () => this.entries.delete(entry);
  }

  /** The function that asks the user (a dialog "Discard the changes to …?"). */
  setAsker(asker: (name: string) => Promise<boolean>) {
    this.asker = asker;
  }

  dirty(): GuardEntry | undefined {
    return Array.from(this.entries).find((entry) => entry.dirty());
  }

  /** Resolves `true` when the user may leave: no dirty form, or Discard. */
  async confirmLeave(only?: GuardEntry): Promise<boolean> {
    const entry = only ? (only.dirty() ? only : undefined) : this.dirty();
    if (!entry) return true;
    if (!this.asker) return window.confirm(this.question(entry.name));
    return this.asker(entry.name);
  }
}

// Drafts ------------------------------------------------------------------------
//
// The drafts are in the recovery store of Pyro (`pyro/priv/ts/recover.ts`,
// imported as `@pyro/recover`): its key `pyro:form:<key>` in `localStorage`,
// its envelope `{v: 1, savedAt, fields, version}`, and its expiry (a day).
// So one `clearRecovery()` of Pyro (on logout) clears the drafts of every
// renderer. The fields of a Solid draft are the typed values of the form
// (numbers, lists, nested records), not the strings of an HTML form.

export { clearDraft };

/** The values of a form in a draft. */
export type DraftValues = Record<string, unknown>;

/**
 * The key of a draft (without the prefix): the page, the view, the action,
 * the record, and the actor, so a draft of one user never restores for
 * another.
 */
export function draftKey(page: string, view: string, action: string, record: string | null, actor: string | null): string {
  return ['pyro_maniac', page, view, action, record ?? 'new', actor ?? 'anonymous'].join(':');
}

/** The values of a draft, or null when it is missing, invalid, or expired (it is removed then). */
export function readDraft(key: string, now: number = Date.now()): DraftValues | null {
  return readStoredDraft<DraftValues>(key, undefined, undefined, now)?.fields ?? null;
}

/** Keeps a draft, without the passwords and the files. */
export function writeDraft(key: string, values: DraftValues, exclude: Set<string>, version: string | null = null, now: number = Date.now()) {
  const fields = Object.fromEntries(Object.entries(values).filter(([name, value]) => !exclude.has(name) && !(value instanceof File)));
  writeStoredDraft<DraftValues>(key, fields, version, undefined, now);
}

/**
 * Removes every draft of the Pyro recovery store (every renderer), or the
 * drafts whose key starts with `prefix` (`'pyro_maniac:'`: the drafts of
 * PyroManiac): `clearRecovery()` of Pyro. Call it on logout.
 */
export function clearDrafts(prefix = '') {
  try {
    clearRecovery(prefix);
  } catch {
    // No storage.
  }
}
