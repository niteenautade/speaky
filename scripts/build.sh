#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Speaky"
APP_DIR="$ROOT_DIR/build/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

echo "==> [1/2] Building native binary (cached libtinyasr.a + libwhisper.a + clang)..."
make -j4 app

echo "==> [2/2] Packaging $APP_DIR..."
rm -rf "$APP_DIR" "$ROOT_DIR/build/TinyASR Handy.app"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$ROOT_DIR/build/Speaky" "$MACOS_DIR/Speaky"
if [ -f "$ROOT_DIR/assets/AppIcon.icns" ]; then
  cp "$ROOT_DIR/assets/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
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
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSMicrophoneUsageDescription</key>
  <string>Speaky captures microphone audio while you hold the Option key for on-device dictation.</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
EOF

# Sign with identifier-based designated requirement so Accessibility & Microphone
# permissions survive rebuilds without changing CDHash requirements.
codesign --force --deep --sign - -r='designated => identifier "com.speaky.app"' "$APP_DIR" >/dev/null 2>&1 || true

APP_SIZE="$(du -sh "$APP_DIR" | awk '{print $1}')"
BIN_SIZE="$(ls -lh "$MACOS_DIR/Speaky" | awk '{print $5}')"
echo "Done: $APP_DIR (app bundle: $APP_SIZE, binary: $BIN_SIZE)"
