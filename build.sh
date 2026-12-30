#!/bin/bash
# Builds build/PortMonitor.app for this Mac. --install also replaces ~/Applications/PortMonitor.app and launches it;
# --release builds for Apple silicon and Intel and zips the app as build/PortMonitor-<version>.zip.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/PortMonitor.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
# Where SwiftPM put the binary; the folder differs between SwiftPM versions.
bin() { swift build -c release "$@" --show-bin-path; }
if [[ "${1:-}" == "--release" ]]; then
  if swift build -c release --arch arm64 --arch x86_64 2>/dev/null; then
    cp "$(bin --arch arm64 --arch x86_64)/PortMonitor" "$APP/Contents/MacOS/"
  else
    # Older SwiftPM without Xcode builds one architecture at a time, possibly into the same folder.
    swift build -c release --triple arm64-apple-macosx14.0
    cp "$(bin --triple arm64-apple-macosx14.0)/PortMonitor" build/PortMonitor-arm64
    swift build -c release --triple x86_64-apple-macosx14.0
    lipo -create build/PortMonitor-arm64 "$(bin --triple x86_64-apple-macosx14.0)/PortMonitor" \
      -output "$APP/Contents/MacOS/PortMonitor"
    rm build/PortMonitor-arm64
  fi
else
  swift build -c release
  cp "$(bin)/PortMonitor" "$APP/Contents/MacOS/"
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
