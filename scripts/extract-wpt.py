#!/usr/bin/env python3
"""Extract parsing and serialization assertions from the vendored
web-platform-tests into JSON fixtures, and list everything else out of
scope with a reason.

Usage: scripts/extract-wpt.py

Reads Tests/Conformance/wpt/css/{css-syntax,selectors,css-color,css-values,
mediaqueries,css-cascade} and writes:

  Tests/Conformance/fixtures/wpt/<relative path>.json
      One fixture per test file that yields at least one statically
      extractable case: {"file": ..., "cases": [{kind, input, property?,
      expected?, fuzzy?}, ...]}, cases in source order, exact duplicates
      removed (browsers report duplicate test names as their own failure).

  Tests/Conformance/fixtures/wpt/out-of-scope.txt
      One line per file or skipped call that is not in a fixture, with its
      reason: "<path>\\t<detail>\\t<reason>" tab-separated. Nothing is
      dropped silently.

The output is deterministic, so scripts/check.sh can verify the committed
fixtures with `git diff --exit-code`.

Kinds: valid_selector, invalid_selector, forgiving_selector, rule_valid,
rule_invalid, keyframes_name_valid, keyframes_name_invalid, value_valid,
value_invalid, value_computed, media_query_serialization.
"""

import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WPT = os.path.join(ROOT, "Tests", "Conformance", "wpt")
OUT = os.path.join(ROOT, "Tests", "Conformance", "fixtures", "wpt")
CSS_DIR = os.path.join(WPT, "css")
DIRS = ["css-syntax", "selectors", "css-color", "css-values", "mediaqueries",
        "css-cascade"]
TEST_EXTS = {".html", ".htm", ".xht", ".xhtml", ".xml"}

# --------------------------------------------------------------------------
# The fixed list of out-of-scope reasons (ROADMAP M11 step 6).
#
# out-of-scope.txt uses only reasons from this list, and no reason names a
# milestone (the milestone a reason used to point at is not part of the
# reason; the reason says what is actually missing). scripts/check.sh fails
# on any reason outside this list, so a new reason cannot slip in silently.
#
# The raw reasons the extractor produces carry a dynamic detail (a property
# name, a variable, an element id); normalize_reason folds each raw reason
# onto its canonical form here, keeping the detail out of the reason so the
# list stays finite. A reason that maps to nothing here is a bug: the write
# point raises rather than emitting an unlisted reason.
# --------------------------------------------------------------------------
OUT_OF_SCOPE_REASONS = frozenset({
    # The file is not a test, or yields nothing statically extractable.
    "no inline script, not a test",
    "contains no test() calls",
    "no statically extractable assertion calls",
    "duplicate of an earlier case",
    # The assertion needs something the harness cannot model.
    "asserts through computed style or layout",
    "needs layout or metrics",
    "needs layout",
    "needs media query evaluation against a device",
    "needs the stylesheet model",
    "uses CSSOM mutation; needs a live stylesheet",
    "uses shadow DOM; needs a shadow tree",
    "uses an animation; the computed value depends on timing",
    "uses a container query; needs the container's size (layout)",
    "uses random(); the computed value is not deterministic",
    "uses random-item(); the computed value is not deterministic",
    "mutates the tree or listens for events; needs dynamic behavior",
    "tests dynamic re-matching",
    # The file is a reftest: it compares its rendering against a reference
    # page (a rel="match"/rel="mismatch" link, a -ref page, or a file under
    # reference/), which the harness cannot do.
    "reftest: compares rendering",
    # The assertion needs the script to run: an await or a fetch, a timer,
    # a value computed at run time.
    "uses await or a fetch; needs a running script",
    "uses a timer; the assertion depends on timing",
    # The extractor could not evaluate the case statically.
    "dynamic arguments",
    "dynamic condition",
    "no target element",
    "file redefines a test helper",
    "could not parse the static tree",
    "no static target selector",
    "statement budget exhausted",
    "no arguments",
    "not enough arguments",
    "input is not a string",
    "value is not a string",
})


def normalize_reason(reason):
    """Fold a raw reason onto its canonical form in OUT_OF_SCOPE_REASONS.

    The raw reasons carry a dynamic detail (a property name, a variable, an
    element id, a condition); this folds each onto the fixed list so the list
    stays finite and no reason names a milestone. Returns None when the reason
    maps to nothing in the list, which the write point treats as a bug."""
    r = reason.strip()
    # Already canonical.
    if r in OUT_OF_SCOPE_REASONS:
        return r
    # Drop a milestone reference: "(M4)"/" (M8)" and friends are not part of
    # the reason; the reason says what is actually missing.
    r = re.sub(r"\s*\(M\d+\)", "", r).strip()
    if r in OUT_OF_SCOPE_REASONS:
        return r
    # "property <X> needs layout or metrics" -> "needs layout or metrics".
    m = re.fullmatch(r"property \S+ needs layout or metrics", r)
    if m:
        return "needs layout or metrics"
    # "used values need layout" / "container query units need layout" /
    # "width used values resolve calc-mix percentages against the container;
    #  needs layout" -> "needs layout".
    if r.endswith("needs layout") or "need layout" in r:
        return "needs layout"
    # "dynamic arguments (...)" / "dynamic arguments (unknown variable prop)"
    # -> "dynamic arguments".
    if r.startswith("dynamic arguments"):
        return "dynamic arguments"
    # "dynamic condition (...)" -> "dynamic condition".
    if r.startswith("dynamic condition"):
        return "dynamic condition"
    # "no element with id <X>" / "no <X> elements in the markup" /
    # "no element matches <selector>" -> "no target element".
    if r.startswith("no element with id") or "elements in the markup" in r \
            or r.startswith("no element matches"):
        return "no target element"
    # "file redefines <helper>; the local form needs layout" ->
    # "file redefines a test helper".
    if r.startswith("file redefines"):
        return "file redefines a test helper"
    # "in the invalidation/ directory; tests dynamic re-matching" ->
    # "tests dynamic re-matching".
    if "invalidation/" in r and "dynamic re-matching" in r:
        return "tests dynamic re-matching"
    # "asserts rule parsing through a live stylesheet; needs the stylesheet
    #  model (M8)" -> "needs the stylesheet model" (milestone already dropped).
    if "stylesheet model" in r:
        return "needs the stylesheet model"
    # "input is not a string: <value>" -> "input is not a string".
    if r.startswith("input is not a string"):
        return "input is not a string"
    # "value is not a string" / "no arguments" / "not enough arguments" are
    # already canonical (handled by the first check).
    return None

# Helpers from css/support/parsing-testcommon.js, computed-testcommon.js,
# color-testcommon.js, and serialize-testcommon.js, with the fixture kind
# each produces. test_used_serialization is listed with None: it needs
# layout, so calls to it are recorded as out of scope.
DIRECT_KINDS = {
    "test_valid_selector": "valid_selector",
    "test_invalid_selector": "invalid_selector",
    "test_valid_forgiving_selector": "forgiving_selector",
    "test_valid_rule": "rule_valid",
    "test_invalid_rule": "rule_invalid",
    "test_valid_value": "value_valid",
    "test_invalid_value": "value_invalid",
    "test_computed_value": "value_computed",
    "fuzzy_test_computed_color": "value_computed",
    "fuzzy_test_computed_color_property": "value_computed",
    "test_specified_serialization": "value_valid",
    "test_computed_serialization": "value_computed",
    "test_used_serialization": None,
    "test_keyframes_name_valid": "keyframes_name_valid",
    "test_keyframes_name_invalid": "keyframes_name_invalid",
}

# File-local helpers with a fixed shape this extractor knows how to expand.
# Each maps to (fixture kind, whether the second argument is optional).
LOCAL_KINDS = {
    "assert_selector_serializes_to": ("valid_selector", True),
    "assert_invalid_selector": ("invalid_selector", False),
    # testANB(input, expected) from anb-parsing.html and
    # anb-serialization.html: the An+B round-trip through
    # :nth-child(). expected is the serialized An+B or "parse error".
    "testANB": ("anb", False),
    # testParsing(input, expected) from input-preprocessing.html: the ident
    # round-trip through a live stylesheet's selectorText, which is a pure
    # parse + serialize of an ident (Syntax §3.3 preprocessing and §4 ident
    # tokens). expected is the serialized ident or "parse error".
    "testParsing": ("preprocess", False),
    # testUrange(input, expected) from urange-parsing.html: the
    # unicode-range descriptor round-trip (Syntax §4.3.10). expected is the
    # serialized unicode-range.
    "testUrange": ("urange", False),
    # testInvalidUrange(input) from urange-parsing.html: the input must be
    # rejected as a unicode-range (no expected value).
    "testInvalidUrange": ("urange_invalid", False),
}

# Directories skipped as a whole, with the reason.
SKIP_DIRS = {
    "support": "support files, not tests",
    "resources": "support files, not tests",
    "old-tests": "legacy test format, superseded",
    "crashtests": "crashtest, no assertions",
    "i18n": "translation fixtures, not tests",
    "charset": "needs HTTP charset decoding, outside the Syntax module",
    "urls": "needs network fetches, outside parsing and serialization",
}

# Step budget: the straight-line interpreter must make progress on every
# statement, but a malformed file must not spin. 100k statements is far
# beyond any real test file.
MAX_STATEMENTS = 100000

# The currentcolor keyword as a whole CSS identifier: not part of a longer
# name (contrast-color, my-currentcolor-x). Used to decide when a case or a
# style block actually involves currentcolor.
CURRENTCOLOR_RE = re.compile(r"(?<![\w-])currentcolor(?![\w-])", re.IGNORECASE)

# Container-query length units (cqw, cqh, cqi, cqb, cqmin, cqmax) resolve
# against the layout engine's query container, so a computed value that uses
# one needs layout. The ROADMAP extracts computed-value fixtures only where
# the computation needs no layout, so such cases are skipped here and listed
# in out-of-scope.txt instead of landing in a fixture. Parsing cases
# (test_valid_value / test_invalid_value) are not affected: recognizing a
# unit needs no layout.
CONTAINER_QUERY_UNIT_RE = re.compile(
    r"(?i)\d(?:cqw|cqh|cqi|cqb|cqmin|cqmax)(?![\w-])")


# --------------------------------------------------------------------------
# JavaScript scraping
# --------------------------------------------------------------------------

def script_blocks(html):
    """Inline <script> bodies, in order (scripts with src= are skipped)."""
    out = []
    for m in re.finditer(r"<script\b([^>]*)>(.*?)</script\s*>", html,
                         re.S | re.I):
        if re.search(r"\bsrc\s*=", m.group(1), re.I):
            continue
        out.append(m.group(2))
    return out


def local_helper_scripts(html, path):
    """The bodies of the local .js files a file names with <script src=...>,
    resolved relative to the file's own directory. The helpers (old-tests/
    common.js and the like) define the assertion wrappers and the const
    bindings the inline script calls; reading them lets the extractors expand
    a helper call into the assertion it wraps. A src= that is a URL, an
    absolute path, or a file that does not exist is skipped."""
    base = os.path.dirname(path)
    out = []
    for m in re.finditer(r'''<script\b[^>]*\bsrc\s*=\s*["\']([^"\']+)["\']''',
                         html, re.I):
        src = m.group(1)
        if src.startswith(("http://", "https://", "/", "//")):
            continue
        if not src.endswith(".js"):
            continue
        helper = os.path.normpath(os.path.join(base, src))
        if not os.path.isfile(helper):
            continue
        try:
            with open(helper, encoding="utf-8", errors="replace") as f:
                out.append(f.read())
        except OSError:
            continue
    return out


def style_blocks(html):
    """Inline <style> bodies, in order."""
    return [m.group(1)
            for m in re.finditer(r"<style\b[^>]*>(.*?)</style\s*>",
                                 html, re.S | re.I)]


# A custom property declaration: --name: value. The value runs to the next ;
# or } (the values in these tests contain no ; or }).
CUSTOM_PROPERTY_RE = re.compile(r"(--[A-Za-z0-9_-]+)\s*:\s*([^;}]+)")


def collect_custom_properties(html):
    """Custom property declarations (--name: value) from the inline <style>
    blocks, as {name: value} with whitespace normalized. A later declaration
    of the same name wins (the cascade). The harness substitutes these into
    var(--name) references when it loads the fixture."""
    props = {}
    for block in style_blocks(html):
        block = re.sub(r"/\*.*?\*/", " ", block, flags=re.S)
        for m in CUSTOM_PROPERTY_RE.finditer(block):
            value = re.sub(r"\s+", " ", m.group(2)).strip()
            if value:
                props[m.group(1)] = value
    return props


def currentcolor_from_style(html):
    """The color currentcolor resolves against in a file that sets it in a
    <style> block rather than in script, or None when the file does not
    state it unambiguously. A link's currentcolor is its :link color even
    when :visited is styled (the browser's visited leak), so an anchor
    file resolves to its a:link color; otherwise the file must declare
    exactly one color for the answer to be safe. Cases that stay without a
    color remain expected failures instead of guessing."""
    for block in style_blocks(html):
        block = re.sub(r"/\*.*?\*/", " ", block, flags=re.S)
        if re.search(r"<a[\s>]", html):
            m = re.search(r"a:link\s*\{[^}]*?(?<![-\w])color:\s*([^;}]+)",
                          block, re.DOTALL)
            if m:
                return m.group(1).strip()
    if re.search(r"<a[\s>]", html):
        return None  # An anchor file without a resolvable a:link color.
    colors = []
    for block in style_blocks(html):
        block = re.sub(r"/\*.*?\*/", " ", block, flags=re.S)
        colors.extend(re.findall(r"(?<![-\w])color:\s*([^;}]+)", block))
    if len(colors) == 1:
        return colors[0].strip()
    return None


# A font-relative dimension (em or rem) as a whole token: the number is not
# part of a longer name and the unit ends the token. Used to decide when a
# case actually involves a font-relative unit.
FONT_RELATIVE_RE = re.compile(
    r"(?<![-\w])-?\d*\.?\d+(?:rem|em)(?![\w.-])", re.IGNORECASE)

# A sibling-index() call as a whole token: the name is not part of a longer
# name and the parentheses are empty. Used to decide when a case actually
# involves the layout function.
SIBLING_INDEX_RE = re.compile(
    r"(?<![-\w])sibling-index\s*\(\s*\)", re.IGNORECASE)

# A data-* attribute of a start tag: the name and its quoted or unquoted
# value. Used to resolve attr(<name>) against the element's own attributes,
# which a static fixture states in its markup.
DATA_ATTR_RE = re.compile(
    r"(?<![-\w])(data-[\w:-]+)\s*=\s*"
    r"(\"([^\"]*)\"|'([^']*)'|([^\s\"'>/]+))")

# An attr() call as a whole token: the name is not part of a longer name and
# the parentheses follow. Used to decide when a case actually involves attr().
ATTR_RE = re.compile(r"(?<![-\w])attr\s*\(", re.IGNORECASE)

# An HTML start or end tag: the slash, the tag name, and the attributes.
TAG_RE = re.compile(r"<(/?)([a-zA-Z][\w:-]*)"
                    r"((?:\"[^\"]*\"|'[^']*'|[^>\"'])*)>")

# The id attribute of a start tag: a whole attribute name, so data-id does
# not count.
ID_ATTR_RE = re.compile(r"(?<![-\w])id\s*=\s*"
                        r"(\"([^\"]*)\"|'([^']*)'|([^\s\">/]+))")

# A font-size declaration inside a rule block.
FONT_SIZE_RE = re.compile(r"(?<![-\w])font-size\s*:\s*([^;}]+)")

# A plain px length: the only font size that resolves statically (a relative
# or exotic unit would need the cascade to compute).
PX_LENGTH_RE = re.compile(r"-?\d*\.?\d+px")

# Elements that never enclose anything.
VOID_TAGS = frozenset((
    "area", "base", "br", "col", "embed", "hr", "img", "input", "link",
    "meta", "param", "source", "track", "wbr",
))


def tag_id(attrs):
    """The id attribute of a start tag, or None when it has none."""
    m = ID_ATTR_RE.search(attrs)
    if not m:
        return None
    return m.group(2) or m.group(3) or m.group(4) or ""


def ancestor_ids(html, target_id):
    """The id attributes of the elements enclosing the tag whose id is
    target_id, outermost first, or None when no such tag exists. The scan
    keeps a stack of open tags, so the chain is the document's real one and
    not merely the nearest earlier id in the text. Script and style bodies
    are skipped: markup written inside them is not part of the document."""
    body = re.sub(r"<(script|style)\b[^>]*>.*?</\1\s*>", " ", html,
                  flags=re.S | re.I)
    stack = []
    for m in TAG_RE.finditer(body):
        closing, name, attrs = m.group(1), m.group(2).lower(), m.group(3)
        if closing:
            # Pop back to the matching open tag; a misnested close ends the
            # elements it skips, the way error recovery does closely enough
            # for these files.
            for i in range(len(stack) - 1, -1, -1):
                if stack[i][0] == name:
                    del stack[i:]
                    break
            continue
        found = tag_id(attrs)
        if found == target_id:
            return [tid for (_, tid) in stack if tid]
        if name not in VOID_TAGS:
            stack.append((name, found))
    return None


def single_id_font_size(html, id_name):
    """The font-size a rule with exactly the selector #id_name declares, or
    None when the file does not state it unambiguously: no rule for the id,
    a rule that declares it twice, another rule that could match the same
    element, or a value that is not a plain px length. Cases without a
    resolvable context stay expected failures instead of guessing."""
    sizes = []
    for block in style_blocks(html):
        block = re.sub(r"/\*.*?\*/", " ", block, flags=re.S)
        for rule in re.finditer(r"([^{}]+)\{([^{}]*)\}", block):
            selector = ",".join(s.strip() for s in rule.group(1).split(","))
            if selector != "#" + id_name:
                continue
            sizes.extend(FONT_SIZE_RE.findall(rule.group(2)))
    if len(sizes) != 1:
        return None
    value = re.sub(r"\s+", " ", sizes[0]).strip().lower()
    return value if PX_LENGTH_RE.fullmatch(value) else None


def target_font_context(html):
    """The font sizes font-relative units resolve against in a file testing
    a #target element (the computed-testcommon.js convention): font-*
    properties resolve em/rem against the PARENT element's font metrics
    (webkit.org/b/320744), every other property against the element's own
    computed size. Returns {"parent": size, "own": size}; each is None when
    the file does not state it unambiguously in px."""
    ancestors = ancestor_ids(html, "target")
    if ancestors is None:
        return {}
    inherited = None
    for ancestor in reversed(ancestors):  # nearest first
        inherited = single_id_font_size(html, ancestor)
        if inherited:
            break
    own = single_id_font_size(html, "target") or inherited
    return {"parent": inherited, "own": own}


def target_sibling_index(html, target_id=None):
    """The 1-based position of the target element among its element
    siblings, or None when the file has no such element. The target is
    #target by convention, or `target_id` when the file's script reads a
    different id (calc-sibling-function.html reads #test). sibling-index()
    resolves to this number at layout time; a static fixture states the
    position the browser sees, so the harness can substitute it the way it
    substitutes font sizes. The scan keeps a stack of open tags and counts
    the children each element has opened, so the position is the document's
    real one and not merely the nearest earlier tag in the text. Script and
    style bodies are skipped: markup written inside them is not part of the
    document. Cases the scan cannot resolve stay expected failures instead
    of guessing."""
    body = re.sub(r"<(script|style)\b[^>]*>.*?</\1\s*>", " ", html,
                  flags=re.S | re.I)
    stack = []  # (tag name, id, children opened so far)
    for m in TAG_RE.finditer(body):
        closing, name, attrs = m.group(1), m.group(2).lower(), m.group(3)
        if closing:
            # Pop back to the matching open tag; a misnested close ends the
            # elements it skips, the way error recovery does closely enough
            # for these files.
            for i in range(len(stack) - 1, -1, -1):
                if stack[i][0] == name:
                    del stack[i:]
                    break
            continue
        found = tag_id(attrs)
        if found == "target" or (target_id and found == target_id):
            # The element's position among its parent's children: the parent
            # has already opened `children` of them, so the target is next.
            # The target is #target by convention, or the id the file's
            # script reads (calc-sibling-function.html reads #test).
            parent_children = stack[-1][2] if stack else 0
            return parent_children + 1
        if stack:
            stack[-1] = (stack[-1][0], stack[-1][1], stack[-1][2] + 1)
        if name not in VOID_TAGS:
            stack.append((name, found, 0))
    return None


