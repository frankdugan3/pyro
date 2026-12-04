// Run with: mise exec node@26 -- node --test test/js/
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

import { HANDLES, clampRect, moveRect, nudgeRect, resizeRect, sameRect } from "../../priv/static/studio/annotate-core.js";

const view = { x: 0, y: 0, width: 400, height: 100 };
const r = { x: 50, y: 20, width: 100, height: 40 };

test("clampRect keeps the selection inside the iframe viewport, at least 8x8", () => {
  assert.deepEqual(clampRect(r, view), r);
  assert.deepEqual(clampRect({ x: -10, y: 90, width: 30, height: 30 }, view), { x: 0, y: 70, width: 30, height: 30 });
  assert.deepEqual(clampRect({ x: 5, y: 5, width: 2, height: 0 }, view), { x: 5, y: 5, width: 8, height: 8 });
  assert.deepEqual(clampRect({ x: 0, y: 0, width: 900, height: 500 }, view), { x: 0, y: 0, width: 400, height: 100 });
  assert.deepEqual(clampRect({ x: 398, y: 98, width: 1, height: 1 }, view), { x: 392, y: 92, width: 8, height: 8 });
  // A viewport smaller than the minimum.
  assert.deepEqual(clampRect({ x: 0, y: 0, width: 1, height: 1 }, { x: 0, y: 0, width: 5, height: 5 }), { x: 0, y: 0, width: 5, height: 5 });
});

test("moveRect keeps the size and stops at the edges", () => {
  assert.deepEqual(moveRect(r, 10, -5, view), { x: 60, y: 15, width: 100, height: 40 });
  assert.deepEqual(moveRect(r, -500, 500, view), { x: 0, y: 60, width: 100, height: 40 });
  assert.deepEqual(moveRect(r, 1000, -1000, view), { x: 300, y: 0, width: 100, height: 40 });
});

test("resizeRect moves one edge per side handle and two per corner", () => {
  assert.deepEqual(HANDLES, ["nw", "n", "ne", "e", "se", "s", "sw", "w"]);
  assert.deepEqual(resizeRect(r, "e", 20, 99, view), { x: 50, y: 20, width: 120, height: 40 });
  assert.deepEqual(resizeRect(r, "w", -20, 99, view), { x: 30, y: 20, width: 120, height: 40 });
  assert.deepEqual(resizeRect(r, "n", 99, -10, view), { x: 50, y: 10, width: 100, height: 50 });
  assert.deepEqual(resizeRect(r, "s", 99, 10, view), { x: 50, y: 20, width: 100, height: 50 });
  assert.deepEqual(resizeRect(r, "se", 10, 10, view), { x: 50, y: 20, width: 110, height: 50 });
  assert.deepEqual(resizeRect(r, "nw", -10, -10, view), { x: 40, y: 10, width: 110, height: 50 });
  assert.deepEqual(resizeRect(r, "ne", 10, -10, view), { x: 50, y: 10, width: 110, height: 50 });
  assert.deepEqual(resizeRect(r, "sw", -10, 10, view), { x: 40, y: 20, width: 110, height: 50 });
});

test("resizeRect clamps to the viewport and never goes below 8 px or flips", () => {
  assert.deepEqual(resizeRect(r, "e", 1000, 0, view), { x: 50, y: 20, width: 350, height: 40 });
  assert.deepEqual(resizeRect(r, "nw", -1000, -1000, view), { x: 0, y: 0, width: 150, height: 60 });
  // Dragging an edge past the opposite one stops at the minimum, the opposite edge stays.
  assert.deepEqual(resizeRect(r, "e", -500, 0, view), { x: 50, y: 20, width: 8, height: 40 });
  assert.deepEqual(resizeRect(r, "w", 500, 0, view), { x: 142, y: 20, width: 8, height: 40 });
  assert.deepEqual(resizeRect(r, "s", 0, -500, view), { x: 50, y: 20, width: 100, height: 8 });
  assert.deepEqual(resizeRect(r, "n", 0, 500, view), { x: 50, y: 52, width: 100, height: 8 });
});

test("nudgeRect moves 1 px, 10 px with Shift, and ignores other keys", () => {
  assert.deepEqual(nudgeRect(r, "ArrowRight", false, view), { ...r, x: 51 });
  assert.deepEqual(nudgeRect(r, "ArrowUp", true, view), { ...r, y: 10 });
  assert.deepEqual(nudgeRect(r, "ArrowDown", true, view), { ...r, y: 30 });
  assert.deepEqual(nudgeRect({ ...r, x: 3 }, "ArrowLeft", true, view), { ...r, x: 0 });
  assert.equal(nudgeRect(r, "a", false, view), null);
  assert.equal(sameRect(r, { ...r }), true);
  assert.equal(sameRect(r, { ...r, x: 51 }), false);
});

test("the Studio and popover textareas share the auto-fit rule", () => {
  const rule = ["field-sizing: content", "min-block-size: 3lh", "max-block-size: 20lh", "overflow-y: auto", "resize: vertical"];
  const css = readFileSync(new URL("../../priv/static/studio/studio.css", import.meta.url), "utf8");
  const popover = readFileSync(new URL("../../priv/static/studio/annotate.js", import.meta.url), "utf8");
  const studioRule = css.match(/^textarea \{[^}]*\}/m)?.[0] || "";
  const popoverRule = popover.match(/^\.card textarea \{[^}]*\}/m)?.[0] || "";
  for (const decl of rule) {
    assert.ok(studioRule.includes(decl), `studio.css textarea lacks ${decl}`);
    assert.ok(popoverRule.includes(decl), `annotate.js .card textarea lacks ${decl}`);
  }
});
