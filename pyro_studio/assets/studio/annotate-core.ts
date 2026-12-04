/*! Built from assets/studio/annotate-core.ts by `mix assets.build`. Do not edit. */

// Pure helpers for Studio annotations. No DOM globals: every function takes the
// nodes or values it works on, so tests can pass a fake tree.
//
// Rectangles are { x, y, width, height } in CSS pixels of the preview viewport.

import type { Rect } from "./capture-math.js";

export type { Rect };

/** A point in CSS pixels. */
export interface Point {
  x: number;
  y: number;
}

/** The modifier state of a key or pointer event, or a forwarded copy. */
export interface Modifiers {
  altKey?: boolean;
  shiftKey?: boolean;
  metaKey?: boolean;
  ctrlKey?: boolean;
}

export type AnnotateKey = "alt" | "shift-alt" | "meta";

/** The annotate key choices. "alt" is Alt on Windows/Linux and Option on macOS. */
export const ANNOTATE_KEYS: readonly AnnotateKey[] = ["alt", "shift-alt", "meta"];
export const DEFAULT_ANNOTATE_KEY: AnnotateKey = "alt";

export const normalizeKey = (key: unknown): AnnotateKey =>
  ANNOTATE_KEYS.includes(key as AnnotateKey) ? (key as AnnotateKey) : DEFAULT_ANNOTATE_KEY;

/**
 * True when the modifier state `{ altKey, shiftKey, metaKey, ctrlKey }` (a key or
 * pointer event, or a forwarded copy) holds exactly the chosen annotate key.
 */
export function modifierMatches(key: unknown, mods: Modifiers = {}): boolean {
  const alt = !!mods.altKey, shift = !!mods.shiftKey, meta = !!mods.metaKey, ctrl = !!mods.ctrlKey;
  switch (normalizeKey(key)) {
    case "shift-alt":
      return alt && shift && !meta && !ctrl;
    case "meta":
      return meta && !alt && !shift && !ctrl;
    default:
      return alt && !shift && !meta && !ctrl;
  }
}

// Shadow DOM ------------------------------------------------------------------

/** True for a ShadowRoot (a document fragment with a host). */
export const isShadowRoot = (node: Node | null | undefined): node is ShadowRoot =>
  !!node && node.nodeType === 11 && !!(node as ShadowRoot).host;

/** The parent element, crossing from a shadow root to its host. */
export function composedParent(el: Node | null | undefined): Element | null {
  const parent = el && el.parentNode;
  if (!parent) return null;
  if (isShadowRoot(parent)) return parent.host;
  return parent.nodeType === 1 ? (parent as Element) : null;
}

/** A document or shadow root that can find the element at a point. */
export interface PointRoot {
  elementFromPoint(x: number, y: number): Element | null;
}

/**
 * The innermost element at (x, y), descending through open shadow roots with
 * `ShadowRoot.elementFromPoint`. `skip(el)` returns true for elements to ignore
 * (the annotate overlay); the result is then null.
 */
export function deepElementFromPoint(
  root: PointRoot,
  x: number,
  y: number,
  skip: ((el: Element) => boolean) | null = null,
): Element | null {
  let el = root.elementFromPoint(x, y);
  for (let depth = 0; el && depth < 32; depth++) {
    if (skip && skip(el)) return null;
    const shadow: Partial<PointRoot> | null = el.shadowRoot;
    if (!shadow || typeof shadow.elementFromPoint !== "function") break;
    const inner: Element | null = shadow.elementFromPoint(x, y);
    if (!inner || inner === el) break;
    el = inner;
  }
  return el && skip && skip(el) ? null : el || null;
}

const firstToken = (value: string | null): string | null => (value || "").trim().split(/\s+/)[0] || null;

/** The `part` of an element in a shadow root, or the `data-part` of a light-DOM part. */
export function partOf(el: Element | null | undefined): string | null {
  if (!el || typeof el.getAttribute !== "function") return null;
  return isShadowRoot(el.parentNode) ? firstToken(el.getAttribute("part")) : firstToken(el.getAttribute("data-part"));
}