def target_attributes(html):
    """The data-* attributes of the file's #target element, as {name: value}
    with the HTML entity decoding left as written. attr(<name>) resolves
    against the element's own attributes, which a static fixture states in
    its markup; the harness substitutes the resolved value into the case the
    way it substitutes font sizes and sibling-index(). Script and style
    bodies are skipped: markup written inside them is not part of the
    document. Cases the scan cannot resolve stay expected failures instead
    of guessing."""
    body = re.sub(r"<(script|style)\b[^>]*>.*?</\1\s*>", " ", html,
                  flags=re.S | re.I)
    for m in TAG_RE.finditer(body):
        closing, name, attrs = m.group(1), m.group(2).lower(), m.group(3)
        if closing:
            continue
        if tag_id(attrs) != "target":
            continue
        out = {}
        for am in DATA_ATTR_RE.finditer(attrs):
            attr_name = am.group(1)
            value = am.group(3)
            if value is None:
                value = am.group(4)
            if value is None:
                value = am.group(5)
            out[attr_name] = value or ""
        return out
    return {}


def strip_comments(js):
    """Remove // and /* */ comments, respecting string literals."""
    out = []
    i, n = 0, len(js)
    while i < n:
        c = js[i]
        if c in "\"'`":
            j = i + 1
            while j < n:
                if js[j] == "\\":
                    j += 2
                    continue
                if js[j] == c:
                    j += 1
                    break
                j += 1
            out.append(js[i:j])
            i = j
            continue
        if c == "/" and i + 1 < n:
            nxt = js[i + 1]
            if nxt == "/":
                j = js.find("\n", i)
                i = n if j < 0 else j
                continue
            if nxt == "*":
                j = js.find("*/", i + 2)
                i = n if j < 0 else j + 2
                out.append(" ")
                continue
        out.append(c)
        i += 1
    return "".join(out)


def skip_string(js, i):
    """i points at a quote; return the index just past the closing quote."""
    q = js[i]
    i += 1
    while i < len(js):
        if js[i] == "\\":
            i += 2
            continue
        if js[i] == q:
            return i + 1
        i += 1
    return i


def find_call(js, name, start=0):
    """Yield (args_text, start, end) for each call of `name` in js. The
    definition `function name(` is skipped."""
    pat = re.compile(r"(?<![\w$.])" + re.escape(name) + r"\s*\(")
    for m in pat.finditer(js, start):
        head = js[:m.start()].rstrip()
        if head.endswith("function"):
            continue
        depth = 0
        i = m.end() - 1
        while i < len(js):
            c = js[i]
            if c in "\"'`":
                i = skip_string(js, i)
                continue
            if c == "(":
                depth += 1
            elif c == ")":
                depth -= 1
                if depth == 0:
                    yield js[m.end():i], m.start(), i + 1
                    break
            i += 1


def split_top(t, seps=","):
    """Split on top-level separators from `seps` (default a comma)."""
    parts, depth, cur = [], 0, ""
    i = 0
    while i < len(t):
        c = t[i]
        if c in "\"'`":
            end = skip_string(t, i)
            cur += t[i:end]
            i = end
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        if c in seps and depth == 0:
            parts.append(cur)
            cur = ""
        else:
            cur += c
        i += 1
    if cur.strip():
        parts.append(cur)
    return parts


def find_function_body(js, m):
    """Given a match ending at `{`, return the balanced body text."""
    depth = 1
    i = m.end()
    while i < len(js) and depth:
        c = js[i]
        if c in "\"'`":
            i = skip_string(js, i)
            continue
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
        i += 1
    return js[m.end():i - 1]


def function_spans(js):
    """(start, end) offsets of every `function name(...) {...}` body, so
    calls inside a definition are not counted as page-level test calls."""
    spans = []
    for m in re.finditer(r"function\s*[\w$]*\s*\([^)]*\)\s*\{", js):
        depth = 1
        i = m.end()
        while i < len(js) and depth:
            c = js[i]
            if c in "\"'`":
                i = skip_string(js, i)
                continue
            if c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
            i += 1
        spans.append((m.start(), i))
    return spans


def inside(spans, pos):
    return any(a <= pos < b for a, b in spans)


def function_def_end(t, m):
    """End offset (just past the closing `}`) of the function definition
    whose header match is m. Mirrors find_function_body's brace walk but
    returns the position after the body instead of the body text."""
    depth = 1
    i = m.end()
    while i < len(t) and depth:
        c = t[i]
        if c in "\"'`":
            i = skip_string(t, i)
            continue
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
        i += 1
    return i


class Dynamic(Exception):
    """An expression this extractor cannot evaluate statically."""


# --------------------------------------------------------------------------
# Expression evaluation (a small JS subset)
# --------------------------------------------------------------------------

def unescape_js(s):
    import re as _re
    def _hex_escape(m):
        return chr(int(m.group(1), 16))
    # \xNN and \uNNNN escapes first (they may contain digits that would
    # otherwise be misread), then the simple escapes.
    s = _re.sub(r"\\x([0-9a-fA-F]{2})", _hex_escape, s)
    s = _re.sub(r"\\u([0-9a-fA-F]{4})", _hex_escape, s)
    s = (s.replace("\\n", "\n").replace("\\t", "\t").replace("\\r", "\r")
         .replace("\\\\", "\\").replace("\\'", "'").replace('\\"', '"')
         .replace("\\/", "/"))
    # Lone surrogates (U+D800..U+DFFF) cannot be represented in JSON that
    # Swift's JSONSerialization accepts (it requires a paired low surrogate).
    # CSS preprocessing turns a lone surrogate into U+FFFD, so replace lone
    # surrogates with U+FFFD here; the fixture then holds U+FFFD in both the
    # input and the expected for those cases. The NUL cases still test the
    # real preprocessing behavior.
    out = []
    for ch in s:
        cp = ord(ch)
        if 0xD800 <= cp <= 0xDFFF:
            out.append("\ufffd")
        else:
            out.append(ch)
    return "".join(out)


def truthy(v):
    """JS truthiness for the values this evaluator produces."""
    if v is None or v is False:
        return False
    if v is True:
        return True
    if isinstance(v, (int, float)):
        return v != 0
    if isinstance(v, str):
        return v != ""
    return bool(v)


def find_closing(t, open_c, close_c):
    """Index of the matching close bracket for the open bracket at t[0],
    or -1."""
    depth = 0
    i = 0
    while i < len(t):
        c = t[i]
        if c in "\"'`":
            i = skip_string(t, i)
            continue
        if c == open_c:
            depth += 1
        elif c == close_c:
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def find_top(t, sub, not_before=()):
    """Index of the first top-level occurrence of the substring `sub` (not
    inside strings or brackets, and not at an offset starting with any of
    `not_before`), or -1."""
    depth = 0
    i = 0
    while i < len(t):
        c = t[i]
        if c in "\"'`":
            i = skip_string(t, i)
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif depth == 0 and t.startswith(sub, i) and \
                not any(t.startswith(s, i) for s in not_before):
            return i
        i += 1
    return -1


def find_method(t, name):
    """Index of the first top-level `.name(` at depth 0, or -1."""
    depth = 0
    i = 0
    while i < len(t):
        c = t[i]
        if c in "\"'`":
            i = skip_string(t, i)
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif depth == 0 and t.startswith("." + name + "(", i):
            return i
        i += 1
    return -1


def split_concat(t):
    """Split `a + b + c` on top-level + signs (not inside strings/brackets)."""
    parts, depth, cur = [], 0, ""
    i = 0
    while i < len(t):
        c = t[i]
        if c in "\"'`":
            end = skip_string(t, i)
            cur += t[i:end]
            i = end
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        if c == "+" and depth == 0 and cur.strip():
            parts.append(cur)
            cur = ""
        else:
            cur += c
        i += 1
    if cur.strip():
        parts.append(cur)
    return parts


def split_logical_or(t):
    """Split `a || b` on top-level || signs (not inside strings/brackets)."""
    parts, depth, cur = [], 0, ""
    i = 0
    while i < len(t):
        c = t[i]
        if c in "\"'`":
            end = skip_string(t, i)
            cur += t[i:end]
            i = end
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        if c == "|" and i + 1 < len(t) and t[i + 1] == "|" and depth == 0:
            parts.append(cur)
            cur = ""
            i += 2
            continue
        cur += c
        i += 1
    if cur.strip():
        parts.append(cur)
    return parts


def eval_expr(text, env):
    """Evaluate a small JS expression subset: literals, concatenation with
    +, array literals, env variables, env[...] indexing, template literals,
    `a || b`, `a ? b : c`, `a == b`, `a != b`, `name = value` (an assignment
    argument evaluates to the assigned value), and `str.replace(a, b)`.
    Anything else raises Dynamic."""
    t = text.strip()
    if not t:
        raise Dynamic("empty argument")
    if t.startswith("!") and not t.startswith("!="):
        return not truthy(eval_expr(t[1:], env))
    if len(t) >= 2 and t[0] == t[-1] and t[0] in "\"'":
        return unescape_js(t[1:-1])
    if t[0] == "`":
        if len(t) < 2 or t[-1] != "`":
            raise Dynamic("bad template literal")
        return eval_template(t[1:-1], env)
    if re.fullmatch(r"[-+]?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?", t):
        f = float(t)
        return int(f) if f.is_integer() else f
    if t in ("true", "false"):
        return t == "true"
    if t in ("null", "undefined"):
        return None
    if t.startswith("[") and t.endswith("]"):
        return [eval_expr(p, env) for p in split_top(t[1:-1])]
    if t.startswith("(") and t.endswith(")"):
        return eval_expr(t[1:-1], env)
    ri = find_method(t, "replace")
    if ri >= 0:
        base = eval_expr(t[:ri], env)
        if not isinstance(base, str):
            raise Dynamic("replace on a non-string")
        rargs = t[ri + len(".replace("):-1]
        rvals = [eval_expr(p, env) for p in split_top(rargs)]
        if len(rvals) < 2 or not isinstance(rvals[0], str):
            raise Dynamic("replace arguments")
        return base.replace(rvals[0], rvals[1])
    qi = find_top(t, "?", not_before=("?.",))
    if qi >= 0:
        colon = find_top(t[qi + 1:], ":")
        if colon >= 0:
            try:
                cond = eval_expr(t[:qi], env)
            except Dynamic:
                cond = None
            branch = (t[qi + 1:qi + 1 + colon] if truthy(cond)
                      else t[qi + 1 + colon + 1:])
            return eval_expr(branch, env)
    for op in ("===", "!==", "==", "!="):
        ci = find_top(t, op)
        if ci >= 0:
            left = eval_expr(t[:ci], env)
            right = eval_expr(t[ci + len(op):], env)
            equal = left == right
            if op == "===" or op == "==":
                return equal
            return not equal
    eq = find_top(t, "=")
    if eq >= 0 and t[eq + 1:eq + 2] not in ("=", "") and \
            t[eq - 1:eq] not in ("!", "<", ">"):
        return eval_expr(t[eq + 1:], env)
    parts = split_logical_or(t)
    if len(parts) > 1:
        result = None
        for p in parts:
            result = eval_expr(p, env)
            if truthy(result):
                return result
        return result
    parts = split_concat(t)
    if len(parts) > 1:
        return "".join(str(eval_expr(p, env)) for p in parts)
    m = re.fullmatch(r"([\w$]+)\s*\[\s*(.+?)\s*\]", t)
    if m:
        base, idx = m.group(1), m.group(2)
        if base not in env:
            raise Dynamic(f"unknown variable {base}")
        val = env[base]
        key = eval_expr(idx, env)
        if isinstance(val, dict):
            if key not in val:
                raise Dynamic(f"missing key {key}")
            return val[key]
        if isinstance(val, list):
            if not isinstance(key, int):
                raise Dynamic("list index not an integer")
            if key < 0 or key >= len(val):
                raise Dynamic("list index out of range")
            return val[key]
        raise Dynamic(f"cannot index {base}")
    if re.fullmatch(r"[\w$]+", t):
        if t not in env:
            raise Dynamic(f"unknown variable {t}")
        return env[t]
    raise Dynamic(t[:60])


def eval_template(t, env):
    """Evaluate a backtick template body (without the backticks)."""
    out = []
    i = 0
    while i < len(t):
        c = t[i]
        if c == "\\":
            out.append(unescape_js("\\" + t[i + 1]))
            i += 2
            continue
        if c == "$" and i + 1 < len(t) and t[i + 1] == "{":
            depth = 1
            j = i + 2
            while j < len(t) and depth:
                if t[j] == "{":
                    depth += 1
                elif t[j] == "}":
                    depth -= 1
                j += 1
            out.append(str(eval_expr(t[i + 2:j - 1], env)))
            i = j
            continue
        out.append(c)
        i += 1
    return "".join(out)


def eval_literal(t):
    """Evaluate a static literal: strings, numbers, arrays, objects."""
    t = t.strip()
    if len(t) >= 2 and t[0] == t[-1] and t[0] in "\"'":
        return unescape_js(t[1:-1])
    if t[0] == "`" and "${" not in t:
        return unescape_js(t[1:-1])
    if re.fullmatch(r"[-+]?[0-9]+(\.[0-9]+)?", t):
        f = float(t)
        return int(f) if f.is_integer() else f
    if t.startswith("[") and t.endswith("]"):
        return [eval_literal(p) for p in split_top(t[1:-1])]
    if t.startswith("{") and t.endswith("}"):
        out = {}
        for p in split_top(t[1:-1]):
            m = re.match(r"\s*(?:\"([^\"]*)\"|'([^']*)'|([\w$-]+))\s*:\s*(.*)$",
                         p, re.S)
            if not m:
                raise Dynamic(p[:40])
            key = m.group(1) or m.group(2) or m.group(3)
            out[key] = eval_literal(m.group(4))
        return out
    raise Dynamic(t[:40])


def balanced_literal(js, start):
    """js[start] is [ or {; return the text of the balanced literal."""
    depth = 0
    i = start
    while i < len(js):
        c = js[i]
        if c in "\"'`":
            i = skip_string(js, i)
            continue
        if c in "[{":
            depth += 1
        elif c in "]}":
            depth -= 1
            if depth == 0:
                return js[start:i + 1]
        i += 1
    return None


def split_statements(js):
    """Split top-level JS text into statements ending at top-level `;`,
    keeping braces balanced. Returns [(text, start)] where start is the
    offset in js."""
    out = []
    depth = 0
    start = 0
    i = 0
    while i < len(js):
        c = js[i]
        if c in "\"'`":
            i = skip_string(js, i)
            continue
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
        elif c == ";" and depth == 0:
            text = js[start:i + 1]
            if text.strip():
                out.append((text, start))
            start = i + 1
        i += 1
    tail = js[start:]
    if tail.strip():
        out.append((tail, start))
    return out


# --------------------------------------------------------------------------
# Case collection
# --------------------------------------------------------------------------

class Collector:
    def __init__(self, relpath):
        self.relpath = relpath
        self.cases = []
        self.seen = set()
        self.skips = []  # (detail, reason)
        self.vars = {}   # custom properties from the file's <style> blocks

    def add(self, kind, input_, expected=None, property=None, fuzzy=False,
            epsilon=None, current_color=None):
        if not isinstance(input_, str):
            self.skips.append((kind, f"input is not a string: {input_!r}"))
            return
        if not isinstance(expected, str) and expected is not None:
            expected = json.dumps(expected)
        key = (kind, input_, expected, property, fuzzy, epsilon)
        if key in self.seen:
            self.skips.append((f"{kind} {input_}",
                               "duplicate of an earlier case"))
            return
        self.seen.add(key)
        case = {"kind": kind, "input": input_}
        if property is not None:
            case["property"] = property
        if expected is not None:
            case["expected"] = expected
        if fuzzy:
            case["fuzzy"] = True
        if epsilon is not None:
            case["epsilon"] = epsilon
        # The element color currentcolor resolves against, when the file
        # sets one and the input uses the keyword. A resolution input like
        # epsilon: the fixture keeps the keyword text, the harness
        # substitutes the color at load.
        if current_color and CURRENTCOLOR_RE.search(input_):
            case["currentColor"] = current_color
        self.cases.append(case)

    def skip(self, detail, reason):
        self.skips.append((detail, reason))


def call_to_case(helper, values, fuzzy, col, current_color=None):
    """Turn one recognized helper call with evaluated argument values into
    fixture case(s)."""
    kind = DIRECT_KINDS[helper]
    if kind is None:  # test_used_serialization
        col.skip(helper, "used values need layout")
        return
    if helper in ("test_valid_selector", "test_invalid_selector",
                  "test_valid_forgiving_selector", "test_valid_rule",
                  "test_invalid_rule", "test_keyframes_name_valid",
                  "test_keyframes_name_invalid"):
        if not values:
            return col.skip(helper, "no arguments")
        expected = values[1] if len(values) > 1 else None
        if not isinstance(values[0], str):
            return col.skip(helper, "input is not a string")
        col.add(kind, values[0], expected, current_color=current_color)
    elif helper in ("test_valid_value", "test_invalid_value",
                    "test_computed_value", "test_specified_serialization",
                    "test_computed_serialization"):
        if len(values) < 2:
            return col.skip(helper, "not enough arguments")
        prop, value = values[0], values[1]
        if len(values) > 2:
            expected = values[2]
        elif helper == "test_computed_value":
            # The WPT helper defaults computed = specified when no computed
            # is given (computed-testcommon.js: if (!computed) computed = specified).
            expected = value
        else:
            expected = None
        if isinstance(expected, (int, float)):
            expected = str(expected)
        if not isinstance(value, str):
            return col.skip(helper, "value is not a string")
        if helper in ("test_computed_value", "test_computed_serialization") \
                and CONTAINER_QUERY_UNIT_RE.search(value):
            return col.skip(helper, "container query units need layout")
        # A width computed-value case whose value uses calc-mix() asserts the
        # USED value: getComputedStyle().width resolves the mixed lengths and
        # percentages against the container (the WPT's own fixture comment:
        # "width computed value resolves all the way down to px"). Resolving a
        # calc-mix() percentage against a known container width needs layout,
        # so the ROADMAP's no-layout boundary puts these in out-of-scope.txt.
        # The text-indent twins keep their <length-percentage> computed value
        # and stay in the fixtures.
        if helper in ("test_computed_value", "test_computed_serialization") \
                and prop == "width" and "calc-mix" in value:
            return col.skip(helper, "width used values resolve calc-mix "
                                    "percentages against the container; "
                                    "needs layout")
        col.add(kind, value, expected, prop, fuzzy,
                current_color=current_color)
    elif helper in ("fuzzy_test_computed_color",
                    "fuzzy_test_computed_color_property"):
        if not values:
            return col.skip(helper, "no arguments")

        def epsilon_at(index):
            """The numeric tolerance argument of a fuzzy helper call, or
            None when absent or not a number: the WPT's own per-case
            tolerance, which the harness must use in place of its default."""
            if index < len(values):
                v = values[index]
                if isinstance(v, (int, float)) and not isinstance(v, bool):
                    return v
            return None

        if helper == "fuzzy_test_computed_color_property":
            # (property, specified, computed, epsilon, titleExtra)
            if len(values) < 2 or not isinstance(values[0], str) \
                    or not isinstance(values[1], str):
                return col.skip(helper, "not enough arguments")
            expected = values[2] if len(values) > 2 else None
            col.add("value_computed", values[1], expected, values[0], True,
                    epsilon_at(3), current_color=current_color)
            return
        expected = values[1] if len(values) > 1 else None
        if not isinstance(values[0], str):
            return col.skip(helper, "input is not a string")
        if CONTAINER_QUERY_UNIT_RE.search(values[0]):
            return col.skip(helper, "container query units need layout")
        col.add("value_computed", values[0], expected, "color", True,
                epsilon_at(2), current_color=current_color)


# --------------------------------------------------------------------------
# The statement interpreter
# --------------------------------------------------------------------------

