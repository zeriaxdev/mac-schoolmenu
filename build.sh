#!/bin/sh
# Builds MacSchoolMenu.app (menu-bar only, no dock icon).
set -e
cd "$(dirname "$0")"
APP=build/MacSchoolMenu.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O Sources/Model.swift Sources/Picker.swift Sources/main.swift -o "$APP/Contents/MacOS/MacSchoolMenu"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>MacSchoolMenu</string>
  <key>CFBundleIdentifier</key><string>dev.zeriax.macschoolmenu</string>
  <key>CFBundleExecutable</key><string>MacSchoolMenu</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST

echo "Built $APP — open it with: open $APP"
