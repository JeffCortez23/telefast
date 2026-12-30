#!/usr/bin/env bash
# Zero-Gradle, 100% pure Rust ARM64 Android APK builder (egui + wgpu + NativeActivity).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
NDK="${ANDROID_NDK_HOME:-$SDK/ndk/28.2.13676358}"
BUILD_TOOLS="$(ls -1 "$SDK/build-tools" | sort -V | tail -n1)"
PLATFORM="$(ls -1 "$SDK/platforms" | sort -V | tail -n1)"
AAPT2="$SDK/build-tools/$BUILD_TOOLS/aapt2"
ZIPALIGN="$SDK/build-tools/$BUILD_TOOLS/zipalign"
APKSIGNER="$SDK/build-tools/$BUILD_TOOLS/apksigner"
ANDROID_JAR="$SDK/platforms/$PLATFORM/android.jar"

if [ -f "$ROOT/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT/.env"
  set +a
fi

OUT_DIR="$ROOT/target/android-rs"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR/lib/arm64-v8a"

echo "==> [1/4] Building 100% Rust ARM64 cdylib (telefast-mobile-rs)..."
ANDROID_NDK_HOME="$NDK" cargo ndk -t arm64-v8a -o "$OUT_DIR/lib" build \
  -p telefast-mobile-rs --lib --release

echo "==> [2/4] Linking AndroidManifest.xml with aapt2..."
"$AAPT2" link \
  -o "$OUT_DIR/unaligned.apk" \
  -I "$ANDROID_JAR" \
  --manifest "$ROOT/android-rs/AndroidManifest.xml" \
  --min-sdk-version 26 \
  --target-sdk-version 35

echo "==> [3/4] Packaging libtelefast_mobile_rs.so into APK..."
(cd "$OUT_DIR" && zip -0 -q -u "$OUT_DIR/unaligned.apk" "lib/arm64-v8a/libtelefast_mobile_rs.so")

"$ZIPALIGN" -f -p 4 "$OUT_DIR/unaligned.apk" "$OUT_DIR/aligned.apk"

KEYSTORE="$HOME/.android/debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
  mkdir -p "$HOME/.android"
  keytool -genkey -v -keystore "$KEYSTORE" -storepass android -alias androiddebugkey \
    -keypass android -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=TeleFast Debug,O=TeleFast,C=US"
fi

echo "==> [4/4] Signing APK..."
FINAL_APK="$ROOT/target/telefast-rust-arm64.apk"
"$APKSIGNER" sign \
  --ks "$KEYSTORE" \
  --ks-pass pass:android \
  --key-pass pass:android \
  --out "$FINAL_APK" \
  "$OUT_DIR/aligned.apk"

echo "✓ Built 100% pure Rust APK: $FINAL_APK ($(du -h "$FINAL_APK" | cut -f1))"
