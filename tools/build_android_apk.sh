#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

GODOT_BIN="${GODOT_BIN:-godot}"
APKSIGNER="${APKSIGNER:-$HOME/Library/Android/sdk/build-tools/35.0.1/apksigner}"
PRESET_NAME="Android"
APK_REL="../dist/Chinese8Ball-arm64.apk"
APK_PATH="$ROOT_DIR/dist/Chinese8Ball-arm64.apk"

for cmd in make "$GODOT_BIN" unzip; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: Required command not found: $cmd" >&2
        exit 1
    fi
done

if [[ ! -x "$APKSIGNER" ]]; then
    echo "ERROR: apksigner not found or not executable at: $APKSIGNER" >&2
    exit 1
fi

echo "==> [1/5] Building Android arm64 GDExtension via make android-arm64..."
make android-arm64

echo "==> [2/5] Preparing output directory..."
mkdir -p "$ROOT_DIR/dist"
rm -f "$APK_PATH"

echo "==> [3/5] Importing Godot assets (headless)..."
"$GODOT_BIN" --headless --path "$ROOT_DIR/godot" --import

echo "==> [4/5] Exporting Android release APK ($PRESET_NAME)..."
"$GODOT_BIN" --headless --path "$ROOT_DIR/godot" --export-release "$PRESET_NAME" "$APK_REL"

echo "==> [5/5] Verifying APK contents and signature..."
if [[ ! -s "$APK_PATH" ]]; then
    echo "ERROR: Expected APK missing or empty: $APK_PATH" >&2
    exit 1
fi

APK_LISTING="$(unzip -l "$APK_PATH")"
for required_lib in \
    "lib/arm64-v8a/libbilliards_gdext.android.arm64.so" \
    "lib/arm64-v8a/libgodot_android.so"; do
    if ! grep -Fq "$required_lib" <<<"$APK_LISTING"; then
        echo "ERROR: Missing required native library inside APK: $required_lib" >&2
        exit 1
    fi
    echo "  [OK] Found $required_lib"
done

"$APKSIGNER" verify --verbose "$APK_PATH"

APK_SIZE="$(du -h "$APK_PATH" | awk '{print $1}')"
echo "==> Build & verification succeeded!"
echo "    APK:  $APK_PATH"
echo "    Size: $APK_SIZE"
