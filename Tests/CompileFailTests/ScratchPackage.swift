import Foundation

/// A package that depends on this repository by path, which the compile-fail tests build one
/// snippet at a time.
///
/// It lives in one directory under the system's temporary directory, shared by every test and
/// every run, so its dependencies build once and each snippet recompiles only its own target.
struct ScratchPackage {
    /// The result of building a snippet.
    struct Build {
        let succeeded: Bool
        let output: String
    }

    let directory: URL

    init() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let name = "core-effect-swift-compile-fail-\(Self.stableHash(repository.path))"
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let sources = directory.appendingPathComponent("Sources/Snippet")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try write(Self.manifest(repository: repository), to: "Package.swift")
        let resolved = repository.appendingPathComponent("Package.resolved")
        if let pins = try? String(contentsOf: resolved, encoding: .utf8) {
            try write(pins, to: "Package.resolved")
        }
        try write(Snippets.prelude, to: "Sources/Snippet/Prelude.swift")
    }

    /// Builds the snippet `source` beside the prelude.
    func build(_ source: String) throws -> Build {
        try write("import Effect\n\n" + source, to: "Sources/Snippet/Snippet.swift")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [
            "swift", "build", "--package-path", directory.path,
            "--scratch-path", directory.appendingPathComponent(".build").path,
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Build(
            succeeded: process.terminationStatus == 0,
            output: String(decoding: output, as: UTF8.self)
        )
    }

    /// Writes `contents` to `path` in the package unless the file already holds them, so an
    /// unchanged manifest does not make SwiftPM resolve again.
    private func write(_ contents: String, to path: String) throws {
        let file = directory.appendingPathComponent(path)
        if (try? String(contentsOf: file, encoding: .utf8)) == contents { return }
        try contents.write(to: file, atomically: true, encoding: .utf8)
    }

    /// A hash of `text` that, unlike `hashValue`, is the same in every run.
    private static func stableHash(_ text: String) -> String {
        let hash = text.utf8.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1) }
        return String(hash, radix: 16)
    }

    private static func manifest(repository: URL) -> String {
        """
        // swift-tools-version: 6.4
        import PackageDescription

        let package = Package(
            name: "Snippet",
            platforms: [.macOS(.v15)],
            dependencies: [.package(path: "\(repository.path)")],
            targets: [
                .target(
                    name: "Snippet",
                    dependencies: [.product(name: "Effect", package: "\(repository.lastPathComponent)")],
                    swiftSettings: [
                        .enableUpcomingFeature("ExistentialAny"),
                        .enableUpcomingFeature("InternalImportsByDefault"),
                        .enableUpcomingFeature("MemberImportVisibility"),
                    ]
                )
            ],
            swiftLanguageModes: [.v6]
        )

        """
    }
}
