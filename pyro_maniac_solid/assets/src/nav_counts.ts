// The count badges of a navigation (an item's `count`: the number of records
// of a resource that match a filter, `PyroManiac.Navigation.Count`): the companion's
// `nav_counts`, read again when a resource of a count changes (realtime, on
// the navigation's channel) or after an action of the user on it
// (`refreshResource`).

import { createSignal, getOwner, onCleanup } from 'solid-js';
import { usePyro } from './context';
import { followLive } from './live';
import { onRefresh } from './read';
import type { NavEntry } from './navigation';

/** The count badge of a navigation item, as the companion's `nav` gives it. */
export interface NavCount {
  resource: string;
  label?: string | null;
  decoration?: string | null;
  /** A count of zero shows a badge ("0") (`show_zero? true`); else it shows none. */
  showZero?: boolean | null;
}

/** The resources of the count badges of entries, groups included. */
export function countResources(entries: NavEntry[]): string[] {
  const out = new Set<string>();
  const walk = (list: NavEntry[]) => {
    for (const entry of list) {
      const count = (entry as NavEntry & { count?: NavCount | null }).count;
      if (count?.resource) out.add(count.resource);
      if (entry.items) walk(entry.items);
    }
  };
  walk(entries);
  return [...out].sort();
}

/**
 * The numbers of the count badges of a navigation, by item name. `start`
 * reads them (once the entries came) and follows the resources of the
 * counts; a burst of changes reads once.
 */
export function createNavCounts(navigation: string) {
  const pyro = usePyro();
  const [counts, setCounts] = createSignal<Record<string, number>>({});
  let timer: ReturnType<typeof setTimeout> | undefined;
  let followed = '';

  const load = () => {
    if (!pyro?.companion) return;
    void pyro.companion.navCounts(navigation).then(
      (data) => setCounts(() => data.counts ?? {}),
      () => undefined,
    );
  };

  const reload = () => {
    clearTimeout(timer);
    timer = setTimeout(load, 50);
  };

  if (getOwner()) onCleanup(() => clearTimeout(timer));

  const start = (entries: NavEntry[]) => {
    const resources = countResources(entries);
    if (resources.length === 0) return;
    load();
    const key = resources.join(',');
    if (key === followed) return;
    followed = key;
    for (const resource of resources) {
      followLive(`nav:${navigation}`, { resource, change: reload, bulk: reload });
      onRefresh(resource, reload);
    }
  };

  const count = (name: string, showZero?: boolean | null): number | undefined => shownCount(counts()[name], showZero);
  return { counts, start, count };
}

/**
 * The number that a count badge shows: none without a number (not counted
 * yet, or not readable), and none for nothing to count (no unread
 * notifications: no "0") unless the item shows a zero (`showZero`).
 */
export function shownCount(n: number | undefined, showZero?: boolean | null): number | undefined {
  return n === undefined || (n === 0 && !showZero) ? undefined : n;
}
