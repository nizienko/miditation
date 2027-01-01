#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=dist/Miditation.app
version=0.1.0
if [[ ${GITHUB_REF_TYPE:-} == tag ]]; then
  [[ $GITHUB_REF_NAME =~ ^v[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || { echo "Expected vX.Y or vX.Y.Z"; exit 1; }
  version=${GITHUB_REF_NAME#v}
  if [[ $version != *.*.* ]]; then version+=.0; fi
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
bash scripts/icon.sh "$app/Contents/Resources/Miditation.icns"
cp LICENSE "$app/Contents/Resources/LICENSE"
for arch in arm64 x86_64; do
  swift build -c release --product Miditation --arch "$arch"
  bin=$(swift build --show-bin-path -c release --arch "$arch")
  cp "$bin/Miditation" "dist/Miditation-$arch"
done
lipo -create dist/Miditation-arm64 dist/Miditation-x86_64 -output "$app/Contents/MacOS/Miditation"
for arch in arm64 x86_64; do
  lipo "$app/Contents/MacOS/Miditation" -verify_arch "$arch"
done
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Miditation</string>
<key>CFBundleName</key><string>Miditation</string>
<key>CFBundleIdentifier</key><string>io.miditation.studio</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Miditation.icns</string>
<key>CFBundleVersion</key><string>${GITHUB_RUN_NUMBER:-1}</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict --verbose "$app"
ditto -c -k --keepParent "$app" dist/Miditation-macOS.zip
