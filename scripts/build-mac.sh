#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app="$PWD/out/Skydive Remote.app"
config="${CONFIG:-release}"
swift build --package-path Mac -c "$config" -j 5
mkdir -p "$app/Contents/MacOS"
cp "Mac/.build/$config/Remote" "$app/Contents/MacOS/Remote"
mkdir -p "$app/Contents/Resources/Web"
cp Mac/Sources/Remote/Web/* "$app/Contents/Resources/Web/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Remote</string>
<key>CFBundleName</key><string>Skydive Remote</string>
<key>CFBundleIdentifier</key><string>dev.sreedharsreeram.skydive-remote.mac</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>Preview your main display on your paired iPhone while sharing is enabled.</string>
</dict></plist>
PLIST
codesign --force --sign "${MAC_SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
