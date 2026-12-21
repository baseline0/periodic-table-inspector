# Cloudflare Pages

This slice makes the static site deployable on Cloudflare Pages. It adds configuration and documentation only:
nothing is deployed, and no Cloudflare credentials are used or stored in the repository.

## Configuration

| File | Purpose |
|---|---|
| `wrangler.toml` | Project name `periodic-table-inspector`, `compatibility_date`, and `pages_build_output_dir = "dist"`. |
| `scripts/build-site.mjs` | Assembles `dist/` (see below). Run by `npm run build` / `just build`. |
| `scripts/cloudflare/_headers` | Response headers, copied to `dist/_headers` by the build. |

No `_redirects` file is needed: every page is a real file (`/`, `/index.html`, `/methodology.html`) and there is no
client-side routing. Add one only if a future route must be rewritten.

## Build output

`npm run build` compiles Tailwind, then assembles this in `dist/`:

    index.html  methodology.html  app.js  core.js  styles.css
    _headers
    data/            elements.json, facets.config.json, facets/*.json, schemas/
    dist/tailwind.css

The pages link `dist/tailwind.css`, so the deployed stylesheet sits one level down inside the output root. The copy at
`dist/tailwind.css` (the CSS build's own output) remains for the repository-root `python3 -m http.server` flow.
`dist/` is git-ignored.

## Local preview

    just build
    npx wrangler pages dev dist --persist-to dist/.wrangler

`npx` downloads wrangler on first use. The local runtime needs no Cloudflare account or login. The
`--persist-to` flag keeps wrangler's local state inside the git-ignored `dist/`.

## Deploys

Authenticate once with `npx wrangler login`, or set `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` in the
environment. Create the project once if it does not exist:

    npx wrangler pages project create periodic-table-inspector

Then, from a checkout with the build assembled:

    # Preview deployment: returns a unique preview URL, keeps production untouched.
    npx wrangler pages deploy dist --project-name periodic-table-inspector --branch <branch>

    # Production deployment (the project's production branch, normally main).
    npx wrangler pages deploy dist --project-name periodic-table-inspector

Deploys are outward actions: the owner runs them, not an agent.

## Custom domain

1. Open **Workers & Pages → periodic-table-inspector → Custom domains** in the Cloudflare dashboard.
2. Choose **Set up a domain**, enter the hostname (for example `periodic-table.example.com`), and continue.
3. If the zone is on Cloudflare, the CNAME is created for you. Otherwise add a CNAME at the DNS provider pointing at
   `periodic-table-inspector.pages.dev`.
4. Wait for the certificate to issue; the domain then serves the same deployment as the `*.pages.dev` URL.

## Headers and caching

`dist/_headers` sets `X-Content-Type-Options`, `Referrer-Policy`, `Permissions-Policy` and a Content-Security-Policy.
There is no `X-Frame-Options`: the table supports embedding (`?embed=1`), so the CSP allows framing
(`frame-ancestors *`) while the app only posts messages outward. HTML revalidates on every request; scripts, styles and
data cache for an hour until filenames are content-hashed.

## Deferred capabilities

This slice stays static. These are deliberately out of scope:

- **Pages Functions** (`functions/`): no server-side code, API or form handling yet.
- **KV, D1, R2**: no bindings; the JSON data ships as static files.
- **Cloudflare Access**: the site is public; no authentication or zero-trust policy is configured.
