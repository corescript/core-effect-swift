# CoreEffect for Swift

The Swift-first projection of [Effect](https://effect.website) 4. `CoreEffect` is the erased fiber runtime that CoreScript's Swift back end compiles TypeScript against; the typed `Effect` API for hand-written Swift lands over it with [CS-0001](https://github.com/corescript/evolution/pull/5) in `corescript/evolution`, which specifies the projection. [`VISION.md`](VISION.md) carries the long answer.

The package supports iOS 17, macOS 14, tvOS 17, visionOS 2, and watchOS 10 or later, and Linux, and is built with Swift 6.

## Installation

Add the package to a `Package.swift` manifest:

```swift
dependencies: [
    .package(url: "https://github.com/corescript/core-effect-swift.git", from: "0.0.0")
],
```

Then add `.product(name: "CoreEffect", package: "core-effect-swift")` to the dependencies of each target that uses it, and `import CoreEffect`. In an Xcode project, choose File > Add Package Dependencies and enter the same URL.

The version above is the latest release; Knope updates it with each one.

## Usage

```swift
import CoreEffect

let erased = Box(["cart-1", "cart-2"])
let carts = try erased.unbox(as: [String].self)  // ["cart-1", "cart-2"]
try erased.unbox(as: Int.self)  // throws TypeMismatchDefect
```

`mise run docs` builds the full API reference as a DocC archive.

## Development

Requirements: macOS with Xcode 27 selected (`xcode-select -p`) and its iOS, tvOS, visionOS, and watchOS platform support installed, plus [mise](https://mise.jdx.dev), which installs everything else from `mise.toml` and `mise.lock`.

```sh
mise trust && mise install
mise run setup     # resolve packages, Beads, git hooks
mise run check     # the blocking gate CI runs
```

| Command                    | Does                                                                                             |
| -------------------------- | ------------------------------------------------------------------------------------------------ |
| `mise run test` (`t`)      | The library's Swift Testing suite.                                                               |
| `mise run test:consumer`   | Builds and tests `Consumer/`, a separate package that depends on this one through a version tag. |
| `mise run build:platforms` | Builds for iOS, tvOS, visionOS, and watchOS at their deployment floors.                          |
| `mise run docs`            | Builds the DocC archive; a broken symbol link fails.                                             |
| `mise run fmt` (`f`)       | Formats Swift, Markdown, JSON, YAML, and TOML in place.                                          |
| `mise run check` (`c`)     | All of the above, plus lint and record validation.                                               |

`mise tasks` lists the rest.

CI's `linux` job runs `mise run test` and `mise run test:consumer` in the official `swift:6.4.2-resolute` image. To run the same checks on Linux locally, use Docker (Colima shares only your home directory by default) from the repository root:

```sh
docker run --rm --volume "$PWD:/package" --workdir /package swift:6.4.2-resolute sh -ec '
    git config --global --add safe.directory /package
    swift test --scratch-path .build/linux -Xswiftc -warnings-as-errors
    PATH="$PWD/tools:$PATH" swift-verify-consumer'
```

## Layout

| Path                                               | What it is                                                                                            |
| -------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| `Package.swift`                                    | The manifest. It stays at the repository root so SwiftPM can resolve this repository as a dependency. |
| `Sources/CoreEffect/`                              | The erased runtime.                                                                                   |
| `Tests/CoreEffectTests/`                           | Its Swift Testing suite.                                                                              |
| `Consumer/`                                        | An external consumer used to verify releases.                                                         |
| `tools/`                                           | Project Swift scripts, run by name (`swift-verify-consumer`).                                         |
| `proposals/`, `decisions/`, `policies/`, `guides/` | The written record of intent and its consequences.                                                    |

## Releasing

Every pull request carries a change file (`workbench change-files create`) or a `Release-Note: none` trailer. On `main`, Knope keeps a release pull request open with the next version and changelog entry. Merging it runs `mise run check` and the Linux tests on the merged commit, then publishes a GitHub release and tags `v<version>`, which is what SwiftPM resolves. See `CHANGELOG.md` for released versions.

The first release is 0.1.0, whatever its change files say: until a release reaches the repository variable `RELEASE_VERSION` (0.1.0 when unset), the Prepare release workflow uses that variable as the next version. Set it to `1.0.0` to declare a stable release.

## License

MIT. See [LICENSE](LICENSE).
