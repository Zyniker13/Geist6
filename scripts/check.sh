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

echo "== out-of-scope reasons are in the fixed list"
python3 - <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location(
    "extract", "scripts/extract-wpt.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
path = "Tests/Conformance/fixtures/wpt/out-of-scope.txt"
bad = []
with open(path, encoding="utf-8") as f:
    for lineno, line in enumerate(f, 1):
        line = line.rstrip("\n")
        if not line:
            continue
        parts = line.split("\t")
        if len(parts) < 3:
            bad.append((lineno, line, "fewer than three tab-separated fields"))
            continue
        reason = parts[2]
        if reason not in m.OUT_OF_SCOPE_REASONS:
            bad.append((lineno, reason, "not in OUT_OF_SCOPE_REASONS"))
        if "M" in reason and any(c.isdigit() for c in reason.split("M", 1)[1][:3]):
            bad.append((lineno, reason, "names a milestone"))
if bad:
    for lineno, value, why in bad:
        print(f"check.sh: line {lineno}: {value!r}: {why}", file=sys.stderr)
    sys.exit("check.sh: out-of-scope.txt uses a reason outside the fixed list")
PY

echo "== regenerate the property table"
python3 scripts/generate-property-table.py

echo "== M9 benchmark (quick mode)"
swift build -c release --product css-bench
CSS_BENCH_QUICK=1 .build/release/css-bench

echo "== git diff --exit-code (fixtures must be committed)"
git diff --exit-code -- Tests/Conformance/fixtures Tests/Conformance/expected-failures.txt Sources/CSS/PropertyTable.swift

echo "check.sh: ok"