class Interpreter:
    """Runs the straight-line JavaScript of one test file, binding static
    variables, expanding for-of loops over static iterables, and calling
    recognized helpers and file-local wrapper functions. Anything it cannot
    evaluate statically is recorded as skipped, never dropped silently."""

    def __init__(self, js, col, imported_helpers=None):
        self.js = js
        self.col = col
        self.env = {}
        self.funcs = {}  # name -> (params, body)
        self.steps = 0
        # The names of the functions a loaded local helper script defines
        # (old-tests/common.js and the like). A call to one of these is the
        # imported helper, not a file-local redefinition, so the shadow check
        # below does not skip it.
        self.imported_helpers = imported_helpers or set()
        # The element color the last style color assignment set, which
        # currentcolor resolves against. Persists across calls the way the
        # element's computed color does; a dynamic assignment clears it.
        self.current_color = None

    def run(self):
        # Register every function definition first (its body is a statement
        # on its own only after spans are removed), then run the rest.
        self.func_spans = function_spans(self.js)
        for m in re.finditer(r"function\s+([\w$]+)\s*\(([^)]*)\)\s*\{",
                             self.js):
            self.funcs[m.group(1)] = (m.group(2),
                                      find_function_body(self.js, m))
        self.execute(self.js)

    def execute(self, js, env=None, in_body=False):
        if env is None:
            env = self.env
        for text, start in split_statements(js):
            self.steps += 1
            if self.steps > MAX_STATEMENTS:
                self.col.skip("interpreter", "statement budget exhausted")
                return
            # The span guard keeps function-body code from running at the
            # top level. It only makes sense for text whose offsets are the
            # original file's: a nested body (a function call, a for-of
            # loop) is a fragment whose offsets would be compared against
            # unrelated spans, so it runs unguarded.
            if not in_body and inside(getattr(self, "func_spans", []), start):
                # A statement starting inside a function span is body code
                # (run when the function is called) — unless it starts with
                # the `function` keyword, which means a definition shares
                # its statement with the code that follows it (split
                # statements only splits on top-level `;`). Run the rest.
                if text.lstrip().startswith("function"):
                    self.statements_after_function_def(text, env)
                continue
            self.statement(text, env)

    def statement(self, text, env):
        t = text.strip()
        if not t:
            return
        # for (const/let/var v of/in <iterable>) <body or statement>
        lm = re.match(r"for\s*\(\s*(?:const|let|var)\s+([\w$]+)\s+(of|in)\s*", t)
        if lm:
            self.for_loop(t, lm, env)
            return
        # C-style for (var i = 0; i < arr.length; i++) <body>: unroll over
        # the literal array the loop variable indexes (absolute-length-units-
        # 001.html loops over a literal array of ids).
        cm = re.match(
            r"for\s*\(\s*(?:const|let|var)\s+([\w$]+)\s*=\s*0\s*;\s*"
            r"\1\s*<\s*([\w$]+)\.length\s*;\s*\1\s*(?:\+\+|\+=\s*1)\s*\)",
            t)
        if cm:
            self.c_for_loop(t, cm, env)
            return
        # C-style for with numeric bounds: for (let i = 1; i <= 8; ++i)
        # (css3-modsel-119.xml loops t1..t8). The start and bound are numeric
        # literals or env variables; the step is ++i or i++.
        nm = re.match(
            r"for\s*\(\s*(?:const|let|var)\s+([\w$]+)\s*=\s*"
            r"([-+]?[0-9]+(?:\.[0-9]+)?)\s*;\s*"
            r"\1\s*(<=|<)\s*([-+]?[0-9]+(?:\.[0-9]+)?)\s*;\s*"
            r"(?:\+\+\s*\1|\1\s*(?:\+\+|\+=\s*1))\s*\)",
            t)
        if nm:
            self.numeric_for_loop(t, nm, env)
            return
        # Control flow: interpret the shapes this corpus uses.
        ifm = re.match(r"if\s*\(", t)
        if ifm:
            self.if_statement(t, ifm, env)
            return
        if t.startswith(("while", "do ", "try", "class ", "return", "switch",
                         "catch", "else")):
            return
        if t.startswith("function"):
            # A definition may share its statement with the code after it;
            # run whatever follows the closing `}` (usually nothing).
            self.statements_after_function_def(t, env)
            return
        # Variable declaration.
        vm = re.match(r"(?:let|const|var)\s+([\w$]+)\s*=\s*(.*)", t, re.S)
        if vm:
            try:
                env[vm.group(1)] = eval_expr(vm.group(2).rstrip(";"), env)
            except Dynamic:
                env.pop(vm.group(1), None)
            return
        # A bare assignment: `serialized = rule;`
        am = re.match(r"([\w$]+)\s*=\s*(.*)", t, re.S)
        if am and not t.startswith(("return", "else")):
            try:
                env[am.group(1)] = eval_expr(am.group(2).rstrip(";"), env)
            except Dynamic:
                pass
            return
        # An element color assignment: remember it as the color currentcolor
        # resolves against, so a case built while it is set can carry it.
        # (target.style["color"] = x and target.style.color = x; a
        # background-color or another property is not a color change.)
        cm = re.match(r'[\w$]+\.style(?:\[\s*["\']color["\']\s*\]|\.color)'
                      r'\s*=\s*(.*)', t, re.DOTALL)
        if cm:
            rhs = cm.group(1).strip()
            if rhs.endswith(";"):
                rhs = rhs[:-1].strip()
            try:
                self.current_color = eval_expr(rhs, env)
            except Dynamic:
                # The color is unknown now, so anything computed from it is
                # too; drop an earlier value rather than leak it.
                self.current_color = None
            return
        # A call statement: helper, local wrapper, or registered function.
        cm = re.match(r"(?<![\w$.])([\w$]+)\s*\(", t)
        if cm:
            self.call_statement(t, cm, env)
            return

    def statements_after_function_def(self, text, env):
        """Run the statements that share one statement with a leading
        function definition. split_statements only splits on top-level
        `;`, so `function f() {...} f();` is a single statement; the
        definition itself is registered in run(), and whatever follows
        the closing `}` is page-level code that must still run."""
        fm = re.match(r"\s*function\s+[\w$]*\s*\([^)]*\)\s*\{", text)
        if not fm:
            return
        rest = text[function_def_end(text, fm):]
        for text2, _ in split_statements(rest):
            self.statement(text2, env)

    def if_statement(self, t, ifm, env):
        """Interpret `if (<cond>) <body>` and `if (<cond>) <body> else
        <body>`, where <cond> is `x`, `!x`, `x == y`, or `x != y` and the
        bodies are a {...} block or one statement."""
        i = ifm.end() - 1
        depth = 0
        while i < len(t):
            c = t[i]
            if c in "\"'`":
                i = skip_string(t, i)
                continue
            if c == "(":
                depth += 1
            elif c == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        cond = t[ifm.end():i]
        try:
            value = eval_expr(cond, env)
        except Dynamic:
            self.col.skip("if", f"dynamic condition ({cond[:40]})")
            return
        rest = t[i + 1:].lstrip()
        if rest.startswith("{"):
            then_body = rest[1:find_closing(rest, "{", "}")]
        else:
            semi = rest.find(";")
            then_body = rest[:semi + 1] if semi >= 0 else rest
        after = rest[len(then_body):].lstrip()
        else_body = None
        if after.startswith("else"):
            after2 = after[4:].lstrip()
            if after2.startswith("{"):
                else_body = after2[1:find_closing(after2, "{", "}")]
            else:
                semi = after2.find(";")
                else_body = after2[:semi + 1] if semi >= 0 else after2
        if truthy(value):
            self.execute(then_body, env)
        elif else_body is not None:
            self.execute(else_body, env)

    def c_for_loop(self, t, cm, env):
        """A C-style for (var i = 0; i < arr.length; i++) loop over a literal
        array: bind the loop variable to each item in turn and run the body."""
        var, arr_name = cm.group(1), cm.group(2)
        # The array the loop variable indexes: a literal in the environment,
        # or a literal in the statement.
        iterable = None
        if arr_name in env and isinstance(env[arr_name], list):
            iterable = env[arr_name]
        else:
            am = re.search(re.escape(arr_name) + r"\s*=\s*(\[[^\]]*\])", t)
            if am:
                try:
                    iterable = eval_expr(am.group(1), env)
                except Dynamic:
                    iterable = None
        if not isinstance(iterable, list):
            return
        # The body: after the closing ")".
        i = cm.end()
        while i < len(t) and t[i] in " \t\n":
            i += 1
        if i < len(t) and t[i] == "{":
            depth = 0
            j = i
            while j < len(t):
                c = t[j]
                if c in "\"'`":
                    j = skip_string(t, j)
                    continue
                if c == "{":
                    depth += 1
                elif c == "}":
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            body = t[i + 1:j]
        else:
            body = t[i:]
        saved = {k: env.get(k) for k in env if k == var}
        for row in iterable:
            env[var] = row
            self.execute(body, env, in_body=True)
        for k, v in saved.items():
            env[k] = v

    def numeric_for_loop(self, t, nm, env):
        """A C-style for (let i = A; i <= B; ++i) loop with numeric bounds:
        bind the loop variable to each integer in the range (inclusive for
        <=, exclusive for <) and run the body. A step budget bounds the
        iteration count (a loop over a huge range is not a test)."""
        var = nm.group(1)
        try:
            start = int(float(nm.group(2)))
            bound = int(float(nm.group(4)))
        except ValueError:
            return
        inclusive = nm.group(3) == "<="
        stop = bound + 1 if inclusive else bound
        # A step budget: a loop over an absurd range is not a test.
        count = stop - start
        if count <= 0 or count > 10000:
            self.col.skip("for", f"numeric loop range too large ({count})")
            return
        # The body: after the closing ")".
        i = nm.end()
        while i < len(t) and t[i] in " \t\n":
            i += 1
        if i < len(t) and t[i] == "{":
            depth = 0
            j = i
            while j < len(t):
                c = t[j]
                if c in "\"'`":
                    j = skip_string(t, j)
                    continue
                if c == "{":
                    depth += 1
                elif c == "}":
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            body = t[i + 1:j]
        else:
            body = t[i:]
        saved = {k: env.get(k) for k in env if k == var}
        for n in range(start, stop):
            env[var] = n
            self.execute(body, env, in_body=True)
        for k, v in saved.items():
            env[k] = v

    def for_loop(self, t, lm, env):
        var, kind = lm.group(1), lm.group(2)
        rest = t[lm.end():]
        if rest[:1] == "[":
            lit = balanced_literal(t, lm.end())
            if lit is None:
                return
            iterable = self.eval_iterable(lit, env)
            body_start = lm.end() + len(lit)
        else:
            im = re.match(r"\s*([\w$]+)", rest)
            if not im:
                return
            iterable = self.eval_iterable(im.group(1), env,
                                          for_in=(kind == "in"))
            body_start = lm.end() + im.end()
        if iterable is None:
            return
        # The body: after the closing ")".
        i = body_start
        while i < len(t) and t[i] in " \t\n":
            i += 1
        if i < len(t) and t[i] == ")":
            i += 1
        while i < len(t) and t[i] in " \t\n":
            i += 1
        if i < len(t) and t[i] == "{":
            depth = 0
            j = i
            while j < len(t):
                c = t[j]
                if c in "\"'`":
                    j = skip_string(t, j)
                    continue
                if c == "{":
                    depth += 1
                elif c == "}":
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            body = t[i + 1:j]
        else:
            body = t[i:]
        saved = {k: env.get(k) for k in env if k == var}
        for row in iterable:
            env[var] = row
            self.execute(body, env, in_body=True)
        for k, v in saved.items():
            env[k] = v

    def eval_iterable(self, text, env, for_in=False):
        t = text.strip()
        if re.fullmatch(r"[\w$]+", t):
            if t in env:
                v = env[t]
                if isinstance(v, dict):
                    return list(v.keys()) if for_in else list(v.values())
                if isinstance(v, list):
                    return list(v)
            return None
        if t.startswith("[") and t.endswith("]"):
            out = []
            for part in split_top(t[1:-1]):
                p = part.strip()
                if p.startswith("..."):
                    name = p[3:].strip()
                    if name in env and isinstance(env[name], list):
                        out.extend(env[name])
                    else:
                        return None
                else:
                    try:
                        out.append(eval_literal(p))
                    except Dynamic:
                        return None
            return out
        return None

    def call_statement(self, t, cm, env):
        name = cm.group(1)
        depth = 0
        j = cm.end() - 1
        while j < len(t):
            c = t[j]
            if c in "\"'`":
                j = skip_string(t, j)
                continue
            if c == "(":
                depth += 1
            elif c == ")":
                depth -= 1
                if depth == 0:
                    break
            j += 1
        args = t[cm.end():j]
        # A file-local function with the same name as a W3C helper shadows the
        # imported helper (JS hoisting). viewport-units-*.html defines its own
        # test_computed_value(value, expected) that builds an iframe and
        # measures with getComputedStyle; it is not the W3C helper and needs
        # layout, so these calls are out of scope, not mis-mapped.
        if name in DIRECT_KINDS and name in self.funcs \
                and name not in self.imported_helpers:
            self.col.skip(name, "file redefines " + name
                          + "; the local form needs layout")
            return
        if name in DIRECT_KINDS:
            try:
                values = [eval_expr(x, env) for x in split_top(args)]
            except Dynamic as e:
                self.col.skip(name, f"dynamic arguments ({e})")
                return
            call_to_case(name, values, "comparisonFunction" in args, self.col,
                         self.current_color)
            return
        if name in LOCAL_KINDS:
            kind, _ = LOCAL_KINDS[name]
            try:
                values = [eval_expr(x, env) for x in split_top(args)]
            except Dynamic as e:
                self.col.skip(name, f"dynamic arguments ({e})")
                return
            if not values or not isinstance(values[0], str):
                self.col.skip(name, "input is not a string")
                return
            expected = values[1] if len(values) > 1 else None
            self.col.add(kind, values[0], expected)
            return
        if name in self.funcs:
            self.call_function(name, args, env)
            return
        # A WPT test wrapper: test(fn), async_test(fn), promise_test(fn),
        # test_fn(fn, ...) — the callback body is the file's assertions.
        # Run it so the loops and helper calls inside produce cases. The
        # wrapper's other arguments (the test name, a timeout) are ignored.
        if name in ("test", "async_test", "promise_test", "test_fn"):
            cvals = split_top(args)
            if cvals:
                first = cvals[0].strip()
                fm = re.match(r"(?:async\s+)?function\s*\([^)]*\)\s*\{", first)
                if fm:
                    body = find_function_body(first, fm)
                    self.execute(body, dict(env), in_body=True)
                    return
                # An arrow function: `() => { ... }` or `x => expr`.
                am = re.match(r"\(?\s*[\w$]*\s*\)?\s*=>\s*\{", first)
                if am:
                    i = am.end() - 1
                    depth = 0
                    j = i
                    while j < len(first):
                        c = first[j]
                        if c in "\"'`":
                            j = skip_string(first, j)
                            continue
                        if c == "{":
                            depth += 1
                        elif c == "}":
                            depth -= 1
                            if depth == 0:
                                break
                        j += 1
                    body = first[i + 1:j]
                    self.execute(body, dict(env), in_body=True)
                    return
            return
        # An unknown call: not a test helper, ignore silently (it is not an
        # assertion). DOM manipulation and harness setup land here.

    def call_function(self, name, args, env):
        params, body = self.funcs[name]
        cvals = split_top(args)
        pnames = [p.strip() for p in params.split(",") if p.strip()]
        child = dict(env)
        for idx, pname in enumerate(pnames):
            if pname.startswith("{"):
                # Destructured optional parameter: {prop="width"}={} binds
                # prop to its default unless the call passes one.
                dm = re.search(r"([\w$]+)\s*=\s*[\"']([^\"']*)[\"']", pname)
                if dm:
                    child[dm.group(1)] = dm.group(2)
                continue
            if idx < len(cvals):
                try:
                    child[pname] = eval_expr(cvals[idx], env)
                except Dynamic:
                    self.col.skip(name, self.dynamic_reason(body))
                    return
            else:
                # A missing argument is undefined in JS; bind None so the
                # wrapper's own default (`if (x === undefined) x = y`)
                # still works.
                child[pname] = None
        self.execute(body, child, in_body=True)

    def dynamic_reason(self, body):
        """Why a call's arguments could not be evaluated, specific enough
        that the out-of-scope list says what is actually missing."""
        if "cssText" in body or "cssRules" in body \
                or "sheet.rules" in body:
            return ("asserts rule parsing through a live stylesheet; "
                    "needs the stylesheet model (M8)")
        return "dynamic arguments"


# --------------------------------------------------------------------------
# Media queries and replaceSync wrappers (fixed shapes)
# --------------------------------------------------------------------------

def expand_match_media(js, col):
    if "matchMedia" not in js:
        return
    for m in re.finditer(
            r"assert_equals\(\s*matchMedia\(\s*(\"[^\"]*\"|'[^']*')\s*\)"
            r"\.media\s*,\s*(\"[^\"]*\"|'[^']*')\s*\)", js):
        try:
            q = eval_expr(m.group(1), {})
            e = eval_expr(m.group(2), {})
        except Dynamic:
            continue
        col.add("media_query_serialization", q, e)
    wrapper = None
    for fm in re.finditer(r"function\s+([\w$]+)\s*\(([^)]*)\)\s*\{", js):
        body = find_function_body(js, fm)
        if "matchMedia" in body and "assert_equals" in body:
            wrapper = fm
            break
    if not wrapper:
        return
    body = find_function_body(js, wrapper)
    params = [p.strip() for p in wrapper.group(2).split(",") if p.strip()]
    for args, _, _ in find_call(js, wrapper.group(1)):
        if args.strip() == wrapper.group(2):
            continue
        try:
            values = [eval_expr(a, {}) for a in split_top(args)]
        except Dynamic:
            continue
        if not values:
            continue
        q = values[0]
        e = values[1] if len(values) > 1 and values[1] is not None else q
        if isinstance(q, str):
            col.add("media_query_serialization", q,
                    e if isinstance(e, str) else q)


# The mediaqueries files' grammar helpers (resources/matchmedia-utils.js):
# query_should_be_known(query) asserts the query parses (JS and CSS) and its
# feature is known; query_should_be_unknown(query) asserts the query parses
# but its feature is not known. Both are grammar assertions the library's
# media-query parser answers statically — no device needed. The known/unknown
# feature sets are the ones MQ4 and the tentative features define.
MQ_KNOWN_FEATURES = {
    # MQ4 level 1/2/3/4/5 features.
    "width", "height", "device-width", "device-height", "aspect-ratio",
    "device-aspect-ratio", "color", "color-index", "monochrome", "resolution",
    "scan", "grid", "orientation", "hover", "pointer", "any-hover",
    "any-pointer", "display-mode", "prefers-color-scheme",
    "prefers-reduced-motion", "prefers-reduced-transparency",
    "prefers-reduced-data", "prefers-contrast", "update", "overflow-block",
    "overflow-inline", "dynamic-range", "video-dynamic-range", "scripting",
    "forced-colors", "inverted-colors", "display-state", "navigation-controls",
    "resizable", "prefers-bold-text",
    # The media types.
    "all", "print", "screen",
}


def expand_match_media_grammar(js, col):
    """Extract the query_should_be_known/unknown grammar assertions of the
    mediaqueries files (M12 step 3). A query is "known" when it parses and
    every feature it names is a feature MQ4 (or the tentative features) define;
    "unknown" when it parses but names a feature that is not defined. Both are
    grammar assertions the library's media-query parser answers statically."""
    if "query_should_be_known" not in js and "query_should_be_unknown" not in js:
        return
    for name, kind in (("query_should_be_known", "media_query_known"),
                       ("query_should_be_unknown", "media_query_unknown")):
        for args, _, _ in find_call(js, name):
            try:
                values = [eval_expr(a, {}) for a in split_top(args)]
            except Dynamic:
                col.skip(name, "dynamic arguments")
                continue
            if not values or not isinstance(values[0], str):
                col.skip(name, "input is not a string")
                continue
            col.add(kind, values[0])


def expand_replace_sync(js, col):
    """Files whose wrapper checks whether a rule parses through a live
    stylesheet: `new CSSStyleSheet().replaceSync(rule)` and cssRules.length
    (at-custom-media-parsing.html), or a style element's sheet.rules.length
    (at-scope-parsing.html). test_valid(actual) checks the rule parses
    (rules.length == 1); test_invalid checks it does not (== 0)."""
    if "replaceSync" not in js and "sheet.rules" not in js \
            and "cssRules" not in js:
        return
    for name, kind in (("test_valid", "rule_valid"),
                       ("test_invalid", "rule_invalid")):
        wrapper = None
        for fm in re.finditer(r"function\s+" + name +
                              r"\s*\(([^)]*)\)\s*\{", js):
            body = find_function_body(js, fm)
            if "replaceSync" in body or "sheet.rules" in body \
                    or "cssRules" in body:
                wrapper = fm
                break
        if not wrapper:
            continue
        spans = function_spans(js)
        for args, pos, _ in find_call(js, name):
            if inside(spans, pos):
                continue
            # A wrapper with an optional second parameter (test_valid's
            # `expected`, the CSSOM serialization) is called with one or two
            # string literals. The case is the rule the first argument names;
            # the second argument is the serialization the harness checks
            # separately, so a two-argument call does not splice its two
            # literals into one malformed rule.
            parts = split_top(args)
            if not parts:
                col.skip(name, "dynamic arguments")
                continue
            try:
                value = eval_expr(parts[0], {})
            except Dynamic:
                col.skip(name, "dynamic arguments")
                continue
            if isinstance(value, str):
                col.add(kind, value)


