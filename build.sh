#!/bin/bash
# Builds build/Filos.app. `./build.sh install` also copies it to /Applications, `./build.sh zip` packs it for the site.
set -euo pipefail
cd "$(dirname "$0")"
A=build/Filos.app; mkdir -p $A/Contents/MacOS $A/Contents/Resources/engine $A/Contents/Resources/fonts
cat > $A/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.maahir.filos</string><key>CFBundleName</key><string>filos</string>
<key>CFBundleExecutable</key><string>filos</string><key>CFBundleIconFile</key><string>filos</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string><key>LSMinimumSystemVersion</key><string>15.0</string><key>LSUIElement</key><true/><key>ATSApplicationFontsPath</key><string>fonts</string><key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Audio</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>None</string><key>LSItemContentTypes</key><array><string>public.audio</string></array></dict></array>
</dict></plist>
P
cp app/icon/filos.icns $A/Contents/Resources/
cp app/fonts/* $A/Contents/Resources/fonts/
cp engine/filos.mjs engine/analysis.mjs $A/Contents/Resources/engine/
swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 -parse-as-library app/*.swift -o $A/Contents/MacOS/filos
xattr -cr $A      # extra attributes would break the signature after a plain unzip
codesign --force --sign - $A
echo "OK: $A"
if [ "${1:-}" = zip ]; then ditto -c -k --keepParent $A build/filos.zip; shasum -a 256 build/filos.zip; fi
if [ "${1:-}" = install ]; then ditto $A /Applications/Filos.app; echo "installed"; fi
