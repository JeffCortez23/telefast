#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# Load local .env if present (never committed) so API_ID / API_HASH embed at build time.
if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

if [ -z "${ANDROID_NDK_HOME:-}" ]; then
  if [ -d "$HOME/Android/Sdk/ndk/28.2.13676358" ]; then
    export ANDROID_NDK_HOME="$HOME/Android/Sdk/ndk/28.2.13676358"
  elif [ -d "$HOME/Android/Sdk/ndk/27.0.12077973" ]; then
    export ANDROID_NDK_HOME="$HOME/Android/Sdk/ndk/27.0.12077973"
  fi
fi

TARGETS=("${@:-arm64-v8a}")
ARGS=()
for t in "${TARGETS[@]}"; do
  ARGS+=(-t "$t")
done

OUT_DIR="$ROOT_DIR/mobile/android/app/src/main/jniLibs"
mkdir -p "$OUT_DIR"

cargo ndk "${ARGS[@]}" -o "$OUT_DIR" build -p telefast-mobile-ffi --release
echo "Built TeleFast Rust FFI libraries in $OUT_DIR"
