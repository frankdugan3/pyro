// Run with: mise exec node@26 -- node --test test/js/
import { test } from "node:test";
import assert from "node:assert/strict";

import { forceSelector, forceStates, forceTokens } from "../../priv/static/studio/force-states.js";

const H = '[data-pyro-force~="hover"]';
const A = '[data-pyro-force~="active"]';
const FV = '[data-pyro-force~="focus-visible"]';

test("rewrites hover, active and focus-visible in selectors", () => {
  assert.equal(forceSelector('[part~="base"]:hover'), `[part~="base"]:is(:hover, ${H})`);
  assert.equal(forceSelector("a:active"), `a:is(:active, ${A})`);
  assert.equal(forceSelector("a:focus-visible"), `a:is(:focus-visible, ${FV})`);
  assert.equal(forceSelector("a:focus"), 'a:is(:focus, [data-pyro-force~="focus"])');
  assert.equal(forceSelector("a:focus-within"), 'a:is(:focus-within, [data-pyro-force~="focus-within"])');
});

test("does not touch similar names", () => {
  assert.equal(forceSelector("a:hovered, a:focused, a:active-x"), "a:hovered, a:focused, a:active-x");
});

test("keeps :host() and :not() semantics", () => {
  assert.equal(forceSelector(":host(:hover) [part~=base]"), `:host(:is(:hover, ${H})) [part~=base]`);
  assert.equal(
    forceSelector('[part~="base"]:hover:not(:disabled, [aria-disabled="true"])'),
    `[part~="base"]:is(:hover, ${H}):not(:disabled, [aria-disabled="true"])`
  );
  assert.equal(forceSelector("a:not(:hover)"), `a:not(:is(:hover, ${H}))`);
});

test("leaves ::part() pseudo-classes alone, since :is() is not allowed after ::part()", () => {
  assert.equal(forceSelector("x-a::part(base):hover"), "x-a::part(base):hover");
});

test("rewrites a real Pyro sheet with layers and selector lists", () => {
  const css = `@layer pyro.reset, pyro.components;
@layer pyro.components {
  :host { display: inline-block; }
  :host(:not([variant])) [part~="base"]:hover:not(:disabled), :host([variant="solid"]) [part~="base"]:active {
    background: var(--_control-hover);
  }
  [part~="base"]:focus-visible { outline: 2px solid; }
}`;
  const out = forceStates(css);
  assert.match(out, /^@layer pyro\.reset, pyro\.components;/);
  assert.ok(out.includes(`:host(:not([variant])) [part~="base"]:is(:hover, ${H}):not(:disabled), :host([variant="solid"]) [part~="base"]:is(:active, ${A}) {`));
  assert.ok(out.includes(`[part~="base"]:is(:focus-visible, ${FV}) { outline: 2px solid; }`));
  assert.ok(out.includes(":host { display: inline-block; }"));
});

test("leaves declarations, comments, strings and at-rule preludes alone", () => {
  const css = `/* a:hover */
@media (hover: hover) { a:hover { content: "b:hover"; background: url(x:hover.png); } }
@supports selector(:focus-visible) { b { color: red } }
[title="c:hover"] { color: red }`;
  const out = forceStates(css);
  assert.ok(out.startsWith("/* a:hover */\n@media (hover: hover) {"));
  assert.ok(out.includes(`a:is(:hover, ${H}) { content: "b:hover"; background: url(x:hover.png); }`));
  assert.ok(out.includes("@supports selector(:focus-visible) {"));
  assert.ok(out.includes('[title="c:hover"] { color: red }'));
});

test("handles nested rules", () => {
  const out = forceStates("a { color: red; &:hover { color: blue } }");
  assert.equal(out, `a { color: red; &:is(:hover, ${H}) { color: blue } }`);
});

test("is idempotent", () => {
  const css = '[part~="base"]:hover:not(:disabled) { color: red } :host(:active) { x: y }';
  const once = forceStates(css);
  assert.equal(forceStates(once), once);
});

test("an empty or state-free sheet is unchanged", () => {
  assert.equal(forceStates(""), "");
  const css = ":host { display: block } [part~=base] { color: red }";
  assert.equal(forceStates(css), css);
});

test("forceTokens maps story states to target and host tokens", () => {
  assert.deepEqual(forceTokens("rest"), { target: [], host: [] });
  assert.deepEqual(forceTokens(undefined), { target: [], host: [] });
  assert.deepEqual(forceTokens("hover"), { target: ["hover"], host: ["hover"] });
  assert.deepEqual(forceTokens("active"), { target: ["hover", "active"], host: ["hover", "active"] });
  assert.deepEqual(forceTokens("focus_visible"), { target: ["focus", "focus-visible"], host: ["focus-within"] });
  assert.deepEqual(forceTokens("focus"), { target: ["focus"], host: ["focus-within"] });
});
