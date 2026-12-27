#!/usr/bin/env sh
set -eu

: "${GITHUB_REPO:?GITHUB_REPO is required}"
: "${GITHUB_TOKEN:?GITHUB_TOKEN is required}"

REPO_DIR="/app/repo"
LOG_DIR="/var/log/app"
mkdir -p "$LOG_DIR"

# Clone once on first start, or fast-forward if already present
if [ ! -d "$REPO_DIR/.git" ]; then
  git clone --depth 1 "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPO}.git" "$REPO_DIR"
else
  git -C "$REPO_DIR" remote set-url origin "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPO}.git"
  git -C "$REPO_DIR" pull --ff-only
fi

# Scrub token from .git/config after cloning
git -C "$REPO_DIR" remote set-url origin "https://github.com/${GITHUB_REPO}.git"

cd "$REPO_DIR/streamlite"
npm ci || npm install
npx --yes tsx --version >/dev/null 2>&1 || npm install --no-save tsx

exec npx tsx server.ts > "$LOG_DIR/tsss.out" 2>&1
