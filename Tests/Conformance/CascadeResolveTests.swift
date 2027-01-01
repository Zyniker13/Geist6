import XCTest
@testable import CSS

/// M8 element-level cascade resolution: `cascadeForElement` filters a parsed
/// stylesheet's cascade input declarations to the ones whose selector matches
/// an element, takes the cascade winner per property, and resolves the
/// element's computed values with the inheritance walk. This is the piece that
/// turns the pure sort, the walker, the property table, and the inheritance
/// walk into a per-element computed-value map.
final class CascadeResolveTests: XCTestCase {

    /// A minimal DOM-like element for the resolution tests.
    final class TestElement: SelectorElement {
        var typeName: String?
        var classNames: [String]
        var identifier: String?
        var attributes: [String: String]
        weak var parent: TestElement?
        var childElements: [TestElement] = []

        init(typeName: String? = nil, classes: [String] = [],
             identifier: String? = nil, attributes: [String: String] = [:]) {
            self.typeName = typeName
            self.classNames = classes
            self.identifier = identifier
            self.attributes = attributes
        }

        func add(_ child: TestElement) {
            child.parent = self
            childElements.append(child)
        }

        var children: [SelectorElement] { childElements }
        var parentElement: SelectorElement? { parent }
        var previousElementSibling: SelectorElement? { nil }
        var nextElementSibling: SelectorElement? { nil }
        func matchesPseudoClass(_ name: String) -> Bool { false }
    }

    // MARK: - Selector matching filters the declarations

    func testMatchingSelectorContributes() {
        // Only the rule whose selector matches the element contributes.
        let element = TestElement(typeName: "div", classes: ["target"])
        let rules = Parser.parseStyleSheet("""
            div { color: red; }
            .target { color: blue; }
            """)
        let result = cascadeForElement(rules, element: element)
        // `.target` (a=0,b=1,c=0) beats `div` (a=0,b=0,c=1), so blue wins.
        XCTAssertEqual(result["color"], "rgb(0, 0, 255)")
    }