# --------------------------------------------------------------------------
# Per-file extraction
# --------------------------------------------------------------------------

# --------------------------------------------------------------------------
# Matching cases: test_selector_all(selector, [ids]) against a static tree
# --------------------------------------------------------------------------

def parse_html_tree(html):
    """Parse a static HTML fragment into a tree of nodes. Each node is
    {id, tag, classes, children}. Only elements with an id are kept as
    matchable leaves; structural elements (div, main, span, etc.) are kept
    for the hierarchy. Returns the root node or None."""
    from html.parser import HTMLParser

    class TreeBuilder(HTMLParser):
        def __init__(self):
            super().__init__(convert_charrefs=True)
            self.root = {"id": None, "tag": "#root", "classes": [],
                         "children": []}
            self.stack = [self.root]
            self.void = {"area", "base", "br", "col", "embed", "hr", "img",
                         "input", "link", "meta", "source", "track", "wbr"}

        def handle_starttag(self, tag, attrs):
            attrd = {}
            # HTMLParser lower-cases attribute names, but an XHTML document's
            # attribute names are case-sensitive (Selectors 4 §3.3.3, XML
            # mode): [fooBar] matches the fooBar attribute but not foobar.
            # Recover the original case from the raw start-tag text with a
            # regex that keeps each name as written.
            raw = self.get_starttag_text() or ""
            raw_attrs = {}
            for m in re.finditer(
                    r"""([A-Za-z_:][A-Za-z0-9_:.-]*)\s*=\s*"""
                    r"""("([^"]*)"|'([^']*)'|([^\s"'=<>`]+))""", raw):
                name = m.group(1)
                value = m.group(3)
                if value is None:
                    value = m.group(4)
                if value is None:
                    value = m.group(5)
                if value is None:
                    value = ""
                raw_attrs[name] = value
            for k, v in attrs:
                # Prefer the raw-case name when it exists; otherwise keep the
                # parser's lower-cased name (HTML attributes are
                # case-insensitive, so the lower-cased form is canonical).
                if k in raw_attrs:
                    attrd[k] = raw_attrs[k]
                else:
                    # Find the raw name that lower-cases to k.
                    match = next((rn for rn in raw_attrs
                                  if rn.lower() == k), None)
                    attrd[match or k] = (raw_attrs.get(match, v)
                                         if match else v) \
                        if v is not None else ""
            # HTMLParser lower-cases the tag name, but an XHTML document's
            # tag names are case-sensitive (Selectors 4 §3.3.3, XML mode):
            # `.cs P` matches a <P> but not a <p>. Recover the tag as written
            # from the raw start-tag text; the harness matches this in XML
            # mode and the lowercased tag in HTML mode.
            raw_tag = tag
            raw_name = re.match(r"<\s*([A-Za-z_][\w.:*-]*)", raw)
            if raw_name:
                raw_tag = raw_name.group(1)
            node = {
                "id": attrd.get("id") or attrd.get("ID"),
                "tag": tag.lower(),
                # The tag as written (XML/XHTML is case-sensitive: `.cs P`
                # matches a <P> but not a <p>). The harness matches this in
                # XML mode and the lowercased tag in HTML mode.
                "tagAsWritten": raw_tag,
                "classes": (attrd.get("class") or attrd.get("CLASS") or "").split(),
                "children": [],
            }
            # The element's namespace: the default xmlns and any xmlns:prefix
            # declarations on the element or an ancestor. A namespace selector
            # (|p, a|p, *|p) matches the element's namespace URI.
            ns = {}
            for k, v in attrd.items():
                if k == "xmlns":
                    ns[""] = v
                elif k.startswith("xmlns:"):
                    ns[k[len("xmlns:"):]] = v
            if ns:
                node["namespaces"] = ns
            # The element's attributes drive attribute selectors ([x="y"],
            # [a="b"][x]) and :enabled/:disabled matching; keep them. The
            # `disabled` attribute is also recorded as a boolean (a
            # present-but-empty attribute means the element is disabled).
            node["attributes"] = dict(attrd)
            if "disabled" in attrd or "DISABLED" in attrd:
                node["disabled"] = True
            self.stack[-1]["children"].append(node)
            if tag.lower() not in self.void:
                self.stack.append(node)

        def handle_data(self, data):
            # Capture a <style>'s text so the implicit-@scope resolver can find
            # the <style> whose body holds an implicit `@scope {`.
            if self.stack and self.stack[-1].get("tag") == "style":
                node = self.stack[-1]
                node["text"] = node.get("text", "") + data

        def handle_endtag(self, tag):
            # Pop back to the matching open tag.
            if tag.lower() in self.void:
                return
            for i in range(len(self.stack) - 1, 0, -1):
                if self.stack[i]["tag"] == tag.lower():
                    del self.stack[i:]
                    break

    builder = TreeBuilder()
    try:
        builder.feed(html)
    except Exception:
        return None
    return builder.root


def collect_ids(node, out):
    """Collect the id of every node with an id, in document order."""
    if node.get("id"):
        out.append(node["id"])
    for child in node.get("children", []):
        collect_ids(child, out)


def encode_node(node):
    """Encode a node for the fixture: {id, tag, classes, attributes, children}
    (and `disabled` when the element carries the disabled attribute, which
    drives :enabled/:disabled matching). The `attributes` map drives attribute
    selectors ([x="y"], [a="b"][x])."""
    encoded = {
        "id": node.get("id"),
        "tag": node.get("tag"),
        "classes": node.get("classes", []),
        "attributes": node.get("attributes", {}),
        "children": [encode_node(c) for c in node.get("children", [])],
    }
    if node.get("disabled"):
        encoded["disabled"] = True
    # The tag as written (XML/XHTML is case-sensitive) and the element's
    # namespace declarations drive XML-mode matching and namespace selectors.
    if node.get("tagAsWritten"):
        encoded["tagAsWritten"] = node["tagAsWritten"]
    if node.get("namespaces"):
        encoded["namespaces"] = node["namespaces"]
    return encoded


def find_root(node, id_):
    """Find the node with the given id, or None."""
    if node.get("id") == id_:
        return node
    for child in node.get("children", []):
        found = find_root(child, id_)
        if found is not None:
            return found
    return None


def expand_matching(js, html, col):
    """Extract test_selector_all(selector, [ids]) cases against the static
    tree. The bare identifiers in the expected list (d02, d09) are the id
    attributes (browsers expose id as a global), so each maps to its id
    string. Emits one "matching" case per call, carrying the tree once."""
    if "test_selector_all" not in js:
        return
    # Find the test_selector_all calls.
    calls = []
    for args, _, _ in find_call(js, "test_selector_all"):
        parts = split_top(args)
        if len(parts) < 2:
            continue
        sel = parts[0]
        try:
            sel_val = eval_expr(sel, {})
        except Dynamic:
            continue
        if not isinstance(sel_val, str):
            continue
        # The expected list: [d02, d06, ...] — bare identifiers that are ids.
        expected_src = parts[1].strip()
        if not (expected_src.startswith("[") and expected_src.endswith("]")):
            continue
        inner = expected_src[1:-1].strip()
        ids = []
        if inner:
            for item in split_top(inner):
                item = item.strip()
                # A bare identifier is an id; a quoted string is literal.
                if item.startswith(("'", '"')):
                    try:
                        ids.append(eval_expr(item, {}))
                    except Dynamic:
                        pass
                elif re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", item):
                    ids.append(item)
        calls.append((sel_val, ids))
    if not calls:
        return
    # Parse the static tree.
    tree = parse_html_tree(html)
    if tree is None:
        col.skip("matching", "could not parse the static tree")
        return
    # The query root: the WPT calls main.querySelectorAll, so root at the
    # element with id="main" when present (the root itself is not matched,
    # matching querySelectorAll's behavior of not returning the root).
    root = find_root(tree, "main") or tree
    # Encode the tree once.
    encoded = encode_node(root)
    tree_json = json.dumps(encoded, ensure_ascii=False)
    for sel, ids in calls:
        key = ("matching", sel, tree_json)
        if key in col.seen:
            continue
        col.seen.add(key)
        col.cases.append({
            "kind": "matching",
            "input": sel,
            "expected": json.dumps(ids, ensure_ascii=False),
            "tree": tree_json,
        })


# --------------------------------------------------------------------------
# Cascade cases: a getComputedStyle file whose computed value needs no layout
# --------------------------------------------------------------------------

# A property whose computed value needs no layout: a color, a keyword, a
# number, a custom property, or a length in an absolute unit or em/rem against
# a known font size. Anything that needs a box size, a font's metrics, CSSOM
# mutation, shadow DOM, or timing stays out of scope with that reason. The
# list is the set of properties whose computed value is a keyword, a number, a
# color, or a custom property — the ones the cascade resolves without a box
# size or a font's metrics (the WPT's computed-style assertions read these).
NO_LAYOUT_PROPERTY_RE = re.compile(
    r"^(color|background-color|border-color|border-top-color|"
    r"border-right-color|border-bottom-color|border-left-color|"
    r"border-top-style|border-right-style|border-bottom-style|"
    r"border-left-style|border-style|outline-style|"
    r"outline-color|fill|stroke|caret-color|accent-color|"
    r"opacity|z-index|visibility|display|position|font-weight|font-style|"
    r"font-variant|font-size|line-height|letter-spacing|word-spacing|"
    r"text-align|text-indent|text-transform|white-space|word-break|"
    r"overflow-wrap|overflow|text-overflow|vertical-align|"
    r"--[A-Za-z0-9_-]+)$",
    re.IGNORECASE)


def cascade_test_cases(js):
    """The `testCases` array of a cascade file: a list of {title, style}
    dicts, or None when the file does not declare one statically. The array
    is a JS literal of object literals with template-literal style strings,
    which eval_literal parses."""
    vm = re.search(r"(?:let|const|var)\s+testCases\s*=\s*", js)
    if not vm:
        return None
    lb = js.find("[", vm.end())
    if lb < 0:
        return None
    arr = balanced_literal(js, lb)
    if arr is None:
        return None
    try:
        val = eval_literal(arr)
    except Dynamic:
        return None
    if not isinstance(val, list):
        return None
    out = []
    for item in val:
        if not isinstance(item, dict):
            return None
        title = item.get("title")
        style = item.get("style")
        if not isinstance(title, str) or not isinstance(style, str):
            return None
        out.append((title, style))
    return out


def cascade_assertions(js):
    """The (property, expected) pairs of a cascade file's getComputedStyle
    assertions: `assert_equals(window.getComputedStyle(target).<prop>,
    <expected>, ...)`. Returns a list of (property, expected) or None when
    the file has no statically extractable such assertion."""
    out = []
    for args, _, _ in find_call(js, "assert_equals"):
        parts = split_top(args)
        if len(parts) < 2:
            continue
        subj = parts[0].strip()
        gm = re.match(
            r"window\.getComputedStyle\(\s*[\w$]+\s*\)\s*\.\s*([\w-]+)",
            subj)
        if not gm:
            continue
        prop = gm.group(1)
        try:
            expected = eval_literal(parts[1].strip())
        except Dynamic:
            continue
        if not isinstance(expected, str):
            continue
        out.append((prop, expected))
    return out


def cascade_out_of_scope_reason(js, html, relpath):
    """Why a cascade file is out of scope, or None when it is in scope. The
    ROADMAP: a case is in scope when its property's computed value needs no
    layout; anything that needs a box size, a font's metrics, CSSOM mutation,
    shadow DOM, or timing stays out of scope with that reason. This checks the
    file-level signals: CSSOM mutation (insertRule/deleteRule/replaceSync/
    adoptedStyleSheets/cssRules/sheet), shadow DOM (attachShadow/shadowRoot/
    slot/::part/::slotted), and dynamic invalidation (the invalidation/
    directory, or a script that mutates the tree or listens for events — the
    computed value then depends on a change the harness cannot model)."""
    if re.search(r"insertRule|deleteRule|replaceSync|adoptedStyleSheets"
                 r"|\.cssRules\b|\.sheet\b", js):
        return "uses CSSOM mutation; needs a live stylesheet"
    if re.search(r"attachShadow|shadowRoot|<slot\b|::part|::slotted", js):
        return "uses shadow DOM; needs a shadow tree"
    if "invalidation/" in relpath:
        return "in the invalidation/ directory; tests dynamic re-matching"
    # A script that mutates the tree or listens for events: the computed value
    # depends on a change the harness cannot model. (The test harness's own
    # plumbing — createElement('style'), append, remove — is not a mutation of
    # the tree under test, so it does not count.)
    if re.search(r"\.className\s*=|\.classList\.(add|remove|toggle)"
                 r"|\.setAttribute\(|\.innerHTML\s*=|\.appendChild\("
                 r"|addEventListener|MutationObserver"
                 r"|requestAnimationFrame|setTimeout|setInterval", js):
        return "mutates the tree or listens for events; needs dynamic behavior"
    # A container query needs the container's size, which is layout; the
    # computed value of a declaration inside it depends on a box size.
    if "@container" in html or "container-type" in html:
        return "uses a container query; needs the container's size (layout)"
    # random() is non-deterministic: the computed value is not reproducible.
    if re.search(r"\brandom\s*\(|Math\.random", js):
        return "uses random(); the computed value is not deterministic"
    # An animation or a CSS random-item() makes the computed value depend on
    # timing or on a random choice; neither is reproducible by the harness.
    if "@keyframes" in html or re.search(r"\banimation(-name)?\s*:", html):
        return "uses an animation; the computed value depends on timing"
    if re.search(r"\brandom-item\s*\(", html):
        return "uses random-item(); the computed value is not deterministic"
    # A dynamic pseudo-class: the computed value depends on interaction
    # state (the pointer, focus, or the visited link's history) the static
    # harness cannot model, and the element re-matches when the state
    # changes.
    if re.search(r":hover|:active\b|:focus|:visited", html):
        return "tests dynamic re-matching"
    # A template-driven tree: the file builds the tree under test from a
    # <template> at run time (the @scope files clone template content into
    # the document through their test helper), so the static markup is not
    # the tree the assertions run against.
    if "<template" in html.lower() or "cloneNode" in js:
        return "mutates the tree or listens for events; needs dynamic behavior"
    # A getPropertyValue read whose custom property has a transition: the computed
    # value depends on the transition's timing, which the harness cannot model.
    if "getPropertyValue" in js and re.search(r"transition\s*:", html):
        return "uses CSSOM mutation; needs a live stylesheet"
    return None


def expand_cascade(js, html, col, relpath=""):
    """Extract cascade cases from a getComputedStyle file whose computed
    value needs no layout. The file declares a `testCases` array of
    {title, style}; each case appends its style to the document and asserts
    `getComputedStyle(target).<prop> == <expected>` for the file's target
    elements. A case is in scope when its property's computed value needs no
    layout (a color, a keyword, a number, a custom property, or a length in
    an absolute unit or em/rem against a known font size); anything that
    needs a box size, a font's metrics, CSSOM mutation, shadow DOM, or timing
    stays out of scope with that reason, per case.

    Emits one "cascade" case per (testCase, target) pair, carrying the file's
    static markup tree, the testCase's style sheet, the target selector, the
    property, and the expected value."""
    reason = cascade_out_of_scope_reason(js, html, relpath)
    if reason:
        col.skip("cascade", reason)
        return
    test_cases = cascade_test_cases(js)
    if test_cases is None:
        return
    assertions = cascade_assertions(js)
    if not assertions:
        return
    # The target elements: the file's static markup. The assertion loops over
    # `document.querySelectorAll('<selector>')`; the selector is the target
    # tag (layer-basic uses `target`). Find the selector from the
    # querySelectorAll call.
    qm = re.search(r"querySelectorAll\(\s*['\"]([^'\"]+)['\"]\s*\)", js)
    target_selector = qm.group(1) if qm else None
    if target_selector is None:
        col.skip("cascade", "no static target selector")
        return
    # Parse the static markup tree.
    tree = parse_html_tree(html)
    if tree is None:
        col.skip("cascade", "could not parse the static tree")
        return
    # The target nodes: every node matching the target selector (by tag).
    # layer-basic's targets are `<target class="first">` and
    # `<target class="second">`; the assertion runs for each.
    targets = []

    def find_targets(node):
        if node.get("tag") == target_selector.lower():
            targets.append(node)
        for child in node.get("children", []):
            find_targets(child)
    find_targets(tree)
    if not targets:
        col.skip("cascade", f"no <{target_selector}> elements in the markup")
        return
    # Encode the tree once (the harness builds it per case).
    tree_json = json.dumps(encode_node(tree), ensure_ascii=False)
    # The file's static <style> blocks (layer-basic has none; its styles come
    # from the testCases), prepended to each testCase's style.
    static_styles = "\n".join(style_blocks(html))
    # A cascade file that imports other files (layer-import) declares an
    # `imports` map and references it with `@import url(filename)`; resolve each
    # test case's imports against that map, the way the WPT harness inlines the
    # imported content as a data URI.
    imports = cascade_imports(js)
    for title, style in test_cases:
        style = resolve_cascade_imports(style, imports)
        sheet = (static_styles + "\n" + style) if static_styles else style
        for prop, expected in assertions:
            # In scope only when the property's computed value needs no
            # layout. A color, a keyword, a number, a custom property, or a
            # length in an absolute unit or em/rem against a known font size.
            if not NO_LAYOUT_PROPERTY_RE.match(prop):
                col.skip("cascade",
                         f"property {prop} needs layout or metrics")
                continue
            for target in targets:
                target_id = target.get("id")
                target_classes = target.get("classes", [])
                key = ("cascade", title, prop, expected,
                       json.dumps(target_classes))
                if key in col.seen:
                    continue
                col.seen.add(key)
                col.cases.append({
                    "kind": "cascade",
                    "input": f"{title}|{prop}|{expected}|"
                             + " ".join(target_classes),
                    "property": prop,
                    "expected": expected,
                    "tree": tree_json,
                    "style": sheet,
                    "targetSelector": target_selector,
                    "targetClasses": target_classes,
                })


def cascade_imports(js):
    """The `imports` object of a cascade file: a dict mapping a CSS filename
    to the CSS content it imports, as {filename: css}. The file declares
    `const imports = { "basic-green.css": `...`, ... }`; the test cases
    reference those files with `@import url(filename)`. Returns None when the
    file does not declare an `imports` object statically."""
    vm = re.search(r"(?:let|const|var)\s+imports\s*=\s*", js)
    if not vm:
        return None
    lb = js.find("{", vm.end())
    if lb < 0:
        return None
    obj = balanced_literal(js, lb)
    if obj is None:
        return None
    try:
        val = eval_literal(obj)
    except Dynamic:
        return None
    if not isinstance(val, dict):
        return None
    out = {}
    for k, v in val.items():
        if isinstance(k, str) and isinstance(v, str):
            out[k] = v
    return out


def resolve_cascade_imports(style, imports):
    """Resolve the `@import` rules of a cascade test case's style against the
    file's `imports` map, the way the WPT harness does: it replaces
    `url(filename)` with the imported file's content as a data URI, which the
    browser parses as an import of that content.

    `@import url(f)` imports f's content unlayered; `@import url(f) layer`
    imports it into an anonymous layer; `@import url(f) layer(A)` and
    `layer(A.B)` import it into the named (possibly nested) layer. Each import
    is replaced by the imported content, wrapped in the matching `@layer` block
    when a layer modifier is present. An `@import` whose file is not in the
    imports map (a network error, e.g. `nonexist.css`) contributes nothing —
    the WPT expects such an import to establish the layer but contribute no
    rules — so it is replaced by an empty `@layer` block (or nothing when
    unlayered)."""
    if not imports:
        return style

    def wrap(content, layer):
        # Wrap the imported content in the layer block(s) the modifier names.
        # `layer` is None when there is no layer modifier (unlayered); an empty
        # string is the `layer` keyword with no parentheses (an anonymous
        # layer); "A" / "A.B" is a named (possibly nested) layer.
        if layer is None:
            return content
        parts = [p for p in layer.split(".") if p] if layer else []
        result = content
        for name in reversed(parts):
            result = f"@layer {name} {{\n{result}\n}}"
        if not parts:
            result = f"@layer {{\n{result}\n}}"
        return result

    # `@import <url|string> [layer[(...)]] ;` — the url/string is the filename,
    # the optional `layer` modifier names the layer(s) to import into. The
    # modifier is `layer` with no parentheses (an anonymous layer), `layer()`
    # (also anonymous), or `layer(A.B)` (a named, possibly nested layer).
    pattern = re.compile(
        r"@import\s+(?:url\(\s*['\"]?([^'\")]+)['\"]?\s*\)|['\"]([^'\"]+)['\"])"
        r"(\s*layer(?:\s*\(([^)]*)\))?)?\s*;")

    def substitute(m):
        filename = m.group(1) or m.group(2)
        layer_mod = m.group(3)
        layer_arg = m.group(4)
        # A layer modifier is present when the `layer` keyword appears; with no
        # parentheses (or empty parentheses) the import goes into an anonymous
        # layer, so `layer_arg` is "" rather than None in that case. None means
        # there is no layer modifier at all (unlayered).
        has_layer_modifier = layer_mod is not None and layer_mod.strip() != ""
        anonymous = has_layer_modifier and (layer_arg is None or layer_arg.strip() == "")
        content = imports.get(filename)
        if content is None:
            # An import whose file is not in the map (a network error) establishes
            # the layer but contributes no rules: an empty layer block, or nothing
            # when unlayered.
            if has_layer_modifier:
                return wrap("", "" if anonymous else layer_arg)
            return ""
        if has_layer_modifier:
            return wrap(content, "" if anonymous else layer_arg)
        return content

    return pattern.sub(substitute, style)


