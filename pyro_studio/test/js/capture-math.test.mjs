// Run with: mise exec node@26 -- node --test test/js/
import { test } from "node:test";
import assert from "node:assert/strict";

import {
  looksLikeViewport,
  outputSize,
  padRect,
  pickCropMethod,
  sourceRect,
  toPageRect
} from "../../priv/static/studio/capture-math.js";

test("pickCropMethod prefers element, then region, then canvas", () => {
  assert.equal(pickCropMethod({ restrictionTarget: true, restrictTo: true, cropTarget: true, cropTo: true }), "element");
  assert.equal(pickCropMethod({ restrictionTarget: true, restrictTo: false, cropTarget: true, cropTo: true }), "region");
  assert.equal(pickCropMethod({ cropTarget: true, cropTo: true }), "region");
  assert.equal(pickCropMethod({ cropTarget: true }), "canvas");
  assert.equal(pickCropMethod(), "canvas");
});

test("padRect pads by 16 on every side and clamps to the bounds", () => {
  const viewport = { x: 0, y: 0, width: 800, height: 120 };
  assert.deepEqual(padRect({ x: 16, y: 16, width: 80, height: 32 }, 16, viewport), { x: 0, y: 0, width: 112, height: 64 });
  assert.deepEqual(padRect({ x: 10, y: 100, width: 100, height: 40 }, 16, viewport), { x: 0, y: 84, width: 126, height: 36 });
  assert.deepEqual(padRect({ x: 5, y: 5, width: 1, height: 1 }, 0), { x: 5, y: 5, width: 1, height: 1 });
  assert.deepEqual(padRect({ x: 900, y: 0, width: 10, height: 10 }, 16, viewport), { x: 884, y: 0, width: 0, height: 26 });
});

test("toPageRect adds the iframe position and border", () => {
  const rect = { x: 0, y: 0, width: 112, height: 64 };
  assert.deepEqual(toPageRect(rect, { x: 1000, y: 500, clientLeft: 1, clientTop: 2 }), { x: 1001, y: 502, width: 112, height: 64 });
  assert.deepEqual(toPageRect(rect, { x: 10.5, y: 20 }), { x: 10.5, y: 20, width: 112, height: 64 });
});

test("sourceRect for element or region capture: the frame shows only the stage", () => {
  // Stage at (1000, 500) of 800x200 CSS px, captured at 2x into a 1600x400 frame.
  const stage = { x: 1000, y: 500, width: 800, height: 200 };
  const target = { x: 1000, y: 520, width: 112, height: 64 };
  const s = sourceRect(target, stage, { width: 1600, height: 400 });
  assert.deepEqual(s, { sx: 0, sy: 40, sw: 224, sh: 128, scaleX: 2, scaleY: 2, clipped: false });
  assert.deepEqual(outputSize(s), { width: 112, height: 64 });
  assert.deepEqual(outputSize(s, "native"), { width: 224, height: 128 });
});

test("sourceRect for a full-tab frame uses the viewport as origin", () => {
  const viewport = { x: 0, y: 0, width: 1280, height: 720 };
  const target = { x: 100.25, y: 50.5, width: 40.5, height: 20.25 };
  const s = sourceRect(target, viewport, { width: 2560, height: 1440 });
  // Edges round outwards: 200.5 -> 200, 101 -> 101, 281.5 -> 282, 141.5 -> 142.
  assert.deepEqual(s, { sx: 200, sy: 101, sw: 82, sh: 41, scaleX: 2, scaleY: 2, clipped: false });
  assert.deepEqual(outputSize(s), { width: 41, height: 21 });
});

test("sourceRect handles fractional device pixel ratios and a downscaled capture", () => {
  // 1.25 dpr screen, but the browser delivers the tab at 1000x562 for a 1280x720 viewport.
  const viewport = { x: 0, y: 0, width: 1280, height: 720 };
  const frame = { width: 1000, height: 562.5 };
  const s = sourceRect({ x: 128, y: 72, width: 256, height: 144 }, viewport, frame);
  assert.equal(s.scaleX, 1000 / 1280);
  assert.deepEqual([s.sx, s.sy, s.sw, s.sh], [100, 56, 200, 113]);
  assert.deepEqual(outputSize(s), { width: 256, height: 145 });
});

test("sourceRect clamps to the frame and reports clipping", () => {
  const stage = { x: 0, y: 0, width: 400, height: 100 };
  const s = sourceRect({ x: 380, y: 80, width: 40, height: 40 }, stage, { width: 400, height: 100 });
  assert.deepEqual(s, { sx: 380, sy: 80, sw: 20, sh: 20, scaleX: 1, scaleY: 1, clipped: true });

  const outside = sourceRect({ x: 500, y: 0, width: 10, height: 10 }, stage, { width: 400, height: 100 });
  assert.equal(outside.sw, 0);
  assert.equal(outside.clipped, true);
});

test("looksLikeViewport checks the aspect ratio of a full-tab frame", () => {
  const viewport = { width: 1280, height: 720 };
  assert.equal(looksLikeViewport({ width: 2560, height: 1440 }, viewport), true);
  assert.equal(looksLikeViewport({ width: 2550, height: 1440 }, viewport), true);
  assert.equal(looksLikeViewport({ width: 1920, height: 1200 }, viewport), false);
  assert.equal(looksLikeViewport({ width: 0, height: 0 }, viewport), false);
});
