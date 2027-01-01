#!/bin/sh
# Measures Media Dev against the screen of Media Viewer, one after the other, about a minute each:
#   ./build-app.sh && compare/run.sh [rounds]
# The windows stay in front meanwhile. Nothing is written but measurements and converted photos, both in a temporary folder.
set -e
cd "$(dirname "$0")/.."
work=$(mktemp -d)
mkdir "$work/converted"
export PUBLIC="$HOME/github/media-viewer/public" CONVERTED="$work/converted"
export DATA="$HOME/Library/Application Support/io.github.mczkzk.media.dev"
if [ ! -d "$DATA/cache/thumbnails" ]; then echo "Open Media Dev once first: it copies the data." >&2; exit 1; fi
swiftc -O compare/window.swift -o "$work/window"
node compare/server.js > "$work/port" &
server=$!
trap 'kill $server 2> /dev/null' EXIT
sleep 1
if [ ! -s "$work/port" ]; then echo "The server did not start." >&2; exit 1; fi
for round in $(seq "${1:-2}"); do
  MEASURE=1 ".build/Media Dev.app/Contents/MacOS/Media" > "$work/new-$round.json"
  "$work/window" "$(cat "$work/port")" > "$work/old-$round.json"
done
node compare/summary.js "$work"
echo "Measurements: $work"
