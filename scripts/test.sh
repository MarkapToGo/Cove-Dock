#!/bin/bash
# Runs all tests. Fails if a test process quits before finishing, which "swift test" alone reports as success.
set -uo pipefail
cd "$(dirname "$0")/.."
log=$(mktemp); trap 'rm -f "$log"' EXIT
if ! swift build --build-tests > "$log" 2>&1; then
    sed 's/\x1b\[[0-9;]*m//g' "$log" | grep 'error:' | sort -u
    echo "The tests did not build."
    exit 1
fi
swift test --skip-build "$@" > "$log" 2>&1; code=$?
sed 's/\x1b\[[0-9;]*m//g' "$log" | grep -E 'error:|recorded an issue|Test run with'
started=$(grep -cE 'Test run started' "$log"); finished=$(grep -cE 'Test run with' "$log")
[ "$started" -gt 0 ] && [ "$started" = "$finished" ] || { echo "A test run did not finish ($finished of $started)."; exit 1; }
exit $code
