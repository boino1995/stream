#!/usr/bin/env sh
set -eu

: "${GITHUB_REPO:?GITHUB_REPO is required}"
: "${GITHUB_TOKEN:?GITHUB_TOKEN is required}"

REPO_DIR="/app/repo"
LOG_DIR="/var/log/app"
mkdir -p "$LOG_DIR"

# Clone or update repo
if [ ! -d "$REPO_DIR/.git" ]; then
  git clone --depth 1 "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPO}.git" "$REPO_DIR"
else
  git -C "$REPO_DIR" remote set-url origin "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPO}.git"
  git -C "$REPO_DIR" pull --ff-only
fi

# Scrub token from .git/config
git -C "$REPO_DIR" remote set-url origin "https://github.com/${GITHUB_REPO}.git"

# Locate and unzip streamlite1.zip
ZIP_PATH=""
for candidate in \
  "$REPO_DIR/streamlite1.zip" \
  "$REPO_DIR/streamlite/streamlite1.zip"
do
  if [ -f "$candidate" ]; then
    ZIP_PATH="$candidate"
    break
  fi
done

if [ -n "$ZIP_PATH" ]; then
  UNZIP_TMP="/tmp/streamlite_unzip"
  rm -rf "$UNZIP_TMP"
  mkdir -p "$UNZIP_TMP"
  unzip -q -o "$ZIP_PATH" -d "$UNZIP_TMP"

  # Handle either <zip>/streamlite/... or <zip>/server.ts directly
  if [ -d "$UNZIP_TMP/streamlite" ]; then
    SRC_DIR="$UNZIP_TMP/streamlite"
  elif [ -f "$UNZIP_TMP/server.ts" ]; then
    SRC_DIR="$UNZIP_TMP"
  else
    echo "ERROR: Unexpected structure inside $ZIP_PATH:" >&2
    find "$UNZIP_TMP" -maxdepth 3 >&2
    exit 1
  fi

  rm -rf "$REPO_DIR/streamlite"
  mkdir -p "$REPO_DIR/streamlite"
  cp -a "$SRC_DIR/." "$REPO_DIR/streamlite/"
fi

cd "$REPO_DIR/streamlite"
npm ci --no-audit --no-fund || npm install --no-audit --no-fund
npx --yes tsx --version >/dev/null 2>&1 || npm install --no-save --no-audit --no-fund tsx

cat <<'EOF' > "$REPO_DIR/streamlite/vite.config.ts"
import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import path from 'path';
import { defineConfig, loadEnv } from 'vite';

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, '.', '');

  return {
    plugins: [react(), tailwindcss()],

    define: {
      'process.env.GEMINI_API_KEY': JSON.stringify(env.GEMINI_API_KEY),
    },

    resolve: {
      alias: {
        '@': path.resolve(__dirname, '.'),
      },
    },

    server: {
      allowedHosts: true,
      hmr: { port: 24680 },
    },
  };
});
EOF

echo "Starting streamlite server.ts..."
set +e
npx tsx server.ts 2>&1 | tee -a "$LOG_DIR/tsss.out"
code=$?
set -e

echo "server.ts exited with code $code"
tail -n 100 "$LOG_DIR/tsss.out" || true
exit "$code"