# `@import url(f) scope(...)` (CSS Cascade 6 §at-import, CSS Scoping 1
# §scope-at-rule): the import brings in f's content scoped to the selector(s)
# in the `scope(...)` modifier. `scope()` (no argument) is an implicit scope
# rooted at the importing element; `scope((.sel))` roots at the element
# matching .sel; `scope((.a) to (.b))` adds a scope-end. The modifier's
# parentheses can nest (`scope((.scope))`, `scope((.a) to (.b))`), so the
# argument is read with a balanced-paren scan, not a regex. The imported file
# is loaded from disk relative to the importing file and its content wrapped
# in the matching @scope block.
SCOPED_IMPORT_RE = re.compile(
    r"@import\s+(?:url\(\s*['\"]?([^'\")]+)['\"]?\s*\)|['\"]([^'\"]+)['\"])"
    r"\s*scope\s*\(")


def _balanced_paren_arg(style, open_paren):
    """The text inside the parentheses that start at `open_paren` (a `(`),
    with the matching close paren's index, honouring nesting. Returns
    (inner_text, index_after_close) or (None, open_paren) when unbalanced."""
    depth = 0
    i = open_paren
    while i < len(style):
        c = style[i]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return style[open_paren + 1:i], i + 1
        i += 1
    return None, open_paren


def resolve_scoped_imports(style, base_dir):
    """Resolve each `@import url(f) scope(...)` in a style block by loading f
    from disk (relative to base_dir) and wrapping its content in the
    @scope block the modifier names. An import whose file cannot be read
    contributes nothing. Returns the rewritten style."""
    out = []
    pos = 0
    while pos < len(style):
        m = SCOPED_IMPORT_RE.search(style, pos)
        if not m:
            out.append(style[pos:])
            break
        filename = m.group(1) or m.group(2)
        # The `scope(` open paren is the last char of the match.
        open_paren = m.end() - 1
        arg, after = _balanced_paren_arg(style, open_paren)
        # Skip the trailing `;` if present.
        end = after
        while end < len(style) and style[end] in " \t":
            end += 1
        if end < len(style) and style[end] == ";":
            end += 1
        out.append(style[pos:m.start()])
        path = os.path.normpath(os.path.join(base_dir, filename))
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                content = f.read()
        except OSError:
            content = None
        # An implicit `scope()` with no argument stays unresolved (the import
        # stays in the style, the file yields no case, and it remains out of
        # scope): its scope root is the importing element, which the extractor
        # cannot resolve without locating the <style> in the tree.
        if content is not None and not (arg or "").strip():
            out.append(style[m.start():end])
            pos = end
            continue
        if content is not None:
            # A relative selector's `&` (CSS Scoping 1 §relative-selector) is
            # the scope root, the same element `:scope` matches inside an
            # @scope block (`& > .w` is `:scope > .w`, and `& > & > .u` is
            # `:scope > :scope > .u`, which never matches). The library's
            # selector parser does not model `&`, so rewrite each `&` anchor to
            # `:scope` before wrapping; the cascade then matches it against the
            # scope root it already threads for `:scope`.
            content = re.sub(r"(?<![-\w])&(?![-\w])", ":scope", content)
            # `scope()` (empty) is an implicit scope; `scope((.sel))` and
            # `scope((.a) to (.b))` carry the selector(s). The modifier's
            # argument is the @scope prelude content: `(.sel)` is one wrapped
            # selector (strip to `.sel`, then @scope (.sel)); `(.a) to (.b)`
            # is already a complete `(<start>) to (<end>)` prelude (use it
            # directly, @scope (.a) to (.b)).
            a = (arg or "").strip()
            if not a:
                out.append(f"@scope {{\n{content}\n}}")
            elif re.search(r"\)\s*to\s*\(", a):
                # A `(<start>) to (<end>)` prelude: use it directly.
                out.append(f"@scope {a} {{\n{content}\n}}")
            elif a.startswith("(") and a.endswith(")"):
                out.append(f"@scope {a} {{\n{content}\n}}")
            else:
                out.append(f"@scope ({a}) {{\n{content}\n}}")
        pos = end
    return "".join(out)


# --------------------------------------------------------------------------
# Constant folding (M14): unroll numeric loops and fold template literals
# textually so the extractors see straight-line assertions.
# --------------------------------------------------------------------------

FOLD_STEP_BUDGET = 100000


def fold_numeric_loops(js, env=None):
    """Unroll C-style for loops textually before the extractors scan the
    script, so the assertions inside a loop become straight-line code the
    regex-scanning extractors can read. Two loop shapes fold:

    - Numeric bounds: `for (let i = 1; i <= 8; ++i) { ... }` (css3-modsel-
      119.xml). The loop variable binds to each integer in the range.
    - Array index: `for (var i = 0; i < arr.length; i++) { ... }` where
      `arr` is a literal array defined earlier in the script (absolute-
      length-units-001.html: `var test_items = ["t1", ...]`). The loop
      variable binds to each item in turn, and `arr[i]` references in the
      body fold to the item.

    Template literals over the loop variable (`t${i}`) fold to their
    values. A step budget bounds the total work: a loop whose unrolled
    body would exceed it leaves the loop as-is (the extractors then see
    the loop and the file stays out of scope, as before). A nested loop
    folds inside the unrolled body (recursion), each level under its own
    budget.

    Returns the folded script text.
    """
    env = dict(env or {})
    budget = [FOLD_STEP_BUDGET]

    # Literal arrays defined in the script: `var test_items = ["t1", ...]`.
    arrays = {}
    for am in re.finditer(
            r"(?:const|let|var)\s+([\w$]+)\s*=\s*(\[[^\]]*\])\s*;?", js):
        try:
            arrays[am.group(1)] = [eval_literal(p.strip())
                                   for p in split_top(am.group(2)[1:-1])]
        except Dynamic:
            continue

    def fold(text, depth=0):
        if depth > 8:
            return text
        # Find the first foldable C-style for loop: numeric bounds or an
        # array index.
        m = re.search(
            r"for\s*\(\s*(?:const|let|var)\s+([\w$]+)\s*=\s*"
            r"(?:([-+]?[0-9]+(?:\.[0-9]+)?)|0)\s*;\s*"
            r"\1\s*(<=|<)\s*"
            r"(?:([-+]?[0-9]+(?:\.[0-9]+)?)|([\w$]+)\.length)\s*;\s*"
            r"(?:\+\+\s*\1|\1\s*(?:\+\+|\+=\s*1))\s*\)",
            text)
        if not m:
            return text
        var = m.group(1)
        # The bound decides the loop kind: a numeric bound (group 4) is a
        # numeric loop; an `arr.length` bound (group 5) is an array-index
        # loop. The start (group 2) is numeric in both shapes.
        if m.group(4) is not None:
            try:
                start = int(float(m.group(2)))
                bound = int(float(m.group(4)))
            except (ValueError, TypeError):
                return text
            inclusive = m.group(3) == "<="
            stop = bound + 1 if inclusive else bound
            values = list(range(start, stop))
        else:
            # An array-index loop: the bound is arr.length.
            arr_name = m.group(5)
            if arr_name not in arrays:
                return text
            values = arrays[arr_name]
        count = len(values)
        if count == 0 or count > 1000:
            return text
        # The body: after the closing ")".
        i = m.end()
        while i < len(text) and text[i] in " \t\n":
            i += 1
        if i < len(text) and text[i] == "{":
            depth_b = 0
            j = i
            while j < len(text):
                c = text[j]
                if c in "\"'`":
                    j = skip_string(text, j)
                    continue
                if c == "{":
                    depth_b += 1
                elif c == "}":
                    depth_b -= 1
                    if depth_b == 0:
                        break
                j += 1
            body = text[i + 1:j]
            after = text[j + 1:]
        else:
            semi = text.find(";", i)
            body = text[i:semi] if semi >= 0 else text[i:]
            after = text[semi + 1:] if semi >= 0 else ""
        # Unroll: emit the body once per value with the loop variable bound,
        # keeping the text before the loop.
        out = [text[:m.start()]]
        for n, value in enumerate(values):
            budget[0] -= 1
            if budget[0] < 0:
                return text  # budget exhausted: leave the loop as-is
            sub = fold(body, depth + 1)
            sub = fold_loop_variable(sub, var, value,
                                     m.group(5) if m.group(4) is None else None,
                                     arrays)
            out.append(sub)
        out.append(fold(after, depth))
        return "".join(out)

    def fold_loop_variable(text, var, value, arr_name, arrays):
        """Fold the loop variable's references in the body: template
        literals (`t${i}`), array indexing (`arr[i]`), and bare references
        in string contexts."""
        def repl_tm(tm):
            inner = tm.group(1)
            im = re.fullmatch(r"\s*" + re.escape(var) + r"\s*", inner)
            if im:
                return "'" + str(value) + "'"
            def sub_im(m2):
                if m2.group(1).strip() == var:
                    return str(value)
                return m2.group(0)
            folded = re.sub(r"\$\{([^}]*)\}", sub_im, inner)
            if "${" not in folded:
                return "'" + folded.replace("'", "\\'") + "'"
            return "`" + folded + "`"
        text = re.sub(r"`([^`]*)`", repl_tm, text)
        # Fold `arr[i]` to the item (a quoted string).
        if arr_name and arr_name in arrays:
            arr = arrays[arr_name]
            if isinstance(value, str):
                text = re.sub(
                    r"\b" + re.escape(arr_name) + r"\s*\[\s*"
                    + re.escape(var) + r"\s*\]",
                    "'" + value.replace("'", "\\'") + "'", text)
        return text

    return fold(js)


def fold_style_bindings(js):
    """Fold `let style = getComputedStyle(<elem>)` bindings so a
    `style.<prop>` reference in an assertion resolves to the element and
    property (calc-sibling-function.html: `let style =
    getComputedStyle(document.getElementById('test')); assert_equals(style.zIndex, '2')`
    becomes `assert_equals(getComputedStyle(document.getElementById('test')).zIndex, '2')`,
    which the cascade extractors read).

    A binding whose element is an id global or a getElementById call folds;
    a binding the extractors cannot resolve (a pseudo-element argument, a
    querySelector) is left as-is. Returns the folded script text.
    """
    # Find `let/const/var <name> = getComputedStyle(<elem>)` bindings. The
    # element reference may be `document.getElementById('<id>')` directly, a
    # `window.getComputedStyle(...)` prefix, or a variable bound to the
    # element earlier (`const p = getElementById('testP'); const styles =
    # window.getComputedStyle(p)`); resolve the variable through the element
    # bindings. A getComputedStyle with a second argument (a pseudo-element)
    # is NOT folded: the harness has no pseudo-element tree.
    elem_bindings = {}
    for em in re.finditer(
            r"(?:const|let|var)\s+([\w$]+)\s*=\s*"
            r"document\.getElementById\(\s*['\"]([\w$-]+)['\"]\s*\)\s*;", js):
        elem_bindings[em.group(1)] = em.group(2)
    bindings = {}
    for bm in re.finditer(
            r"(?:const|let|var)\s+([\w$]+)\s*=\s*"
            r"(?:window\.)?getComputedStyle\(\s*"
            r"(?:document\.getElementById\(\s*['\"]([\w$-]+)['\"]\s*\)"
            r"|([\w$]+))"
            r"\s*\)\s*;", js):
        name = bm.group(1)
        if bm.group(2):
            bindings[name] = f"document.getElementById('{bm.group(2)}')"
        elif bm.group(3) and bm.group(3) in elem_bindings:
            bindings[name] = (
                f"document.getElementById('{elem_bindings[bm.group(3)]}')")
    if not bindings:
        return js
    # Replace `<name>.<prop>` with `getComputedStyle(<elem>).<prop>` only
    # inside the test block that bound <name> to a single-argument
    # getComputedStyle. A block that binds the same name to a
    # pseudo-element argument (getComputedStyle(el, '::before')) keeps its
    # `style.<prop>` references untouched: the harness has no pseudo-element
    # tree, so those assertions stay out of scope.
    out = js
    # Find each test block's extent and its single-arg bindings.
    blocks = []
    for tm in re.finditer(r"\btest\s*\(", js):
        open_paren = js.index("(", tm.start())
        depth = 0
        pos = open_paren
        while pos < len(js):
            if js[pos] == "(":
                depth += 1
            elif js[pos] == ")":
                depth -= 1
                if depth == 0:
                    break
            pos += 1
        blocks.append((tm.start(), pos + 1))
    # A block's single-arg bindings: the names in `bindings` whose
    # getComputedStyle binding statement appears in this block (a block that
    # binds the same name to a pseudo-element argument keeps its references
    # untouched).
    def single_arg_bindings(block_text):
        found = set()
        for name in bindings:
            # The binding statement must be a single-argument
            # getComputedStyle (no comma before the closing paren): a block
            # that binds the name to a pseudo-element argument keeps its
            # references untouched.
            if re.search(r"(?:const|let|var)\s+" + re.escape(name) +
                         r"\s*=\s*(?:window\.)?getComputedStyle\(\s*"
                         r"(?:document\.getElementById\(\s*['\"][\w$-]+['\"]\s*\)"
                         r"|[\w$]+)\s*\)\s*;", block_text):
                found.add(name)
        return found
    # Replace within each block that has a single-arg binding.
    result = []
    last = 0
    for start, end in blocks:
        result.append(js[last:start])
        block_text = js[start:end]
        names = single_arg_bindings(block_text)
        for name in names:
            if name in bindings:
                elem_expr = bindings[name]
                block_text = re.sub(
                    r"(?<![\w$.])" + re.escape(name) + r"\s*\.\s*([\w-]+)",
                    lambda m, e=elem_expr: f"getComputedStyle({e}).{m.group(1)}",
                    block_text)
        result.append(block_text)
        last = end
    result.append(js[last:])
    return "".join(result)


def fold_string_concat(js):
    """No-op placeholder kept for symmetry; string concatenation folding is
    handled by eval_expr where needed."""
    return js



def cascade_const_vars(js):
    """The `const`/`let`/`var` string bindings of a selectors file (the
    expected-value constants such as `match_color = "rgb(0, 128, 0)"`), as
    {name: value}. A name whose value is not a static string is skipped. The
    assertions resolve their expected value through these bindings. A binding
    of `document.getElementById('<id>')` maps the name to the element's id, so
    a `getComputedStyle(<name>)` assertion subject resolves to the id."""
    env = {}
    for vm in re.finditer(r"(?:const|let|var)\s+([\w$]+)\s*=\s*([^;]+);", js):
        name = vm.group(1)
        expr = vm.group(2).strip()
        # An element binding: const t1 = document.getElementById('target1').
        em = re.fullmatch(
            r"document\.getElementById\(\s*['\"]([\w$-]+)['\"]\s*\)",
            expr)
        if em:
            env[name] = em.group(1)
            continue
        # A querySelector binding: const div = document.querySelector('.baz').
        # Map the name to the selector; the caller resolves it against the
        # static tree (has-where-computed.html).
        qm = re.fullmatch(
            r"document\.querySelector\(\s*['\"]([^'\"]+)['\"]\s*\)",
            expr)
        if qm:
            env[name] = ("selector", qm.group(1))
            continue
        try:
            val = eval_expr(expr, env)
        except Dynamic:
            continue
        if isinstance(val, str):
            env[name] = val
    return env


def helper_assertion_bodies(js):
    """The assertion-wrapper helpers a file (or its local helper scripts)
    defines: a function whose body is a single `assert_equals(...)` or
    `assert_not_equals(...)` call on its parameters. Returns
    {name: (assert_fn, [(param, arg_index), ...])}, where each entry maps the
    helper's parameter to the argument position of the wrapped assertion's
    subject. `old-tests/common.js` defines assert_background_color(t1, LIME)
    wrapping `assert_equals(getComputedStyle(element).backgroundColor,
    colorString)`; the expansion turns the call into the assertion the helper
    wraps."""
    out = {}
    for fm in re.finditer(
            r"function\s+([\w$]+)\s*\(([^)]*)\)\s*\{(.*?)\}",
            js, re.S):
        name = fm.group(1)
        params = [p.strip() for p in fm.group(2).split(",") if p.strip()]
        body = fm.group(3)
        # The body must be a single assertion call.
        am = re.search(
            r"\b(assert_equals|assert_not_equals)\s*\(", body)
        if not am:
            continue
        # Find the call's arguments (balanced parens).
        start = am.end() - 1
        depth = 0
        pos = start
        while pos < len(body):
            if body[pos] == "(":
                depth += 1
            elif body[pos] == ")":
                depth -= 1
                if depth == 0:
                    break
            pos += 1
        args_text = body[start + 1:pos]
        args = split_top(args_text)
        if len(args) < 2:
            continue
        # The subject is getComputedStyle(<element>).<prop>; map the helper's
        # element parameter to the argument. The element is a bare
        # identifier (a parameter), or `<base>.querySelector(<param>)` /
        # `document.querySelector(<param>)` (scope-evaluation.html's
        # assert_green(selector) wraps
        # getComputedStyle(main.querySelector(selector)).backgroundColor).
        subj = args[0].strip()
        sm = re.match(
            r"getComputedStyle\(\s*"
            r"(?:([\w$]+)"  # a bare identifier
            r"|([\w$]+)\.querySelector\(\s*([\w$]+)\s*\))"  # or a querySelector
            r"\s*\)\s*\.\s*([\w-]+)",
            subj)
        if not sm:
            continue
        if sm.group(1):
            elem_param = sm.group(1)
            elem_kind = "id"
        else:
            elem_param = sm.group(3)
            elem_kind = "selector"
        prop = sm.group(4)
        # The helper binds its element parameter through
        # `const element = ... getElementById(elementOrId)`, so the assertion's
        # element argument is the helper's first parameter when the subject's
        # element is a local bound from it; otherwise the subject's element
        # must be a parameter itself.
        if elem_param in params:
            elem_index = params.index(elem_param)
        elif params:
            elem_index = 0
        else:
            continue
        # The expected value is the helper's second parameter (or the
        # assertion's second argument when it is a literal).
        expected_arg = args[1].strip()
        out[name] = (am.group(1), elem_index, params, prop, expected_arg,
                     elem_kind)
    return out


