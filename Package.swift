// swift-tools-version: 6.4

import PackageDescription

// Every target compiles in the Swift 6 language mode (complete strict concurrency) with these
// upcoming features, so the public API stays explicit about existentials and re-exported imports.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "core-effect-swift",
    // The runtime needs `Synchronization.Mutex` and `TaskExecutor`, which first ship in these
    // releases; `mise run build:platforms` proves every floor still compiles. Linux has no floor to
    // declare; CI's `linux` job tests it.
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .tvOS(.v18),
        .visionOS(.v2),
        .watchOS(.v11),
    ],
    products: [
        .library(name: "CoreEffect", targets: ["CoreEffect"])
    ],
    targets: [
        .target(name: "CoreEffect", swiftSettings: swiftSettings),
        .testTarget(
            name: "CoreEffectTests",
            dependencies: ["CoreEffect"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ConformanceTests",
            dependencies: ["CoreEffect"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
