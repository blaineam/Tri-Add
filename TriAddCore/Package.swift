// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TriAddCore",
    defaultLocalization: "en",
    // macOS included so `swift test` runs the pure engine on the Mac, like
    // RidgeshotCore. iOS/watchOS are the real runtime targets.
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [
        .library(name: "TriAddCore", targets: ["TriAddCore"])
    ],
    targets: [
        .target(
            name: "TriAddCore",
            path: "Sources/TriAddCore",
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "TriAddCoreTests",
            dependencies: ["TriAddCore"],
            path: "Tests/TriAddCoreTests"
        )
    ]
)