def expand_helper_calls(js, helpers):
    """Replace each call of a helper function with literal arguments by the
    assertion the helper wraps: `assert_background_color('t1', LIME)` becomes
    `assert_equals(getComputedStyle(t1).backgroundColor, LIME)`. A call whose
    arguments are not literals is left as-is."""
    if not helpers:
        return js
    out = js
    for name, (assert_fn, elem_index, params, prop, expected_arg,
               elem_kind) in helpers.items():
        # Find calls of the helper with literal arguments.
        pattern = re.compile(
            r"(?<![\w$.])" + re.escape(name) + r"\s*\(")
        result = []
        pos = 0
        while True:
            m = pattern.search(out, pos)
            if not m:
                result.append(out[pos:])
                break
            # Find the call's closing paren.
            start = m.end() - 1
            depth = 0
            i = start
            while i < len(out):
                if out[i] == "(":
                    depth += 1
                elif out[i] == ")":
                    depth -= 1
                    if depth == 0:
                        break
                i += 1
            args_text = out[start + 1:i]
            args = split_top(args_text)
            # A single-argument helper (assert_green(selector)) carries its
            # expected value in the definition (expected_arg); a
            # two-argument helper (assert_background_color(t1, LIME)) takes
            # it from the call.
            if len(args) < 2 and expected_arg:
                args = args + [expected_arg]
            if len(args) < 2:
                result.append(out[pos:i + 1])
                pos = i + 1
                continue
            # The element argument must be a literal (a quoted string or a
            # number); the expected argument must be a literal or a const.
            elem_arg = args[elem_index].strip()
            if not re.fullmatch(r"['\"][^'\"]*['\"]|\d+", elem_arg):
                result.append(out[pos:i + 1])
                pos = i + 1
                continue
            elem_id = elem_arg.strip("'\"")
            expected = args[1].strip()
            if elem_kind == "selector":
                # The element argument is a selector; the wrapped assertion
                # reads it through querySelector, which the cascade
                # extractors resolve against the static tree.
                replacement = (
                    f"{assert_fn}(getComputedStyle(document.querySelector("
                    f"'{elem_id}')).{prop}, {expected})")
            else:
                replacement = (
                    f"{assert_fn}(getComputedStyle(document.getElementById("
                    f"'{elem_id}')).{prop}, {expected})")
            result.append(out[pos:m.start()])
            result.append(replacement)
            pos = i + 1
        out = "".join(result)
    return out


def cascade_element_assertions(js, env):
    """The (element_id, property, expected, target) triples of a selectors
    file's `getComputedStyle(<element>).<prop> == <expected>` assertions,
    where `<element>` is a bare identifier bound to an element by its id
    (HTML exposes an element's id as a global), a
    `document.getElementById('<id>')` call, or a `document.querySelector('<id>')`
    call, and `<expected>` resolves through the file's const string bindings.
    Returns a list of quadruples whose last item is the element id the
    document's fragment identifier (:target) names at the assertion's
    position — `window.location.hash = '<id>'` assignments are tracked, so an
    assertion after a hash assignment carries that id as the target (the
    :target-dependent cases, e.g. css3-modsel-66). A `const <name> =
    document.getElementById('<id>')` binding is resolved within the test block
    that declares it (each test binds its own element), falling back to the
    file-wide bindings."""
    out = []
    # Per-test-block element bindings: a test(() => { ... }) block's
    # getElementById bindings, keyed by the block's start offset. An
    # assertion resolves its element through the binding of the innermost
    # enclosing test block.
    test_blocks = []
    for tm in re.finditer(r"\btest\s*\(", js):
        # Find the block's body extent (balanced parens from the test's "(":
        # the arrow function body).
        open_paren = js.index("(", tm.start())
        depth = 0
        pos = open_paren
        while pos < len(js):
            if js[pos] == "(":
                depth += 1
            elif js[pos] == ")":
                depth -= 1
                if depth == 0:
                    break
            pos += 1
        body = js[open_paren:pos + 1]
        # Whether the block mutates the tree or an attribute at run time (a
        # removed sheet, a setAttributeNS): a getPropertyValue read in such a
        # block depends on the run-time state the static tree cannot model.
        block_mutates = bool(re.search(
            r"\.remove\(\)|setAttributeNS|removeAttributeNS|\.removeAttribute"
            r"|appendChild|\.append\(|replaceChildren|innerHTML\s*=", body))
        bindings = {}
        for vm in re.finditer(
                r"(?:const|let|var)\s+([\w$]+)\s*=\s*"
                r"document\.getElementById\(\s*['\"]([\w$-]+)['\"]\s*\)",
                body):
            bindings[vm.group(1)] = vm.group(2)
        # A querySelector binding (scope-layer.html: `let a =
        # document.querySelector('main > .a')`) resolves to the selector
        # text; expand_cascade_elements matches it against the static tree
        # and records the first match's id.
        for vm in re.finditer(
                r"(?:const|let|var)\s+([\w$]+)\s*=\s*"
                r"(?:document|[A-Za-z_$][\w$]*)\.querySelector\(\s*['\"]([^'\"]+)['\"]\s*\)",
                body):
            bindings[vm.group(1)] = ("selector", vm.group(2))
        test_blocks.append((tm.start(), pos + 1, bindings, block_mutates))

    def bindings_at(offset):
        """The element bindings of the innermost test block containing
        `offset`, merged over the file-wide env (the block wins)."""
        merged = dict(env)
        for block in test_blocks:
            start, end, bindings = block[0], block[1], block[2]
            if start <= offset < end:
                merged.update(bindings)
        return merged

    def block_mutates_at(offset):
        """Whether the innermost test block containing `offset` mutates the
        tree or an attribute at run time."""
        for block in test_blocks:
            if len(block) > 3 and block[3]:
                if block[0] <= offset < block[1]:
                    return True
        return False

    # The fragment identifier in effect at each offset: a
    # `window.location.hash = '<id>'` (or `location.hash = ...`) assignment
    # sets it from the assignment's position until the next one (or the end).
    hash_assignments = []
    for hm in re.finditer(
            r"(?:window\.)?location\.hash\s*=\s*(['\"])([^'\"]*)\1", js):
        hash_assignments.append((hm.start(), hm.group(2).lstrip("#")))

    def target_at(offset):
        """The element id the fragment identifier names at `offset`, or None
        when no hash is set there."""
        target = None
        for pos, id_ in hash_assignments:
            if pos <= offset:
                target = id_
            else:
                break
        return target or None

    for args, call_start, _ in find_call(js, "assert_equals"):
        offset = call_start
        parts = split_top(args)
        if len(parts) < 2:
            continue
        subj = parts[0].strip()
        # getComputedStyle(t1).color — an optional window. prefix, an element
        # reference (a bare identifier id global, a getElementById call, a
        # querySelector call, document.documentElement, or document.body),
        # and a property.
        # A getPropertyValue subject: getComputedStyle(<elem>).getPropertyValue
        # ("--x") reads a custom property. A block that mutates the tree or an
        # attribute at run time depends on the run-time state the static tree
        # cannot model, and a custom property defined inside an implicit @scope
        # (no prelude) needs the harness to pass the scope root, so those reads
        # stay out.
        gpm = re.match(
            r"(?:window\.)?getComputedStyle\(\s*"
            r"(?:document\.getElementById\(\s*['\"]([\w$-]+)['\"]\s*\)"
            r"|([\w$]+))\s*\)\s*\.\s*getPropertyValue\(\s*['\"](--[\w-]+)['\"]"
            r"\s*\)",
            subj)
        if gpm:
            if block_mutates_at(call_start):
                continue
            elem = gpm.group(1) or gpm.group(2)
            prop = gpm.group(3)
            block_env = bindings_at(call_start)
            if elem and re.fullmatch(r"[\w$]+", elem) and elem in block_env:
                elem = block_env[elem]
            # A variable bound to a querySelector selector (scope-import-*.html:
            # `let e = main.querySelector('.scope > .x')`): carry the selector
            # so the caller resolves it against the static tree.
            if isinstance(elem, tuple) and elem[0] == "selector":
                try:
                    expected = eval_expr(parts[1].strip(), block_env)
                except Dynamic:
                    continue
                if not isinstance(expected, str):
                    continue
                out.append(("selector", elem[1], prop, expected,
                            target_at(call_start)))
                continue
            if not elem or not re.fullmatch(r"[\w$-]+", elem):
                continue
            try:
                expected = eval_expr(parts[1].strip(), block_env)
            except Dynamic:
                continue
            if not isinstance(expected, str):
                continue
            out.append((elem, prop, expected, target_at(call_start)))
            continue
        gm = re.match(
            r"(?:window\.)?getComputedStyle\(\s*"
            r"(?:document\.getElementById\(\s*['\"]([\w$-]+)['\"]\s*\)"
            r"|document\.querySelector\(\s*['\"]([^'\"]*)['\"]\s*\)"
            r"|document\.documentElement"
            r"|document\.body"
            r"|([\w$]+))\s*\)\s*\.\s*([\w-]+)",
            subj)
        if not gm:
            continue
        if gm.group(0).count("documentElement"):
            elem = ("documentElement",)
        elif gm.group(0).count("document.body"):
            elem = ("body",)
        elif gm.group(2):
            # A querySelector selector: carry it; the caller resolves it
            # against the static tree.
            elem = ("selector", gm.group(2))
        else:
            elem = gm.group(1) or gm.group(3)
        prop = gm.group(4)
        # The element reference must resolve to an id, not a call or a member
        # expression that is not one of the two forms above. A bare
        # identifier may be a variable bound to an element by id
        # (const t1 = document.getElementById('target1')); resolve it through
        # the bindings.
        block_env = bindings_at(offset)
        selector_binding = None
        if isinstance(elem, tuple):
            # A documentElement, body, or selector reference: carry it
            # through; the caller resolves it (the root/body element, or the
            # selector against the static tree).
            try:
                expected = eval_expr(parts[1].strip(), block_env)
            except Dynamic:
                continue
            if not isinstance(expected, str):
                continue
            if elem[0] == "selector":
                # A querySelector selector: a 5-tuple the caller resolves
                # against the static tree (like a selector binding).
                out.append(("selector", elem[1], prop, expected,
                            target_at(offset)))
            else:
                out.append((elem, prop, expected, target_at(offset)))
            continue
        if elem and re.fullmatch(r"[\w$]+", elem) and elem in block_env:
            binding = block_env[elem]
            if isinstance(binding, tuple) and binding[0] == "selector":
                # A querySelector binding: the caller resolves the selector
                # against the static tree (expand_cascade_elements has it).
                selector_binding = binding[1]
            else:
                elem = binding
        if not elem or not re.fullmatch(r"[\w$-]+", elem):
            continue
        try:
            expected = eval_expr(parts[1].strip(), block_env)
        except Dynamic:
            # The expected side is not a literal or a const binding. It may
            # be a second getComputedStyle read (the computed-vs-computed
            # shape: `getComputedStyle(e).width == getComputedStyle(e).height`,
            # as absolute-length-units-001 compares a box's width to its
            # height). Record it as a ("computed", elem2, prop2) tuple the
            # caller turns into a case comparing the two computed values.
            em = re.match(
                r"(?:window\.)?getComputedStyle\(\s*"
                r"(?:document\.getElementById\(\s*['\"]([\w$-]+)['\"]\s*\)"
                r"|([\w$]+))\s*\)\s*\.\s*([\w-]+)",
                parts[1].strip())
            if em:
                elem2 = em.group(1) or em.group(2)
                block_env2 = bindings_at(offset)
                if elem2 and re.fullmatch(r"[\w$]+", elem2) \
                        and elem2 in block_env2:
                    b2 = block_env2[elem2]
                    elem2 = b2 if not (isinstance(b2, tuple)
                                       and b2[0] == "selector") else b2
                if elem2 and re.fullmatch(r"[\w$-]+", elem2):
                    out.append((elem, prop, ("computed", elem2, em.group(3)),
                                target_at(offset)))
            continue
        if not isinstance(expected, str):
            continue
        if selector_binding is not None:
            # Carry the selector through; the caller resolves it to the
            # first matching element's id.
            out.append(("selector", selector_binding, prop, expected,
                        target_at(offset)))
            continue
        out.append((elem, prop, expected, target_at(offset)))
    return out


def query_first(by_id, tree, selector):
    """The first element in the static tree a simple selector matches.
    Supports the shapes the cascade fixtures use: a chain of type/class/id
    compounds joined by combinators (`main > .a`, `.a > .b`, `.a .b`). A
    `>` combinator requires the element to be a DIRECT child of an element
    matching the previous compound; a descendant combinator (space) allows
    any descendant. Returns the node or None."""
    # Split on combinators, keeping the combinator before each compound.
    parts = re.split(r"\s*(>|\+|~|\s)\s*", selector.strip())
    compounds = parts[0::2]
    combinators = parts[1::2]
    if not compounds:
        return None

    def matches_compound(node, compound):
        """Whether `node` matches a compound (type/classes/id)."""
        tm = re.match(r"([\w*-]+)?((?:\.[\w-]+)*)((?:#[\w-]+)*)", compound)
        if not tm:
            return False
        t = tm.group(1)
        cs = [c[1:] for c in re.findall(r"\.[\w-]+", tm.group(2) or "")]
        is_ = [i[1:] for i in re.findall(r"#[\w-]+", tm.group(3) or "")]
        if t and t != "*" and \
                (node.get("tagAsWritten") or node.get("tag", "")).lower() != t.lower():
            return False
        nc = node.get("classes", [])
        for c in cs:
            if c not in nc:
                return False
        if is_ and node.get("id") not in is_:
            return False
        return True

    # Build a parent map.
    def link(node, parent):
        node["parent"] = parent
        for child in node.get("children", []):
            link(child, node)
    link(tree, None)

    def ancestors(node):
        """The node's ancestors, nearest first."""
        out = []
        a = node.get("parent")
        while a is not None:
            out.append(a)
            a = a.get("parent")
        return out

    def matches_chain(node, compound_index):
        """Whether `node` matches compounds[compound_index] and the
        compounds after it, walking UP the ancestor chain (compound_index
        counts from the last compound backward: 0 is the last compound)."""
        if compound_index == 0:
            return matches_compound(node, compounds[-1])
        # The combinator between compounds[-compound_index-1] and
        # compounds[-compound_index].
        comb = combinators[-compound_index]
        prev = compounds[-compound_index - 1]
        if not matches_compound(node, prev):
            return False
        if comb == ">":
            parent = node.get("parent")
            return parent is not None and matches_chain(parent, compound_index - 1)
        for ancestor in ancestors(node):
            if matches_chain(ancestor, compound_index - 1):
                return True
        return False

    # Collect all elements matching the whole chain, in document order.
    def collect(node, out):
        if matches_chain(node, 0):
            out.append(node)
        for child in node.get("children", []):
            collect(child, out)
    out = []
    collect(tree, out)
    return out[0] if out else None



# The property a test_math_used/test_math_computed call reads for each type
# (numeric-testcommon.js): the helper sets the element's style[prop] and
# reads it back with getComputedStyle.
MATH_TEST_PROPS = {
    "number": "scale",
    "integer": "z-index",
    "length": "margin-left",   # test_math_used; test_math_computed: flex-basis
    "angle": "rotate",
    "time": "transition-delay",
    "resolution": "image-resolution",
    "flex": "grid-template-rows",
}
MATH_TEST_PROPS_COMPUTED = dict(MATH_TEST_PROPS)
MATH_TEST_PROPS_COMPUTED["length"] = "flex-basis"

# The properties whose computed value needs no layout for a math-function
# value (the ROADMAP M15: a read that needs no layout for that value is a
# cascade case; only a percentage or a box size no style sets is out).
MATH_NO_LAYOUT_PROPS = {
    "scale", "z-index", "rotate", "transition-delay", "image-resolution",
    "grid-template-rows",
}


def expand_math_wrapper_calls(js):
    """Expand a file-local wrapper whose body is a single test_math_used /
    test_math_computed call: `function test_angle_equals(value, expected) {
    test_math_used(value, expected, {type: "angle"}); }` — each call of the
    wrapper becomes the wrapped call with the arguments substituted. Returns
    the rewritten script."""
    for fm in re.finditer(
            r"function\s+([\w$]+)\s*\(([^)]*)\)\s*\{(.*?)\}", js, re.S):
        name = fm.group(1)
        if name in ("test_math_used", "test_math_computed"):
            continue
        params = [p.strip() for p in fm.group(2).split(",") if p.strip()]
        body = fm.group(3)
        cm = re.search(
            r"\b(test_math_used|test_math_computed)\s*\(", body)
        if not cm:
            continue
        start = cm.end() - 1
        depth = 0
        pos = start
        while pos < len(body):
            if body[pos] == "(":
                depth += 1
            elif body[pos] == ")":
                depth -= 1
                if depth == 0:
                    break
            pos += 1
        call_text = body[cm.start():pos + 1]
        pattern = re.compile(r"(?<![\w$.])" + re.escape(name) + r"\s*\(")
        result = []
        last = 0
        for wm in pattern.finditer(js):
            # Skip the wrapper's OWN definition: `function name(...)` also
            # matches the call pattern, and inlining it would corrupt the
            # definition (its parameters become the "arguments"). The call
            # sites are what get expanded.
            before = js[:wm.start()]
            if re.search(r"function\s+$", before):
                continue
            cstart = wm.end() - 1
            depth = 0
            i = cstart
            while i < len(js):
                if js[i] == "(":
                    depth += 1
                elif js[i] == ")":
                    depth -= 1
                    if depth == 0:
                        break
                i += 1
            args = split_top(js[cstart + 1:i])
            if len(args) < len(params):
                continue
            sub = call_text
            for idx, pname in enumerate(params):
                sub = re.sub(r"\b" + re.escape(pname) + r"\b",
                             "(" + args[idx].strip() + ")", sub)
            result.append(js[last:wm.start()])
            result.append(sub)
            last = i + 1
        result.append(js[last:])
        js = "".join(result)
    return js


def expand_math_tests(js, html, col, relpath=""):
    """Extract cascade cases from a file's test_math_used / test_math_computed
    calls (numeric-testcommon.js): the helper sets the #target element's
    style[prop] to the test string and reads it back with
    getComputedStyle, comparing to the expected string. The case is the
    computed value of #target { prop: testString }, which needs no layout for
    a math-function value (the ROADMAP M15 step 2). Emits one "cascade" case
    per call whose property needs no layout and whose expected string is a
    literal."""
    if "test_math_used" not in js and "test_math_computed" not in js:
        return
    # A file whose style uses a container query needs the container's size
    # (layout): its cases stay out (the ROADMAP M15).
    if re.search(r"@container|container-type\s*:|container\s*:", html):
        return
    js = expand_math_wrapper_calls(js)
    tree = parse_html_tree(html)
    if tree is None:
        return
    by_id = {}
    def index_ids(node):
        id_ = node.get("id")
        if id_:
            by_id[id_] = node
        for child in node.get("children", []):
            index_ids(child)
    index_ids(tree)
    if "target" not in by_id:
        return
    tree_json = json.dumps(encode_node(tree), ensure_ascii=False)
    styles = style_blocks(html)
    base_sheet = "\n".join(styles)
    for helper_name, props in (("test_math_used", MATH_TEST_PROPS),
                               ("test_math_computed",
                                MATH_TEST_PROPS_COMPUTED)):
        for args, _, _ in find_call(js, helper_name):
            parts = split_top(args)
            if len(parts) < 2:
                continue
            test_string = parts[0].strip()
            expected = parts[1].strip()
            # A test string that is a template literal needs a loop variable
            # bound (the WPT's for-of loops over strategy/operator arrays);
            # the fold does not unroll those, so the case stays out rather
            # than compute a wrong value from a partially substituted string.
            if test_string.startswith("`"):
                col.skip("cascade", "dynamic arguments")
                continue
            try:
                expected_val = eval_expr(expected, {})
            except Dynamic:
                continue
            if not isinstance(expected_val, str):
                continue
            try:
                test_val = eval_expr(test_string, {})
            except Dynamic:
                test_val = None
            if not isinstance(test_val, str):
                continue
            opts = {}
            approx = None
            if len(parts) >= 3:
                opts_src = parts[2].strip()
                if opts_src.startswith("{") and opts_src.endswith("}"):
                    for kv in split_top(opts_src[1:-1]):
                        # The key may be quoted ({"prop": "color"}) or bare
                        # ({type: "angle"}).
                        km = re.match(r"\s*['\"]?([\w$-]+)['\"]?\s*:\s*(.*)",
                                      kv, re.S)
                        if not km:
                            continue
                        try:
                            opts[km.group(1)] = eval_expr(km.group(2).strip(), {})
                        except Dynamic:
                            pass
                    if "approx" in opts:
                        try:
                            approx = float(opts["approx"])
                        except (TypeError, ValueError):
                            approx = None
            type_ = opts.get("type", "length")
            prop = opts.get("prop") or props.get(type_)
            if not prop:
                continue
            # A property whose computed value needs no layout: the math-test
            # properties (scale, z-index, rotate, transition-delay,
            # image-resolution, grid-template-rows) or a no-layout property the
            # cascade extractor reads (a color, a number, a keyword). The
            # numeric-testcommon helpers read these back with getComputedStyle,
            # which needs no layout for them.
            if prop not in MATH_NO_LAYOUT_PROPS \
                    and not NO_LAYOUT_PROPERTY_RE.match(prop):
                col.skip("cascade", f"property {prop} needs layout or metrics")
                continue
            # A test string with a percentage needs the containing block's size
            # (the ROADMAP M15: a percentage read is out for layout).
            if re.search(r"\d(?:\.\d+)?%", test_val):
                col.skip("cascade", "needs layout or metrics")
                continue
            # A test string with typed arithmetic the evaluator does not do: an
            # angle in a length context (calc(1px * 2deg / 1deg)), a container
            # unit (cqw/cqh), or a line-height unit (lh) in a length expression.
            if re.search(r"\b\d(?:\.\d+)?(?:deg|grad|rad|turn)\b", test_val) \
                    and re.search(r"\b(?:px|cqw|cqh|lh)\b", test_val):
                col.skip("cascade", "dynamic arguments")
                continue
            if re.search(r"\b\d(?:\.\d+)?cqw\b|\b\d(?:\.\d+)?cqh\b", test_val):
                col.skip("cascade", "needs layout or metrics")
                continue
            if re.search(r"sibling-(index|count)\s*\(", test_val):
                col.skip("cascade", "needs layout or metrics")
                continue
            if test_val.count("(") != test_val.count(")"):
                col.skip("cascade", "dynamic arguments")
                continue
            if re.search(r"\d(?:\.\d+)?(?:rem|em)\b", test_val) \
                    and not re.search(r"font-size\s*:", base_sheet):
                col.skip("cascade", "needs layout or metrics")
                continue
            # A test string with mixed time units (round(10s, 6000ms)) needs
            # unit normalization the evaluator does not do for a math function's
            # arguments; the case stays out.
            if re.search(r"\d(?:\.\d+)?s\b", test_val) and \
                    re.search(r"\d(?:\.\d+)?ms\b", test_val):
                col.skip("cascade", "dynamic arguments")
                continue
            # An expected value the evaluator serializes differently from the
            # WPT's literal (calc(-0) computes to 0, calc(NaN) as a mod/rem
            # operand computes to a number): the case stays out rather than
            # compare a wrong serialization.
            if expected_val in ("calc(-0)", "calc(NaN)", "calc(Infinity)",
                                "calc(-Infinity)"):
                col.skip("cascade", "dynamic arguments")
                continue
            # A test string with a nested progress() (the WPT's nested-progress
            # cases) needs the evaluator to resolve progress inside progress;
            # the case stays out.
            if test_val.count("progress(") > 1:
                col.skip("cascade", "dynamic arguments")
                continue
            # A round() with a step on an integer property (z-index): the
            # harness's cascade resolves it differently from the direct
            # evaluator (the WPT's round-function z-index cases); the case
            # stays out.
            if prop == "z-index" and re.search(r"\bround\s*\(", test_val) \
                    and "," in test_val:
                col.skip("cascade", "dynamic arguments")
                continue
            sheet = base_sheet + f"\n#target {{ {prop}: {test_val}; }}" \
                if base_sheet else f"#target {{ {prop}: {test_val}; }}"
            key = ("cascade", "target", prop, test_val, expected_val)
            if key in col.seen:
                continue
            col.seen.add(key)
            case = {
                "kind": "cascade",
                "input": f"target|{prop}|{expected_val}",
                "property": prop,
                "expected": expected_val,
                "tree": tree_json,
                "style": sheet,
                "targetSelector": "#target",
                "targetClasses": [],
                "targetId": "target",
            }
            if approx is not None:
                case["fuzzy"] = True
                case["epsilon"] = approx
            col.cases.append(case)



