// Compiles the JSX of every .tsx file under a directory with Solid's
// compiler (DOM output, dev build), as `@solidjs/vite-plugin` does for an
// app. It writes `x.ts` in place of `x.tsx`; esbuild then strips the types.
// Usage: node compile.mjs <dir>

import { readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { transform } from "@solidjs/compiler";

const walk = (dir) =>
  readdirSync(dir, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(join(dir, e.name)) : [join(dir, e.name)]));

for (const file of walk(process.argv[2]).filter((f) => f.endsWith(".tsx"))) {
  const { code } = transform(readFileSync(file, "utf8"), { filename: file, generate: "dom", dev: true });
  writeFileSync(file.replace(/\.tsx$/, ".ts"), code);
  rmSync(file);
}
