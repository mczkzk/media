#!/bin/sh
# Builds the app into .build/. Two apps come out of the same code, each with data of its own:
#   ./build-app.sh         "Media Dev.app", for trying things out, without a certificate
#   ./build-app.sh daily   "Media.app", for daily use; ./install.sh signs and installs it
set -e
cd "$(dirname "$0")"
if [ "$1" = daily ]; then name="Media"; id=io.github.mczkzk.media; else name="Media Dev"; id=io.github.mczkzk.media.dev; fi
# The one for trying things out has no icon, to be told apart in the Dock.
icon=
[ "$1" != daily ] || icon="<key>CFBundleIconFile</key><string>icon</string>"
swift build -c release
app=".build/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Left by a signing that was broken off, it would spoil the next one.
rm -f "$app/Contents/MacOS/Media.cstemp"
[ "$1" != daily ] || cp Resources/icon.icns "$app/Contents/Resources/"
cp .build/release/Media "$app/Contents/MacOS/Media"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Media</string>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$(cat VERSION)</string>
<key>CFBundleDevelopmentRegion</key><string>ja</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
$icon
</dict></plist>
P
codesign --force --sign - "$app"
