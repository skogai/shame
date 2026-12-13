# shame.skogai.se

Roasts a DOTA2 squad. To just look at it, open `public/index.html` in a browser;
it works offline with bundled data.

The site and the API are two Cloudflare Workers. Everything runs through mise:

```bash
mise trust && mise install      # once: gets wrangler, node and jq
mise x -- wrangler login        # once: opens the browser
mise run status                 # is it up?
mise run deploy --apply         # put it online
```

## What you get

- **`shame.skogai.se`** — the static site (Cloudflare Worker `shame`, static assets)
- **`shame.api.skogai.se`** — tiny API Worker for reading/writing JSON
  (worker name `shame-api`; also reachable at `shame-api.<sub>.workers.dev`)
- **In-page admin panel** — press **`~`** anywhere on the site, enter your
  password, edit any roast or stat, hit SAVE. Live in ~5 seconds for everyone.

---

## STARTING FROM NOTHING

Only needed on a new Cloudflare account. Change the account id in `mise.toml`,
`wrangler.jsonc` and `worker/wrangler.toml` first.

```bash
mise x -- wrangler kv namespace create SHAME_KV   # id goes in worker/wrangler.toml
mise x -- wrangler d1 create shame-db             # database_id goes in worker/wrangler.toml
mise run deploy --apply
mise x -- wrangler secret put ADMIN_PASSWORD -c worker/wrangler.toml
```

Add `shame.skogai.se` as a custom domain on the `shame` Worker in the dashboard.
An empty store cannot be compared, so seed the roasts once from the `~` panel;
after that `data:push` works.

---

## DAILY USE

### Add new trash talk

1. Open <https://shame.skogai.se>
2. Press **`~`**
3. Type the password
4. Pick a tab (TRASH TALK / SQUAD / WALL OF SHAME / MATCH AUTOPSY)
5. Edit, hit SAVE. Live for everyone in ~5s.

### Add a new match autopsy

See `tools/opendota-to-match.md`. Two ways:

- **Via admin panel:** open the Match Autopsy tab in the admin panel, paste
  the new match JSON, hit SAVE.
- **Via curl:**

  ```bash
  curl -X PUT $WORKER/data/match \
    -H "authorization: Bearer $TOKEN" \
    -H "content-type: application/json" \
    --data @new-match.json
  ```

### Deploy after changing code

```bash
mise run deploy            # dry run: shows what would happen
mise run deploy --apply    # check, migrate, deploy API and site
```

Pushing to `master` deploys nothing; only this command does.

### Keep the repo and the live roasts in step

A deploy never touches the live roasts.

```bash
mise run data:diff            # what differs
mise run data:pull            # save edits made with ~ into the repo
mise run data:push --apply    # overwrite live with the repo; asks for the password
```

---

## STATIC-ONLY MODE (no worker)

If you want a static site with no editable backend:

1. Skip step 1 (worker).
2. Leave `__WORKER_URL__` as `''` in `index.html`.
3. The data loader uses the bundled `fallback-data.js`.
4. To update content: edit the JSON file, `mise run data:fallback`, redeploy.

The admin panel still opens with `~` but operates in OFFLINE PREVIEW (changes
don't persist). Useful for trying out a new burn before committing.

---

## STRUCTURE

```
.                              repo root
├── mise.toml, mise-tasks/     tools and commands (`mise tasks`)
├── wrangler.jsonc             config for the site
├── public/                    static site → Worker `shame`
│   ├── index.html
│   ├── data-loader.js
│   ├── data/                  starting JSON (also the static fallback)
│   │   ├── squad.json
│   │   ├── disses.json
│   │   ├── shame.json
│   │   └── match.json
│   ├── components/
│   │   └── admin.jsx          press ~ to open
│   └── ...
├── worker/                    Cloudflare Worker → admin API
│   ├── src/index.js
│   └── wrangler.toml
├── tools/
│   └── opendota-to-match.md   how to import a new match
└── README.md                  this file
```

---

## TROUBLESHOOTING

- **"This Worker does not exist on your account"** — the wrong Cloudflare
  account. The right one is pinned in `mise.toml` and both wrangler configs.
- **Authentication error** — a `CLOUDFLARE_API_TOKEN` in your shell wins over
  the wrangler login. `unset CLOUDFLARE_API_TOKEN`.

- **`~` doesn't open the panel** — focus is on an input/textarea; click empty
  space first.
- **"OFFLINE PREVIEW" shown when authed** — `__WORKER_URL__` not set in
  index.html. Fix and redeploy.
- **401 on save** — wrong password, or `ADMIN_PASSWORD` secret not set on the
  worker. Run
  `mise x -- wrangler secret put ADMIN_PASSWORD -c worker/wrangler.toml`.
- **Changes not showing** — the worker caches reads at the edge for 5 seconds.
  Wait, then hard-refresh.
- **Worker quota** — Free plan: 100k requests/day, plenty.
- **KV write limits** — 1 write/key/sec. Don't smash the SAVE button.
