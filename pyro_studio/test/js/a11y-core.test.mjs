// Run with: mise exec node@26 -- node --test test/js/
import { test } from "node:test";
import assert from "node:assert/strict";

import { AXE_OPTIONS, compactResults, truncate } from "../../priv/static/studio/a11y-core.js";

test("AXE_OPTIONS asks for violations and incomplete checks, without the region rule", () => {
  assert.deepEqual(AXE_OPTIONS.resultTypes, ["violations", "incomplete"]);
  assert.equal(AXE_OPTIONS.rules.region.enabled, false);
});

test("truncate cuts long text with an ellipsis", () => {
  assert.equal(truncate("abc", 5), "abc");
  assert.equal(truncate("abcdef", 4), "abc…");
  assert.equal(truncate(undefined, 4), "");
});

test("compactResults keeps the fields of the audit and counts every result type", () => {
  const node = (n) => ({ target: [["pyro-button", `button:nth-child(${n})`]], html: "<button>" + "x".repeat(400) + "</button>", failureSummary: "Fix this", any: [], all: [] });
  const results = {
    testEngine: { version: "4.14.0" },
    violations: [
      { id: "button-name", impact: "critical", help: "Buttons must have discernible text", helpUrl: "https://example.test/button-name", tags: ["wcag2a"], nodes: Array.from({ length: 12 }, (_, i) => node(i)) }
    ],
    incomplete: [{ id: "color-contrast", impact: "serious", help: "Contrast", helpUrl: "https://example.test/cc", nodes: [{ target: ["b"], html: "<b>x</b>" }] }],
    passes: [{ id: "a" }, { id: "b" }],
    inapplicable: [{ id: "c" }]
  };

  const audit = compactResults(results);
  assert.equal(audit.axe_version, "4.14.0");
  assert.deepEqual(audit.counts, { violations: 1, incomplete: 1, passes: 2, inapplicable: 1 });

  const [v] = audit.violations;
  assert.deepEqual(Object.keys(v).sort(), ["help", "helpUrl", "id", "impact", "node_count", "nodes"]);
  assert.equal(v.node_count, 12);
  assert.equal(v.nodes.length, 10);
  assert.equal(v.nodes[0].html.length, 300);
  assert.ok(v.nodes[0].html.endsWith("…"));
  assert.deepEqual(v.nodes[0].target, [["pyro-button", "button:nth-child(0)"]]);
  assert.equal(v.nodes[0].failureSummary, "Fix this");

  assert.equal(audit.incomplete[0].nodes[0].failureSummary, null);
});

test("compactResults accepts empty or partial results", () => {
  assert.deepEqual(compactResults({}, "4.0.0"), {
    axe_version: "4.0.0",
    counts: { violations: 0, incomplete: 0, passes: 0, inapplicable: 0 },
    violations: [],
    incomplete: []
  });
});
