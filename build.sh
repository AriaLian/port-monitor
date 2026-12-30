#!/bin/bash
# Builds build/PortMonitor.app; with --install, replaces ~/Applications/PortMonitor.app and launches it.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP=build/PortMonitor.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/PortMonitor "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
mkdir -p "$APP/Contents/Resources/Icons"
cp Resources/Icons/*.svg "$APP/Contents/Resources/Icons/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x PortMonitor || true
  while pgrep -x PortMonitor >/dev/null; do sleep 0.2; done
  rm -rf ~/Applications/PortMonitor.app
  cp -R "$APP" ~/Applications/
  open ~/Applications/PortMonitor.app
fi
