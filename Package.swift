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
    // The deployment floors Xcode 27 recommends (each SDK's `RecommendedDeploymentTarget`). Raise
    // one only when the library adopts an API that needs it; `mise run build:platforms` proves
    // every floor still compiles. Linux has no floor to declare; CI's `linux` job tests it.
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .tvOS(.v17),
        .visionOS(.v2),
        .watchOS(.v10),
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
    ],
    swiftLanguageModes: [.v6]
)
