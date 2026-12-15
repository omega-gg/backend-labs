#!/bin/sh
set -e

# Runs what the CI runs, on Windows. It builds clientVBML and Sky-runtime when one of them or Sky
# changed, and compares the results with the CI baseline.
#
# Usage: sh ci.sh [play | stream | extract | throttle | measure]

#--------------------------------------------------------------------------------------------------
# Settings
#--------------------------------------------------------------------------------------------------

root=$(dirname "$(dirname "$(readlink -f "$0")")")

level=${1:-play}

source="https://github.com/omega-gg"

cd "$root"

#--------------------------------------------------------------------------------------------------
# Measure
#--------------------------------------------------------------------------------------------------

# NOTE: This tells how YouTube treats the network we are on, it needs no build.
if [ "$level" = "measure" ]; then

    sh test/measure-youtube.sh

    exit 0
fi

#--------------------------------------------------------------------------------------------------
# Builds
#--------------------------------------------------------------------------------------------------

version=$(for name in clientVBML Sky-runtime Sky; do

    git ls-remote $source/$name HEAD | cut -f1
done)

if [ "$(cat build/ci/bin/version 2> /dev/null)" != "$version" ]; then

    sh test/build-ci.sh

    echo "$version" > build/ci/bin/version
fi

#--------------------------------------------------------------------------------------------------
# ffprobe
#--------------------------------------------------------------------------------------------------

if [ "$level" != "extract" ] && ! command -v ffprobe > /dev/null; then

    choco install ffmpeg --no-progress -y

    PATH="$PATH:/c/ProgramData/chocolatey/bin"
fi

#--------------------------------------------------------------------------------------------------
# Tests
#--------------------------------------------------------------------------------------------------

CLIENT_BIN="$root/build/ci/bin" SKY_BIN="$root/build/ci/player" \
BASELINE="$root/test/baseline-ci.tsv" sh test/all.sh "$level"
