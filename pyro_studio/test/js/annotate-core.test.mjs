// Run with: mise exec node@26 -- node --test test/js/
import { test } from "node:test";
import assert from "node:assert/strict";

import {
  boundPayload, customProps, deepElementFromPoint, fracIn, hoverLabel, intersects, isClick, locate,
  markerPosition, modifierMatches, nearestHost, normalizeKey, pathLabel, pathSteps, placePopover, pointAt,
  rectFromPoints, resolveSteps, shortPath, stylesOf
} from "../../priv/static/studio/annotate-core.js";
import { annotationCrop } from "../../priv/static/studio/capture-math.js";

// A tiny fake DOM: elements, shadow roots and attributes, nothing else.
function append(parent, child) {
  child.parentNode = parent;
  parent.children.push(child);
  return child;
}

function h(tag, attrs = {}, children = []) {
  const el = {
    nodeType: 1,
    localName: tag,
    attrs,
    parentNode: null,
    children: [],
    shadowRoot: null,
    getAttribute(name) {
      return name in this.attrs ? this.attrs[name] : null;
    }
  };
  for (const c of children) append(el, c);
  return el;
}

function shadow(host, children) {
  const root = { nodeType: 11, host, children: [] };
  for (const c of children) append(root, c);
  host.shadowRoot = root;
  return host;
}

// main
//   pyro-dropdown  (shadow: div[part=surface] > pyro-button (shadow: button[part=base] > span))
//   pyro-button    (shadow: button[part=base])
//   pyro-button    (shadow: button[part=base])
function tree() {
  const span = h("span");
  const base = h("button", { part: "base" }, [span]);
  const inner = shadow(h("pyro-button", { intent: "action" }), [base]);
  const surface = h("div", { part: "surface" }, [inner]);
  const dropdown = shadow(h("pyro-dropdown", { open: "" }), [surface]);
  const b1 = shadow(h("pyro-button"), [h("button", { part: "base" })]);
  const b2 = shadow(h("pyro-button"), [h("button", { part: "base" })]);
  const main = h("main", { id: "pyro-preview" }, [dropdown, b1, b2]);
  return { main, dropdown, surface, inner, base, span, b1, b2 };
}

test("modifierMatches checks exactly the chosen key", () => {
  assert.equal(normalizeKey("bogus"), "alt");
  assert.equal(modifierMatches("alt", { altKey: true }), true);
  assert.equal(modifierMatches("alt", { altKey: true, shiftKey: true }), false);
  assert.equal(modifierMatches("alt", { altKey: true, ctrlKey: true }), false);
  assert.equal(modifierMatches("shift-alt", { altKey: true, shiftKey: true }), true);
  assert.equal(modifierMatches("shift-alt", { altKey: true }), false);
  assert.equal(modifierMatches("meta", { metaKey: true }), true);
  assert.equal(modifierMatches("meta", { metaKey: true, altKey: true }), false);
  assert.equal(modifierMatches("alt", {}), false);
});

test("deepElementFromPoint descends through open shadow roots", () => {
  const t = tree();
  const doc = { elementFromPoint: () => t.dropdown };
  t.dropdown.shadowRoot.elementFromPoint = () => t.inner;
  t.inner.shadowRoot.elementFromPoint = () => t.span;
  assert.equal(deepElementFromPoint(doc, 5, 5), t.span);

  // A shadow root that answers with its own host stops the descent.
  t.dropdown.shadowRoot.elementFromPoint = () => t.dropdown;
  assert.equal(deepElementFromPoint(doc, 5, 5), t.dropdown);

  // The overlay is skipped.
  const overlay = h("div");
  assert.equal(deepElementFromPoint({ elementFromPoint: () => overlay }, 1, 1, (el) => el === overlay), null);
  assert.equal(deepElementFromPoint({ elementFromPoint: () => null }, 1, 1), null);
});

