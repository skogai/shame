# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

`shame.skogai.se` — a static React site that roasts a DOTA2 squad, plus a tiny Cloudflare Worker that lets the trash talk be edited live. There is **no build step, no bundler, no test suite, no linter.** mise runs everything (`mise tasks`); `package.json` only exists so Cloudflare's GitHub build can install wrangler. JSX is transformed in the browser by `@babel/standalone`; React is loaded from `unpkg`.

If you find yourself wanting to add a build pipeline, stop and re-read this paragraph — the deliberate constraint is that `public/index.html` works when opened directly off disk.

## Layout (the parts that matter)

- `public/` — the site. Deployed as a Cloudflare Worker with Static Assets.
  - `index.html` — boots everything. Sets `window.__WORKER_URL__` (empty = static/offline mode).
  - `fallback-data.js` — inlined copy of `public/data/*.json`. Used when no worker is configured or fetch fails. Must stay in sync with the JSON files.
  - `data-loader.js` — synchronously hydrates `window.*` globals from fallback (fast path) or fetches from the worker with a 1.5s timeout per key (slow path). Dispatches `data-loaded`.
  - `data/{squad,disses,shame,match}.json` — canonical content. These four keys are hard-coded everywhere.
  - `app.jsx`, `components/*.jsx` — UI. Loaded by `index.html` as `type="text/babel"` after `data-loaded` fires.
  - `tweaks-panel.jsx` — visual-editor side panel (separate from the admin panel below).
- `worker/` — Cloudflare Worker `shame.api`. Source: `worker/src/index.js`. Wrangler config: `worker/wrangler.toml`.
- `wrangler.jsonc` — site config (`name = "shame"`, `assets.directory = "public"`). Deploys the static site as a **Worker with Static Assets** via `wrangler deploy`. The Cloudflare GitHub integration also runs this on every push.
- `tools/opendota-to-match.md` — agent-facing instructions for turning an OpenDota match JSON into a new `match.json` + autopsy roast lines.
- `DEPLOY.md`, `START_HERE.md` — human-facing setup docs. Read `START_HERE.md` first if you're orienting.

There are two wrangler config files: `worker/wrangler.toml` (the API Worker) and top-level `wrangler.jsonc` (the site). They are separate deploy targets. **Never run bare `wrangler deploy`/`wrangler dev` by hand** — it silently resolves whichever config is nearest your cwd, which is the classic way to deploy the wrong thing. Use the mise tasks (see below); they always pass the right `-c` flag from any directory. Both configs and `mise.toml` pin the Cloudflare account, because the wrangler login reaches several.

## Architecture

### Globals-as-state

Components don't import each other. Each `.jsx` file attaches things to `window.*`:

- `data-loader.js` populates `window.SQUAD`, `window.SQUAD_STATS`, `window.DISSES`, `window.SHAME_FEEDERS`, `window.SHAME_KDA`, `window.SHAME_DURATION`, `window.SHAME_FOUNTAIN`, `window.MATCH`.
- `components/shared.jsx` exports `window.SkogComponents` (Marquee, AgentTerminal, ToastBurns, ShameMeter, Donut).
- `components/{squad,pages,autopsy,admin}.jsx` register `window.SquadPage`, `window.SoloPage`, `window.WallOfShame`, `window.MatchAutopsyPage`, `window.AdminPanel`.
- `app.jsx` is the entry; it reads from `window.*` and renders.

Boot order is controlled by the script list in `index.html` — `shared.jsx` must come before consumers. If you add a component file, append it there.

### Worker API (`worker/src/index.js`)

| Route | Auth | Purpose |
|-------|------|---------|
| `POST /auth` | password in body | Verifies admin password |
| `GET /data/:key` | none | Returns JSON (5s edge cache). `match` = latest row from D1; others from KV |
| `PUT /data/:key` | `Bearer <ADMIN_PASSWORD>` | Writes JSON. `match` upserts into D1 (+ KV mirror); others to KV |
| `GET /list` | bearer | Dumps all KV keys |
| `GET /matches` | none | Match history summary, newest first (D1) |
| `GET /matches/:id` | none | Full shaped JSON for one match (D1) |
| `GET /trends` | none | Per-player aggregates across all matches (D1) |