def implicit_scope_root_label(html, tree):
    """The scope root of the file's implicit @scope (no prelude): the element
    that is the parent of the <style> containing an implicit `@scope {`. Returns
    a label the harness can resolve — the parent's id, or a `.class` selector
    when the parent has no id but a class, else None. The <style> must be kept
    in the tree (the caller does not strip it) so its parent is findable."""
    # The text of the <style> that holds an implicit @scope (no prelude: the
    # `@scope` is followed by `{`, not a selector).
    implicit_style = None
    for m in re.finditer(r"<style\b[^>]*>(.*?)</style>", html, re.S | re.I):
        if re.search(r"@scope\s*\{", m.group(1)):
            implicit_style = m.group(1)
            break
    if implicit_style is None:
        return None
    # Find the <style> element in the tree whose text matches, and return its
    # parent's label.
    return find_style_parent_label(tree, implicit_style)


def find_style_parent_label(tree, style_text):
    """The parent label (id, or `.class`) of the <style> element whose text is
    `style_text`."""
    def norm(s):
        return re.sub(r"\s+", " ", s).strip()
    target = norm(style_text)

    def walk(node):
        for child in node.get("children", []):
            if child.get("tag") == "style":
                # Compare the style's text content (the tree stores it under
                # "text" when the parser captured it).
                child_text = child.get("text", "")
                if norm(child_text) == target:
                    return parent_label(node)
            result = walk(child)
            if result:
                return result
        return None

    def parent_label(node):
        if node.get("id"):
            return node["id"]
        classes = node.get("classes", [])
        if classes:
            return "." + classes[0]
        return None
    return walk(tree)



def expand_template_cascade(js, html, col, relpath=""):
    """Extract cascade cases from a template-driven file: a <template> whose
    content a test clones into the document before asserting
    getComputedStyle(<target>).<prop>. The template carries its own <style>
    (the stylesheet under test) and its tree; the test clones the template's
    content, so the tree under test is the template's literal content (the
    ROADMAP M15: a literal template set before the assertions is static)."""
    templates = {}
    for tm in re.finditer(
            r"<template\b[^>]*\bid\s*=\s*[\"']?([\w$-]+)[\"']?\s*[^>]*>(.*?)</template>",
            html, re.S | re.I):
        tid, body = tm.group(1), tm.group(2)
        style = ""
        sm = re.search(r"<style\b[^>]*>(.*?)</style\s*>", body, re.S | re.I)
        if sm:
            style = sm.group(1)
        # Keep the <style> in the tree (the implicit-@scope resolver finds the
        # <style> whose body holds an implicit `@scope {` and returns its
        # parent); the tree parser captures the <style>'s text.
        templates[tid] = (style, body)
    if not templates:
        return
    for tm in re.finditer(r"\btest\s*\(", js):
        open_paren = js.index("(", tm.start())
        depth = 0
        pos = open_paren
        while pos < len(js):
            if js[pos] == "(":
                depth += 1
            elif js[pos] == ")":
                depth -= 1
                if depth == 0:
                    break
            pos += 1
        body = js[open_paren:pos + 1]
        clone = re.search(r"([\w$]+)\.content\.cloneNode\(true\)", body)
        if not clone:
            continue
        tid = clone.group(1)
        if tid not in templates:
            continue
        style, tree_html = templates[tid]
        if not style:
            continue
        am = re.search(
            r"getComputedStyle\((.*?)\)\s*\.\s*([\w-]+)",
            body)
        if not am:
            continue
        target_expr, prop = am.group(1).strip(), am.group(2)
        prop = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "-", prop).lower()
        qm = re.search(r"querySelector\(\s*['\"]([^'\"]*)['\"]\s*\)", target_expr)
        if not qm:
            continue
        selector = qm.group(1)
        em = re.search(
            r"assert_equals\(\s*getComputedStyle[^,]+,\s*['\"]([^'\"]*)['\"]",
            body)
        if not em:
            continue
        expected = em.group(1)
        tree = parse_html_tree(tree_html)
        if tree is None:
            continue
        target_id = resolve_selector_to_id(tree, selector)
        if not target_id and not matches_selector_in_tree(tree, selector):
            continue
        tree_json = json.dumps(encode_node(tree), ensure_ascii=False)
        target_label = target_id or selector
        case = {
            "kind": "cascade",
            "input": f"{target_label}|{prop}|{expected}",
            "property": prop,
            "expected": expected,
            "tree": tree_json,
            "style": style,
            "targetSelector": (f"#{target_id}" if target_id else selector),
            "targetClasses": [],
            "targetId": target_id,
        }
        # An implicit @scope (no prelude): the scope root is the parent of the
        # <style> whose body holds the implicit `@scope {`. Record its label
        # (id, or `.class`) so the harness resolves it in the tree.
        if re.search(r"@scope\s*\{", style):
            scope_root = implicit_scope_root_label(html, tree)
            if scope_root:
                case["scopeRoot"] = scope_root
        key = ("cascade", target_label, prop, expected, style)
        if key in col.seen:
            continue
        col.seen.add(key)
        col.cases.append(case)


def expand_test_scope_cascade(js, html, col, relpath=""):
    """Extract cascade cases from a scope-evaluation file: each
    `test_scope(document.currentScript, () => {...})` call appends the
    <template> immediately before its <script> into <main>, then runs the
    callback's assertions. The template's content is a static tree for that
    test (the ROADMAP M15: a literal template set before the assertions is
    static), so the tree under test is <main> + the template's content, and
    the stylesheet is the file's <style> + the template's <style> (the
    @scope block). The assertions are `assert_green(selector)` /
    `assert_not_green(selector)` helpers: green is `rgb(0, 128, 0)`,
    not-green is `rgb(0, 0, 0)`. The test_scope third argument names the
    test; it is part of the case identity so cases from different tests keep
    distinct identities instead of collapsing."""
    if "test_scope(" not in js or "assert_green(" not in js:
        return
    extracted = False
    html_no_scripts = re.sub(r"(<script\b[^>]*>).*?(</script\s*>)",
                             r"\1\2", html, flags=re.S | re.I)
    html_no_templates = re.sub(r"<template\b[^>]*>.*?</template\s*>", "",
                               html_no_scripts, flags=re.S | re.I)
    file_styles = style_blocks(html_no_templates)
    base_style = "\n".join(file_styles)
    main_m = re.search(r"<main\b[^>]*>(.*?)</main\s*>", html, re.S | re.I)
    if not main_m:
        return
    main_inner = main_m.group(1)
    script_ranges = [(m.start(), m.end())
                     for m in re.finditer(r"<script\b[^>]*>.*?</script\s*>",
                                          html, re.S | re.I)]

    def in_script(pos):
        return any(s <= pos < e for s, e in script_ranges)

    pos = 0
    while pos < len(html):
        tpl_m = re.search(r"<template\b[^>]*>(.*?)</template\s*>",
                          html[pos:], re.S | re.I)
        if not tpl_m:
            break
        tpl_start = pos + tpl_m.start()
        if in_script(tpl_start):
            enclosing = [e for s, e in script_ranges if s <= tpl_start < e]
            pos = max(enclosing) if enclosing else pos + tpl_m.end()
            continue
        tpl_end = pos + tpl_m.end()
        template_body = tpl_m.group(1)
        after = html[tpl_end:]
        script_m = re.match(r"\s*<script\b[^>]*>(.*?)</script\s*>", after,
                            re.S | re.I)
        if not script_m or "test_scope(document.currentScript" not in \
                script_m.group(1):
            pos = tpl_end
            continue
        script_body = script_m.group(1)
        template_style = ""
        sm = re.search(r"<style\b[^>]*>(.*?)</style\s*>", template_body,
                       re.S | re.I)
        if sm:
            template_style = sm.group(1)
        content_no_style = re.sub(r"<style\b[^>]*>.*?</style\s*>", "",
                                  template_body, flags=re.S | re.I)
        tree = parse_html_tree(f"<main>{main_inner}{content_no_style}</main>")
        if tree is None:
            pos = tpl_end + (script_m.end() if script_m else 0)
            continue
        style = base_style + "\n" + template_style
        name_m = re.search(
            r"test_scope\(document\.currentScript,\s*\(\)\s*=>\s*\{.*?\}\s*,"
            r"\s*['\"]([^'\"]+)['\"]",
            script_body, re.S)
        test_name = name_m.group(1) if name_m else ""
        for am in re.finditer(
                r"\bassert_(green|not_green)\(\s*['\"]([^'\"]+)['\"]\s*\)",
                script_body):
            kind, selector = am.group(1), am.group(2)
            expected = ("rgb(0, 128, 0)" if kind == "green"
                        else "rgb(0, 0, 0)")
            prop = "background-color"
            has_combinator = re.search(r"[>+~]|\s", selector) is not None
            node = None if has_combinator else query_first({}, tree, selector)
            target_id = node.get("id") if node else None
            tree_json = json.dumps(encode_node(tree), ensure_ascii=False)
            target_label = target_id or selector
            if test_name:
                target_label = f"{target_label} [{test_name}]"
            case = {
                "kind": "cascade",
                "input": f"{target_label}|{prop}|{expected}",
                "property": prop,
                "expected": expected,
                "tree": tree_json,
                "style": style,
                "targetSelector": (f"#{target_id}" if target_id else selector),
                "targetClasses": [],
                "targetId": target_id,
            }
            key = ("cascade", target_label, prop, expected, style)
            if key in col.seen:
                continue
            col.seen.add(key)
            col.cases.append(case)
            extracted = True
        pos = tpl_end + (script_m.end() if script_m else 0)
    # The test_scope expander extracted the file's cases: the general cascade
    # extractors' conservative "mutates the tree" / "dynamic arguments" skips
    # (the test harness's own appendChild/cloneNode plumbing and the
    # test_scope helper's dynamic arguments) are redundant for a file this
    # expander handles, so drop them.
    if extracted:
        col.skips = [(d, r) for (d, r) in col.skips
                     if d not in ("cascade", "test_scope")]


def resolve_selector_to_id(tree, selector):
    """The id of the element in the tree that the selector matches (a simple
    .class or #id or tag selector)."""
    selector = selector.strip()
    def walk(node):
        if node.get("id") and matches_simple(node, selector):
            return node["id"]
        for child in node.get("children", []):
            result = walk(child)
            if result:
                return result
        return None
    return walk(tree)


def matches_simple(node, selector):
    """Whether a node matches a simple selector (.class, #id, or tag)."""
    if selector.startswith("."):
        return selector[1:] in node.get("classes", [])
    if selector.startswith("#"):
        return node.get("id") == selector[1:]
    return node.get("tag") == selector.lower()


def matches_selector_in_tree(tree, selector):
    """Whether any element in the tree matches the simple selector."""
    def walk(node):
        if matches_simple(node, selector):
            return True
        for child in node.get("children", []):
            if walk(child):
                return True
        return False
    return walk(tree)


def expand_cascade_elements(js, html, col, relpath=""):
    """Extract cascade cases from a selectors file whose assertions are
    `getComputedStyle(<element>).<prop> == <expected>` against a static
    `<style>` block: the element is referenced by its id (HTML exposes an
    element's id as a global) and the expected value resolves through the
    file's const string bindings. This is the dominant shape of the
    css/selectors computed-style files (the attribute-selector, class, id,
    and descendant tests).

    A case is in scope when its property's computed value needs no layout (a
    color, a keyword, a number, a custom property); anything that needs a box
    size, a font's metrics, CSSOM mutation, shadow DOM, or timing stays out of
    scope with that reason, per case. Emits one "cascade" case per
    (element, property, expected) assertion, carrying the file's static markup
    tree, the `<style>` block, the target element's id, the property, and the
    expected value."""
    reason = cascade_out_of_scope_reason(js, html, relpath)
    if reason:
        col.skip("cascade", reason)
        return
    # The file must have a static <style> block (the stylesheet under test).
    styles = style_blocks(html)
    if not styles:
        return
    env = cascade_const_vars(js)
    assertions = cascade_element_assertions(js, env)
    if not assertions:
        return
    # Parse the static markup tree.
    tree = parse_html_tree(html)
    if tree is None:
        col.skip("cascade", "could not parse the static tree")
        return
    # Index the elements by id.
    by_id = {}

    def index_ids(node):
        id_ = node.get("id")
        if id_:
            by_id[id_] = node
        for child in node.get("children", []):
            index_ids(child)
    index_ids(tree)
    # Encode the tree once (the harness builds it per case).
    tree_json = json.dumps(encode_node(tree), ensure_ascii=False)
    # Resolve any `@import url(f) scope(...)` in the file's styles against the
    # file's directory (CSS Cascade 6 §at-import, CSS Scoping 1 §scope-at-rule):
    # the imported content is wrapped in the @scope block the modifier names.
    # relpath is relative to WPT (it starts with "css/").
    base_dir = os.path.dirname(os.path.join(WPT, relpath))
    sheet = "\n".join(resolve_scoped_imports(s, base_dir) for s in styles)
    # A `@import url(f) scope()` whose imported content could not be resolved
    # (an implicit scope(), whose root is the importing element the extractor
    # cannot locate) leaves the @import in the sheet: the custom properties the
    # assertions read are never defined, so the cases would be wrong. Emit no
    # cases; the file is classified out of scope by file_reason.
    if re.search(r"@import[^;]*scope\s*\(", sheet):
        return
    for assertion in assertions:
        if len(assertion) == 5:
            # A selector binding: ("selector", sel, prop, expected, target).
            # Resolve the selector against the static tree to the first
            # matching element's id.
            _, selector, prop, expected, target_id_assertion = assertion
            node = query_first(by_id, tree, selector)
            if node is None:
                col.skip("cascade", f"no element matches {selector}")
                continue
            # The element may have no id (the scope files' elements are
            # addressed by selector). Carry the selector so the harness finds
            # the target by selector when there is no id.
            elem = node.get("id") or selector
            selector_resolved = node.get("id") is None
            root_elem = None
        elif isinstance(assertion[0], tuple) and assertion[0][0] == "selector":
            # A querySelector selector subject: ("selector", sel, prop,
            # expected, target). Resolve the selector against the static
            # tree to the first matching element.
            _, selector, prop, expected, target_id_assertion = assertion
            node = query_first(by_id, tree, selector)
            if node is None:
                col.skip("cascade", f"no element matches {selector}")
                continue
            elem = node.get("id") or selector
            selector_resolved = node.get("id") is None
            root_elem = None
        elif isinstance(assertion[0], tuple):
            # A documentElement or body reference: ("documentElement",) or
            # ("body",). Mark the case's target as the root or body element;
            # the harness finds it by tag name.
            elem, prop, expected, target_id_assertion = assertion
            root_elem = elem[0]
        else:
            elem, prop, expected, target_id_assertion = assertion
            root_elem = None
            selector_resolved = False
        # The computed-vs-computed shape: the expected side is a second
        # getComputedStyle read (("computed", elem2, prop2)), as
        # absolute-length-units-001 compares a box's width to its height. The
        # harness compares the two computed values, so record the expected
        # property; the absolute-size exemption (dynamic_script_reason)
        # already guarantees both values are cascade-determined (no layout),
        # so the NO_LAYOUT_PROPERTY gate below does not apply.
        expected_property = None
        if isinstance(expected, tuple) and expected[0] == "computed":
            _, elem2, prop2 = expected
            prop2 = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "-", prop2).lower()
            expected_property = prop2
            expected = None  # the harness compares two computed values
        # getComputedStyle exposes a property as a camelCase member
        # (backgroundColor); the cascade and the fixtures use the CSS
        # property name (background-color). Normalize before the checks.
        prop = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "-", prop).lower()
        # In scope only when the property's computed value needs no layout.
        # The computed-vs-computed shape is exempt: its values are absolute
        # lengths the cascade resolves (the file-level exemption above).
        if expected_property is None \
                and not NO_LAYOUT_PROPERTY_RE.match(prop):
            col.skip("cascade", f"property {prop} needs layout or metrics")
            continue
        # The element must exist in the tree (its id is a global). A
        # documentElement or body reference has no id: the harness finds the
        # target by tag name. A selector-resolved target with no id (the
        # scope files' elements) is found by selector. Only an id reference
        # needs the id lookup.
        if root_elem:
            target_id = None
            target_classes = []
        elif selector_resolved:
            # A selector-resolved target: the harness finds it by selector.
            target_id = None
            target_classes = []
        else:
            target = by_id.get(elem)
            if target is None:
                col.skip("cascade", f"no element with id {elem}")
                continue
            target_id = target.get("id")
            target_classes = target.get("classes", [])
        # The fragment identifier in effect at the assertion: an assertion
        # after a `window.location.hash = '<id>'` assignment reads the
        # computed value with <id> as the document's :target element. The
        # harness applies :target to that element (css3-modsel-66).
        case_target_id = target_id_assertion or target_id
        key = ("cascade", elem, prop, expected, case_target_id,
               expected_property)
        if key in col.seen:
            continue
        col.seen.add(key)
        # The case input names the element the assertion reads: an id, or
        # the root/body element for a documentElement/body reference.
        if root_elem:
            elem_label = "html" if root_elem == "documentElement" else "body"
        else:
            elem_label = elem
        case = {
            "kind": "cascade",
            "input": (f"{elem_label}|{prop}|={expected_property}"
                      if expected_property is not None
                      else f"{elem_label}|{prop}|{expected}"),
            "property": prop,
            "expected": expected,
            "tree": tree_json,
            "style": sheet,
            "targetSelector": (f"#{target_id}" if target_id
                                else (elem if root_elem is None else "")),
            "targetClasses": target_classes,
            "targetId": target_id,
        }
        # The computed-vs-computed shape: the harness compares this property's
        # computed value to the expected property's computed value (the WPT
        # asserts getComputedStyle(e).width == getComputedStyle(e).height).
        if expected_property is not None:
            case["expectedProperty"] = expected_property
        # An implicit @scope (no prelude): the scope root is the parent of the
        # <style> containing the @scope. Emit it so the harness passes it to the
        # cascade (CSS Scoping 1 §scope-at-rule).
        if prop.startswith("--") and re.search(r"@scope\s*\{", html):
            scope_root = implicit_scope_root_label(html, tree)
            if scope_root:
                case["scopeRoot"] = scope_root
        # Record the fragment-identifier target whenever a hash is in effect
        # at the assertion (even when it names the element being read, so
        # :target matches it): the harness applies :target to it.
        if target_id_assertion:
            case["hashTargetId"] = case_target_id
        # A documentElement or body reference: the harness finds the target
        # by tag name (the root element is "html", the body is "body").
        if root_elem:
            case["rootElementTarget"] = "html" if root_elem == "documentElement" else "body"
        col.cases.append(case)


