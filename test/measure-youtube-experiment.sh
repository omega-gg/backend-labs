#!/bin/sh
set -e

# Measures the streams of a visitor in experiment 52227522, which limits the stream URLs of the
# VISIONOS answer to about their first minute. It compares them with the HLS segments of the same
# answer. These are the numbers in doc/observation.md.
#
# Usage: sh measure-youtube-experiment.sh [video id]

#--------------------------------------------------------------------------------------------------
# Settings
#--------------------------------------------------------------------------------------------------

id=${1:-aqz-KE-bpKQ}

player="https://www.youtube.com/youtubei/v1/player?prettyPrint=false"

agent="Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) \
Version/26.0 Safari/605.1.15"

# NOTE: The new visitors we try before giving up, about 4 in 10 are in the experiment.
tries=15

#--------------------------------------------------------------------------------------------------
# Functions
#--------------------------------------------------------------------------------------------------

# Prints the status of a request. 1: url, 2: range or empty.
status()
{
    curl -s --ssl-no-revoke --max-time 30 ${2:+-r "$2"} -o /dev/null -w '%{http_code}' "$1" || true
}

# Prints the status of the first, middle and last segments of a playlist. 1: playlist url.
segments()
{
    list=$(curl -s --ssl-no-revoke "$1" | grep -v '^#' | grep .)

    count=$(echo "$list" | wc -l)

    printf '%s segments, first %s, middle %s, last %s\n' "$count" \
           "$(status "$(echo "$list" | sed -n 1p)")" \
           "$(status "$(echo "$list" | sed -n "$((count / 2 + 1))p")")" \
           "$(status "$(echo "$list" | sed -n "${count}p")")"
}

#--------------------------------------------------------------------------------------------------
# Visitor in the experiment
#--------------------------------------------------------------------------------------------------

i=0

while [ $i -lt $tries ]; do

    i=$((i + 1))

    visitor=$(curl -s --ssl-no-revoke --compressed "https://www.youtube.com/sw.js_data" \
              | grep -o '"Cg[^"]*"' | head -1 | tr -d '"')

    body="{\"context\": {\"client\": {\"clientName\": \"VISIONOS\", \"clientVersion\": \"1.02\",
           \"deviceMake\": \"Apple\", \"deviceModel\": \"RealityDevice17,1\",
           \"userAgent\": \"$agent\", \"osName\": \"visionOS\", \"osVersion\": \"26.5.23O471\",
           \"hl\": \"en\", \"timeZone\": \"UTC\", \"utcOffsetMinutes\": 0}}, \"videoId\": \"$id\",
           \"contentCheckOk\": true, \"racyCheckOk\": true}"

    data=$(curl -s --ssl-no-revoke --compressed -X POST "$player" -H "User-Agent: $agent" \
                -H "Content-Type: application/json" -H "X-Goog-Visitor-Id: $visitor" -d "$body")

    if echo "$data" | grep -q 52227522; then

        break
    fi

    data=""
done

if [ -z "$data" ]; then

    echo "No visitor in the experiment after $tries tries."

    exit 1
fi

echo "visitor $i is in the experiment"

#--------------------------------------------------------------------------------------------------
# Stream URLs
#--------------------------------------------------------------------------------------------------

formats=$(echo "$data" | sed 's/{"itag"/\n{"itag"/g')

for itag in 251 140 399 137; do

    format=$(echo "$formats" | grep "\"itag\":$itag," | grep -v 'drc' | head -1)

    if [ -z "$format" ]; then

        continue
    fi

    # NOTE: The last format holds the rest of the answer, with the thumbnail urls.
    url=$(echo "$format" | grep -o '"url":"[^"]*"' | head -1 | cut -d'"' -f4 | sed 's/\\u0026/\&/g')

    size=$(echo "$format" | grep -o '"contentLength":"[0-9]*"' | head -1 | cut -d'"' -f4)

    middle=$((size / 2))

    echo "itag $itag: whole $(status "$url" 0-), 256 KB from the start $(status "$url" 0-262143)," \
         "256 KB from the middle $(status "$url" "$middle-$((middle + 262143))")"
done

#--------------------------------------------------------------------------------------------------
# HLS
#--------------------------------------------------------------------------------------------------

manifest=$(echo "$data" | sed -n 's/.*"hlsManifestUrl":"\([^"]*\)".*/\1/p')

master=$(curl -s --ssl-no-revoke "$manifest")

echo "HLS variants:"

echo "$master" | grep '^#EXT-X-STREAM-INF' \
               | sed -n 's/.*CODECS="\([^"]*\)".*RESOLUTION=\([0-9x]*\).*FRAME-RATE=\([0-9.]*\).*/  \2 \3 \1/p'

printf 'top video: '
segments "$(echo "$master" | grep -A1 '^#EXT-X-STREAM-INF' | grep -v '^#' | grep . | tail -1)"

printf 'audio: '
segments "$(echo "$master" | grep '^#EXT-X-MEDIA.*TYPE=AUDIO' | head -1 | sed -n 's/.*URI="\([^"]*\)".*/\1/p')"
