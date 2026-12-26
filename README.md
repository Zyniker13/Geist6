# swift-css

CSS for Swift that behaves the same everywhere: the CSS Syntax tokenizer and parser, Selectors Level 4 with matching and specificity, colors, values and `calc()`, media queries, and the cascade with layers. It's held to the web-platform-tests and the CSS specifications themselves. No dependencies. Works on macOS, iOS, and Linux.

Status: early development. See `ROADMAP.md` and `STATUS.md`. License: MIT.

## API guide

Every example below is verified against the real API by
`Tests/Conformance/ReadmeAPITests.swift`, so an example that drifts from the
API fails the build.

### Colors

`parseColor(_:)` parses any CSS color (named, hex, `rgb()`, `hsl()`, `hwb()`,
`lab()`, `lch()`, `oklab()`, `oklch()`, `color()`, `color-mix()`,
`contrast-color()`, system colors); `serialize(color:)` serializes it back.

```swift
import CSS

serialize(color: parseColor("rgb(255, 0, 0)")!)   // "rgb(255, 0, 0)"
serialize(color: parseColor("#ff0000")!)          // "rgb(255, 0, 0)"
serialize(color: parseColor("red")!)              // "rgb(255, 0, 0)"
```

### Tokenizer

`tokenizeAll(_:)` tokenizes a CSS input (CSS Syntax §4).

```swift
tokenizeAll("a { color: red; }").count            // 11
```

### Parser and serializer

`Parser.parseStyleSheet(_:)` parses a stylesheet into a rule tree;
`serialize(rules:)` serializes it back (CSS Syntax §5.4).

```swift
let rules = Parser.parseStyleSheet("a { color: red; }")
rules.count                                       // 1
serialize(rules: rules)                           // "a {color: red;}"
```

### Selectors and specificity

`parseSelector(_:)` parses a selector list (Selectors 4 §3);
`Specificity.of(_:)` computes its specificity (Selectors 4 §6.5).

```swift
let selector = parseSelector("div > p#id")!
Specificity.of(selector)                          // (a: 1, b: 0, c: 2)
```

### Values and `calc()`

`parseValue(_:)` parses a CSS value; `evaluateValue(_:)` evaluates it
(resolving `calc()`, math functions, and the like).

```swift
evaluateValue(parseValue("calc(1px + 2px)")!)     // "3px"
```

### Media queries

`mediaQueryMatches(_:environment:)` evaluates a media query against a
`MediaEnvironment` (Media Queries 4).

```swift
mediaQueryMatches("(min-width: 100px)",
                  environment: MediaEnvironment(width: 800))   // true
mediaQueryMatches("(min-width: 1000px)",
                  environment: MediaEnvironment(width: 800))   // false
```

### The cascade

`cascadeDeclarations(_:environment:)` flattens a parsed stylesheet into
cascade input declarations (tracking layers and `@media` gates);
`cascadeForElement(_:element:parent:environment:)` resolves one element's
computed values by selector matching and the inheritance walk (Cascade 5 §6).

```swift
// See Tests/Conformance/CascadeResolveTests.swift for worked examples.
```

### Limits

`ParseLimits` bounds input size, nesting depth, token count, and selector-list
length; past a limit comes a parse error, never a crash or a hang (the
ROADMAP's "Safe by default" clause).

```swift
Parser.parseStyleSheetWithResult(css, limits: .default)
```
