#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

TARGET="${1:-aarch64-apple-ios}"
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-15.0}"

cargo build --release --locked --target "$TARGET" -p telefast-mobile-ffi

OUT_DIR="$ROOT_DIR/mobile/ios/Frameworks"
mkdir -p "$OUT_DIR"
cp "$ROOT_DIR/target/$TARGET/release/libtelefast_mobile_ffi.a" "$OUT_DIR/libtelefast_mobile_ffi.a"

cat > "$ROOT_DIR/mobile/ios/Flutter/TeleFastRust.xcconfig" <<'EOF'
OTHER_LDFLAGS = $(inherited) -force_load "$(SRCROOT)/Frameworks/libtelefast_mobile_ffi.a" -framework Security -framework SystemConfiguration -lresolv
DEAD_CODE_STRIPPING = NO
STRIP_STYLE = non-global
EOF

echo "Built TeleFast iOS static library at $OUT_DIR/libtelefast_mobile_ffi.a"
