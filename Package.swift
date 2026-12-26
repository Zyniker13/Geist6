// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "CSS",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .library(name: "CSS", targets: ["CSS"]),
        .executable(name: "css-bench", targets: ["CSSBench"])
    ],
    targets: [
        .target(
            name: "CSS",
            dependencies: [],
            path: "Sources/CSS"
        ),
        .executableTarget(
            name: "CSSBench",
            dependencies: ["CSS"],
            path: "Sources/CSSBench"
        ),
        .testTarget(
            name: "CSSConformanceTests",
            dependencies: ["CSS"],
            path: "Tests/Conformance",
            exclude: ["wpt", "css-parsing-tests", "fixtures",
                      "SOURCE.md", "expected-failures.txt",
                      "TokenizerOracleTests.swift",
                      "TokenizerAlgorithmTests.swift",
                      "ParserOracleTests.swift"]
        ),
        .testTarget(
            name: "CSSTokenizerOracleTests",
            dependencies: ["CSS"],
            path: "Tests/Conformance",
            sources: ["TokenizerOracleTests.swift",
                      "TokenizerAlgorithmTests.swift"],
            resources: [
                .copy("css-parsing-tests/component_value_list.json"),
                .copy("css-parsing-tests/one_component_value.json")
            ]
        ),
        .testTarget(
            name: "CSSParserOracleTests",
            dependencies: ["CSS"],
            path: "Tests/Conformance",
            sources: ["ParserOracleTests.swift"],
            resources: [
                .copy("css-parsing-tests/one_rule.json"),
                .copy("css-parsing-tests/one_declaration.json"),
                .copy("css-parsing-tests/rule_list.json")
            ]
        )
    ]
)