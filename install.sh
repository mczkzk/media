#!/bin/sh
# Puts "Media.app" into /Applications, signed with the certificate for development on this Mac.
# macOS remembers by the signature what the app may do (read an external disk), so it asks once
# and not after every update. It asks for the keychain password: choose "Allow", not "Always
# Allow", or any program could sign with the key from then on.
set -e
cd "$(dirname "$0")"
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')
if [ -z "$identity" ]; then echo "No certificate for development on this Mac." >&2; exit 1; fi
if pgrep -f "^/Applications/Media.app/" > /dev/null; then echo "Quit Media first." >&2; exit 1; fi
./build-app.sh daily
codesign --force --sign "$identity" ".build/Media.app"
codesign --verify --strict ".build/Media.app"

# The first time, it begins with what Media Dev has learned, as asking for the places takes long.
support="$HOME/Library/Application Support"
dev="$support/io.github.mczkzk.media.dev"; daily="$support/io.github.mczkzk.media"
if [ -d "$dev" ] && [ ! -e "$daily" ]; then
    if [ -e "$daily.partial" ]; then echo "A copy was broken off. Delete this folder and start again: $daily.partial" >&2; exit 1; fi
    cp -Rc "$dev" "$daily.partial"
    mv "$daily.partial" "$daily"
fi

ditto ".build/Media.app" "/Applications/Media.app"
codesign --verify --strict "/Applications/Media.app"
echo "Installed version $(cat VERSION)."
