#!/bin/sh
# Checks that Media Dev keeps up with files that come, go and change. Uses made-up photos and data of its own.
cd "$(dirname "$0")/.."
DATA=$(mktemp -d) MEASURE=folders ".build/Media Dev.app/Contents/MacOS/Media"
