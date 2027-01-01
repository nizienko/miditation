#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=dist/Miditation.app
mkdir -p "$app/Contents/MacOS"
for arch in arm64 x86_64; do
  swift build -c release --product Miditation --arch "$arch"
  bin=$(swift build --show-bin-path -c release --arch "$arch")
  cp "$bin/Miditation" "dist/Miditation-$arch"
done
lipo -create dist/Miditation-arm64 dist/Miditation-x86_64 -output "$app/Contents/MacOS/Miditation"
lipo -verify_arch arm64 x86_64 "$app/Contents/MacOS/Miditation"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Miditation</string>
<key>CFBundleName</key><string>Miditation</string>
<key>CFBundleIdentifier</key><string>io.miditation.studio</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict --verbose "$app"
ditto -c -k --keepParent "$app" dist/Miditation-macOS.zip
