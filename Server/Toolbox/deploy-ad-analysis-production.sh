#!/usr/bin/env bash
# Provision and deploy the production AdAnalysisWorker from its git-ignored
# wrangler.production.toml. Safe to re-run: the D1 database and secrets that
# already exist are kept. Run it in the toolbox from the repository root:
#   scripts/server-toolbox.sh Server/Toolbox/deploy-ad-analysis-production.sh
# The first run needs AD_ANALYSIS_OPENAI_API_KEY (v3 on GPT-6.1 Terra, the
# default model) and AD_ANALYSIS_GEMINI_API_KEY in Server/Toolbox/cloudflare.env.
set -euo pipefail

root=/work
worker_dir="$root/Server/AdAnalysisWorker"
config=wrangler.production.toml
database=opencast-ad-analysis-production
placeholder=REPLACE_WITH_D1_DATABASE_ID
host=opencast-ad-analysis.mkcs.dev

step() { printf '\n==> %s\n' "$*"; }
wrangler() { "$root/node_modules/.bin/wrangler" "$@"; }
has_secret() { wrangler secret list --config "$config" 2>/dev/null | grep -qw "$1"; }

if [[ -z "${CLOUDFLARE_API_TOKEN:-}" || -z "${CLOUDFLARE_ACCOUNT_ID:-}" ]]; then
  echo "Set CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID in Server/Toolbox/cloudflare.env." >&2
  exit 1
fi
[[ -f "$worker_dir/$config" ]] || { echo "Missing $worker_dir/$config" >&2; exit 1; }

if [[ ! -d "$root/node_modules/wrangler" ]]; then
  step "Installing dependencies"
  (cd "$root" && yarn install --immutable)
fi

cd "$worker_dir"

if grep -q "$placeholder" "$config"; then
  step "D1 database $database"
  if ! wrangler d1 info "$database" >/dev/null 2>&1; then
    wrangler d1 create "$database"
  fi
  database_id="$(wrangler d1 info "$database" --json | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1)"
  if [[ -z "$database_id" ]]; then
    echo "Couldn't read the database ID of $database." >&2
    exit 1
  fi
  sed -i "s/$placeholder/$database_id/" "$config"
fi

# wrangler deploy does not run migrations; applied ones are skipped.
step "D1 migrations"
wrangler d1 migrations apply "$database" --remote --config "$config"

# Before the deploy: the default v3 model (GPT-6.1 Terra) fails every job
# without it.
if ! has_secret OPENAI_API_KEY; then
  step "Setting OPENAI_API_KEY"
  if [[ -z "${AD_ANALYSIS_OPENAI_API_KEY:-}" ]]; then
    echo "Set AD_ANALYSIS_OPENAI_API_KEY in Server/Toolbox/cloudflare.env and run again." >&2
    exit 1
  fi
  printf '%s' "$AD_ANALYSIS_OPENAI_API_KEY" | wrangler secret put OPENAI_API_KEY --config "$config"
fi

step "Deploying opencast-ad-analysis"
wrangler deploy --config "$config"

if ! has_secret GEMINI_API_KEY; then
  step "Setting GEMINI_API_KEY"
  if [[ -z "${AD_ANALYSIS_GEMINI_API_KEY:-}" ]]; then
    echo "Set AD_ANALYSIS_GEMINI_API_KEY in Server/Toolbox/cloudflare.env and run again." >&2
    exit 1
  fi
  printf '%s' "$AD_ANALYSIS_GEMINI_API_KEY" | wrangler secret put GEMINI_API_KEY --config "$config"
fi

if ! has_secret CHALLENGE_SOURCE_HASH_KEY; then
  step "Setting CHALLENGE_SOURCE_HASH_KEY"
  openssl rand -base64 32 | tr -d '\n' | wrangler secret put CHALLENGE_SOURCE_HASH_KEY --config "$config"
fi

# Optional bearer lane for Debug builds and simulators (OPENCAST_AD_ANALYSIS_CLIENT_TOKEN).
if [[ -n "${AD_ANALYSIS_CLIENT_TOKEN:-}" ]] && ! has_secret AD_ANALYSIS_CLIENT_TOKEN; then
  step "Setting AD_ANALYSIS_CLIENT_TOKEN"
  printf '%s' "$AD_ANALYSIS_CLIENT_TOKEN" | wrangler secret put AD_ANALYSIS_CLIENT_TOKEN --config "$config"
fi

step "Health"
for _ in 1 2 3 4 5 6; do
  if curl -fsS "https://$host/health"; then
    echo
    step "Done"
    echo "Ad analysis server: https://$host"
    exit 0
  fi
  sleep 10
done
echo "https://$host/health did not answer yet; the custom domain can take a few minutes." >&2
exit 1
