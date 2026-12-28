#!/bin/bash
# Builds dist/VB24 Sign - Certificate.app
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product VB24Sign
APP="dist/VB24 Sign - Certificate.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/VB24Sign "$APP/Contents/MacOS/"
cp Resources/AppIcon.icns Resources/MenuBar.png "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>md.iasig.vb24sign</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleDisplayName</key><string>VB24 Sign - Certificate</string>
<key>CFBundleName</key><string>VB24 Sign - Certificate</string>
<key>CFBundleExecutable</key><string>VB24Sign</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "Built $APP"
