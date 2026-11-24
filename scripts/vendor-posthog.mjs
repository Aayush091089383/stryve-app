// Copies the posthog-js ESM build out of node_modules into the portal's static
// assets. The portal is plain HTML served by FastAPI with no bundler, so the
// browser imports the vendored file directly; run this after changing the
// posthog-js version in package.json.
import { copyFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const source = join(root, "node_modules", "posthog-js", "dist", "module.mjs");
const target = join(root, "backend", "static", "vendor", "posthog-js", "posthog.module.mjs");

mkdirSync(dirname(target), { recursive: true });
copyFileSync(source, target);
console.log(`posthog-js vendored -> ${target}`);
