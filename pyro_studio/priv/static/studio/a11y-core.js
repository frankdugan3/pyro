/*! Built from assets/studio/a11y-core.ts by `mix assets.build`. Do not edit. */
const LIMITS = { nodes: 10, html: 300, summary: 1e3 };
const AXE_OPTIONS = {
  resultTypes: ["violations", "incomplete"],
  rules: { region: { enabled: false } }
};
function truncate(text, max) {
  const s = typeof text === "string" ? text : "";
  return s.length > max ? s.slice(0, Math.max(0, max - 1)) + "…" : s;
}
function compactRule(rule, limits) {
  const nodes = Array.isArray(rule.nodes) ? rule.nodes : [];
  return {
    id: String(rule.id),
    impact: rule.impact || null,
    help: rule.help || "",
    helpUrl: rule.helpUrl || "",
    node_count: nodes.length,
    nodes: nodes.slice(0, limits.nodes).map((n) => ({
      target: n.target ?? null,
      html: truncate(n.html, limits.html),
      failureSummary: n.failureSummary ? truncate(n.failureSummary, limits.summary) : null
    }))
  };
}
const list = (rules) => Array.isArray(rules) ? rules : [];
function compactResults(results, version = null, limits = LIMITS) {
  const violations = list(results.violations);
  const incomplete = list(results.incomplete);
  return {
    axe_version: results.testEngine?.version || version,
    counts: {
      violations: violations.length,
      incomplete: incomplete.length,
      passes: list(results.passes).length,
      inapplicable: list(results.inapplicable).length
    },
    violations: violations.map((r) => compactRule(r, limits)),
    incomplete: incomplete.map((r) => compactRule(r, limits))
  };
}
export {
  AXE_OPTIONS,
  LIMITS,
  compactResults,
  truncate
};
