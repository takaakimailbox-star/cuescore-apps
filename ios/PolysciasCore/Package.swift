// swift-tools-version:5.9
// PolysciasCore: Foundation-only Swift logic shared by the iOS app target (compiled directly from
// Sources/PolysciasCore) and this macOS test package. It holds Swift ports of read-side CueScore
// rules (player order, Free/Pro record eligibility, history filtering, identity matching,
// Race-to options). Parity against the shipped JavaScript is proven by
// Tests/PolysciasCoreTests, which read fixtures generated from the real JS sources.
import PackageDescription

let package = Package(
    name: "PolysciasCore",
    platforms: [.macOS(.v12), .iOS(.v15)],
    products: [
        .library(name: "PolysciasCore", targets: ["PolysciasCore"])
    ],
    targets: [
        .target(name: "PolysciasCore", path: "Sources/PolysciasCore"),
        .testTarget(
            name: "PolysciasCoreTests",
            dependencies: ["PolysciasCore"],
            path: "Tests/PolysciasCoreTests"
        )
    ]
)
