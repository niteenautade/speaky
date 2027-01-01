#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Speaky"
VERSION="${VERSION:-1.6.1}"
MIN_MACOS="${MIN_MACOS:-11.0}"
UNIVERSAL="${UNIVERSAL:-0}"
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
if [ "${1:-}" = "--universal" ]; then
  UNIVERSAL=1
fi

APP_DIR="$ROOT_DIR/build/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

if [ "$UNIVERSAL" = "1" ]; then
  echo "==> [1/2] Building universal (x86_64 + arm64) binary for macOS $MIN_MACOS+..."
  make -j4 ARCH=x86_64 MIN_MACOS="$MIN_MACOS" app
  make -j4 ARCH=arm64  MIN_MACOS="$MIN_MACOS" app
  lipo -create "$ROOT_DIR/build/Speaky-x86_64" "$ROOT_DIR/build/Speaky-arm64" -output "$ROOT_DIR/build/Speaky"
else
  HOST_ARCH="$(uname -m)"
  echo "==> [1/2] Building native ($HOST_ARCH) binary for macOS $MIN_MACOS+..."
  make -j4 ARCH="$HOST_ARCH" MIN_MACOS="$MIN_MACOS" app
  cp "$ROOT_DIR/build/Speaky-$HOST_ARCH" "$ROOT_DIR/build/Speaky"
fi

echo "==> [2/2] Packaging $APP_DIR..."
rm -rf "$APP_DIR" "$ROOT_DIR/build/TinyASR Handy.app"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$CONTENTS_DIR/Frameworks"
cp "$ROOT_DIR/build/Speaky" "$MACOS_DIR/Speaky"
if [ -f "$ROOT_DIR/assets/AppIcon.icns" ]; then
  cp "$ROOT_DIR/assets/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
# Runtime libraries ship compressed in Resources and unpack on first use.
# This keeps the app bundle small and avoids loading unused engines at launch.
if [ -f "$ROOT_DIR/vendor/onnxruntime/lib/libonnxruntime.1.16.3.dylib" ]; then
  gzip -9 -c "$ROOT_DIR/vendor/onnxruntime/lib/libonnxruntime.1.16.3.dylib" > "$RESOURCES_DIR/libonnxruntime.1.16.3.dylib.gz"
fi
if [ -f "$ROOT_DIR/vendor/transcribe/lib/libCTranscribe.dylib" ]; then
  gzip -9 -c "$ROOT_DIR/vendor/transcribe/lib/libCTranscribe.dylib" > "$RESOURCES_DIR/libCTranscribe.dylib.gz"
fi

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>Speaky</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.speaky.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Speaky</string>
  <key>CFBundleDisplayName</key>
  <string>Speaky</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_MACOS</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSMicrophoneUsageDescription</key>
  <string>Speaky captures microphone audio while you hold the Option key for on-device dictation.</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
EOF

# Ad-hoc builds use an identifier-based designated requirement so Accessibility &
# Microphone permissions survive rebuilds. Release builds use the Developer ID
# identity with hardened runtime so the app can be notarized.
if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --sign - -r='designated => identifier "com.speaky.app"' "$APP_DIR" >/dev/null 2>&1 || true
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
fi

APP_SIZE="$(du -sh "$APP_DIR" | awk '{print $1}')"
BIN_SIZE="$(ls -lh "$MACOS_DIR/Speaky" | awk '{print $5}')"
echo "Done: $APP_DIR (app bundle: $APP_SIZE, binary: $BIN_SIZE)"
