#!/bin/sh
# Builds .build/Media Dev.app, which has data of its own, apart from Media Viewer's.
set -e
cd "$(dirname "$0")"
swift build -c release
app=".build/Media Dev.app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/Media "$app/Contents/MacOS/Media"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Media</string>
<key>CFBundleIdentifier</key><string>io.github.mczkzk.media.dev</string>
<key>CFBundleName</key><string>Media Dev</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleDevelopmentRegion</key><string>ja</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$app"
