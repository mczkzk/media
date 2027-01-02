#!/bin/sh
# Lets the lantern of Media Dev turn in a small window for a minute.
#   compare/lantern.sh            whether it keeps up with the screen
#   compare/lantern.sh <folder>   pictures of it, which hold up the frames
#   SHAPE=1.54                    the same on a screen of another shape, here a MacBook
# They show the reader's own photos, so keep them out of the repository.
cd "$(dirname "$0")/.."
[ -z "$1" ] || export PICTURES="$1"
MEASURE=lantern ".build/Media Dev.app/Contents/MacOS/Media"
