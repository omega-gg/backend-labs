#!/bin/sh
set -e

# Runs what the CI runs, on Windows. It downloads the latest Windows builds of clientVBML and
# Sky-runtime from Azure, and compares the results with the CI baseline.
#
# Usage: sh ci.sh [play | stream | extract | throttle | measure]

#--------------------------------------------------------------------------------------------------
# Settings
#--------------------------------------------------------------------------------------------------

root=$(dirname "$(dirname "$(readlink -f "$0")")")

level=${1:-play}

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

# NOTE: An artifact is there as soon as its job passed, even when other jobs are still running.
latest="branchName=refs/heads/master&queryOrder=queueTimeDescending&\$top=10&api-version=7.0"

names="clientVBML"

# NOTE: Only the play level needs Sky-runtime.
if [ "$level" = "play" ]; then

    names="$names Sky-runtime"
fi

mkdir -p build/ci

for name in $names; do

    api="https://dev.azure.com/bunjee/$name/_apis/build/builds"

    ids=$(curl -sf "$api?$latest" | grep -o '"id":[0-9]*,"buildNumber"' | grep -o '[0-9]*')

    for id in $ids; do

        url=$(curl -sf "$api/$id/artifacts?artifactName=$name-win64-qt6&api-version=7.0" \
              | grep -o '"downloadUrl":"[^"]*' | cut -d'"' -f4)

        [ -n "$url" ] && break
    done

    echo "$name build $id"

    # NOTE: This gets the zip inside the artifact, instead of a zip of the artifact.
    curl -sfL "${url%zip}file&subPath=/$name.zip" -o "build/ci/$name.zip"

    rm -rf "build/ci/$name"

    # NOTE: The git of Sky-runtime is half of it, and we don't need it.
    7z x "build/ci/$name.zip" -o"build/ci/$name" -x!git > /dev/null
done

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

CLIENT_BIN="$root/build/ci/clientVBML" SKY_BIN="$root/build/ci/Sky-runtime" \
BASELINE="$root/test/baseline-ci.tsv" sh test/all.sh "$level"
