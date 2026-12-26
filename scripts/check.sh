#!/usr/bin/env bash
# Run everything CI runs, locally and in CI: build, test, regenerate the
# fixtures and data tables, and fail on any difference.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== swift build"
swift build

echo "== swift test"
python3 scripts/run-bounded.py "${TEST_TIMEOUT:-600}" swift test

echo "== regenerate fixtures"
python3 scripts/extract-wpt.py

echo "== regenerate the property table"
python3 scripts/generate-property-table.py

echo "== M9 benchmark (quick mode)"
swift build -c release --product css-bench
CSS_BENCH_QUICK=1 .build/release/css-bench

echo "== git diff --exit-code (fixtures must be committed)"
git diff --exit-code -- Tests/Conformance/fixtures Tests/Conformance/expected-failures.txt Sources/CSS/PropertyTable.swift

echo "check.sh: ok"