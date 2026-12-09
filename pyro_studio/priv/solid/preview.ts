// The entry of Studio's Solid preview bundle. The page holds the cell as
// JSON in `#pyro-cell`: the component, its props and its slots, with slot
// content as text or `{ component, props, slots }`. It renders the cell
// into `#pyro-preview` and resolves the page's `__pyroRenderedPromise`.
// The library's helpers are on `window.__pyroHelpers`, by file name.
import { createComponent, createSignal, createStore, flush, merge } from "solid-js";
import { render } from "@solidjs/web";
import * as C from "./solid/src/index";
import { helpers } from "./helpers";

// The helpers, for the browser test that runs their examples.
(window as unknown as { __pyroHelpers?: unknown }).__pyroHelpers = helpers;

interface Child {
  component: string;
  props?: Record<string, unknown>;
  slots?: Record<string, unknown>;
  // The events that the story handles: a handler records each call.
  handles?: { prop: string; event: string }[];
}

interface Cell extends Child {
  controls?: Record<string, [string, string] | { drop: string; key: string }>;
  locale?: string | null;
  time_zone?: string | null;
  // The element around the component, such as "ul" for an `<li>` root.
  frame?: string | null;
}

const components = C as unknown as Record<string, (props: Record<string, unknown>) => unknown>;

// A slot with an argument is `{let: content}`, a function of the argument;
// `{arg: path}` reads a field of it, as text or as a prop.
interface Arg {
  arg: string[];
}

const isArg = (value: unknown): value is Arg =>
  typeof value === "object" && value !== null && Array.isArray((value as Arg).arg);

const isLet = (value: unknown): value is { let: unknown } =>
  typeof value === "object" && value !== null && !Array.isArray(value) && "let" in value;

const read = (arg: unknown, path: string[]): unknown =>
  path.reduce<unknown>((v, k) => (typeof v === "object" && v !== null ? (v as Record<string, unknown>)[k] : undefined), arg);

// A slot with entries is a list of `{attrs, content}`: objects with their
// content as `children`. An entry without content has no `children`, as an
// app writes it, so the slot's fallback shows.
const isEntry = (value: unknown): value is { attrs: Record<string, unknown>; content: unknown } =>
  typeof value === "object" && value !== null && "attrs" in value && "content" in value;

const empty = (value: unknown): boolean => value === "" || (Array.isArray(value) && value.length === 0);

const content = (value: unknown, arg?: unknown): unknown =>
  Array.isArray(value) && value.some(isEntry)
    ? value
        .filter(isEntry)
        .map((e) => (empty(e.content) ? { ...e.attrs } : { ...e.attrs, children: content(e.content, arg) }))
    : isLet(value)
    ? (a: unknown) => content(value.let, a)
    : Array.isArray(value)
      ? value.map((item) =>
          typeof item === "string"
            ? item
            : isArg(item)
              ? String(read(arg, item.arg))
              : createComponent(components[(item as Child).component] as never, props(item as Child, arg)),
        )
      : value;

// The handlers record their calls in `window.__pyroEvents`, for the
// behavior specs.
const events: { type: string; detail: unknown }[] = [];
(window as unknown as { __pyroEvents?: unknown }).__pyroEvents = events;

const props = (x: Child, arg?: unknown): Record<string, unknown> => {
  const out: Record<string, unknown> = {};
  for (const [name, value] of Object.entries(x.props || {})) out[name] = isArg(value) ? read(arg, value.arg) : value;
  // A component in a slot whose events the story handles. The cell's own
  // handlers replace these below, with their controls.
  for (const { prop, event } of x.handles || [])
    out[prop] = (detail?: Record<string, unknown>) => {
      events.push({ type: event, detail: detail ?? null });
    };
  // Slots are getters, as compiled JSX passes them, so a family's members
  // render inside its context.
  for (const [name, value] of Object.entries(x.slots || {}))
    Object.defineProperty(out, name, { get: () => content(value, arg), enumerable: true, configurable: true });
  return out;
};

