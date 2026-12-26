import XCTest
@testable import CSS

/// M7 media-query evaluation tests (MQ4 §4-§5, §10-§12): a parsed media query
/// list is matched against a MediaEnvironment. One test per feature family,
/// plus the range syntax and the not/and/or/comma logic. These are unit tests
/// against a MediaEnvironment value — the vendored WPT evaluation fixtures are
/// reftest-style (a real viewport) and are not extractable.
final class MediaQueryMatchTests: XCTestCase {

    // MARK: - The media type and the query list

    func testMediaTypeAndList() {
        let screen = MediaEnvironment(mediaType: "screen")
        let print = MediaEnvironment(mediaType: "print")
        // A matching media type.
        XCTAssertTrue(mediaQueryMatches("screen", environment: screen))
        XCTAssertFalse(mediaQueryMatches("screen", environment: print))
        XCTAssertTrue(mediaQueryMatches("print", environment: print))
        // `all` matches any type.
        XCTAssertTrue(mediaQueryMatches("all", environment: screen))
        // A comma-separated list matches when any query matches (OR).
        XCTAssertTrue(mediaQueryMatches("print, screen", environment: screen))
        XCTAssertTrue(mediaQueryMatches("print, screen", environment: print))
        XCTAssertFalse(mediaQueryMatches("print, tty", environment: screen))
        // `or` separates queries like a comma.
        XCTAssertTrue(mediaQueryMatches("print or screen", environment: screen))
        // An empty or unparseable list matches nothing.
        XCTAssertFalse(mediaQueryMatches("", environment: screen))
        XCTAssertFalse(mediaQueryMatches("   ", environment: screen))
    }

    // MARK: - not / and / comma logic

    func testNotAndCommaLogic() {
        let env = MediaEnvironment(mediaType: "screen")
        // `not` negates the whole query.
        XCTAssertTrue(mediaQueryMatches("not print", environment: env))
        XCTAssertFalse(mediaQueryMatches("not screen", environment: env))
        // `and` joins the type to a feature: both must hold.
        XCTAssertTrue(mediaQueryMatches("screen and (color)", environment: env))
        XCTAssertFalse(mediaQueryMatches(
            "screen and (min-width: 2000px)", environment: env))
        XCTAssertTrue(mediaQueryMatches(
            "screen and (min-width: 800px)", environment: env))
    }

    // MARK: - width / height

    func testWidthAndHeight() {
        let env = MediaEnvironment(width: 800, height: 600)
        XCTAssertTrue(mediaQueryMatches("(min-width: 800px)", environment: env))
        XCTAssertTrue(mediaQueryMatches("(max-width: 800px)", environment: env))
        XCTAssertFalse(mediaQueryMatches("(min-width: 801px)", environment: env))
        XCTAssertFalse(mediaQueryMatches("(max-width: 799px)", environment: env))
        // The range syntax.
        XCTAssertTrue(mediaQueryMatches("(width >= 800px)", environment: env))
        XCTAssertFalse(mediaQueryMatches("(width > 800px)", environment: env))
        XCTAssertTrue(mediaQueryMatches("(width > 799px)", environment: env))
        XCTAssertTrue(mediaQueryMatches("(width < 801px)", environment: env))
        XCTAssertTrue(mediaQueryMatches("(height >= 600px)", environment: env))
        // A percentage resolves against the environment's own dimension: 60%
        // of 800px is 480px, and 800 >= 480 matches; 90% of 800px is 720px,
        // and 800 >= 720 matches, but 100% is 800px (800 >= 800 matches) and
        // a value above the width (min-width: 1000px) does not.
        XCTAssertTrue(mediaQueryMatches("(min-width: 50%)", environment: env))
        XCTAssertTrue(mediaQueryMatches("(min-width: 60%)", environment: env))
        XCTAssertFalse(mediaQueryMatches("(min-width: 1000px)", environment: env))
        // em/rem resolve against the environment's font size: 50em at 16px is
        // 800px (matches), 51em is 816px (does not).
        XCTAssertTrue(mediaQueryMatches("(min-width: 50em)",
                                        environment: env))
        XCTAssertFalse(mediaQueryMatches("(min-width: 51em)",
                                         environment: env))
        // At a 10px font size, 80em is 800px and matches.
        let smallFont = MediaEnvironment(width: 800, height: 600, fontSize: 10)
        XCTAssertTrue(mediaQueryMatches("(min-width: 80em)",
                                        environment: smallFont))
        XCTAssertFalse(mediaQueryMatches("(min-width: 81em)",
                                         environment: smallFont))
    }

    // MARK: - aspect-ratio

    func testAspectRatio() {
        let env = MediaEnvironment(width: 800, height: 600)  // 4/3
        XCTAssertTrue(mediaQueryMatches("(min-aspect-ratio: 4/3)",
                                        environment: env))
        XCTAssertTrue(mediaQueryMatches("(max-aspect-ratio: 4/3)",
                                        environment: env))
        XCTAssertFalse(mediaQueryMatches("(min-aspect-ratio: 16/9)",
                                         environment: env))
        XCTAssertTrue(mediaQueryMatches("(aspect-ratio >= 4/3)",
                                        environment: env))
        // A bare number is the ratio.
        XCTAssertTrue(mediaQueryMatches("(min-aspect-ratio: 1.3333333)",
                                        environment: env))
    }

