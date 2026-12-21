# Serve the periodic table inspector over HTTP for local review.
# The app loads its data with fetch, so it must be served rather than opened as a file.

# Port defaults: latest 8001, dev 8000. Override with PORT=... on the command line.
latest_port := env_var_or_default("LATEST_PORT", "8001")
dev_port := env_var_or_default("DEV_PORT", "8000")

# Folder for the dev version (the unmerged consolidation): a sibling of this checkout. Override with PERIODIC_DEV_DIR.
dev_dir := env_var_or_default("PERIODIC_DEV_DIR", justfile_directory() / "../periodic-table-inspector-consolidate")

default:
    @just --list

# Refresh the browser-target database that the CSS build reads (silences the caniuse-lite warning).
update-browsers:
    npx --yes update-browserslist-db@latest

# Compile the stylesheet the pages link (dist/tailwind.css). dist/ is git-ignored and rebuilt here.
build-css:
    @test -d node_modules || npm install --no-audit --no-fund
    npm run build:css

# Assemble the deployable site in dist/ (pages, scripts, compiled CSS, data and _headers).
build: build-css
    npm run build:site

# Serve dist/ through the Cloudflare Pages runtime. npx downloads wrangler on first use; no account is needed.
# Local state goes under dist/ so the checkout stays clean (dist/ is git-ignored).
preview: build
    npx --yes wrangler pages dev dist --persist-to dist/.wrangler

# Serve the latest version: this checkout, which is main.
serve-latest PORT=latest_port: build-css
    @echo "latest (main) at http://localhost:{{PORT}}  (Ctrl+C to stop)"
    cd "{{justfile_directory()}}" && python3 -m http.server {{PORT}}

# Serve the dev version: the consolidation worktree, not yet merged.
serve-dev PORT=dev_port:
    @test -f "{{dev_dir}}/index.html" || { echo "no dev version at {{dev_dir}}; set PERIODIC_DEV_DIR" >&2; exit 1; }
    @echo "dev (consolidation) at http://localhost:{{PORT}}  (Ctrl+C to stop)"
    cd "{{dev_dir}}" && python3 -m http.server {{PORT}}

# Check facet registry, lenses, status values and citations (data/facets.config.json, data/schemas/).
validate: test-js build-css
    python3 scripts/validate_facets.py

# Create an annotated release tag locally. Refuses unless VERSION is X.Y.Z, the branch is main, the tree is clean,
# the tag is new, and validation passes. It never pushes: pushing a tag is outward and needs the owner's sign-off.
tag VERSION:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! [[ "{{VERSION}}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "tag: VERSION must look like 0.1.0, got '{{VERSION}}'" >&2; exit 1
    fi
    if [ "$(git branch --show-current)" != "main" ]; then
        echo "tag: switch to main first" >&2; exit 1
    fi
    if [ -n "$(git status --porcelain)" ]; then
        echo "tag: working tree is not clean" >&2; exit 1
    fi
    if git rev-parse -q --verify "refs/tags/v{{VERSION}}" >/dev/null; then
        echo "tag: v{{VERSION}} already exists" >&2; exit 1
    fi
    just validate
    git tag -a "v{{VERSION}}" -m "Release v{{VERSION}}"
    echo "Tagged v{{VERSION}} at $(git rev-parse --short HEAD). Not pushed."
    echo "To publish the tag, the owner runs: git push origin v{{VERSION}} (sign-off gate)."

# Browser-side tests (jsdom) and data contracts. Installs node_modules on first run; no browser is needed.
test-js:
    @test -d node_modules || npm install --no-audit --no-fund
    npm test

# Publish the site to GitHub Pages now, from main. Runs the manual Pages workflow. Outward: it asks for a typed yes.
# Validation runs first, so a failing data check stops the publish.
publish:
    #!/usr/bin/env bash
    set -euo pipefail
    just validate
    if [ "$(git branch --show-current)" != "main" ]; then
        echo "publish: switch to main first" >&2; exit 1
    fi
    if [ -n "$(git status --porcelain)" ]; then
        echo "publish: working tree is not clean; commit or stash first" >&2; exit 1
    fi
    git fetch -q origin main
    if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
        echo "publish: local main is not the same as origin/main; push first" >&2; exit 1
    fi
    echo "This starts the Pages workflow for $(git rev-parse --short HEAD) on baseline0/periodic-table-inspector."
    read -r -p "Type yes to publish: " ans
    if [ "$ans" != "yes" ]; then echo "publish: cancelled"; exit 1; fi
    before="$(gh run list --workflow pages.yml --limit 1 --json databaseId --jq '.[0].databaseId // 0')"
    gh workflow run pages.yml --ref main
    # Find the run this call started: the newest id after the trigger.
    run=""
    for _ in $(seq 1 30); do
        sleep 2
        run="$(gh run list --workflow pages.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
        [ "$run" != "$before" ] && break
    done
    echo "Pages run $run started. Waiting for it to finish..."
    if gh run watch "$run" --exit-status >/dev/null 2>&1; then
        repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
        url="$(gh api "repos/$repo/pages" --jq .html_url 2>/dev/null || true)"
        if [ -n "$url" ]; then
            echo "Published: $url"
        else
            echo "Deployed, but GitHub returned no Pages URL. Check https://github.com/$repo/settings/pages" >&2
        fi
    else
        echo "publish: run $run failed. Log: gh run view $run --log-failed" >&2
        exit 1
    fi
