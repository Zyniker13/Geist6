// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "CSS",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .library(name: "CSS", targets: ["CSS"])
    ],
    targets: [
        .target(
            name: "CSS",
            dependencies: [],
            path: "Sources/CSS"
        ),
        .testTarget(
            name: "CSSConformanceTests",
            dependencies: ["CSS"],
            path: "Tests/Conformance",
            exclude: ["wpt", "css-parsing-tests", "fixtures",
                      "SOURCE.md", "expected-failures.txt",
                      "TokenizerOracleTests.swift",
                      "TokenizerProbeTests.swift",
                      "TokenizerDebugTests.swift",
                      "TokenizerURLProbeTests.swift",
                      "TokenizerURLTraceTests.swift",
                      "TokenizerUnicodeRangeTraceTests.swift",
                      "TokenizerEscapeTraceTests.swift",
                      "TokenizerURLStringTraceTests.swift",
                      "TokenizerBlockTraceTests.swift",
                      "TokenizerFunctionTraceTests.swift",
                      "TokenizerAlgorithmTests.swift",
                      "TokenizerAlgorithmTraceTests.swift",
                      "TokenizerPreprocessTraceTests.swift"]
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
        )
    ]
)