    func testRevertRuleRollsBackToPreviousRule() {
        // The revert-rule keyword rolls the cascade back to the previous rule
        // (Cascade 5 §6.4, revert-rule-basic): `#test1 { color: green; }
        // #test1 { color: red; color: revert-rule; }` — the revert-rule
        // discards the red and itself, so the previous rule's green wins.
        let element = TestElement(typeName: "div", identifier: "test1")
        let rules = Parser.parseStyleSheet("""
            #test1 { color: green; }
            #test1 { color: red; color: revert-rule; }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(0, 128, 0)")
    }

    func testRevertRuleChainWorks() {
        // A chain of revert-rule works (revert-rule-basic test4): each
        // revert-rule rolls back to the previous rule, so the value comes from
        // the rule before the chain (z-index: 2).
        let element = TestElement(typeName: "div", identifier: "test4")
        let rules = Parser.parseStyleSheet("""
            #test4 { z-index: 1; }
            #test4 { z-index: 2; }
            #test4 { z-index: -1; z-index: revert-rule; }
            #test4 { z-index: -1; z-index: revert-rule; }
            #test4 { z-index: -1; z-index: revert-rule; }
            """)
        let result = cascadeForElement(rules, element: element)
        // Each revert-rule rolls back the -1 before it in its rule and falls
        // back to the previous rule; the chain resolves to rule 2's z-index: 2.
        XCTAssertEqual(result["z-index"], "2")
    }

    func testRevertLayerRollsBackToPreviousLayer() {
        // The revert-layer keyword rolls the cascade back to the previous layer
        // (Cascade 5 §6.4, revert-rule-revert-layer): an anonymous layer's
        // `color: revert-layer` discards the current layer's color and falls
        // back to the previous layer's green.
        let element = TestElement(typeName: "div", identifier: "test1")
        let rules = Parser.parseStyleSheet("""
            @layer { #test1 { color: green; } }
            @layer { #test1 { color: red; } #test1 { color: revert-layer; } }
            """)
        let result = cascadeForElement(rules, element: element)
        // The revert-layer rolls back the second layer's color to the first
        // layer's green.
        XCTAssertEqual(result["color"], "rgb(0, 128, 0)")
    }

    func testLightDarkHonorsColorSchemeAndCurrentColor() {
        // light-dark() resolves to its dark argument in a dark color scheme,
        // and currentColor resolves to the inherited color (Color 4 §9, Color 5
        // §light-dark, light-dark-currentcolor-in-color): #child has
        // `color-scheme: dark; color: light-dark(red, currentColor)` and
        // inherits `color: green` from #parent, so its computed color is green.
        let parent = TestElement(typeName: "div", identifier: "parent")
        let child = TestElement(typeName: "div", identifier: "child")
        parent.add(child)
        let rules = Parser.parseStyleSheet("""
            #parent { color: green; }
            #child { color-scheme: dark; color: light-dark(red, currentColor); }
            """)
        // The child inherits the parent's computed color (green).
        let parentValues = cascadeForElement(rules, element: parent)
        let result = cascadeForElement(rules, element: child,
                                       parent: parentValues)
        // color-scheme: dark selects light-dark()'s dark argument,
        // currentColor, which resolves to the inherited green.
        XCTAssertEqual(result["color"], "rgb(0, 128, 0)")
    }

    func testLightDarkLightSchemePicksLightArgument() {
        // In a light (or default) color scheme, light-dark() resolves to its
        // light argument.
        let element = TestElement(typeName: "div", identifier: "child")
        let rules = Parser.parseStyleSheet("""
            #child { color: light-dark(red, currentColor); }
            """)
        let result = cascadeForElement(rules, element: element)
        // No color-scheme (light default) selects the light argument, red.
        XCTAssertEqual(result["color"], "rgb(255, 0, 0)")
    }

    func testAttrFallbackResolvesToRevertRule() {
        // An attr() declaration whose attribute the element does not carry
        // resolves to its fallback value (CSS Values 4 §attr()); a
        // revert-rule fallback rolls the cascade back to the previous rule
        // (attr-revert-rule): #test1 { color: green; } #test1 { color: red;
        // color: attr(data-unknown, revert-rule); } — the element has no
        // data-unknown, so the fallback revert-rule rolls back to green.
        let element = TestElement(typeName: "div", identifier: "test1")
        let rules = Parser.parseStyleSheet("""
            #test1 { color: green; }
            #test1 { color: red; color: attr(data-unknown, revert-rule); }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(0, 128, 0)")
    }

    func testIfFunctionResolvesAgainstComputedStyleCustomProperty() {
        // The if() function (CSS Values 5 §if()) resolves its condition against
        // the element's computed custom properties, which the cascade resolves
        // first (if-function-revert-rule): #test1 { color: red; --x: 3;
        // color: if(style(--x:1000):red; else:revert-rule); } — --x computes
        // to 3, so the condition fails and the else branch is revert-rule,
        // which rolls the cascade back to the previous rule's green.
        let element = TestElement(typeName: "div", identifier: "test1")
        let rules = Parser.parseStyleSheet("""
            #test1 { color: green; }
            #test1 { color: red; --x: 3;
                     color: if(style(--x:1000):red; else:revert-rule); }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(0, 128, 0)")
    }

    func testIfFunctionThenBranchWithCustomPropertyMatch() {
        // The mirror case (if-function-revert-rule test2): --x computes to
        // 1000, so the condition passes and the then branch is revert-rule,
        // which rolls back to green.
        let element = TestElement(typeName: "div", identifier: "test2")
        let rules = Parser.parseStyleSheet("""
            #test2 { color: green; }
            #test2 { color: red; --x: 1000;
                     color: if(style(--x:1000):revert-rule; else:red); }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(0, 128, 0)")
    }

    func testIfFunctionResolvesToPlainValue() {
        // An if() whose condition passes resolves to its then value:
        // #t { --x: 5; color: if(style(--x: 5): red; else: blue); } is red.
        let element = TestElement(typeName: "div", identifier: "t")
        let rules = Parser.parseStyleSheet("""
            #t { --x: 5; color: if(style(--x: 5): red; else: blue); }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(255, 0, 0)")
        // The custom property itself still computes.
        XCTAssertEqual(result["--x"], "5")
    }

    func testNonMatchingSelectorDoesNotContribute() {
        // A rule whose selector does not match the element does not contribute.
        let element = TestElement(typeName: "span")
        let rules = Parser.parseStyleSheet("div { color: red; }")
        let result = cascadeForElement(rules, element: element)
        XCTAssertNil(result["color"])
    }

    func testHigherSpecificityMatchingSelectorWins() {
        // Among matching selectors, the higher specificity wins.
        let element = TestElement(typeName: "div", identifier: "x")
        let rules = Parser.parseStyleSheet("""
            div { color: red; }
            #x { color: blue; }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(0, 0, 255)")
    }

    // MARK: - Inheritance through the tree

    func testInheritedPropertyInheritsFromParentElement() {
        // `color` is inherited: a child element that does not declare it
        // inherits the parent's computed value.
        let parent = TestElement(typeName: "div")
        let child = TestElement(typeName: "span")
        parent.add(child)
        let rules = Parser.parseStyleSheet("div { color: red; }")
        // The parent's computed values.
        let parentValues = cascadeForElement(rules, element: parent)
        XCTAssertEqual(parentValues["color"], "rgb(255, 0, 0)")
        // The child inherits `color` from the parent (it declares nothing).
        let childValues = cascadeForElement(rules, element: child,
                                            parent: parentValues)
        XCTAssertEqual(childValues["color"], "rgb(255, 0, 0)")
    }

    func testNonInheritedPropertyDoesNotInheritFromParentElement() {
        // `margin` is not inherited: a child element does not inherit the
        // parent's value.
        let parent = TestElement(typeName: "div")
        let child = TestElement(typeName: "span")
        parent.add(child)
        let rules = Parser.parseStyleSheet("div { margin: 10px; }")
        let parentValues = cascadeForElement(rules, element: parent)
        XCTAssertEqual(parentValues["margin"], "10px")
        let childValues = cascadeForElement(rules, element: child,
                                            parent: parentValues)
        XCTAssertNil(childValues["margin"])
    }

    // MARK: - Important wins across matching selectors

    func testImportantMatchingSelectorWins() {
        // An !important matching declaration beats a normal one of higher
        // specificity (importance crosses specificity in the cascade).
        let element = TestElement(typeName: "div")
        let rules = Parser.parseStyleSheet("""
            div { color: red; }
            div { color: blue !important; }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(0, 0, 255)")
    }

    // MARK: - @scope containment (CSS Scoping 1 §scope-at-rule)

    func testScopeRuleDoesNotMatchItsOwnRootWithoutScope() {
        // A scope rule's selector does not match the scope root itself unless
        // it uses :scope (scope-evaluation: "Scope can not match its own root
        // without :scope"). @scope (.a) { .a { green } } does not apply to the
        // .a scope root.
        let root = TestElement(typeName: "div", classes: ["a"])
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { .a { background-color: green; } }
            """)
        let result = cascadeForElement(rules, element: root)
        XCTAssertNil(result["background-color"],
                     "the scope root must not match its own scope rule")
    }

    func testScopeRuleMatchesItsOwnRootWithScope() {
        // :scope matches the scope root (scope-evaluation: "Selecting self
        // with :scope"). @scope (.a) { :scope { green } } applies to the .a
        // scope root.
        let root = TestElement(typeName: "div", classes: ["a"])
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { :scope { background-color: green; } }
            """)
        let result = cascadeForElement(rules, element: root)
        XCTAssertEqual(result["background-color"], "rgb(0, 128, 0)")
    }

    func testScopeRuleAppliesToDescendants() {
        // A scope rule's selector applies to the scope root's descendants
        // (scope-evaluation: "Single scope"). @scope (.a) { span { green } }
        // applies to a span inside the .a scope root.
        let root = TestElement(typeName: "div", classes: ["a"])
        let span = TestElement(typeName: "span")
        root.add(span)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { span { background-color: green; } }
            """)
        let result = cascadeForElement(rules, element: span)
        XCTAssertEqual(result["background-color"], "rgb(0, 128, 0)")
    }

    func testScopeRuleDoesNotApplyOutsideTheScope() {
        // A scope rule's selector does not apply outside the scope
        // (scope-evaluation: "Single scope"). @scope (.a) { span { green } }
        // does not apply to a span outside the .a scope root.
        let root = TestElement(typeName: "div", classes: ["a"])
        let outside = TestElement(typeName: "span")
        let otherRoot = TestElement(typeName: "div", classes: ["b"])
        otherRoot.add(outside)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { span { background-color: green; } }
            """)
        let result = cascadeForElement(rules, element: outside)
        XCTAssertNil(result["background-color"])
    }

    func testNestedScopeAppliesOnlyInsideBothScopes() {
        // A declaration inside nested @scope blocks applies only within EVERY
        // enclosing scope (scope-evaluation: "Nested scopes").
        // @scope (.a) { @scope (.b) { span { green } } } applies to a span
        // inside .a > .b, but not to a .b outside .a.
        let outerRoot = TestElement(typeName: "div", classes: ["a"])
        let innerRoot = TestElement(typeName: "div", classes: ["b"])
        let span = TestElement(typeName: "span")
        innerRoot.add(span)
        outerRoot.add(innerRoot)
        // A .b outside the .a scope.
        let outsideRoot = TestElement(typeName: "div", classes: ["b"])
        let outsideSpan = TestElement(typeName: "span")
        outsideRoot.add(outsideSpan)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { @scope (.b) { span { background-color: green; } } }
            """)
        let inside = cascadeForElement(rules, element: span)
        XCTAssertEqual(inside["background-color"], "rgb(0, 128, 0)")
        let outside = cascadeForElement(rules, element: outsideSpan)
        XCTAssertNil(outside["background-color"],
                     "a .b outside the .a scope must not match the inner scope")
    }

    func testScopeEndExcludesTheScopeEndElement() {
        // The scope ends at the scope-end element: @scope (.a) to (.b) applies
        // to elements between .a and .b, but NOT to .b itself or below it
        // (scope-evaluation: "The scoping limit is not in scope").
        let root = TestElement(typeName: "div", classes: ["a"])
        let mid = TestElement(typeName: "div")
        let limit = TestElement(typeName: "div", classes: ["b"])
        let below = TestElement(typeName: "div")
        mid.add(limit)
        limit.add(below)
        root.add(mid)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) to (.b) { * { background-color: green; } }
            """)
        let between = cascadeForElement(rules, element: mid)
        XCTAssertEqual(between["background-color"], "rgb(0, 128, 0)",
                       "an element between .a and .b is in scope")
        let atLimit = cascadeForElement(rules, element: limit)
        XCTAssertNil(atLimit["background-color"],
                     "the scope-end element .b is not in scope")
        let belowLimit = cascadeForElement(rules, element: below)
        XCTAssertNil(belowLimit["background-color"],
                     "an element below the scope-end is not in scope")
    }

    func testScopeEndScopeExcludesEverything() {
        // @scope (.a) to (:scope): the scope-end is the scope root itself, so
        // nothing is in scope (scope-evaluation: "Scope with no elements").
        let root = TestElement(typeName: "div", classes: ["a"])
        let child = TestElement(typeName: "div")
        root.add(child)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) to (:scope) { * { background-color: green; } }
            """)
        let rootResult = cascadeForElement(rules, element: root)
        XCTAssertNil(rootResult["background-color"])
        let childResult = cascadeForElement(rules, element: child)
        XCTAssertNil(childResult["background-color"])
    }

