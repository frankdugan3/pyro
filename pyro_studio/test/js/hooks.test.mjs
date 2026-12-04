// A hook method with the name of a LiveView hook property replaces it, and
// LiveView only warns in the browser console. This test keeps them apart, and
// checks that every phx-hook in the templates has a registered hook.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";

const reserved = [
  "el", "liveSocket", "pushEvent", "pushEventTo", "handleEvent", "removeHandleEvent",
  "upload", "uploadTo", "js", "__view", "__listeners", "__isDisconnected"
];

const studioDir = new URL("../../priv/static/studio/", import.meta.url);
const libDir = new URL("../../lib/", import.meta.url);

// Every Studio JS file that defines hooks as `Hooks.Name = { ... };`.
const hookFiles = readdirSync(studioDir)
  .filter((name) => name.endsWith(".js"))
  .map((name) => ({ name, source: readFileSync(new URL(name, studioDir), "utf8") }))
  .filter(({ source }) => /^Hooks\.\w+\s*=\s*\{/m.test(source));

// `{ name, body }` for each hook object literal.
function hookBlocks(source) {
  return [...source.matchAll(/^Hooks\.(\w+)\s*=\s*\{\n([\s\S]*?)^\};/gm)].map((m) => ({ name: m[1], body: m[2] }));
}

test("app.js defines hooks", () => {
  assert.ok(hookFiles.some((f) => f.name === "app.js"), "app.js has no Hooks.X = { ... } blocks");
});

test("Studio hooks do not overwrite LiveView hook properties", () => {
  for (const { name: file, source } of hookFiles) {
    const blocks = hookBlocks(source);
    assert.ok(blocks.length > 0, `${file}: found no hook objects`);
    for (const { name: hook, body } of blocks) {
      const methods = [...body.matchAll(/^  (?:async )?([A-Za-z_$][\w$]*)\s*\([^)]*\)\s*\{/gm)].map((m) => m[1]);
      assert.ok(methods.length > 0, `${file}: hook ${hook} has no methods`);
      for (const method of methods) {
        assert.ok(!reserved.includes(method), `${file}: ${hook}.${method} overwrites a LiveView hook property`);
      }
    }
  }
});

test("every phx-hook in the templates is registered", () => {
  const registered = new Set(hookFiles.flatMap(({ source }) => hookBlocks(source).map((b) => b.name)));
  const app = readFileSync(new URL("app.js", studioDir), "utf8");
  assert.match(app, /hooks: Hooks/, "app.js does not pass Hooks to the LiveSocket");

  const used = new Set();
  for (const entry of readdirSync(libDir, { recursive: true })) {
    if (!/\.(ex|heex)$/.test(entry)) continue;
    const source = readFileSync(new URL(entry, libDir), "utf8");
    for (const m of source.matchAll(/phx-hook="([^"]+)"/g)) used.add(m[1]);
  }

  assert.ok(used.size > 0, "found no phx-hook in lib/");
  for (const name of used) assert.ok(registered.has(name), `phx-hook="${name}" has no Hooks.${name} in the Studio JS`);
});
