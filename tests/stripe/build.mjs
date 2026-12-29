// Bundles the Stripe tests with the database swapped for a recorder and
// Stripe pointed at a local fake server. Run: npm run test:stripe
import * as esbuild from "esbuild";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
const here = path.dirname(fileURLToPath(import.meta.url));
const app = path.resolve(here, "../..");
const ts = (p) => [".ts", ".tsx", "/index.ts"].map((e) => p + e).find((f) => fs.existsSync(f)) ?? p;
await esbuild.build({
  entryPoints: [path.join(here, "run.ts")], bundle: true, platform: "node", format: "esm",
  outfile: path.join(here, "out/run.mjs"), packages: "external", logLevel: "warning",
  plugins: [{
    name: "alias",
    setup(b) {
      b.onResolve({ filter: /^server-only$/ }, () => ({ path: path.join(here, "empty.ts") }));
      b.onResolve({ filter: /^@\/lib\/supabase\/admin$/ }, () => ({ path: path.join(here, "fake-admin.ts") }));
      b.onResolve({ filter: /^@\/lib\/stripe$/ }, () => ({ path: path.join(here, "lib-stripe.ts") }));
      b.onResolve({ filter: /^@\// }, (a) => ({ path: ts(path.join(app, a.path.slice(2))) }));
    },
  }],
});
