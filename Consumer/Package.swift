// swift-tools-version: 6.4

import PackageDescription

// An external consumer of the library, written exactly as a dependent package would write it.
// `mise run test:consumer` (tools/swift-verify-consumer) tags a snapshot of the working tree with
// the version below, mirrors this URL to that local repository, and runs `swift test` here.
// Knope keeps the version below equal to the latest release; see `knope.toml`.
let package = Package(
    name: "core-effect-swift-consumer",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/corescript/core-effect-swift.git", from: "0.0.0")
    ],
    targets: [
        .testTarget(
            name: "ConsumerTests",
            dependencies: [
                .product(name: "CoreEffect", package: "core-effect-swift"),
                .product(name: "Effect", package: "core-effect-swift"),
                .product(name: "EffectTesting", package: "core-effect-swift"),
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
