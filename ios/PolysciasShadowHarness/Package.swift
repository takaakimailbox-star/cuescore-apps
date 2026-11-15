// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PolysciasShadowHarness",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "PolysciasShadowHarness", targets: ["PolysciasShadowHarness"]),
        .executable(name: "polyscias-shadow", targets: ["PolysciasShadowRunner"])
    ],
    targets: [
        .target(name: "PolysciasShadowHarness"),
        .executableTarget(name: "PolysciasShadowRunner", dependencies: ["PolysciasShadowHarness"]),
        .testTarget(name: "PolysciasShadowHarnessTests", dependencies: ["PolysciasShadowHarness"])
    ]
)
