#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="${1:-$ROOT/dist}"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "prepare.sh is for macOS. On Windows, run .\\prepare.ps1 instead." >&2
  exit 1
fi

NODE_VER="v22.24.0"
ARCH="$(uname -m)"
case "$ARCH" in
  arm64)
    NODE_ARCH="arm64"
    NODE_SHA256="f9ae3f7a1f6b2824904a30a5c9bb0b9cd9ef0d8fbc1f1c9545adaa5bc8f071b8"
    ;;
  x86_64)
    NODE_ARCH="x64"
    NODE_SHA256="69056ebc84cffca68420333923a49f5add99040b42d3245d72d55f21b0f09322"
    ;;
  *)
    echo "Unsupported macOS architecture: $ARCH" >&2
    exit 1
    ;;
esac

has_modern_node() {
  command -v node >/dev/null 2>&1 || return 1
  command -v npm >/dev/null 2>&1 || return 1
  local major
  major="$(node -p 'parseInt(process.versions.node, 10)' 2>/dev/null || echo 0)"
  [[ "$major" -ge 20 ]]
}

if ! has_modern_node; then
  CACHE_DIR="$ROOT/sdk/node"
  NODE_NAME="node-${NODE_VER}-darwin-${NODE_ARCH}"
  NODE_DIR="$CACHE_DIR/$NODE_NAME"
  TARBALL="$CACHE_DIR/${NODE_NAME}.tar.xz"
  URL="https://nodejs.org/dist/${NODE_VER}/${NODE_NAME}.tar.xz"

  mkdir -p "$CACHE_DIR"
  if [[ ! -x "$NODE_DIR/bin/node" || ! -x "$NODE_DIR/bin/npm" ]]; then
    if [[ ! -f "$TARBALL" ]]; then
      echo "Downloading portable Node.js ${NODE_VER} (${NODE_ARCH}) into sdk/node/..."
      curl --fail --location --retry 2 -o "${TARBALL}.tmp" "$URL"
      mv "${TARBALL}.tmp" "$TARBALL"
    fi

    ACTUAL_SHA256="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
    if [[ "$ACTUAL_SHA256" != "$NODE_SHA256" ]]; then
      rm -f "$TARBALL"
      echo "Unexpected SHA-256 for ${TARBALL}: got ${ACTUAL_SHA256}, expected ${NODE_SHA256}" >&2
      exit 1
    fi

    echo "Extracting portable Node.js..."
    rm -rf "$NODE_DIR"
    tar -xJf "$TARBALL" -C "$CACHE_DIR"
  fi

  export PATH="$NODE_DIR/bin:$PATH"
fi

echo "Using node $(node -v) ($(command -v node)), npm $(npm -v)"

(
  cd "$ROOT"
  npm ci --no-audit --no-fund
)

"$ROOT/build.sh" --target "$TARGET" --deps "$ROOT"