// snake_case keys to camelCase, in nested objects too (a map prop).
const camelKeys = (value: unknown): unknown =>
  Array.isArray(value)
    ? value.map(camelKeys)
    : typeof value === "object" && value !== null
      ? Object.fromEntries(
          Object.entries(value).map(([k, v]) => [k.replace(/_([a-z0-9])/g, (_, c: string) => c.toUpperCase()), camelKeys(v)]),
        )
      : value;

const cell = JSON.parse(document.getElementById("pyro-cell")!.textContent || "{}") as Cell;
const preview = document.getElementById("pyro-preview")!;
// A story's frame wraps the component, as the LiveView page has it
// (`Pyro.IR.Story.frame_tags/1`): a `listbox` is a named `<div role="listbox">`.
const frame = (name: string): HTMLElement => {
  if (name !== "listbox") return document.createElement(name);
  const listbox = document.createElement("div");
  listbox.setAttribute("role", "listbox");
  listbox.setAttribute("aria-label", "Options");
  return listbox;
};
const target = cell.frame ? preview.appendChild(frame(cell.frame)) : preview;
const done = (window as unknown as { __pyroRendered?: (error?: string) => void }).__pyroRendered;

try {
  const component = components[cell.component];
  if (!component) throw new Error(`no Solid component ${cell.component}`);
  const own = props(cell);
  // A controlled story's event sets its prop, or drops the slot entry
  // whose `value` is the detail's key.
  // The props that the caller changed since: a controlled story's events
  // and a behavior spec's `set_props` (`window.__pyroSetProps`, with
  // snake_case names). They override the cell's props, and the component
  // updates, as for a caller that renders it with new props. A store, so a
  // read tracks its own key only (a slot's getter does not run again).
  const [changed, change] = createStore<Record<string, unknown>>({});
  const set = (values: Record<string, unknown>) =>
    change((draft) => {
      Object.assign(draft, values);
    });
  (window as unknown as { __pyroSetProps?: unknown }).__pyroSetProps = (values: Record<string, unknown>) =>
    set(camelKeys(values) as Record<string, unknown>);
  for (const { prop, event } of cell.handles || []) {
    const control = cell.controls?.[event];
    let apply: ((detail: Record<string, unknown>) => void) | undefined;
    if (Array.isArray(control)) {
      const [name, key] = control;
      apply = (detail) => set({ [name]: detail[key] });
    } else if (control) {
      const { drop, key } = control;
      const [get, write] = createSignal<unknown[]>((cell.slots?.[drop] as unknown[]) || []);
      Object.defineProperty(own, drop, { get: () => content(get()), enumerable: true });
      apply = (detail) =>
        write((entries) =>
          entries.filter((entry) => typeof entry === "string" || (entry as Child).props?.value !== detail[key]),
        );
    }
    own[prop] = (detail?: Record<string, unknown>) => {
      events.push({ type: event, detail: detail ?? null });
      if (apply && detail) apply(detail);
    };
  }
  const view = () => createComponent(component as never, merge(own, changed) as never);
  // The cell renders inside the library's LocaleProvider, in its locale
  // (whose catalog loads first) and its zone.
  const provider = components["LocaleProvider"];
  const library = C as unknown as { loadLocale?: (locale?: string) => Promise<void> };
  const show = () => {
    render(
      () =>
        provider
          ? createComponent(provider as never, {
              locale: cell.locale ?? undefined,
              timeZone: cell.time_zone ?? "UTC",
              get children() {
                return view();
              },
            } as never)
          : view(),
      target,
    );
    flush();
    done?.();
  };
  (library.loadLocale?.(cell.locale ?? undefined) ?? Promise.resolve()).then(show, (error: unknown) => {
    console.error(error);
    done?.(String(error));
  });
} catch (error) {
  console.error(error);
  done?.(String((error as Error).message || error));
}