    // MARK: - resolution

    func testResolution() {
        let env = MediaEnvironment(resolution: 2)
        XCTAssertTrue(mediaQueryMatches("(min-resolution: 2dppx)",
                                        environment: env))
        XCTAssertTrue(mediaQueryMatches("(min-resolution: 2x)",
                                        environment: env))
        XCTAssertFalse(mediaQueryMatches("(min-resolution: 3dppx)",
                                         environment: env))
        XCTAssertTrue(mediaQueryMatches("(resolution >= 2dppx)",
                                        environment: env))
        // dpi resolves to dppx (192dpi = 2dppx).
        XCTAssertTrue(mediaQueryMatches("(min-resolution: 192dpi)",
                                        environment: env))
    }

    // MARK: - orientation

    func testOrientation() {
        let landscape = MediaEnvironment(width: 800, height: 600)
        let portrait = MediaEnvironment(width: 600, height: 800)
        XCTAssertTrue(mediaQueryMatches("(orientation: landscape)",
                                        environment: landscape))
        XCTAssertFalse(mediaQueryMatches("(orientation: portrait)",
                                         environment: landscape))
        XCTAssertTrue(mediaQueryMatches("(orientation: portrait)",
                                        environment: portrait))
        XCTAssertFalse(mediaQueryMatches("(orientation: landscape)",
                                         environment: portrait))
    }

    // MARK: - color / hover / pointer (boolean features)

    func testBooleanFeatures() {
        let colorEnv = MediaEnvironment(color: true)
        let noColorEnv = MediaEnvironment(color: false)
        XCTAssertTrue(mediaQueryMatches("(color)", environment: colorEnv))
        XCTAssertFalse(mediaQueryMatches("(color)", environment: noColorEnv))
        XCTAssertTrue(mediaQueryMatches("(hover)",
                                        environment: MediaEnvironment(hover: "hover")))
        XCTAssertFalse(mediaQueryMatches("(hover)",
                                         environment: MediaEnvironment(hover: "none")))
        XCTAssertTrue(mediaQueryMatches("(pointer)",
                                        environment: MediaEnvironment(pointer: "fine")))
        XCTAssertFalse(mediaQueryMatches("(pointer)",
                                         environment: MediaEnvironment(pointer: "none")))
        // An unknown feature never matches.
        XCTAssertFalse(mediaQueryMatches("(unknown-feature)",
                                         environment: colorEnv))
    }

    // MARK: - prefers-*

    func testPrefersColorScheme() {
        let dark = MediaEnvironment(prefersColorScheme: "dark")
        let light = MediaEnvironment(prefersColorScheme: "light")
        XCTAssertTrue(mediaQueryMatches("(prefers-color-scheme: dark)",
                                        environment: dark))
        XCTAssertFalse(mediaQueryMatches("(prefers-color-scheme: light)",
                                         environment: dark))
        XCTAssertTrue(mediaQueryMatches("(prefers-color-scheme: light)",
                                        environment: light))
    }

    func testPrefersReducedMotion() {
        let reduce = MediaEnvironment(prefersReducedMotion: "reduce")
        let noPreference = MediaEnvironment(prefersReducedMotion: "no-preference")
        XCTAssertTrue(mediaQueryMatches("(prefers-reduced-motion: reduce)",
                                        environment: reduce))
        XCTAssertFalse(mediaQueryMatches("(prefers-reduced-motion: reduce)",
                                         environment: noPreference))
        XCTAssertTrue(mediaQueryMatches("(prefers-reduced-motion: no-preference)",
                                        environment: noPreference))
    }

    func testPrefersContrast() {
        let more = MediaEnvironment(prefersContrast: "more")
        XCTAssertTrue(mediaQueryMatches("(prefers-contrast: more)",
                                        environment: more))
        XCTAssertFalse(mediaQueryMatches("(prefers-contrast: less)",
                                         environment: more))
        // The legacy "higher" normalizes to "more".
        XCTAssertTrue(mediaQueryMatches("(prefers-contrast: higher)",
                                        environment: more))
    }

    func testPrefersReducedTransparencyAndData() {
        let reduce = MediaEnvironment(prefersReducedTransparency: "reduce",
                                      prefersReducedData: "reduce")
        XCTAssertTrue(mediaQueryMatches("(prefers-reduced-transparency: reduce)",
                                        environment: reduce))
        XCTAssertTrue(mediaQueryMatches("(prefers-reduced-data: reduce)",
                                        environment: reduce))
        let none = MediaEnvironment()
        XCTAssertFalse(mediaQueryMatches("(prefers-reduced-data: reduce)",
                                         environment: none))
    }

    // MARK: - scan / display-mode

    func testScanAndDisplayMode() {
        XCTAssertTrue(mediaQueryMatches("(scan: progressive)",
                                        environment: MediaEnvironment(scan: "progressive")))
        XCTAssertFalse(mediaQueryMatches("(scan: interlace)",
                                         environment: MediaEnvironment(scan: "progressive")))
        XCTAssertTrue(mediaQueryMatches("(display-mode: standalone)",
                                        environment: MediaEnvironment(displayMode: "standalone")))
        XCTAssertFalse(mediaQueryMatches("(display-mode: browser)",
                                         environment: MediaEnvironment(displayMode: "standalone")))
    }
}