test("pathSteps builds a composed path through shadow roots", () => {
  const t = tree();
  const isRoot = (n) => n === t.main;
  const steps = pathSteps(t.span, isRoot);
  assert.deepEqual(steps, [
    { tag: "pyro-dropdown", part: null, nth: null, shadow: false },
    { tag: "div", part: "surface", nth: null, shadow: true },
    { tag: "pyro-button", part: null, nth: null, shadow: false },
    { tag: "button", part: "base", nth: null, shadow: true },
    { tag: "span", part: null, nth: null, shadow: false }
  ]);
  assert.equal(shortPath(pathSteps(t.base, isRoot)), "pyro-dropdown › ::part(surface) › pyro-button › ::part(base)");
  assert.equal(pathLabel(steps), "pyro-dropdown › ::part(surface) › pyro-button › ::part(base) › span");

  // Same-tag siblings get nth-of-type.
  const second = pathSteps(t.b2.shadowRoot.children[0], isRoot);
  assert.deepEqual(second[0], { tag: "pyro-button", part: null, nth: 2, shadow: false });
  assert.equal(pathLabel(second), "pyro-button:nth-of-type(2) › ::part(base)");

  assert.equal(nearestHost(t.span, "pyro-"), t.inner);
  assert.equal(nearestHost(t.surface, "pyro-"), t.dropdown);
  assert.equal(nearestHost(t.main, "pyro-"), null);
});

test("hoverLabel names the host and the part", () => {
  const t = tree();
  assert.equal(hoverLabel(t.base, t.inner), "pyro-button::part(base)");
  assert.equal(hoverLabel(t.inner, t.inner), "pyro-button");
  assert.equal(hoverLabel(t.span, t.inner), "pyro-button › span");
  assert.equal(hoverLabel(h("div"), null), "div");
});

test("locate finds the element again after a re-render", () => {
  const t = tree();
  const isRoot = (n) => n === t.main;
  const anchor = { steps: pathSteps(t.base, isRoot), index: 0, frac: { x: 0.25, y: 0.5 } };
  assert.equal(locate(t.main, anchor), t.base);

  // The inner button re-renders its shadow tree: new nodes, same structure.
  const fresh = h("button", { part: "base" });
  t.inner.shadowRoot.children = [];
  append(t.inner.shadowRoot, fresh);
  assert.equal(locate(t.main, anchor), fresh);

  // The part is gone: no match, the marker falls back to the stored point.
  fresh.attrs.part = "label";
  assert.equal(locate(t.main, anchor), null);
  const rectOf = () => ({ x: 0, y: 0, width: 0, height: 0 });
  assert.deepEqual(markerPosition(t.main, { anchor, point: { x: 7, y: 9 } }, rectOf), { x: 7, y: 9, located: false });
  assert.equal(markerPosition(t.main, { anchor }, rectOf), null);
});

test("markerPosition puts the marker at the anchor fraction of the live rect", () => {
  const t = tree();
  const anchor = { steps: pathSteps(t.b1, (n) => n === t.main), index: 0, frac: { x: 0.25, y: 0.5 } };
  const rectOf = (el) => (el === t.b1 ? { x: 100, y: 20, width: 200, height: 40 } : { x: 0, y: 0, width: 0, height: 0 });
  assert.deepEqual(markerPosition(t.main, { anchor }, rectOf), { x: 150, y: 40, located: true });
});

test("resolveSteps and the anchor index pick one of several matches", () => {
  const t = tree();
  // Without nth, the path matches every pyro-button in main; the index picks one.
  const steps = [{ tag: "pyro-button", part: null, nth: null, shadow: false }, { tag: "button", part: "base", nth: null, shadow: true }];
  const matches = resolveSteps(t.main, steps);
  assert.deepEqual(matches, [t.b1.shadowRoot.children[0], t.b2.shadowRoot.children[0]]);
  assert.equal(locate(t.main, { steps, index: 1 }), t.b2.shadowRoot.children[0]);
  assert.equal(locate(t.main, { steps, index: 9 }), t.b2.shadowRoot.children[0]);
  assert.deepEqual(resolveSteps(t.main, []), []);
  assert.equal(locate(t.main, null), null);
});

