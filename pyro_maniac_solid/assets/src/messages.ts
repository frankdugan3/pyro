// The messages of PyroManiac: the texts of the app (the labels, the
// descriptions, the titles) and the runtime's own strings
// (`messages.json`, by key), each the `msgid` of a message of the app's
// Gettext backend in the domain `pyro_maniac` (`PyroManiac.Gettext`). The
// app's locale plug serves their translations (`GET /<locale>/pyro_maniac.json`);
// without them, a message is its English text.

import { createContext, useContext } from 'solid-js';
import type { Catalog } from '@pyro/solid';
import texts from './messages.json';

/** A string of the runtime, by its key in `messages.json`. */
export type MessageKey = keyof typeof texts;

/** The text of a `msgid` in the locale, with its variables (`%{name}`). */
export type Translate = (msgid: string, values?: Record<string, string | number>) => string;

/** The English text of each string of the runtime. */
export const messageTexts: Readonly<Record<MessageKey, string>> = texts;

/** A text with its variables: `%{name}` is the value of `name`. */
export function fill(text: string, values?: Record<string, string | number>): string {
  if (!values) return text;
  return text.replace(/%\{(\w+)\}/g, (all: string, name: string) => (name in values ? String(values[name]) : all));
}

/** The messages of the locale: `t` translates a `msgid`, `m` a string of the runtime by its key. */
export interface Messages {
  t: Translate;
  m: (key: MessageKey, values?: Record<string, string | number>) => string;
}

/** The messages from a translation of the `msgid`s. */
export function messagesOf(t: Translate): Messages {
  return { t, m: (key, values) => t(messageTexts[key], values) };
}

/** The English messages: the default catalog, without a provider. */
export const englishMessages: Messages = messagesOf(fill);

const MessagesContext = createContext<Messages>(englishMessages);

/** Provides the messages of the locale to the adapters (`PyroManiacProvider` does). */
export const MessagesProvider = MessagesContext;

/**
 * The messages of the locale, for a component that can render outside
 * `PyroManiacProvider` (the adapters of `pyroComponents`): English without it.
 */
export function useMessages(): Messages {
  return useContext(MessagesContext);
}

/** The translation of each `msgid` of a catalog of the plug (no `msgctxt`). */
export function createTranslate(catalog: Catalog | undefined): Translate {
  const own = catalog?.[''] ?? {};
  return (msgid, values) => {
    const found = own[msgid];
    return fill(typeof found === 'string' && found !== '' ? found : msgid, values);
  };
}

