// The Node half of Studio's conformance test (test/pyro_studio/conformance_test.exs).
// `Pyro.Studio.Conformance` bundles it with the library's Solid sources,
// compiled for SSR, and runs it as `node conformance.mjs <cases.json> <results.json>`.
//
// For each case, it renders the Solid cell to a string with Solid's server
// build (the same cell data that the Solid preview page renders), parses
// that HTML and the LiveView HTML (from Elixir) in happy-dom, and runs
// pyro's conformance checker on both (`./checks.js`): `failures` gives the
// failed checks, `normalize` the tree that the targets must share. It also
// runs the examples of the library's helpers. The results go to
// `results.json`; Elixir compares them.
import { readFileSync, writeFileSync } from "node:fs";
import { Window } from "happy-dom";
import { createComponent } from "solid-js";
import { renderToString } from "@solidjs/web";
import * as C from "./solid/src/index";
import { helpers } from "./helpers";
import { failures, normalize } from "./checks.js";

interface Child {
  component: string;
  props?: Record<string, unknown>;
  slots?: Record<string, unknown>;
  handles?: { prop: string; event: string }[];
}

interface SolidCell extends Child {
  locale?: string | null;
  time_zone?: string | null;
  frame?: string | null;
}

interface Case {
  key: string;
  tag: string;
  checks: unknown[];
  live_view: { html?: string; error?: string };
  solid: { cell?: SolidCell; error?: string };
}

interface Helper {
  component: string;
  name: string;
  file: string;
  ts: string;
  examples: { args: unknown[]; result: unknown }[];
}

interface Rendered {
  failures?: string[];
  tree?: unknown;
  errors?: string[];
  error?: string;
}

const components = C as unknown as Record<string, (props: Record<string, unknown>) => unknown>;

// As priv/solid/preview.ts: slot content is text or child cells, and slots
// are getters, as compiled JSX passes them. A slot with an argument is
// `{let: content}`, a function of it; `{arg: path}` reads a field of it.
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

const props = (x: Child, arg?: unknown): Record<string, unknown> => {
  const out: Record<string, unknown> = {};
  for (const [name, value] of Object.entries(x.props || {})) out[name] = isArg(value) ? read(arg, value.arg) : value;
  for (const [name, value] of Object.entries(x.slots || {}))
    Object.defineProperty(out, name, { get: () => content(value, arg), enumerable: true, configurable: true });
  // A child's handlers (`handles:` in a story slot) do nothing here.
  for (const { prop } of x.handles || []) out[prop] = () => {};
  return out;
};

// The cell as HTML. Its handlers are there, so the component renders as it
// does for a caller that handles the events; they do nothing here.
// It renders inside the library's LocaleProvider, in the cell's locale
// (whose catalog loads first) and zone.
async function renderSolid(cell: SolidCell): Promise<string> {
  const component = components[cell.component];
  if (!component) throw new Error(`no Solid component ${cell.component}`);
  const own = props(cell);
  const view = () => createComponent(component as never, own);
  const provider = components["LocaleProvider"];
  const library = C as unknown as { loadLocale?: (locale?: string) => Promise<void> };
  await library.loadLocale?.(cell.locale ?? undefined);
  const html = renderToString(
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
    { noScripts: true },
  ) as string;
  // A story's frame wraps the component, as the LiveView HTML has it
  // (`Pyro.IR.Story.frame_tags/1`: a listbox frame is a div).
  if (cell.frame === "listbox") return `<div role="listbox" aria-label="Options">${html}</div>`;
  return cell.frame ? `<${cell.frame}>${html}</${cell.frame}>` : html;
}

// Messages that Solid logs while it renders (its dev diagnostics).
let logged: string[] = [];
for (const level of ["error", "warn"] as const) {
  const original = console[level];
  console[level] = (...args: unknown[]) => {
    logged.push(`${level}: ${args.map((a) => (a instanceof Error ? a.message : String(a))).join(" ")}`);
    if (process.env.PYRO_CONFORMANCE_DEBUG) original(...args);
  };
}

const window = new Window({ url: "http://localhost/" });
const document = window.document;

// The checks on HTML in a page as the previews have it: the root is the
// element with the component's class, or the first in `#pyro-preview`.
function check(html: string, c: Case): Rendered {
  document.body.innerHTML = `<div id="pyro-preview">${html}</div>`;
  const preview = document.getElementById("pyro-preview")!;
  // The HTML parser drops a newline right after `<textarea>` (LiveView
  // writes one); browsers do, happy-dom does not.
  for (const el of preview.querySelectorAll("textarea")) {
    const textarea = el as unknown as { value: string; defaultValue: string };
    if (textarea.defaultValue.startsWith("\n")) textarea.value = textarea.defaultValue = textarea.defaultValue.slice(1);
  }
  const host = (preview.querySelector(`.${c.tag}`) || preview.firstElementChild) as unknown as Element | null;
  return {
    failures: failures(host, c.checks, c.tag),
    tree: host ? normalize(host) : null,
  };
}

const [input, output] = process.argv.slice(2);
const { cases, helpers: helperCases } = JSON.parse(readFileSync(input, "utf8")) as { cases: Case[]; helpers: Helper[] };

const results: Record<string, { live_view: Rendered; solid: Rendered }> = {};

for (const c of cases) {
  const live_view: Rendered = c.live_view.error ? { error: c.live_view.error } : check(c.live_view.html!, c);

  let solid: Rendered;
  if (c.solid.error) {
    solid = { error: c.solid.error };
  } else {
    logged = [];
    try {
      const html = await renderSolid(c.solid.cell!);
      solid = { ...check(html, c), errors: logged };
    } catch (error) {
      solid = { error: `${(error as Error).message || error}`, errors: logged };
    }
  }

  results[c.key] = { live_view, solid };
}

const library = helpers as unknown as Record<string, Record<string, (...args: unknown[]) => unknown>>;

const helperResults = helperCases.map((h) =>
  h.examples.map((x) => {
    try {
      return library[h.file][h.ts](...x.args.map((a) => a ?? undefined));
    } catch (error) {
      return `raised: ${error}`;
    }
  }),
);

writeFileSync(output, JSON.stringify({ cases: results, helpers: helperResults }));
await window.happyDOM.close();