test("rect math", () => {
  assert.deepEqual(rectFromPoints({ x: 50, y: 10 }, { x: 20, y: 40 }), { x: 20, y: 10, width: 30, height: 30 });
  assert.equal(isClick({ x: 0, y: 0 }, { x: 3, y: -3 }), true);
  assert.equal(isClick({ x: 0, y: 0 }, { x: 4, y: 0 }), false);
  assert.equal(intersects({ x: 0, y: 0, width: 10, height: 10 }, { x: 9, y: 9, width: 5, height: 5 }), true);
  assert.equal(intersects({ x: 0, y: 0, width: 10, height: 10 }, { x: 10, y: 0, width: 5, height: 5 }), false);

  const r = { x: 16, y: 16, width: 80, height: 32 };
  const frac = fracIn(r, { x: 40, y: 30 });
  assert.deepEqual(frac, { x: 0.3, y: 0.4375 });
  assert.deepEqual(pointAt(r, frac), { x: 40, y: 30 });
  assert.deepEqual(fracIn(r, { x: -100, y: 999 }), { x: 0, y: 1 });
  assert.deepEqual(fracIn({ x: 0, y: 0, width: 0, height: 0 }, { x: 1, y: 1 }), { x: 0.5, y: 0.5 });

  // Below the anchor, clamped into the viewport; needHeight says how tall the iframe must grow.
  assert.deepEqual(placePopover({ x: 700, y: 16, width: 80, height: 32 }, { width: 280, height: 140 }, { width: 800, height: 64 }), {
    x: 516, y: 56, needHeight: 204
  });
});

test("annotationCrop pads by 8, stays inside the iframe and translates to the page", () => {
  const box = { x: 300, y: 200, clientLeft: 1, clientTop: 1, clientWidth: 400, clientHeight: 100 };
  assert.deepEqual(annotationCrop({ x: 10, y: 10, width: 50, height: 20 }, box), { x: 303, y: 203, width: 66, height: 36 });
  // At the iframe's corner the padding is cut off.
  assert.deepEqual(annotationCrop({ x: 0, y: 90, width: 20, height: 10 }, box), { x: 301, y: 283, width: 28, height: 18 });
  // Without a viewport size the padding is not clamped.
  assert.deepEqual(annotationCrop({ x: 0, y: 0, width: 4, height: 4 }, { x: 10, y: 10 }, 2), { x: 8, y: 8, width: 8, height: 8 });
});

test("boundPayload truncates strings, caps elements and depth", () => {
  const long = "x".repeat(5000);
  const deep = { a: { b: { c: { d: { e: { f: { g: 1 } } } } } } };
  const payload = {
    comment: `  ${long}  `,
    nearby_text: long,
    selected_text: "short",
    url: long,
    elements: Array.from({ length: 20 }, (_, i) => ({ path: `p${i}`, text: long, deep, n: 1.23456, bad: NaN })),
    anchor: { steps: Array.from({ length: 60 }, () => ({ tag: "div" })) }
  };
  const out = boundPayload(payload);
  assert.equal(out.comment.length, 4000);
  assert.equal(out.nearby_text.length, 1000);
  assert.ok(out.nearby_text.endsWith("…"));
  assert.equal(out.selected_text, "short");
  assert.equal(out.url.length, 300);
  assert.equal(out.elements.length, 12);
  assert.equal(out.elements[0].text.length, 300);
  assert.equal(out.elements[0].n, 1.23);
  assert.equal(out.elements[0].bad, null);
  assert.equal(out.elements[0].deep.a.b.c.d.e, null);
  assert.equal(out.anchor.steps.length, 40);
  assert.ok(JSON.stringify(out).length < 64000);
});

test("stylesOf and customProps read a computed style", () => {
  const fake = (values) => {
    const names = Object.keys(values);
    const cs = { length: names.length, getPropertyValue: (p) => values[p] ?? "" };
    names.forEach((n, i) => (cs[i] = n));
    return cs;
  };
  const rootCs = fake({ "--pyro-color-accent": " blue", "--pyro-radius": "4px" });
  const cs = fake({
    color: "rgb(0, 0, 0)",
    "--pyro-color-accent": "blue",
    "--pyro-radius": "8px",
    "--_control-bg": " red ",
    "--other": "x"
  });
  assert.deepEqual(stylesOf(cs, ["color", "gap"]), { color: "rgb(0, 0, 0)" });
  assert.deepEqual(customProps(cs, rootCs), { "--pyro-radius": "8px", "--_control-bg": "red" });
  assert.deepEqual(customProps(cs, rootCs, 1), { "--pyro-radius": "8px" });
});
