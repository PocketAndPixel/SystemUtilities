#!/bin/sh

# Prints the highest released version, read from the vX.Y.Z git tags.
# Pass a version to get the highest one below it. Prints nothing if there is none.

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

git -C "$ROOT_DIR" tag --list 'v*' 2> /dev/null | awk -v before="${1:-}" '
    function rank(version, parts) {
        split(version, parts, ".")
        return parts[1] * 10000000000 + parts[2] * 100000 + parts[3]
    }
    { sub(/^v/, "") }
    !/^[0-9]+\.[0-9]+\.[0-9]+$/ { next }
    before != "" && rank($0) >= rank(before) { next }
    latest == "" || rank($0) > rank(latest) { latest = $0 }
    END { if (latest != "") print latest }
'
