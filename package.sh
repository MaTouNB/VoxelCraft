#!/bin/bash
# Builds VoxelCraft.app from the release binary. Run from the package root.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN=.build/release/VoxelCraft
APP=VoxelCraft.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>VoxelCraft</string>
    <key>CFBundleDisplayName</key><string>VoxelCraft</string>
    <key>CFBundleIdentifier</key><string>com.karl.voxelcraft</string>
    <key>CFBundleVersion</key><string>2.0</string>
    <key>CFBundleShortVersionString</key><string>2.0</string>
    <key>CFBundleExecutable</key><string>VoxelCraft</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
</dict>
</plist>
PLIST

cp "$BIN" "$APP/Contents/MacOS/VoxelCraft"

# icon: rendered by the game itself from its procedural grass-block art
ICONDIR=$(mktemp -d)/AppIcon.iconset
mkdir -p "$ICONDIR"
"$BIN" --icon "$ICONDIR/icon_1024.png"
for s in 16 32 64 128 256 512; do
  sips -z $s $s "$ICONDIR/icon_1024.png" --out "$ICONDIR/icon_${s}x${s}.png" >/dev/null
  d=$((s*2))
  sips -z $d $d "$ICONDIR/icon_1024.png" --out "$ICONDIR/icon_${s}x${s}@2x.png" >/dev/null
done
mv "$ICONDIR/icon_1024.png" "$ICONDIR/icon_512x512@2x.png"
iconutil -c icns "$ICONDIR" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force -s - "$APP"
echo "Packaged: $(pwd)/$APP"