    func testScopeEndScopeExcludesEverythingWhenRootHasAncestors() {
        // The same, but the scope root has ancestors (the WPT harness tree:
        // main > div#above > div.a > ...). The scope-end :scope must still
        // match the scope root, so nothing is in scope. A :scope that falls
        // back to "an element with no parent" would miss the root here and
        // wrongly apply the rule.
        let grandparent = TestElement(typeName: "div")
        let above = TestElement(typeName: "div", identifier: "above")
        let root = TestElement(typeName: "div", classes: ["a"])
        let child = TestElement(typeName: "div")
        grandparent.add(above)
        above.add(root)
        root.add(child)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) to (:scope) { * { background-color: green; } }
            """)
        let rootResult = cascadeForElement(rules, element: root)
        XCTAssertNil(rootResult["background-color"],
                     "the scope root is the scope-end, so it is not in scope")
        let childResult = cascadeForElement(rules, element: child)
        XCTAssertNil(childResult["background-color"],
                     "nothing below the scope root is in scope")
    }

    func testNestedScopeWithScopeEnd() {
        // A nested scope whose inner scope has a scope-end
        // (scope-evaluation: "Nested scopes, with to-selector"):
        // @scope (.a) { @scope (.b) to (.c) { span { green } } } applies to a
        // span inside .a > .b but not past the inner scope-end .c, and not
        // outside the outer .a scope.
        let outerRoot = TestElement(typeName: "div", classes: ["a"])
        let innerRoot = TestElement(typeName: "div", classes: ["b"])
        let span = TestElement(typeName: "span")
        innerRoot.add(span)
        outerRoot.add(innerRoot)
        // A .c inside the .b scope: a span below it is past the scope-end.
        let limit = TestElement(typeName: "div", classes: ["c"])
        let limitSpan = TestElement(typeName: "span")
        limit.add(limitSpan)
        innerRoot.add(limit)
        // A .b outside the .a scope.
        let outsideRoot = TestElement(typeName: "div", classes: ["b"])
        let outsideSpan = TestElement(typeName: "span")
        outsideRoot.add(outsideSpan)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { @scope (.b) to (.c) { span { background-color: green; } } }
            """)
        let inside = cascadeForElement(rules, element: span)
        XCTAssertEqual(inside["background-color"], "rgb(0, 128, 0)",
                       "a span inside .a > .b is in both scopes")
        let pastLimit = cascadeForElement(rules, element: limitSpan)
        XCTAssertNil(pastLimit["background-color"],
                     "a span below the inner scope-end .c is not in scope")
        let outside = cascadeForElement(rules, element: outsideSpan)
        XCTAssertNil(outside["background-color"],
                     "a .b outside the .a scope is not in scope")
    }

    func testLeadingCombinatorInsideScopeIsRelativeToTheScopeRoot() {
        // A relative selector (a leading combinator) inside @scope is
        // relative to the scope root (scope-evaluation: "Relative selector
        // inside @scope"): @scope (.a) { > span { green } } applies to a span
        // that is a DIRECT child of the .a scope root, but not to a span
        // deeper inside, and not to a span outside the scope.
        let root = TestElement(typeName: "div", classes: ["a"])
        let directChild = TestElement(typeName: "span")
        root.add(directChild)
        let deeper = TestElement(typeName: "div")
        let deepSpan = TestElement(typeName: "span")
        deeper.add(deepSpan)
        root.add(deeper)
        let outside = TestElement(typeName: "span")
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { > span { background-color: green; } }
            """)
        let child = cascadeForElement(rules, element: directChild)
        XCTAssertEqual(child["background-color"], "rgb(0, 128, 0)",
                       "a span that is a direct child of the scope root matches")
        let deep = cascadeForElement(rules, element: deepSpan)
        XCTAssertNil(deep["background-color"],
                     "a span deeper than a direct child does not match > span")
        let out = cascadeForElement(rules, element: outside)
        XCTAssertNil(out["background-color"],
                     "a span outside the scope does not match")
    }

    func testScopePseudoInRuleInsideScopeMatchesTheScopeRoot() {
        // :scope in a rule selector inside @scope matches the scope root
        // (scope-evaluation: "Single scope, :scope pseudo in main selector"):
        // @scope (.a) { :scope > span { green } } applies to a span that is a
        // direct child of the .a scope root (:scope is the root).
        let root = TestElement(typeName: "div", classes: ["a"])
        let directChild = TestElement(typeName: "span")
        root.add(directChild)
        let deeper = TestElement(typeName: "div")
        let deepSpan = TestElement(typeName: "span")
        deeper.add(deepSpan)
        root.add(deeper)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { :scope > span { background-color: green; } }
            """)
        let child = cascadeForElement(rules, element: directChild)
        XCTAssertEqual(child["background-color"], "rgb(0, 128, 0)",
                       ":scope > span matches a direct child of the scope root")
        let deep = cascadeForElement(rules, element: deepSpan)
        XCTAssertNil(deep["background-color"],
                     ":scope > span does not match a deeper span")
    }

    func testScopePseudoInScopeEndSelector() {
        // :scope in the scope-end selector (scope-evaluation: "Single scope,
        // :scope pseudo in to-selector"): @scope (.a) to (:scope > .b) ends the
        // scope at a .b that is a DIRECT child of the .a root. A span inside
        // such a .b is past the scope-end (not green); a span inside a .b that
        // is NOT a direct child of the root is still in scope (green).
        let root = TestElement(typeName: "div", classes: ["a"])
        // .a > .b (a direct child): the scope ends here.
        let directB = TestElement(typeName: "div", classes: ["b"])
        let directBSpan = TestElement(typeName: "span")
        directB.add(directBSpan)
        root.add(directB)
        // .a > .c > .b (NOT a direct child of the root): the scope does not
        // end here.
        let c = TestElement(typeName: "div", classes: ["c"])
        let innerB = TestElement(typeName: "div", classes: ["b"])
        let innerBSpan = TestElement(typeName: "span")
        innerB.add(innerBSpan)
        c.add(innerB)
        root.add(c)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) to (:scope > .b) { span { background-color: green; } }
            """)
        let pastEnd = cascadeForElement(rules, element: directBSpan)
        XCTAssertNil(pastEnd["background-color"],
                     "a span inside a .b that is a direct child of the root is past the scope-end")
        let inScope = cascadeForElement(rules, element: innerBSpan)
        XCTAssertEqual(inScope["background-color"], "rgb(0, 128, 0)",
                     "a span inside a .b that is not a direct child of the root is in scope")
    }

    func testMultipleScopesFromOneScopeRuleElementInAnyScope() {
        // A single @scope (.a) rule over a tree with two .a elements creates a
        // scope per match, and an element is in scope if inside ANY of them
        // (scope-evaluation: "Multiple scopes from same @scope-rule, only one
        // limited"). div.a > div > div.a > div.b > div.c with
        // @scope (.a) to (:scope > .b) { .c { green } }: the inner .a's scope
        // ends at its direct-child .b (so .c is past it), but the OUTER .a's
        // scope is not limited (its :scope > .b has no match — the .b is a
        // child of the inner .a), so .c is in the outer scope and green.
        let outerA = TestElement(typeName: "div", classes: ["a"])
        let mid = TestElement(typeName: "div")
        let innerA = TestElement(typeName: "div", classes: ["a"])
        let b = TestElement(typeName: "div", classes: ["b"])
        let c = TestElement(typeName: "div", classes: ["c"])
        outerA.add(mid)
        mid.add(innerA)
        innerA.add(b)
        b.add(c)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) to (:scope > .b) { .c { background-color: green; } }
            """)
        let result = cascadeForElement(rules, element: c)
        XCTAssertEqual(result["background-color"], "rgb(0, 128, 0)",
                       ".c is in the outer (unlimited) scope")
    }

    func testInnerScopeWithScopeInFromSelector() {
        // An inner @scope whose from-selector uses :scope (scope-evaluation:
        // "Inner @scope with :scope in from-selector"): @scope (.a) {
        // @scope (:scope > .b) { span { green } } } — the inner scope's root
        // is a .b that is a direct child of the OUTER scope root .a.
        let outerA = TestElement(typeName: "div", classes: ["a"])
        let innerB = TestElement(typeName: "div", classes: ["b"])
        let span = TestElement(typeName: "span")
        innerB.add(span)
        outerA.add(innerB)
        // A .b deeper inside (not a direct child of the outer .a).
        let midDiv = TestElement(typeName: "div")
        let deepB = TestElement(typeName: "div", classes: ["b"])
        let deepSpan = TestElement(typeName: "span")
        deepB.add(deepSpan)
        midDiv.add(deepB)
        outerA.add(midDiv)
        let rules = Parser.parseStyleSheet("""
            @scope (.a) { @scope (:scope > .b) { span { background-color: green; } } }
            """)
        let inside = cascadeForElement(rules, element: span)
        XCTAssertEqual(inside["background-color"], "rgb(0, 128, 0)",
                       "a span inside a .b that is a direct child of the outer root is green")
        let deep = cascadeForElement(rules, element: deepSpan)
        XCTAssertNil(deep["background-color"],
                     "a span inside a .b that is not a direct child of the outer root is not green")
    }
    func testRelativeSelectorInsideScopeBeatsLowerSpecificityRule() {
        // A relative selector (leading combinator) inside @scope has the
        // specificity of its absolute form (:scope > span, CSS Scoping 1
        // section scope-at-rule; scope-evaluation: "Relative selector inside
        // @scope"). The file's base black rule (`span { background-color:
        // black; }`, specificity 0-0-1) must NOT beat the scoped green rule:
        // the relative selector's specificity counts the type selector, so
        // green wins. A nil specificity (an unparsed leading combinator)
        // would sort the declaration below every selector and lose the
        // cascade.
        let root = TestElement(typeName: "div", classes: ["a"])
        let span = TestElement(typeName: "span")
        root.add(span)
        let rules = Parser.parseStyleSheet("""
            span { background-color: black; }
            @scope (.a) { > span { background-color: green; } }
            """)
        let result = cascadeForElement(rules, element: span)
        XCTAssertEqual(result["background-color"], "rgb(0, 128, 0)",
                       "the scoped relative selector wins on specificity")
    }
}
