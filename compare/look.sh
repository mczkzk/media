#!/bin/sh
# Takes a picture of each screen of Media Dev: compare/look.sh <folder>
# They show the reader's own photos, so keep them out of the repository.
cd "$(dirname "$0")/.."
MEASURE=look PICTURES="$1" ".build/Media Dev.app/Contents/MacOS/Media"