/** The nearest element (itself included) whose tag starts with `prefix`, such as "pyro-". */
export function nearestHost(el: Element | null | undefined, prefix: string): Element | null {
  for (let node: Element | null | undefined = el, i = 0; node && i < 64; node = composedParent(node), i++) {
    if (node.localName && node.localName.startsWith(prefix)) return node;
  }
  return null;
}

// Paths -----------------------------------------------------------------------

/** One step of a composed path. */
export interface Step {
  tag: string;
  part: string | null;
  nth: number | null;
  shadow: boolean;
}

/**
 * One step of a composed path: `{ tag, part, nth, shadow }`. `shadow` is true when
 * the element is a child of the previous step's shadow root. `nth` is its
 * position among same-tag siblings, only when there are several.
 */
export function stepOf(el: Element): Step {
  const parent = el.parentNode as ParentNode | null;
  const kids = parent && parent.children ? Array.from(parent.children) : [el];
  const same = kids.filter((k) => k.localName === el.localName);
  return {
    tag: el.localName,
    part: partOf(el),
    nth: same.length > 1 ? same.indexOf(el) + 1 : null,
    shadow: isShadowRoot(parent as Node | null),
  };
}

/** The steps from below `isRoot` (exclusive) down to `el`, outermost first. At most 40. */
export function pathSteps(el: Element, isRoot: (node: Element) => boolean): Step[] {
  const steps: Step[] = [];
  for (let node: Element | null = el; node && !isRoot(node) && steps.length < 40; node = composedParent(node)) {
    steps.unshift(stepOf(node));
  }
  return steps;
}

export function stepLabel(step: Step): string {
  if (step.part && step.shadow) return `::part(${step.part})`;
  if (step.part) return `${step.tag}[data-part="${step.part}"]`;
  return step.nth ? `${step.tag}:nth-of-type(${step.nth})` : step.tag;
}

/** Every step, joined with " › ". */
export const pathLabel = (steps: readonly Step[]): string => steps.map(stepLabel).join(" › ");

/**
 * The readable path: custom element hosts and parts, plus the element itself,
 * such as `pyro-dropdown › ::part(surface) › pyro-button › ::part(base)`.
 */
export function shortPath(steps: readonly Step[]): string {
  return steps
    .filter((s, i) => s.part || s.tag.includes("-") || i === steps.length - 1)
    .map(stepLabel)
    .join(" › ");
}

function stepMatches(el: Element, step: Step): boolean {
  if (el.localName !== step.tag) return false;
  if (!step.part) return true;
  const attr = step.shadow ? "part" : "data-part";
  return (el.getAttribute(attr) || "").split(/\s+/).includes(step.part);
}

/** Every element below `root` that matches the steps, in document order. */
export function resolveSteps(root: Element, steps: readonly Step[] | null | undefined): Element[] {
  let current = [root];
  for (const step of steps || []) {
    const next: Element[] = [];
    for (const node of current) {
      const scope: ParentNode | null = step.shadow ? node.shadowRoot : node;
      if (!scope || !scope.children) continue;
      const same = Array.from(scope.children).filter((k) => k.localName === step.tag);
      const candidates = step.nth ? (same[step.nth - 1] ? [same[step.nth - 1]!] : []) : same;
      for (const k of candidates) if (stepMatches(k, step)) next.push(k);
    }
    current = next;
    if (current.length === 0) break;
  }
  return (steps || []).length === 0 ? [] : current;
}

/** Where an annotation points: a path, the match among equal paths and the point in it. */
export interface Anchor {
  steps: Step[];
  index?: number;
  frac?: Point;
  path?: string;
}

/**
 * Finds the annotated element again from `anchor = { steps, index }`.
 * Returns null when the path no longer matches.
 */
