// From pyro_solid/test/fixtures/render/compile.mjs, for the Studio preview
// bundle, with an output mode. Compiles the JSX of every .tsx file under a
// directory with Solid's compiler (dev build), as `@solidjs/vite-plugin`
// does for an app: DOM output (the default) or SSR output (`ssr`, for
// `renderToString`). It writes `x.ts` in place of `x.tsx`; esbuild then
// strips the types.
// Usage: node compile.mjs <dir> [dom|ssr]

import { readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { transform } from "@solidjs/compiler";

const walk = (dir) =>
  readdirSync(dir, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(join(dir, e.name)) : [join(dir, e.name)]));

const generate = process.argv[3] === "ssr" ? "ssr" : "dom";

for (const file of walk(process.argv[2]).filter((f) => f.endsWith(".tsx"))) {
  const { code } = transform(readFileSync(file, "utf8"), { filename: file, generate, hydratable: false, dev: true });
  writeFileSync(file.replace(/\.tsx$/, ".ts"), code);
  rmSync(file);
}
