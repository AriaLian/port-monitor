#!/bin/bash
# Builds build/PortMonitor.app for this Mac. --install also replaces ~/Applications/PortMonitor.app and launches it;
# --release builds for Apple silicon and Intel and zips the app as build/PortMonitor-<version>.zip.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/PortMonitor.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
if [[ "${1:-}" == "--release" ]]; then
  # Without Xcode, SwiftPM builds one architecture at a time; lipo joins them.
  swift build -c release --triple arm64-apple-macosx14.0
  swift build -c release --triple x86_64-apple-macosx14.0
  lipo -create .build/arm64-apple-macosx/release/PortMonitor .build/x86_64-apple-macosx/release/PortMonitor \
    -output "$APP/Contents/MacOS/PortMonitor"
else
  swift build -c release
  cp .build/release/PortMonitor "$APP/Contents/MacOS/"
fi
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

if [[ "${1:-}" == "--release" ]]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
  rm -f build/PortMonitor-*.zip
  ditto -c -k --keepParent "$APP" "build/PortMonitor-$VERSION.zip"
  echo "build/PortMonitor-$VERSION.zip"
fi
