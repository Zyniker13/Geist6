# Vendored test data

Two external test suites are vendored here, both under permissive
licenses, at fixed upstream commits. Nothing else is copied in.

## Tests/Conformance/wpt

- Upstream: https://github.com/web-platform-tests/wpt
- Commit: 1fdcb979b3d90a6b9a61a0bb71d4c287b7c23d53 (2026-12-11)
- License: 3-Clause BSD, "Copyright © web-platform-tests contributors"
  (the full text is at wpt/LICENSE.md, copied verbatim).
- What is here: the `css/` subtree restricted to the directories this
  project implements: css-syntax, selectors, css-color, css-values,
  mediaqueries, and css-cascade. The css/README.md upstream describes the
  tree.
- How it is used: `scripts/extract-wpt.py` reads the test files and
  writes `Tests/Conformance/fixtures/wpt/` plus the out-of-scope list.
  The test files themselves are never executed by this repository.

## Tests/Conformance/css-parsing-tests

- Upstream: https://github.com/CourtBouillon/css-parsing-tests
  (the maintained home of Simon Sapin's css-parsing-tests; the original
  README.rst is copied verbatim).
- Commit: 203ce36bffd617db7f118c551e32794561fb273d (2025-09-24)
- License: CC0-1.0 public domain dedication, in the upstream LICENSE
  file, copied verbatim.
- What is here: the JSON oracle files at the repository root, verbatim
  (An+B.json, stylesheet.json, one_rule.json, the color_* files, and
  others).
- How it is used: the harness reads the JSON directly; the tokenizer and
  parser milestones run these oracles as-is.

To update either suite, re-vendor at a new upstream commit, keep the
license files verbatim, and note the new commit in this file.