export function locate(root: Element | null | undefined, anchor: Anchor | null | undefined): Element | null {
  if (!root || !anchor || !Array.isArray(anchor.steps)) return null;
  const matches = resolveSteps(root, anchor.steps);
  if (matches.length === 0) return null;
  const index = Number.isInteger(anchor.index) && anchor.index! >= 0 ? anchor.index! : 0;
  return matches[Math.min(index, matches.length - 1)]!;
}

// Rectangles ------------------------------------------------------------------

export function rectFromPoints(a: Point, b: Point): Rect {
  const x = Math.min(a.x, b.x), y = Math.min(a.y, b.y);
  return { x, y, width: Math.abs(a.x - b.x), height: Math.abs(a.y - b.y) };
}

/** True when the pointer moved less than `threshold` px: a click, not a drag. */
export const isClick = (a: Point, b: Point, threshold = 4): boolean =>
  Math.abs(a.x - b.x) < threshold && Math.abs(a.y - b.y) < threshold;

export const center = (r: Rect): Point => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 });

export function intersects(a: Rect, b: Rect): boolean {
  return a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
}

const clamp = (v: number, lo: number, hi: number): number => Math.min(Math.max(v, lo), hi);
const round = (v: number, digits = 4): number => Math.round(v * 10 ** digits) / 10 ** digits;

/** The point's position inside the rectangle as fractions 0..1. */
export function fracIn(rect: Rect, point: Point): Point {
  return {
    x: rect.width > 0 ? round(clamp((point.x - rect.x) / rect.width, 0, 1)) : 0.5,
    y: rect.height > 0 ? round(clamp((point.y - rect.y) / rect.height, 0, 1)) : 0.5,
  };
}

/** The inverse of `fracIn`: the marker position in a (possibly resized) rectangle. */
export function pointAt(rect: Rect, frac: Point = { x: 0.5, y: 0.5 }): Point {
  return {
    x: rect.x + clamp(Number(frac.x) || 0, 0, 1) * rect.width,
    y: rect.y + clamp(Number(frac.y) || 0, 0, 1) * rect.height,
  };
}

/** The part of an annotation that places its marker. */
export interface Placed {
  anchor?: Anchor | null;
  point?: Point | null;
}

/** A marker position; `located` is false when it falls back to the stored point. */
export interface MarkerSpot extends Point {
  located: boolean;
}

/**
 * Where a marker for `annotation` goes: on the re-located element at the anchor
 * fraction, else at the stored point. `rectOf(el)` returns the element's rectangle.
 */
export function markerPosition(root: Element, annotation: Placed, rectOf: (el: Element) => Rect): MarkerSpot | null {
  const el = locate(root, annotation.anchor);
  if (el) {
    const r = rectOf(el);
    if (r.width > 0 || r.height > 0) return { ...pointAt(r, annotation.anchor!.frac), located: true };
  }
  if (annotation.point) return { x: annotation.point.x, y: annotation.point.y, located: false };
  return null;
}

// Adjusting a selection -------------------------------------------------------

export type Handle = "nw" | "n" | "ne" | "e" | "se" | "s" | "sw" | "w";

/** The resize handles of a selection: corners and edges, as compass points. */
export const HANDLES: readonly Handle[] = ["nw", "n", "ne", "e", "se", "s", "sw", "w"];

/** The smallest selection, in CSS px. */
export const MIN_SELECTION = 8;

/**
 * Keeps a rectangle inside `bounds` (the iframe viewport) and at least `min`
 * on each side. A rectangle larger than the bounds shrinks to them.
 */
export function clampRect(rect: Rect, bounds: Rect, min = MIN_SELECTION): Rect {
  const width = Math.max(Math.min(min, bounds.width), Math.min(Math.max(rect.width, min), bounds.width));
  const height = Math.max(Math.min(min, bounds.height), Math.min(Math.max(rect.height, min), bounds.height));
  return {
    x: clamp(rect.x, bounds.x, bounds.x + bounds.width - width),
    y: clamp(rect.y, bounds.y, bounds.y + bounds.height - height),
    width,
    height,
  };
}

