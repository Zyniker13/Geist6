#!/usr/bin/env python3
"""Generate the CSS property-inheritance table from the vendored webref data.

The ROADMAP's generated-data rule: generated data is vendored with its source
and license and turned into Swift by a script in `scripts/`. It is written as
string literals decoded at first use, never as large typed literals. This
script reads `Tests/Conformance/webref/css.json` (the @webref/css package, the
canonical machine-readable CSS property index) and writes
`Sources/CSS/PropertyTable.swift`.

The `inherited` field of each property carries the spec's inheritance: "yes"
(inherited), "no" (not inherited), or a non-boolean for shorthands ("see
individual properties") and a few uncertain values. Only the definite
"yes"/"no" properties go into the table; a shorthand or uncertain property is
left out, so a caller never inherits a shorthand's value by mistake.

`scripts/check.sh` regenerates the table and fails on any difference, so the
committed Swift file must match what this script produces from the vendored
JSON.
"""

import json
import os
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE_JSON = os.path.join(REPO_ROOT, "Tests", "Conformance", "webref", "css.json")
OUTPUT_SWIFT = os.path.join(REPO_ROOT, "Sources", "CSS", "PropertyTable.swift")

# The `inherited` values that mean a definite boolean. Everything else (a
# shorthand's "see individual properties", "?", "n/a", "yes?", prose caveats)
# is left out of the table.
INHERITED_YES = {"yes"}
INHERITED_NO = {"no"}


def load_properties():
    with open(SOURCE_JSON, encoding="utf-8") as handle:
        data = json.load(handle)
    return data.get("properties", [])


def build_table(properties):
    """Map each property with a definite inherited value to a bool."""
    table = {}
    for prop in properties:
        name = prop.get("name")
        inherited = prop.get("inherited")
        if not isinstance(name, str) or not isinstance(inherited, str):
            continue
        if inherited in INHERITED_YES:
            table[name] = True
        elif inherited in INHERITED_NO:
            table[name] = False
        # Any other value (shorthand, uncertain) is left out.
    return table


def swift_string(value):
    """A Swift string literal for `value` (it is a CSS property name: ASCII
    letters, digits, and hyphens, so no escaping is needed, but escape
    defensively anyway)."""
    out = []
    for ch in value:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


def render(table):
    lines = []
    lines.append("// The CSS property-inheritance table (Cascade 5 §6.4, §6.3):")
    lines.append("// whether a property inherits, for the inheritance walk.")
    lines.append("//")
    lines.append("// This is generated data: `scripts/generate-property-table.py`")
    lines.append("// turns the vendored `Tests/Conformance/webref/css.json` (the")
    lines.append("// @webref/css package, the canonical machine-readable CSS")
    lines.append("// property index) into this file. Do not edit it by hand; edit")
    lines.append("// the generator or re-vendor the JSON and regenerate. Only")
    lines.append("// properties with a definite inherited value (yes/no) are in the")
    lines.append("// table; a shorthand or uncertain property is left out, so a")
    lines.append("// caller never inherits a shorthand's value by mistake.")
    lines.append("//")
    lines.append("// The lookup is a lazy dictionary built on first use, written as")
    lines.append("// string literals decoded at first use (never a large typed")
    lines.append("// literal), per the ROADMAP's generated-data rule.")
    lines.append("")
    lines.append("/// Whether a CSS property inherits, by property name.")
    lines.append("///")
    lines.append("/// A property with no entry (a shorthand, an uncertain property,")
    lines.append("/// or an unknown property) is not inherited; a caller treats a")
    lines.append("/// missing entry as `false` (the safe default).")
    lines.append("public let cssPropertyInherits: [String: Bool] = {")
    lines.append("    let table: [String: Bool] = [")
    for name in sorted(table):
        value = "true" if table[name] else "false"
        lines.append(f"        {swift_string(name)}: {value},")
    lines.append("    ]")
    lines.append("    return table")
    lines.append("}()")
    lines.append("")
    return "\n".join(lines)


def main():
    properties = load_properties()
    table = build_table(properties)
    swift = render(table)
    with open(OUTPUT_SWIFT, "w", encoding="utf-8") as handle:
        handle.write(swift)
    print(f"generate-property-table: wrote {len(table)} properties to "
          f"{os.path.relpath(OUTPUT_SWIFT, REPO_ROOT)}")


if __name__ == "__main__":
    main()
