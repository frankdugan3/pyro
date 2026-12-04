/*! Built from assets/studio/annotate-core.ts by `mix assets.build`. Do not edit. */
const ANNOTATE_KEYS = ["alt", "shift-alt", "meta"];
const DEFAULT_ANNOTATE_KEY = "alt";
const normalizeKey = (key) => ANNOTATE_KEYS.includes(key) ? key : DEFAULT_ANNOTATE_KEY;
function modifierMatches(key, mods = {}) {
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
const isShadowRoot = (node) => !!node && node.nodeType === 11 && !!node.host;
function composedParent(el) {
  const parent = el && el.parentNode;
  if (!parent) return null;
  if (isShadowRoot(parent)) return parent.host;
  return parent.nodeType === 1 ? parent : null;
}
function deepElementFromPoint(root, x, y, skip = null) {
  let el = root.elementFromPoint(x, y);
  for (let depth = 0; el && depth < 32; depth++) {
    if (skip && skip(el)) return null;
    const shadow = el.shadowRoot;
    if (!shadow || typeof shadow.elementFromPoint !== "function") break;
    const inner = shadow.elementFromPoint(x, y);
    if (!inner || inner === el) break;
    el = inner;
  }
  return el && skip && skip(el) ? null : el || null;
}
const firstToken = (value) => (value || "").trim().split(/\s+/)[0] || null;
function partOf(el) {
  if (!el || typeof el.getAttribute !== "function") return null;
  return isShadowRoot(el.parentNode) ? firstToken(el.getAttribute("part")) : firstToken(el.getAttribute("data-part"));
}
function nearestHost(el, prefix) {
  for (let node = el, i = 0; node && i < 64; node = composedParent(node), i++) {
    if (node.localName && node.localName.startsWith(prefix)) return node;
  }
  return null;
}
function stepOf(el) {
  const parent = el.parentNode;
  const kids = parent && parent.children ? Array.from(parent.children) : [el];
  const same = kids.filter((k) => k.localName === el.localName);
  return {
    tag: el.localName,
    part: partOf(el),
    nth: same.length > 1 ? same.indexOf(el) + 1 : null,
    shadow: isShadowRoot(parent)
  };
}
function pathSteps(el, isRoot) {
  const steps = [];
  for (let node = el; node && !isRoot(node) && steps.length < 40; node = composedParent(node)) {
    steps.unshift(stepOf(node));
  }
  return steps;
}
function stepLabel(step) {
  if (step.part && step.shadow) return `::part(${step.part})`;
  if (step.part) return `${step.tag}[data-part="${step.part}"]`;
  return step.nth ? `${step.tag}:nth-of-type(${step.nth})` : step.tag;
}
const pathLabel = (steps) => steps.map(stepLabel).join(" › ");
function shortPath(steps) {
  return steps.filter((s, i) => s.part || s.tag.includes("-") || i === steps.length - 1).map(stepLabel).join(" › ");
}
function stepMatches(el, step) {
  if (el.localName !== step.tag) return false;
  if (!step.part) return true;
  const attr = step.shadow ? "part" : "data-part";
  return (el.getAttribute(attr) || "").split(/\s+/).includes(step.part);
}
function resolveSteps(root, steps) {
  let current = [root];
  for (const step of steps || []) {
    const next = [];
    for (const node of current) {
      const scope = step.shadow ? node.shadowRoot : node;
      if (!scope || !scope.children) continue;
      const same = Array.from(scope.children).filter((k) => k.localName === step.tag);
      const candidates = step.nth ? same[step.nth - 1] ? [same[step.nth - 1]] : [] : same;
      for (const k of candidates) if (stepMatches(k, step)) next.push(k);
    }
    current = next;
    if (current.length === 0) break;
  }
  return (steps || []).length === 0 ? [] : current;
}
function locate(root, anchor) {
  if (!root || !anchor || !Array.isArray(anchor.steps)) return null;
  const matches = resolveSteps(root, anchor.steps);
  if (matches.length === 0) return null;
  const index = Number.isInteger(anchor.index) && anchor.index >= 0 ? anchor.index : 0;
  return matches[Math.min(index, matches.length - 1)];
}
function rectFromPoints(a, b) {
  const x = Math.min(a.x, b.x), y = Math.min(a.y, b.y);
  return { x, y, width: Math.abs(a.x - b.x), height: Math.abs(a.y - b.y) };
}
const isClick = (a, b, threshold = 4) => Math.abs(a.x - b.x) < threshold && Math.abs(a.y - b.y) < threshold;
const center = (r) => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 });
function intersects(a, b) {
  return a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
}
const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);
const round = (v, digits = 4) => Math.round(v * 10 ** digits) / 10 ** digits;
function fracIn(rect, point) {
  return {
    x: rect.width > 0 ? round(clamp((point.x - rect.x) / rect.width, 0, 1)) : 0.5,
    y: rect.height > 0 ? round(clamp((point.y - rect.y) / rect.height, 0, 1)) : 0.5
  };
}
function pointAt(rect, frac = { x: 0.5, y: 0.5 }) {
  return {
    x: rect.x + clamp(Number(frac.x) || 0, 0, 1) * rect.width,
    y: rect.y + clamp(Number(frac.y) || 0, 0, 1) * rect.height
  };
}
function markerPosition(root, annotation, rectOf) {
  const el = locate(root, annotation.anchor);
  if (el) {
    const r = rectOf(el);
    if (r.width > 0 || r.height > 0) return { ...pointAt(r, annotation.anchor.frac), located: true };
  }
  if (annotation.point) return { x: annotation.point.x, y: annotation.point.y, located: false };
  return null;
}
const HANDLES = ["nw", "n", "ne", "e", "se", "s", "sw", "w"];
const MIN_SELECTION = 8;
function clampRect(rect, bounds, min = MIN_SELECTION) {
  const width = Math.max(Math.min(min, bounds.width), Math.min(Math.max(rect.width, min), bounds.width));
  const height = Math.max(Math.min(min, bounds.height), Math.min(Math.max(rect.height, min), bounds.height));
  return {
    x: clamp(rect.x, bounds.x, bounds.x + bounds.width - width),
    y: clamp(rect.y, bounds.y, bounds.y + bounds.height - height),
    width,
    height
  };
}
const moveRect = (rect, dx, dy, bounds) => clampRect({ ...rect, x: rect.x + dx, y: rect.y + dy }, bounds);
function resizeRect(rect, handle, dx, dy, bounds, min = MIN_SELECTION) {
  let left = rect.x, top = rect.y;
  let right = rect.x + rect.width, bottom = rect.y + rect.height;
  const maxX = bounds.x + bounds.width, maxY = bounds.y + bounds.height;
  if (handle.includes("w")) left = clamp(left + dx, bounds.x, right - min);
  if (handle.includes("e")) right = clamp(right + dx, left + min, maxX);
  if (handle.includes("n")) top = clamp(top + dy, bounds.y, bottom - min);
  if (handle.includes("s")) bottom = clamp(bottom + dy, top + min, maxY);
  return clampRect({ x: left, y: top, width: right - left, height: bottom - top }, bounds, min);
}
const NUDGES = {
  ArrowLeft: [-1, 0],
  ArrowRight: [1, 0],
  ArrowUp: [0, -1],
  ArrowDown: [0, 1]
};
function nudgeRect(rect, key, shift, bounds) {
  const step = NUDGES[key];
  if (!step) return null;
  const n = shift ? 10 : 1;
  return moveRect(rect, step[0] * n, step[1] * n, bounds);
}
const sameRect = (a, b) => !!a && !!b && a.x === b.x && a.y === b.y && a.width === b.width && a.height === b.height;
function placePopover(anchor, size, viewport, gap = 8) {
  const x = clamp(anchor.x, 4, Math.max(4, viewport.width - size.width - 4));
  const y = Math.max(4, anchor.y + anchor.height + gap);
  return { x, y, needHeight: Math.ceil(y + size.height + gap) };
}
const LIMITS = { comment: 4e3, text: 1e3, string: 300, elements: 12, keys: 40, list: 40, depth: 5 };
function truncate(value, max) {
  if (typeof value !== "string") return value;
  const s = value.replace(/\s+/g, " ").trim();
  return s.length > max ? s.slice(0, max - 1) + "…" : s;
}
function boundValue(value, limits = LIMITS, depth = 0) {
  if (depth > limits.depth) return null;
  if (typeof value === "string") return truncate(value, limits.string);
  if (typeof value === "number") return Number.isFinite(value) ? round(value, 2) : null;
  if (typeof value === "boolean" || value === null || value === void 0) return value ?? null;
  if (Array.isArray(value)) return value.slice(0, limits.list).map((v) => boundValue(v, limits, depth + 1));
  if (typeof value === "object") {
    const out = {};
    for (const key of Object.keys(value).slice(0, limits.keys)) {
      const v = value[key];
      if (v !== void 0) out[key.slice(0, 80)] = boundValue(v, limits, depth + 1);
    }
    return out;
  }
  return null;
}
function boundPayload(payload, limits = LIMITS) {
  const out = boundValue(
    { ...payload, comment: void 0, nearby_text: void 0, selected_text: void 0, elements: void 0 },
    limits
  );
  out.comment = typeof payload.comment === "string" ? payload.comment.trim().slice(0, limits.comment) : "";
  if (payload.nearby_text) out.nearby_text = truncate(payload.nearby_text, limits.text);
  if (payload.selected_text) out.selected_text = truncate(payload.selected_text, limits.text);
  out.elements = (payload.elements || []).slice(0, limits.elements).map((e) => boundValue(e, limits));
  return out;
}
const STYLE_PROPS = [
  "display",
  "position",
  "inline-size",
  "block-size",
  "margin",
  "padding",
  "border-width",
  "border-style",
  "border-color",
  "border-radius",
  "background-color",
  "color",
  "font-family",
  "font-size",
  "font-weight",
  "line-height",
  "gap",
  "opacity",
  "box-shadow",
  "outline"
];
function stylesOf(cs, props = STYLE_PROPS) {
  const out = {};
  for (const p of props) {
    const v = cs.getPropertyValue(p);
    if (v !== "" && v != null) out[p] = String(v).trim();
  }
  return out;
}
function customProps(cs, rootCs, max = 24) {
  const out = {};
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
function hoverLabel(el, host) {
  if (!el) return "";
  const part = partOf(el);
  if (!host) return part ? `${el.localName}[data-part="${part}"]` : el.localName;
  if (el === host) return host.localName;
  if (part && isShadowRoot(el.parentNode)) return `${host.localName}::part(${part})`;
  if (part) return `${host.localName} › [data-part="${part}"]`;
  return `${host.localName} › ${el.localName}`;
}
export {
  ANNOTATE_KEYS,
  DEFAULT_ANNOTATE_KEY,
  HANDLES,
  LIMITS,
  MIN_SELECTION,
  STYLE_PROPS,
  boundPayload,
  boundValue,
  center,
  clampRect,
  composedParent,
  customProps,
  deepElementFromPoint,
  fracIn,
  hoverLabel,
  intersects,
  isClick,
  isShadowRoot,
  locate,
  markerPosition,
  modifierMatches,
  moveRect,
  nearestHost,
  normalizeKey,
  nudgeRect,
  partOf,
  pathLabel,
  pathSteps,
  placePopover,
  pointAt,
  rectFromPoints,
  resizeRect,
  resolveSteps,
  sameRect,
  shortPath,
  stepLabel,
  stepOf,
  stylesOf,
  truncate
};
