#!/usr/bin/env bash
# Shared helpers for the mise tasks. Sourced, not run.
set -euo pipefail

SITE_URL="${SITE_URL:-https://shame.skogai.se}"
API_URL="${API_URL:-https://shame.api.skogai.se}"
API_CONFIG="worker/wrangler.toml"
SITE_CONFIG="wrangler.jsonc"
KEYS=(squad disses shame match)

dry_run_note() {
  [ "$1" = "true" ] || printf '(dry run; pass --apply to do it for real)\n'
}

# live KEY -> the live JSON, pretty-printed; fails on HTTP errors.
live() { curl -fsS -m 15 "$API_URL/data/$1" | jq .; }

# drift KEY -> diff from live to repo; returns 1 when they differ, 2 on errors.
drift() {
  local json
  json=$(live "$1") || return 2
  diff -u --label "live/$1" --label "repo/$1" \
    <(jq -S . <<<"$json") <(jq -S . "public/data/$1.json")
}

# fallback -> what public/fallback-data.js should contain.
fallback() {
  printf '%s\n' "// FALLBACK DATA — used when fetch() can't reach data/*.json (editor, file://, offline)"
  printf 'window.__FALLBACK_DATA__ = '
  (cd public/data && jq -n '[inputs | {(input_filename | rtrimstr(".json")): .}] | add' \
    "${KEYS[@]/%/.json}") | sed '$ s/$/;/'
}
