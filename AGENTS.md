# CoreEffect for Swift

Use Workbench for process decisions the human leaves open. Their explicit instructions in this conversation take precedence over all Workbench guidance, including the setup steps below.

Workbench loads from `.workbench`, a gitignored link that `mise install` restores: when `.workbench` is missing or dangling, the harness loads no Workbench content and tasks that call `workbench` fail, so run `mise install`.

This file holds only what is true of this project. The process itself comes from the Workbench package.

## Purpose and layout

`core-effect-swift` is the Swift-first projection of Effect 4: the `CoreEffect` runtime that CoreScript's Swift back end compiles against, and the typed Swift API over it. Dependents add it with SwiftPM from this repository's `v<version>` tags; there is no other distribution.

CoreScript proposals that change this package live in [`corescript/evolution`](https://github.com/corescript/evolution), not in `proposals/` here: this repository implements them, the way Swift's repository implements Swift Evolution proposals. The current one is [CS-0001](https://github.com/corescript/evolution/pull/5) (`proposals/0001-swift-effect-projection.md` on its branch). Its Deviation Ledger records every intended difference from upstream Effect; a new difference is agreed with the owner and ledgered there before code depends on it.

| Path                                        | What it is                                                                                                                                                                                                      |
| ------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Package.swift`                             | The package manifest: Swift 6 language mode, platform floors, the products. It must stay at the repository root, because SwiftPM resolves a Git dependency only from a root manifest.                           |
| `Sources/CoreEffect/`                       | The erased runtime and CoreScript's compile target. Every `public` declaration is API that dependents can rely on.                                                                                              |
| `Tests/CoreEffectTests/`                    | Its Swift Testing suite, run on macOS and, in CI, on Linux.                                                                                                                                                     |
| `Consumer/`                                 | A separate package that depends on the library by URL and version, exactly as a dependent would. It is a verification fixture, not a product.                                                                   |
| `tools/`                                    | Project Swift scripts. Mise puts this directory on `PATH`, so `tools/swift-<name>` runs by that name. Never call one as `swift <name>`: the Swift.org driver on Linux looks for subcommands only beside itself. |
| `.agents/skills/`                           | Swift skills for API design, package structure, testing, concurrency, and declaration layout.                                                                                                                   |
| `knope.toml`, `CHANGELOG.md`, `.changeset/` | Releases: Knope turns change files into the changelog, the version in `README.md` and `Consumer/Package.swift`, and the `v<version>` tag.                                                                       |

## Commands

| Command                                        | Does                                                                                                                                                                    |
| ---------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `mise run build` (`b`)                         | `swift build` for this machine, warnings as errors.                                                                                                                     |
| `mise run test` (`t`)                          | The library's Swift Testing suite, warnings as errors.                                                                                                                  |
| `mise run test:consumer`                       | `swift-verify-consumer`: tags a snapshot of the working tree `v<version>`, then builds and tests `Consumer/` against it through SwiftPM with testable imports disabled. |
| `mise run build:platforms`                     | Builds the library for iOS, tvOS, visionOS, and watchOS devices at the declared floors.                                                                                 |
| `mise run docs`                                | Builds the DocC archive from documentation comments; a broken symbol link fails.                                                                                        |
| `mise run release:prepare`, `mise run release` | Knope's release pull request and GitHub release. CI runs them with `GITHUB_TOKEN`; never run them locally.                                                              |

`mise run check` depends on `test`, `test:consumer`, `build:platforms`, and `docs`, then runs `hk check --all` (swift-format, dprint, actionlint, whitespace) and `mise run validate`. CI's `linux` job runs `test` and `test:consumer` on Linux in the official `swift:6.4.2-resolute` image, installing nothing from `mise.toml`; README's "Development" section has the Docker command that runs the same checks locally.

## Platform rules and preview

- `swift`, `swift format`, and `xcodebuild` come from the selected Xcode 27 (`xcode-select -p`) on macOS; the `linux` jobs in `ci.yml` and `release.yml` use the Swift.org toolchain of the `swift:6.4.2-resolute` image. `mise.toml` disables any Mise-managed `swift` so a Swift.org toolchain never shadows Xcode's on macOS. No platform tool is pinned in Mise.
- Swift 6 language mode with complete strict concurrency, plus the `ExistentialAny`, `InternalImportsByDefault`, and `MemberImportVisibility` upcoming features. Do not add `@preconcurrency`, `nonisolated(unsafe)`, or `@unchecked Sendable` to silence a diagnostic; fix the isolation. The one deliberate `@unchecked Sendable` is `CoreEffect.Box`, which CS-0001 specifies: compiled CoreScript values stay in the isolation domain that created them.
- Every `public` declaration has a documentation comment that starts with a one-line summary; swift-format's `AllPublicDeclarationsHaveDocumentation` and `ValidateDocumentationComments` rules enforce it, and `mise run docs` resolves every symbol link.
- The public API is the contract. A change that removes or changes the meaning of a `public` declaration is a `major` change file. Exercise new API from `Consumer/` with plain `import CoreEffect`; never reach for `@testable` there.
- Raise a platform floor in `Package.swift` only when the library adopts an API that needs it, and say so in the change file. `mise run build:platforms` proves each floor compiles.
- The library supports iOS, macOS, tvOS, visionOS, watchOS, and Linux. `Sources/` imports only the Swift standard library; keep it that way unless the library needs more. Foundation exists on Linux, but Apple-only modules (`Darwin`, `os`, `Combine`, `SwiftUI`, …) need an `#if canImport(…)` guard and a Linux path, which the `linux` job proves.
- To drop a platform the library will not support, remove its proof and its claim together: for iOS, tvOS, visionOS, or watchOS, its `platforms:` entry, its `build:platforms` line, and its name in `README.md` and here; for Linux, the `linux` jobs in `ci.yml` and `release.yml` and the README's Linux sentence and Docker command. SwiftPM cannot exclude a platform, so a dependent can still try to build for a dropped one; it is simply untested and unclaimed.
- Tests run on macOS and, in CI, on Linux; iOS, tvOS, visionOS, and watchOS are build-only. A reviewer previews a change by running `mise run check` and reading the `Consumer/` tests, which show the API as a dependent sees it.
- This repository is public and licensed under MIT: `LICENSE` at the root and `## License` in `README.md` reading `MIT. See [LICENSE](LICENSE).` (SwiftPM has no license field.) The License job in `.github/workflows/workbench.yml` fails a pull request that gets either side wrong. Never add a second license.
