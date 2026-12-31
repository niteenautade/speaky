#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_SRC="$ROOT_DIR/build/Speaky.app"
APP_DST="/Applications/Speaky.app"

"$ROOT_DIR/scripts/build.sh"

echo "==> Installing Speaky to $APP_DST..."
pkill -x Speaky >/dev/null 2>&1 || true
sleep 0.4

if [ -w "/Applications" ]; then
  rm -rf "$APP_DST"
  ditto "$APP_SRC" "$APP_DST"
else
  osascript -e "do shell script \"rm -rf '$APP_DST' && ditto '$APP_SRC' '$APP_DST'\" with administrator privileges"
fi

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DST"
echo "Installed: $APP_DST"
open "$APP_DST"
