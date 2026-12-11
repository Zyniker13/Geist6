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
                      "SOURCE.md", "expected-failures.txt"]
        )
    ]
)