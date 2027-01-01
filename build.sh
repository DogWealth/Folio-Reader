#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="$ROOT/dist"
DEPS="$ROOT"
QUICK=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --quick|-q|-Quick)
      QUICK=1
      shift
      ;;
    --target|-t)
      TARGET="$2"
      shift 2
      ;;
    --deps|-d)
      DEPS="$2"
      shift 2
      ;;
    *)
      echo "Usage: $0 [--quick] [--target <dir>] [--deps <dir>]" >&2
      exit 1
      ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "build.sh is for macOS. On Windows, run .\\build.ps1 instead." >&2
  exit 1
fi

ARCH="$(uname -m)"
case "$ARCH" in
  arm64) SWIFT_TARGET="arm64-apple-macosx14.0" ;;
  x86_64) SWIFT_TARGET="x86_64-apple-macosx14.0" ;;
  *)
    echo "Unsupported macOS architecture: $ARCH" >&2
    exit 1
    ;;
esac

# Prefer node on PATH; fall back to cached portable Node.js in sdk/node/.
if ! command -v node >/dev/null 2>&1; then
  for candidate in "$DEPS"/sdk/node/node-*-darwin-*/bin; do
    if [[ -x "$candidate/node" ]]; then
      export PATH="$candidate:$PATH"
      break
    fi
  done
fi

MODS="$DEPS/node_modules"
if [[ ! -x "$MODS/.bin/esbuild" ]]; then
  echo "Dependencies not installed. Run ./prepare.sh first." >&2
  exit 1
fi

APP_BUNDLE="$TARGET/知页 Folio.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
APP_DIR="$RES_DIR/app"
LICENSES_DIR="$RES_DIR/licenses"

mkdir -p "$MACOS_DIR" "$APP_DIR"

if [[ "$QUICK" -eq 0 ]]; then
  DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
  if [[ -z "$DEV_DIR" || ! -d "$DEV_DIR" ]]; then
    echo "macOS Command Line Tools not found. Install them with: xcode-select --install" >&2
    exit 1
  fi
  if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "swiftc not found under $DEV_DIR." >&2
    exit 1
  fi

  echo "Compiling macOS Swift host ($SWIFT_TARGET)..."
  xcrun swiftc -O \
    -target "$SWIFT_TARGET" \
    -framework Cocoa \
    -framework WebKit \
    -framework Security \
    -framework UniformTypeIdentifiers \
    -lsqlite3 \
    "$ROOT"/macos/*.swift \
    -o "$MACOS_DIR/Folio"

  cp "$ROOT/macos/Info.plist.template" "$CONTENTS/Info.plist"
  plutil -lint "$CONTENTS/Info.plist" >/dev/null

  # Generate Folio.icns from Folio.ico using built-in sips + iconutil.
  ICON_TMP="$(mktemp -d)"
  trap 'rm -rf "$ICON_TMP"' EXIT
  ICONSET="$ICON_TMP/Folio.iconset"
  mkdir -p "$ICONSET"
  BASE_PNG="$ICON_TMP/base.png"
  sips -s format png "$ROOT/Folio.ico" --out "$BASE_PNG" >/dev/null
  for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" "$BASE_PNG" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
    dbl=$((sz * 2))
    sips -z "$dbl" "$dbl" "$BASE_PNG" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$RES_DIR/Folio.icns"

  # Record codex CLI path if available at build time (mirrors build.ps1).
  if CODEX_PATH="$(command -v codex 2>/dev/null || true)" && [[ -n "$CODEX_PATH" ]]; then
    printf '%s' "$CODEX_PATH" > "$RES_DIR/cli.txt"
  else
    rm -f "$RES_DIR/cli.txt"
  fi

  # Copy PDF.js runtime assets, KaTeX, Inter font, and open-source licenses.
  for sub in cmaps standard_fonts wasm iccs; do
    rm -rf "$APP_DIR/$sub"
    cp -R "$MODS/pdfjs-dist/$sub" "$APP_DIR/$sub"
  done
  cp "$MODS/pdfjs-dist/build/pdf.worker.min.mjs" "$APP_DIR/worker.js"
  cp "$MODS/@fontsource-variable/inter/files/inter-latin-wght-normal.woff2" "$APP_DIR/inter.woff2"
  rm -rf "$APP_DIR/fonts"
  cp -R "$MODS/katex/dist/fonts" "$APP_DIR/fonts"
  cp "$MODS/katex/dist/katex.min.css" "$APP_DIR/katex.min.css"

  mkdir -p "$LICENSES_DIR"
  for dep in pdfjs-dist katex lucide marked dompurify @fontsource-variable/inter; do
    name="${dep##*/}"
    for lic in "$MODS/$dep"/LICENSE*; do
      if [[ -f "$lic" ]]; then
        cp "$lic" "$LICENSES_DIR/${name}.txt"
        break
      fi
    done
  done
fi

cp "$ROOT/index.html" "$ROOT/style.css" "$APP_DIR/"
NODE_PATH="$MODS" "$MODS/.bin/esbuild" "$ROOT/main.js" \
  --bundle --format=esm --target=safari17 --minify \
  "--outfile=$APP_DIR/main.js"

# Ad-hoc sign so Apple Silicon macOS accepts the bundle cleanly.
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Built $APP_BUNDLE"
