/*! Built from assets/studio/a11y-core.ts by `mix assets.build`. Do not edit. */

// Pure helpers for the a11y_audit tool. No DOM globals: the preview client
// passes the axe-core results, and tests pass plain objects.
//
// The preview client loads axe-core into the preview frame only while an
// audit runs, calls `axe.run(<#pyro-preview>, AXE_OPTIONS)` and uploads
// `compactResults(results)`.

/** One node of an axe-core result. Only the fields that the audit keeps. */
export interface AxeNode {
  target?: unknown;
  html?: string;
  failureSummary?: string;
}

/** One rule of an axe-core result. */
export interface AxeRule {
  id: string;
  impact?: string | null;
  help?: string;
  helpUrl?: string;
  nodes?: AxeNode[];
}

/** The fields of `axe.run` results that the audit reads. */
export interface AxeResults {
  testEngine?: { version?: string };
  violations?: AxeRule[];
  incomplete?: AxeRule[];
  passes?: AxeRule[];
  inapplicable?: AxeRule[];
}

/** A rule as the audit uploads it. */
export interface CompactRule {
  id: string;
  impact: string | null;
  help: string;
  helpUrl: string;
  node_count: number;
  nodes: { target: unknown; html: string; failureSummary: string | null }[];
}

/** The upload of an audit: `{ a11y: CompactResults }`. */
export interface CompactResults {
  axe_version: string | null;
  counts: { violations: number; incomplete: number; passes: number; inapplicable: number };
  violations: CompactRule[];
  incomplete: CompactRule[];
}

export interface Limits {
  nodes: number;
  html: number;
  summary: number;
}

export const LIMITS: Limits = { nodes: 10, html: 300, summary: 1000 };

// Only violations and incomplete checks carry nodes. `region` is a page-level
// rule: a component on a test page has no landmarks around it.
export const AXE_OPTIONS = {
  resultTypes: ["violations", "incomplete"],
  rules: { region: { enabled: false } },
};

/** Cuts `text` to `max` characters, with an ellipsis at the end. */
export function truncate(text: unknown, max: number): string {
  const s = typeof text === "string" ? text : "";
  return s.length > max ? s.slice(0, Math.max(0, max - 1)) + "…" : s;
}

function compactRule(rule: AxeRule, limits: Limits): CompactRule {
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
      failureSummary: n.failureSummary ? truncate(n.failureSummary, limits.summary) : null,
    })),
  };
}

const list = (rules: AxeRule[] | undefined): AxeRule[] => (Array.isArray(rules) ? rules : []);

/** The compact JSON of an audit: counts, the axe version, violations and incomplete checks. */
export function compactResults(results: AxeResults, version: string | null = null, limits: Limits = LIMITS): CompactResults {
  const violations = list(results.violations);
  const incomplete = list(results.incomplete);
  return {
    axe_version: results.testEngine?.version || version,
    counts: {
      violations: violations.length,
      incomplete: incomplete.length,
      passes: list(results.passes).length,
      inapplicable: list(results.inapplicable).length,
    },
    violations: violations.map((r) => compactRule(r, limits)),
    incomplete: incomplete.map((r) => compactRule(r, limits)),
  };
}
