// swift-tools-version: 6.4

import CompilerPluginSupport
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
        .library(name: "CoreEffect", targets: ["CoreEffect"]),
        .library(name: "CoreEffectTesting", targets: ["CoreEffectTesting"]),
        .library(name: "Effect", targets: ["Effect"]),
        .library(name: "EffectTesting", targets: ["EffectTesting"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", from: "604.0.0")
    ],
    targets: [
        .target(name: "CoreEffect", swiftSettings: swiftSettings),
        .target(
            name: "Effect",
            dependencies: ["CoreEffect", "EffectMacros"],
            swiftSettings: swiftSettings
        ),
        .macro(
            name: "EffectMacros",
            dependencies: [
                .product(name: "SwiftBasicFormat", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftDiagnostics", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
            ],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "CoreEffectTesting",
            dependencies: ["CoreEffect"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "EffectTesting",
            dependencies: ["Effect", "CoreEffectTesting"],
            swiftSettings: swiftSettings
        ),
        // CS-0001's gate-5 measurements; `mise run bench` runs them in release.
        .executableTarget(
            name: "EffectBenchmarks",
            dependencies: ["CoreEffect", "Effect"],
            path: "Benchmarks/EffectBenchmarks",
            swiftSettings: swiftSettings
        ),
        // CS-0001's preview: an outside consumer's program, `swift run CartDemo`. The shop's
        // services and effects live in a library so the companion tests can run them too. They
        // build in plain Swift 6 mode, without the upcoming features above, as a dependent's
        // code usually does: under `ExistentialAny`, `#yield(CartStore.self)` would have to be
        // spelled `#yield((any CartStore).self)`.
        .target(
            name: "CartDemoKit",
            dependencies: ["Effect"],
            path: "Examples/CartDemo/CartDemoKit"
        ),
        .executableTarget(
            name: "CartDemo",
            dependencies: ["CartDemoKit", "Effect"],
            path: "Examples/CartDemo/CartDemo"
        ),
        .testTarget(
            name: "CartDemoTests",
            dependencies: ["CartDemoKit", "Effect", "EffectTesting"],
            path: "Examples/CartDemo/Tests"
        ),
        // The guides' worked examples, verbatim, in the same plain Swift 6 mode as the preview.
        .testTarget(name: "GuideTests", dependencies: ["Effect", "EffectTesting"]),
        .testTarget(
            name: "CoreEffectTests",
            dependencies: ["CoreEffect", "CoreEffectTesting"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "CoreEffectTestingTests",
            dependencies: ["CoreEffect", "CoreEffectTesting"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ConformanceTests",
            dependencies: ["CoreEffect", "CoreEffectTesting"],
            resources: [.copy("Fixtures")],
            swiftSettings: swiftSettings
        ),
        .testTarget(name: "CompileFailTests", swiftSettings: swiftSettings),
        .testTarget(
            name: "EffectTests",
            dependencies: ["Effect", "CoreEffect", "EffectTesting"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "EffectTestingTests",
            dependencies: ["Effect", "EffectTesting"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "EffectMacrosTests",
            dependencies: [
                "Effect",
                "EffectMacros",
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacroExpansion", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacrosGenericTestSupport", package: "swift-syntax"),
            ],
            swiftSettings: swiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
