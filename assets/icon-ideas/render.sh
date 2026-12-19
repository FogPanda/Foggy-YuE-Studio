#!/bin/bash
# Regenerate the Foggy icon concept PNGs from the app's SwiftUI mascot.
# Usage: bash assets/icon-ideas/render.sh [output-directory]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/assets/icon-ideas}"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/foggy-icon-render.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT

# On Macs where the default toolchain is only Command Line Tools, prefer Xcode's SwiftUI SDK.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

swiftc -parse-as-library \
  "$ROOT/app/YuEStudio/Sources/YuEStudio/Mascot.swift" \
  "$ROOT/assets/icon-ideas/RenderFoggyIcons.swift" \
  -o "$BUILD_DIR/render-foggy-icons"

"$BUILD_DIR/render-foggy-icons" "$OUT"