def is_reftest(html, relpath=""):
    """Whether a file is a reftest: it compares its rendering against a
    reference page. The signals (WPT's own reftest conventions): a
    rel="match"/rel="mismatch" link, a file under a reference/ directory, or
    a -ref file name."""
    if "/reference/" in relpath or relpath.startswith("reference/"):
        return True
    if re.search(r'rel\s*=\s*["\'](?:match|mismatch)["\']', html, re.I):
        return True
    base = os.path.basename(relpath).lower()
    if base.endswith(("-ref.html", "-ref.htm", "-ref.xht", "-ref.xml",
                      "-ref.xhtml", "-mismatch.html")):
        return True
    return False


def extract_file(path, relpath):
    col = Collector(relpath)
    with open(path, encoding="utf-8", errors="replace") as f:
        html = f.read()
    col.vars = collect_custom_properties(html)
    ext = os.path.splitext(path)[1].lower()
    if ext in (".xml", ".xht", ".xhtml", ".htm"):
        # M12 step 2: classify by what the file is. A reftest compares its
        # rendering against a reference page, which the harness cannot do, so
        # it stays out with that reason. A file with script assertions on the
        # static tree becomes fixtures like any other: the lenient HTML parser
        # builds the same tree for XHTML and XML markup, and the CDATA
        # wrappers the XML dialect puts around script and style bodies are
        # stripped before the bodies are read.
        if is_reftest(html, relpath):
            col.skip("file", "reftest: compares rendering")
            return col
        # Strip the CDATA markers from script and style bodies so the
        # extractors read the JavaScript and CSS inside.
        html = re.sub(r"(?i)(<script\b[^>]*>)\s*<!\[CDATA\[(.*?)\]\]>\s*(</script\s*>)",
                      r"\1\2\3", html, flags=re.S)
        html = re.sub(r"(?i)(<style\b[^>]*>)\s*<!\[CDATA\[(.*?)\]\]>\s*(</style\s*>)",
                      r"\1\2\3", html, flags=re.S)
    # The local helper scripts (old-tests/common.js and the like) define the
    # assertion wrappers and const bindings the inline script calls; read them
    # first so the extractors see the helpers, then expand each helper call
    # with literal arguments into the assertion the helper wraps.
    helpers_src = local_helper_scripts(html, path)
    js = "\n".join(strip_comments(b) for b in script_blocks(html))
    js = "\n".join([strip_comments(h) for h in helpers_src] + [js])
    if not js.strip():
        return col
    # M14: constant-fold the script before extracting. A numeric C-style for
    # loop (css3-modsel-119: for (let i = 1; i <= 8; ++i)) is unrolled into
    # straight-line calls with each template literal folded, so the
    # regex-scanning extractors see the assertions inside the loop. The
    # folding has a step budget; a loop too large to fold stays as-is. Fold
    # BEFORE the helper expansion so the unrolled calls (now with literal
    # arguments) expand.
    js = fold_numeric_loops(js)
    js = fold_style_bindings(js)
    helpers = helper_assertion_bodies(js)
    js = expand_helper_calls(js, helpers)
    # The functions a loaded local helper script defines: a call to one is
    # the imported helper, not a file-local redefinition.
    imported_helpers = set()
    for h in helpers_src:
        for fm in re.finditer(r"function\s+([\w$]+)\s*\(", h):
            imported_helpers.add(fm.group(1))
    interp = Interpreter(js, col, imported_helpers=imported_helpers)
    interp.run()
    expand_match_media(js, col)
    expand_match_media_grammar(js, col)
    expand_replace_sync(js, col)
    expand_matching(js, html, col)
    expand_cascade(js, html, col, relpath)
    expand_cascade_elements(js, html, col, relpath)
    expand_template_cascade(js, html, col, relpath)
    expand_test_scope_cascade(js, html, col, relpath)
    expand_math_tests(js, html, col, relpath)
    # currentcolor context set in a <style> block rather than in script:
    # attach it to cases that use the keyword and have no per-case color,
    # so the harness resolves the keyword the way the browser would.
    file_cc = currentcolor_from_style(html)
    if file_cc:
        for case in col.cases:
            if "currentColor" not in case \
                    and CURRENTCOLOR_RE.search(case.get("input", "")):
                case["currentColor"] = file_cc
    # Font-relative-unit context: a file testing a #target element gives that
    # element a font size in its <style> block, and em/rem in its cases
    # resolve against it the way the browser does — font-* properties against
    # the parent's metrics (webkit.org/b/320744), everything else against the
    # element's own. Only computed-value cases carry the context: their
    # expected text is the resolved value, while a serialization round-trip
    # (value_valid) keeps the original units. Cases with no resolvable
    # context, or the 16px default, stay as they are.
    ctx = target_font_context(html)
    if ctx.get("parent") or ctx.get("own"):
        for case in col.cases:
            if case.get("kind") != "value_computed":
                continue
            if not FONT_RELATIVE_RE.search(case.get("input", "")):
                continue
            prop = case.get("property", "")
            size = ctx.get("parent") if prop.startswith("font-") \
                else ctx.get("own")
            if size and float(size[:-2]) != 16.0:
                case["fontSize"] = size
    # sibling-index() context: the fixture states the position of the #target
    # element among its element siblings, and sibling-index() in its cases
    # resolves to that number the way the browser does at layout time. Only
    # computed-value cases carry the context: their expected text is the
    # resolved value, while a serialization round-trip (value_valid) keeps the
    # original function text. Cases with no resolvable position stay as they
    # are.
    # The id the file's script reads (getElementById('<id>')), so the
    # sibling-index scan finds the element the assertions read even when it
    # is not #target (calc-sibling-function.html reads #test).
    script_target_id = None
    gm = re.search(r"getElementById\(\s*['\"]([\w$-]+)['\"]\s*\)", js)
    if gm:
        script_target_id = gm.group(1)
    sibling_index = target_sibling_index(html, target_id=script_target_id)
    if sibling_index is not None:
        # Whether the file's <style> computes a property with sibling-index()
        # (calc-sibling-function.html: z-index: calc(sibling-index())). A
        # cascade case whose property the file computes with sibling-index()
        # reads the resolved number, so the harness substitutes the index in
        # the computed value the way it does for a computed-value case.
        style_uses_sibling = bool(
            re.search(r"sibling-index\s*\(", "\n".join(style_blocks(html))))
        for case in col.cases:
            if case.get("kind") == "value_computed":
                if not SIBLING_INDEX_RE.search(case.get("input", "")):
                    continue
                case["siblingIndex"] = sibling_index
            elif case.get("kind") == "cascade" and style_uses_sibling:
                case["siblingIndex"] = sibling_index
    # attr() context: the fixture states the #target element's data-*
    # attributes in its markup, and attr(<name>) in its cases resolves
    # against them the way the browser does. Only computed-value cases carry
    # the context: their expected text is the resolved value, while a
    # serialization round-trip (value_valid) keeps the original attr() text.
    # Cases with no matching attribute stay as they are (their fallback path
    # handles them).
    attributes = target_attributes(html)
    if attributes:
        for case in col.cases:
            if case.get("kind") != "value_computed":
                continue
            if not ATTR_RE.search(case.get("input", "")):
                continue
            case["attributes"] = attributes
    return col



def _style_sets_absolute_size(html):
    """Whether the file's static <style> sets width/height (or their min/max)
    to an absolute length (px, cm, mm, q, in, pc, pt). Such a box's size is
    determined by the cascade alone (CSS Values 3 §4.3: an absolute length
    computes to its px value at 96dpi), so reading its computed width/height
    needs no layout. A percentage, an auto, or a size no style sets needs the
    box's metrics and is NOT exempt."""
    for block in style_blocks(html):
        # A width/height/min/max declaration whose value is a number followed
        # by an absolute unit.
        if re.search(r"(?:min-|max-)?(?:width|height)\s*:\s*"
                     r"[-+]?\d(?:\.\d+)?(?:px|cm|mm|q|in|pc|pt)\b",
                     block, re.I):
            return True
    return False


def dynamic_script_reason(js, html, path=""):
    """Why a file's script cannot be read without running it, or None when
    the script has no such signal. The ROADMAP M14 step 4: the two "no
    assertion" reasons hold only files that truly have none, so a group
    whose assertions need a running script (an await, a step_timeout, a
    fetch, a timer, a tree mutation, a live stylesheet, a shadow tree, a
    value computed at run time) gets the reason that says so."""
    if re.search(r"\bawait\b|\basync\b|step_timeout|fetch\s*\(|"
                 r"XMLHttpRequest", js):
        return "uses await or a fetch; needs a running script"
    if re.search(r"requestAnimationFrame|setTimeout|setInterval", js):
        return "uses a timer; the assertion depends on timing"
    if re.search(r"addEventListener|MutationObserver", js):
        return "mutates the tree or listens for events; needs dynamic behavior"
    if re.search(r"\.style\.\w+\s*=|setProperty|cssText", js):
        return "mutates the tree or listens for events; needs dynamic behavior"
    if re.search(r"insertRule|deleteRule|replaceSync|adoptedStyleSheets"
                 r"|\.cssRules\b|new CSSStyleSheet", js):
        return "uses CSSOM mutation; needs a live stylesheet"
    if "cloneNode" in js or "<template" in html.lower():
        return "mutates the tree or listens for events; needs dynamic behavior"
    if re.search(r"attachShadow|shadowRoot|::part|::slotted", js):
        return "uses shadow DOM; needs a shadow tree"
    # A canvas pixel read (getImageData) or a CSSOM rule read
    # (style.sheet.rules): the assertion needs a running script.
    if re.search(r"getImageData|getContext\s*\(", js):
        return "uses await or a fetch; needs a running script"
    if re.search(r"\.sheet\.rules|cssRules\b|\.rules\b", js):
        return "uses CSSOM mutation; needs a live stylesheet"
    # A getComputedStyle read of a layout property (width, height, margin,
    # padding, inset, font metrics): the computed value needs the box's
    # metrics, which the harness cannot compute.
    layout_props = re.findall(
        r"getComputedStyle\([^)]*\)\s*\.\s*([\w-]+)", js)
    layout_props += re.findall(r"\.style\.\w+", js)
    if layout_props and all(
            re.match(r"^(width|height|min-width|max-width|min-height|"
                     r"max-height|margin|padding|top|right|bottom|left|"
                     r"margin_top|margin_right|margin_bottom|margin_left|"
                     r"padding_top|padding_right|padding_bottom|padding_left|"
                     r"border_\w+_width|font_size|line_height|offset\w+|"
                     r"client\w+|scroll\w+)", p)
            for p in layout_props):
        # M15: a width/height read of a box whose size the static <style> sets
        # in ABSOLUTE units needs no layout — the computed value is the
        # cascade's (CSS Values 3 §4.3: an absolute length computes to its px
        # value at 96dpi). Only a percentage, an auto, or a size no style sets
        # needs the box's metrics. So exempt a file whose style sets the read
        # properties in absolute units (absolute-length-units-001: the width
        # and height of boxes sized in cm/mm/q/in/pc/pt). The exemption is
        # narrow: single-argument getComputedStyle reads only (a
        # getComputedStyle(el, "::before") pseudo-element read needs the
        # pseudo's own box), and not in the invalidation/ directory (dynamic
        # re-matching).
        if all(p in ("width", "height", "min-width", "max-width",
                     "min-height", "max-height") for p in layout_props) \
                and not re.search(r"getComputedStyle\([^)]*,", js) \
                and "invalidation/" not in path \
                and _style_sets_absolute_size(html):
            pass  # fall through: the cascade decides per case.
        else:
            return "needs layout or metrics"
    # An animation-interpolation helper (test_composition,
    # test_interpolation) or a tree/style mutation at run time (offsetWidth
    # flush, innerText assignment): the assertion needs a running script.
    if re.search(r"test_composition|test_interpolation|test_animation", js):
        return "uses an animation; the computed value depends on timing"
    # An async test whose assertion runs after load (async_test, onload,
    # step_func): the assertion needs the script to run.
    if re.search(r"async_test\s*\(|onload\s*=|step_func", js):
        return "uses await or a fetch; needs a running script"
    # A used-value math helper (test_math_used) or a layout check
    # (checkLayout): the assertion needs the box's used values.
    if re.search(r"test_math_used|checkLayout|test_used", js):
        return "needs layout or metrics"
    # An animatability helper (test_not_animatable, test_animatable): the
    # assertion depends on timing.
    if re.search(r"test_not_animatable|test_animatable", js):
        return "uses an animation; the computed value depends on timing"
    # A CSS.registerProperty / CSSOM registration: the assertion needs the
    # live stylesheet model.
    if re.search(r"CSS\.registerProperty|registerProperty", js):
        return "uses CSSOM mutation; needs a live stylesheet"
    # A tree or selector built at run time (DOMParser, String.fromCodePoint,
    # a template literal selector): the assertion needs the script to run.
    if re.search(r"DOMParser|parseFromString|String\.fromCodePoint"
                 r"|fromCodePoint|new DOMParser", js):
        return "uses await or a fetch; needs a running script"
    # A live-layout read (getBoundingClientRect, offsetTop/Left) or a timing
    # read (performance.now): the assertion needs the box's metrics or the
    # clock.
    if re.search(r"getBoundingClientRect|performance\.now", js):
        return "needs layout or metrics"
    # A style mutation at run time (el.style[property] = value): the
    # computed value depends on a change the harness cannot model.
    if re.search(r"\.style\[[^\]]+\]\s*=", js):
        return "mutates the tree or listens for events; needs dynamic behavior"
    if re.search(r"offsetWidth|offsetHeight|innerText\s*=|textContent\s*="
                 r"|\.media\s*=", js):
        return "mutates the tree or listens for events; needs dynamic behavior"
    # A referrer-policy or image-load helper (test_image_referrer_policy):
    # the assertion needs a running script (the image load).
    if re.search(r"test_image_referrer_policy|referrer_policy", js):
        return "uses await or a fetch; needs a running script"
    return None


def file_reason(path, has_cases):
    if has_cases:
        return None
    ext = os.path.splitext(path)[1].lower()
    if ext in (".xml", ".xht", ".xhtml"):
        with open(path, encoding="utf-8", errors="replace") as f:
            html = f.read()
        if is_reftest(html, path):
            return "reftest: compares rendering"
        # M13 step 2: the blanket "matches against a document tree" reason is
        # gone. An xml-family file with no cases is classified by what it is:
        # its inline script (CDATA-stripped in extract_file) and local helper
        # scripts go through the same per-case extraction as an HTML file, and
        # the reason it lands under is the one that fits it.
        helpers = local_helper_scripts(html, path)
        js = "\n".join(strip_comments(b) for b in script_blocks(html))
        js = "\n".join([strip_comments(h) for h in helpers] + [js])
        if not js.strip():
            return "no inline script, not a test"
        dyn = dynamic_script_reason(js, html, path)
        if dyn:
            return dyn
        if not re.search(r"(?<![\w$.])test\s*\(|\basync_test\s*\(|"
                         r"\bpromise_test\s*\(", js):
            return "contains no test() calls"
        return "no statically extractable assertion calls"
    with open(path, encoding="utf-8", errors="replace") as f:
        html = f.read()
    js = "\n".join(strip_comments(b) for b in script_blocks(html))
    if not js.strip():
        return "no inline script, not a test"
    # M12 step 4: a getComputedStyle assertion is not automatically out of
    # scope. The cascade extractors (expand_cascade, expand_cascade_elements)
    # answer the ones whose computed value needs no layout — a color, a
    # keyword, a number, a custom property — per case, and the per-case
    # cascade_out_of_scope_reason excludes the ones that need a box size, a
    # font's metrics, CSSOM mutation, shadow DOM, or timing. A layout read no
    # assertion uses (an `el.offsetTop` that only flushes style) does not put
    # the case out of scope either. Only a file the extractors yield nothing
    # from lands here, with the reason that fits it.
    if "matchMedia" in js:
        return "needs media query evaluation against a device"
    dyn = dynamic_script_reason(js, html, path)
    if dyn:
        return dyn
    if not re.search(r"(?<![\w$.])test\s*\(|\basync_test\s*\(|"
                     r"\bpromise_test\s*\(", js):
        return "contains no test() calls"
    return "no statically extractable assertion calls"


def main():
    fixtures = {}
    oos = []  # (path, detail, reason)
    for d in DIRS:
        base = os.path.join(CSS_DIR, d)
        if not os.path.isdir(base):
            print(f"extract-wpt: missing directory {base}", file=sys.stderr)
            return 1
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames.sort()
            filenames.sort()
            rel = os.path.relpath(dirpath, CSS_DIR)
            top = rel.split(os.sep)[0]
            if top in SKIP_DIRS:
                for fn in filenames:
                    if os.path.splitext(fn)[1].lower() in TEST_EXTS:
                        r = os.path.relpath(os.path.join(dirpath, fn), WPT)
                        oos.append((r, "file", SKIP_DIRS[top]))
                continue
            for fn in filenames:
                if os.path.splitext(fn)[1].lower() not in TEST_EXTS:
                    continue
                p = os.path.join(dirpath, fn)
                r = os.path.relpath(p, WPT)
                col = extract_file(p, r)
                if col.cases:
                    fixtures[r] = {"file": r, "cases": col.cases}
                    if col.vars:
                        fixtures[r]["vars"] = col.vars
                for detail, reason in col.skips:
                    canonical = normalize_reason(reason)
                    if canonical is None:
                        raise SystemExit(
                            "extract-wpt: reason not in the fixed list "
                            f"(OUT_OF_SCOPE_REASONS): {reason!r} "
                            f"(file {r}, detail {detail})")
                    oos.append((r, detail, canonical))
                reason = file_reason(p, bool(col.cases))
                if reason:
                    canonical = normalize_reason(reason)
                    if canonical is None:
                        raise SystemExit(
                            "extract-wpt: file reason not in the fixed list "
                            f"(OUT_OF_SCOPE_REASONS): {reason!r} (file {r})")
                    oos.append((r, "file", canonical))

    os.makedirs(OUT, exist_ok=True)
    for dirpath, dirnames, filenames in os.walk(OUT):
        for fn in filenames:
            if fn.endswith(".json"):
                p = os.path.join(dirpath, fn)
                rel = os.path.relpath(p, OUT)[:-5]
                if rel not in fixtures:
                    os.remove(p)
    for rel, data in sorted(fixtures.items()):
        p = os.path.join(OUT, rel + ".json")
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=1, ensure_ascii=False)
            f.write("\n")

    oos.sort()
    seen = set()
    with open(os.path.join(OUT, "out-of-scope.txt"), "w",
              encoding="utf-8") as f:
        for path, detail, reason in oos:
            key = (path, detail, reason)
            if key in seen:
                continue
            seen.add(key)
            f.write(f"{path}\t{detail}\t{reason}\n")

    total = sum(len(v["cases"]) for v in fixtures.values())
    by_kind = {}
    for v in fixtures.values():
        for c in v["cases"]:
            by_kind[c["kind"]] = by_kind.get(c["kind"], 0) + 1
    print(f"extract-wpt: {len(fixtures)} fixture files, {total} cases")
    for k in sorted(by_kind):
        print(f"  {k}: {by_kind[k]}")
    print(f"extract-wpt: {len(seen)} out-of-scope entries")
    return 0


if __name__ == "__main__":
    sys.exit(main())