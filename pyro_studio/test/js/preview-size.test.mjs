import { test } from "node:test";
import assert from "node:assert/strict";
import { neededHeight, isCentered, MIN_HEIGHT, MAX_HEIGHT, FILL_HEIGHT } from "../../priv/static/studio/preview-size.js";

test("flow content needs its bottom edge", () => {
  assert.equal(neededHeight(100), 104);
});

test("a centered popover needs its height, so growing the frame cannot feed back", () => {
  assert.equal(neededHeight(60, [{ bottom: 500, height: 300, centered: true }]), 332);
  // The same box after the frame grew: same answer.
  assert.equal(neededHeight(60, [{ bottom: 516, height: 300, centered: true }]), 332);
});

test("a box that fills the viewport needs FILL_HEIGHT, so growing the frame cannot feed back", () => {
  // A narrow-screen dialog with block-size: 100dvh in a 300px frame...
  assert.equal(neededHeight(60, [{ bottom: 300, height: 300, centered: true }], 300), FILL_HEIGHT);
  // ...and the same dialog after the frame grew: same answer.
  assert.equal(neededHeight(60, [{ bottom: 480, height: 480, centered: true }], 480), FILL_HEIGHT);
  // A dialog shorter than the viewport still needs its height.
  assert.equal(neededHeight(60, [{ bottom: 400, height: 300, centered: true }], 600), 332);
});

test("an anchored popover needs its bottom edge", () => {
  assert.equal(neededHeight(60, [{ bottom: 240, height: 180, centered: false }]), 256);
});

test("the height stays within limits", () => {
  assert.equal(neededHeight(0), MIN_HEIGHT);
  assert.equal(neededHeight(99999), MAX_HEIGHT);
});

test("isCentered reads the default popover placement", () => {
  assert.equal(isCentered({ position: "fixed", marginTop: "120px", marginBottom: "120px", top: "0px", bottom: "0px" }), true);
  assert.equal(isCentered({ position: "fixed", marginTop: "0px", marginBottom: "40px", top: "50px", bottom: "auto" }), false);
  assert.equal(isCentered({ position: "absolute", marginTop: "0px", marginBottom: "0px", top: "0px", bottom: "0px" }), false);
});
