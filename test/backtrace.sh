#!/bin/sh
set -e

# Runs a query in gdb and prints where clientVBML crashes. Needs gdb in your PATH, and a clientVBML
# built with symbols for a readable result, by adding CONFIG+=force_debug_info to its qmake call.
#
# Usage: sh backtrace.sh <url | query>

. "$(dirname "$(readlink -f "$0")")/common.sh"

#--------------------------------------------------------------------------------------------------
# Syntax
#--------------------------------------------------------------------------------------------------

if [ $# != 1 ]; then

    echo "Usage: sh backtrace.sh <url | query>"

    exit 1
fi

#--------------------------------------------------------------------------------------------------
# Run
#--------------------------------------------------------------------------------------------------

mkdir -p "$root/build/backtrace"

cd "$root/build/backtrace"

rm -rf storage

gdb -q -batch -ex run -ex "bt 20" --args "$CLIENT_BIN/clientVBML" --index="$index" "$1"
