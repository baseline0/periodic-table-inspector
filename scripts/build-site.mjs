// Assembles the deployable site in dist/. Source files stay at the repository root; dist/ is generated and
// git-ignored. Run it through `npm run build` (compiles Tailwind first) or `just build`.
//
// The output is what Cloudflare Pages serves: the two pages, the browser scripts and stylesheet, the compiled
// Tailwind CSS, the JSON data the pages fetch, and the _headers file. Keep this the only place that decides what
// ships; the GitHub Pages workflow uploads the same directory.
import { copyFileSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const DIST = join(ROOT, "dist");

// Files the pages load directly. data/ is copied whole: app.js fetches data/elements.json,
// data/facets.config.json and every modular facet file named in that config.
const STATIC_FILES = ["index.html", "methodology.html", "app.js", "core.js", "styles.css"];
const HEADERS_FILE = join(ROOT, "scripts", "cloudflare", "_headers");
const TAILWIND_CSS = join(DIST, "tailwind.css");

if (!existsSync(TAILWIND_CSS)) {
    console.error("build-site: dist/tailwind.css is missing; run `npm run build:css` first (or `npm run build`).");
    process.exit(1);
}

// Rebuild the directory but keep the compiled stylesheet, which the CSS step writes here.
mkdirSync(DIST, { recursive: true });
for (const entry of readdirSync(DIST)) {
    if (entry === "tailwind.css") continue;
    rmSync(join(DIST, entry), { recursive: true, force: true });
}

for (const file of STATIC_FILES) copyFileSync(join(ROOT, file), join(DIST, file));
cpSync(join(ROOT, "data"), join(DIST, "data"), { recursive: true });
copyFileSync(HEADERS_FILE, join(DIST, "_headers"));

// The pages link "dist/tailwind.css", so the deployed copy lives one level down. The root copy stays so the
// existing `python3 -m http.server` flow keeps working from the repository root.
mkdirSync(join(DIST, "dist"), { recursive: true });
copyFileSync(TAILWIND_CSS, join(DIST, "dist", "tailwind.css"));

// Fail the build if a modular facet points at a data file that did not ship.
const config = JSON.parse(readFileSync(join(DIST, "data", "facets.config.json"), "utf8"));
const missing = config.facets
    .map((facet) => facet.source)
    .filter(Boolean)
    .filter((source) => !existsSync(join(DIST, source)));
if (missing.length) {
    console.error(`build-site: modular facet data is missing from dist/: ${missing.join(", ")}`);
    process.exit(1);
}

function countFiles(directory) {
    return readdirSync(directory, { withFileTypes: true }).reduce(
        (total, entry) => total + (entry.isDirectory() ? countFiles(join(directory, entry.name)) : 1),
        0,
    );
}

console.log(`build-site: dist/ assembled (${countFiles(DIST)} files) for Cloudflare Pages.`);
