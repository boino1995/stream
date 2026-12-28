#!/usr/bin/env sh
set -eu

: "${GITHUB_REPO:?GITHUB_REPO is required}"
: "${GITHUB_TOKEN:?GITHUB_TOKEN is required}"

REPO_DIR="/app/repo"
APP_DIR="$REPO_DIR/streamlite"
LOG_DIR="/var/log/app"
mkdir -p "$LOG_DIR" /var/www/html/json

export NODE_ENV="${NODE_ENV:-production}"
export PORT="${PORT:-7000}"
export PIP_BREAK_SYSTEM_PACKAGES=1
export PIP_NO_CACHE_DIR=1
export NPM_CONFIG_UPDATE_NOTIFIER=false
export NPM_CONFIG_FUND=false
export NPM_CONFIG_AUDIT=false

# URL-encode token characters if needed for git remote URLs
ENCODED_TOKEN=$(node -e 'console.log(encodeURIComponent(process.argv[1] || ""))' "$GITHUB_TOKEN")

# Clone or update repo
if [ ! -d "$REPO_DIR/.git" ]; then
  git clone --depth 1 "https://x-access-token:${ENCODED_TOKEN}@github.com/${GITHUB_REPO}.git" "$REPO_DIR"
else
  git -C "$REPO_DIR" remote set-url origin "https://x-access-token:${ENCODED_TOKEN}@github.com/${GITHUB_REPO}.git"
  if ! git -C "$REPO_DIR" pull --ff-only; then
    git -C "$REPO_DIR" fetch --depth 1 origin
    git -C "$REPO_DIR" reset --hard FETCH_HEAD
  fi
fi

# Scrub token from .git/config immediately
git -C "$REPO_DIR" remote set-url origin "https://github.com/${GITHUB_REPO}.git"

# Locate and unzip streamlite1.zip
ZIP_PATH=""
for candidate in \
  "$REPO_DIR/streamlite1.zip" \
  "$APP_DIR/streamlite1.zip"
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

  if [ -d "$UNZIP_TMP/streamlite" ]; then
    SRC_DIR="$UNZIP_TMP/streamlite"
  elif [ -f "$UNZIP_TMP/server.ts" ]; then
    SRC_DIR="$UNZIP_TMP"
  else
    echo "ERROR: Unexpected structure inside $ZIP_PATH:" >&2
    find "$UNZIP_TMP" -maxdepth 3 >&2
    exit 1
  fi

  rm -rf "$APP_DIR"
  mkdir -p "$APP_DIR"
  cp -a "$SRC_DIR/." "$APP_DIR/"
fi

cd "$APP_DIR"

# Install Node dependencies
npm ci --no-audit --no-fund || npm install --no-audit --no-fund
if ! ./node_modules/.bin/tsx --version >/dev/null 2>&1 && ! npx --yes tsx --version >/dev/null 2>&1; then
  npm install --no-save --no-audit --no-fund tsx
fi

# Write vite.config.ts after clone/unzip so changes are preserved
cat <<'EOF' > "$APP_DIR/vite.config.ts"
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

# Build production dist/ if a build script exists
if [ -f package.json ] && grep -q '"build"' package.json; then
  npm run build
fi

# Pre-install Python dependencies once before starting server
if command -v python3 >/dev/null 2>&1; then
  python3 -m pip install --break-system-packages --no-cache-dir requests beautifulsoup4 pywidevine lxml pwinput || true
fi

# Log run metadata and replace shell with tsx server process
{
  echo "=== $(date -u +%Y-%m-%dT%H:%M:%SZ) PID=$$ PORT=$PORT NODE_ENV=$NODE_ENV ==="
} >> "$LOG_DIR/tsss.out"

echo "Starting streamlite server.ts (PID=$$, PORT=$PORT, NODE_ENV=$NODE_ENV)..."

if [ -x "$APP_DIR/node_modules/.bin/tsx" ]; then
  exec "$APP_DIR/node_modules/.bin/tsx" server.ts 2>&1 | tee -a "$LOG_DIR/tsss.out"
else
  exec npx --yes tsx server.ts 2>&1 | tee -a "$LOG_DIR/tsss.out"
fi