/** Moves a rectangle by (dx, dy), keeping its size and staying inside `bounds`. */
export const moveRect = (rect: Rect, dx: number, dy: number, bounds: Rect): Rect =>
  clampRect({ ...rect, x: rect.x + dx, y: rect.y + dy }, bounds);

/**
 * Drags one handle of `rect` by (dx, dy): "n", "s", "e", "w" move one edge, the
 * corners move two. Edges stay inside `bounds`, and the opposite edge stays put,
 * so the rectangle never gets smaller than `min` or flips over.
 */
export function resizeRect(rect: Rect, handle: string, dx: number, dy: number, bounds: Rect, min = MIN_SELECTION): Rect {
  let left = rect.x, top = rect.y;
  let right = rect.x + rect.width, bottom = rect.y + rect.height;
  const maxX = bounds.x + bounds.width, maxY = bounds.y + bounds.height;
  if (handle.includes("w")) left = clamp(left + dx, bounds.x, right - min);
  if (handle.includes("e")) right = clamp(right + dx, left + min, maxX);
  if (handle.includes("n")) top = clamp(top + dy, bounds.y, bottom - min);
  if (handle.includes("s")) bottom = clamp(bottom + dy, top + min, maxY);
  return clampRect({ x: left, y: top, width: right - left, height: bottom - top }, bounds, min);
}

const NUDGES: Record<string, [number, number] | undefined> = {
  ArrowLeft: [-1, 0],
  ArrowRight: [1, 0],
  ArrowUp: [0, -1],
  ArrowDown: [0, 1],
};

/** Moves a rectangle for an arrow key: 1 px, or 10 px with Shift. Null for other keys. */
export function nudgeRect(rect: Rect, key: string, shift: boolean, bounds: Rect): Rect | null {
  const step = NUDGES[key];
  if (!step) return null;
  const n = shift ? 10 : 1;
  return moveRect(rect, step[0] * n, step[1] * n, bounds);
}

export const sameRect = (a: Rect | null | undefined, b: Rect | null | undefined): boolean =>
  !!a && !!b && a.x === b.x && a.y === b.y && a.width === b.width && a.height === b.height;

/**
 * Places a popover of `size` below `anchor`, clamped horizontally to `viewport`.
 * `needHeight` is how tall the viewport must be to show it.
 */
export function placePopover(
  anchor: Rect,
  size: { width: number; height: number },
  viewport: { width: number; height: number },
  gap = 8,
): { x: number; y: number; needHeight: number } {
  const x = clamp(anchor.x, 4, Math.max(4, viewport.width - size.width - 4));
  const y = Math.max(4, anchor.y + anchor.height + gap);
  return { x, y, needHeight: Math.ceil(y + size.height + gap) };
}

// Payload ---------------------------------------------------------------------

export interface Limits {
  comment: number;
  text: number;
  string: number;
  elements: number;
  keys: number;
  list: number;
  depth: number;
}

export const LIMITS: Limits = { comment: 4000, text: 1000, string: 300, elements: 12, keys: 40, list: 40, depth: 5 };

export function truncate<T>(value: T, max: number): T | string {
  if (typeof value !== "string") return value;
  const s = value.replace(/\s+/g, " ").trim();
  return s.length > max ? s.slice(0, max - 1) + "…" : s;
}

/** A JSON value. */
export type Json = string | number | boolean | null | Json[] | { [key: string]: Json };

