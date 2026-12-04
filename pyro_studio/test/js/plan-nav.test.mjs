// Run with: mise exec node@26 -- node --test test/js/
import { test } from "node:test";
import assert from "node:assert/strict";

import { questionStep } from "../../priv/static/studio/plan-nav.js";

test("from a focused question, the next and previous ones by index", () => {
  const tops = [-400, 16, 900];
  assert.equal(questionStep(tops, 1, 1), 2);
  assert.equal(questionStep(tops, 1, -1), 0);
  assert.equal(questionStep(tops, 2, 1), null);
  assert.equal(questionStep(tops, 0, -1), null);
});

test("without focus, the move is relative to the landing line", () => {
  const tops = [-400, 16, 900];
  // The question at the line is the current one: next skips it.
  assert.equal(questionStep(tops, null, 1, 16), 2);
  assert.equal(questionStep(tops, null, -1, 16), 0);
  // Between questions.
  assert.equal(questionStep(tops, null, 1, 100), 2);
  assert.equal(questionStep(tops, null, -1, 100), 1);
});

test("no question in that direction", () => {
  assert.equal(questionStep([], null, 1), null);
  assert.equal(questionStep([-50], null, 1), null);
  assert.equal(questionStep([50], null, -1), null);
});
