// Build worker/src-public/ → worker/public/. Wrangler's [assets] binding
// serves whatever lives in worker/public/, so this script is the only thing
// that puts files there. Dev mode copies verbatim so stack traces and line
// numbers match source.

import { cp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const SRC = resolve(ROOT, "src-public");
const DIST = resolve(ROOT, "public");
const dev = process.argv.includes("--dev");

await rm(DIST, { recursive: true, force: true });
await mkdir(DIST, { recursive: true });

if (dev) {
  await cp(SRC, DIST, { recursive: true });
} else {
  // Defer the heavy modules — they cost ~300–500ms to import and aren't used
  // by the predev hot path that runs on every `pnpm dev`.
  const [esbuild, htmlMinifier] = await Promise.all([
    import("esbuild"),
    import("html-minifier-terser"),
  ]);
  await Promise.all([
    esbuild.build({
      entryPoints: [resolve(SRC, "landing.js")],
      outfile: resolve(DIST, "landing.js"),
      minify: true,
      target: "es2022",
      legalComments: "none",
      absWorkingDir: ROOT,
    }),
    (async () => {
      const html = await readFile(resolve(SRC, "index.html"), "utf8");
      const minified = await htmlMinifier.minify(html, {
        collapseWhitespace: true,
        minifyCSS: true,
        removeComments: true,
        removeRedundantAttributes: true,
      });
      await writeFile(resolve(DIST, "index.html"), minified);
    })(),
  ]);
}