/** Bounds any JSON-like value: strings, list lengths, key counts and depth. */
export function boundValue(value: unknown, limits: Limits = LIMITS, depth = 0): Json {
  if (depth > limits.depth) return null;
  if (typeof value === "string") return truncate(value, limits.string);
  if (typeof value === "number") return Number.isFinite(value) ? round(value, 2) : null;
  if (typeof value === "boolean" || value === null || value === undefined) return value ?? null;
  if (Array.isArray(value)) return value.slice(0, limits.list).map((v) => boundValue(v, limits, depth + 1));
  if (typeof value === "object") {
    const out: { [key: string]: Json } = {};
    for (const key of Object.keys(value).slice(0, limits.keys)) {
      const v = (value as Record<string, unknown>)[key];
      if (v !== undefined) out[key.slice(0, 80)] = boundValue(v, limits, depth + 1);
    }
    return out;
  }
  return null;
}

/** An annotation payload before bounding. */
export interface Payload {
  comment?: unknown;
  nearby_text?: string | null;
  selected_text?: string | null;
  elements?: unknown[];
  [key: string]: unknown;
}

/** Bounds the annotation payload: the comment and texts keep more room than other strings. */
export function boundPayload(payload: Payload, limits: Limits = LIMITS): { [key: string]: Json } {
  const out = boundValue(
    { ...payload, comment: undefined, nearby_text: undefined, selected_text: undefined, elements: undefined },
    limits,
  ) as { [key: string]: Json };
  out.comment = typeof payload.comment === "string" ? payload.comment.trim().slice(0, limits.comment) : "";
  if (payload.nearby_text) out.nearby_text = truncate(payload.nearby_text, limits.text);
  if (payload.selected_text) out.selected_text = truncate(payload.selected_text, limits.text);
  out.elements = (payload.elements || []).slice(0, limits.elements).map((e) => boundValue(e, limits));
  return out;
}

// Styles ----------------------------------------------------------------------

/** The computed styles that each annotated element reports. */
export const STYLE_PROPS = [
  "display", "position", "inline-size", "block-size", "margin", "padding",
  "border-width", "border-style", "border-color", "border-radius",
  "background-color", "color", "font-family", "font-size", "font-weight", "line-height",
  "gap", "opacity", "box-shadow", "outline",
];

/** The part of a computed style declaration that the helpers read. */
export interface StyleSource {
  readonly length?: number;
  readonly [index: number]: string | undefined;
  getPropertyValue(name: string): string;
}

/** Reads `props` from a computed style declaration. Empty values are left out. */
export function stylesOf(cs: StyleSource, props: readonly string[] = STYLE_PROPS): Record<string, string> {
  const out: Record<string, string> = {};
  for (const p of props) {
    const v = cs.getPropertyValue(p);
    if (v !== "" && v != null) out[p] = String(v).trim();
  }
  return out;
}

/**
 * The `--pyro-*` and `--_*` custom properties of a computed style. `--_*` are the
 * component's own; `--pyro-*` only when they differ from the document root, so
 * inherited tokens stay out. Reads the declaration's own list only (cheap);
 * browsers that do not list custom properties there give an empty result.
 */
export function customProps(cs: StyleSource, rootCs: StyleSource | null | undefined, max = 24): Record<string, string> {
  const out: Record<string, string> = {};
  let count = 0;
  for (let i = 0; i < (cs.length || 0) && count < max; i++) {
    const name = cs[i];
    if (typeof name !== "string") continue;
    const own = name.startsWith("--_");
    if (!own && !name.startsWith("--pyro-")) continue;
    const value = cs.getPropertyValue(name).trim();
    if (!own && rootCs && rootCs.getPropertyValue(name).trim() === value) continue;
    out[name] = value;
    count++;
  }
  return out;
}

/** The hover label: `pyro-button::part(base)`, `pyro-button › span` or just `div`. */
export function hoverLabel(el: Element | null | undefined, host: Element | null | undefined): string {
  if (!el) return "";
  const part = partOf(el);
  if (!host) return part ? `${el.localName}[data-part="${part}"]` : el.localName;
  if (el === host) return host.localName;
  if (part && isShadowRoot(el.parentNode)) return `${host.localName}::part(${part})`;
  if (part) return `${host.localName} › [data-part="${part}"]`;
  return `${host.localName} › ${el.localName}`;
}