`ALLOWED_KEYS` is hard-coded to `{squad, disses, shame, match}`. To introduce a new data key, you must update **all four** of: `worker/src/index.js`, `data-loader.js`, `fallback-data.js`, and the `applyToWindow`/state list in `components/admin.jsx`.

KV binding: `SHAME_KV` (id `991b275ce576427795c436d1d5cbc061` is committed in `worker/wrangler.toml`). `ADMIN_PASSWORD` is a Worker secret — set with `mise x -- wrangler secret put ADMIN_PASSWORD -c worker/wrangler.toml`.

### Match history (D1)

`squad`, `disses`, `shame` are KV singletons. `match` is special: it's backed by a
**Cloudflare D1** (SQLite) database `shame-db` so matches accumulate as history
instead of overwriting. `GET /data/match` still returns the same single-match JSON
shape the autopsy UI expects (the latest row's `raw` column), so the offline
fallback and frontend are unchanged.

- Schema + migrations: `worker/migrations/*.sql` (`matches`, `match_players`).
- D1 binding `SHAME_DB` in `worker/wrangler.toml`.
- Apply migrations with `mise run db:migrate --apply`.
- `PUT /data/match` upserts the match row + a `match_players` row per tracked
  squad player (any top-level key carrying `fight_part`; `enemy_carry` is
  excluded by that rule). KV still mirrors the latest match for `/list`/fallback.

### Admin panel (`components/admin.jsx`)

Press `` ` `` or `~` to toggle (suppressed when an input is focused). When `__WORKER_URL__` is empty, runs in **offline preview**: any password works, edits update `window.*` but don't persist. When configured, saves via `PUT /data/:key` and the live UI re-reads from updated globals (no full reload).

### Match autopsy roasts

The `MATCH_DISSES` object at the top of `components/autopsy.jsx` is hand-written per match and lives **alongside** `public/data/match.json`. When you import a new match (see `tools/opendota-to-match.md`), update both. Voice is "40+ dudes locker-room, specific numbers > generic insults."

### Visual editor hooks

`app.jsx` uses `/*EDITMODE-BEGIN*/.../*EDITMODE-END*/` markers around the `TWEAK_DEFAULTS` object and a `postMessage`-based protocol (`__edit_mode_*`) to integrate with an external visual editor. Don't reformat those markers or the surrounding JSON.

## Common commands

Tasks live in `mise-tasks/`, shared helpers in `lib/shame.sh`. Anything that changes live state is a dry run until you pass `--apply`.

```bash
xdg-open public/index.html       # just look at the site, no toolchain

mise run dev:site                # site on :8787
mise run dev:api                 # API on :8788, local KV and D1
mise run check                   # JSON valid, fallback in sync, worker parses
mise run status                  # site and API up? latest deploys

mise run deploy --apply          # check, migrate, deploy API and site
mise run deploy:site --apply     # or one at a time (deploy:api)

mise run data:diff               # repo vs live roasts
mise run data:pull               # live -> public/data + fallback-data.js
mise run data:push --apply       # public/data -> live; asks for the admin password
```

A deploy never touches the live roasts. Pushing to `master` also deploys the site (not the API) through Cloudflare's GitHub build.

After deploy, set `window.__WORKER_URL__` in `public/index.html` to the deployed API worker URL, then redeploy the site — otherwise the admin panel is stuck in offline preview.

## Editing gotchas

- **Editing `public/data/*.json`** only affects the static fallback. Live data lives in KV; either run `mise run data:push --apply`, or edit through the `~` admin panel.
- **`fallback-data.js` drift**: when the four JSON files change meaningfully, run `mise run data:fallback`; `mise run check` fails when it is stale.
- **Allowed-keys symmetry**: see the four-file list under "Worker API" before adding a new dataset.
- **Component boot order**: appending a new `components/X.jsx`? Add it to the `scripts` array in `index.html`, after `shared.jsx`.
- **No npm/test scaffolding**: don't `npm init` or add Jest/Vitest/etc. without explicit instruction — the no-toolchain stance is intentional.
