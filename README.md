# CoreEffect for Swift

The Swift-first projection of [Effect](https://effect.website) 4, following `effect@4.1.7`. It serves two kinds of user from one runtime. Swift applications write against `Effect`: typed failures, services the compiler checks, scoped resources, structured concurrency on Swift tasks, and tests on a virtual clock. CoreScript's Swift back end compiles TypeScript against `CoreEffect`, the erased runtime beneath it. [CS-0001](https://github.com/corescript/evolution/pull/5) in `corescript/evolution` specifies the projection, and [`VISION.md`](VISION.md) explains why it exists.

The package supports iOS 18, macOS 15, tvOS 18, visionOS 2, and watchOS 11 or later, and Linux, and is built with Swift 6.

## Installation

Add the package to a `Package.swift` manifest:

```swift
dependencies: [
    .package(url: "https://github.com/corescript/core-effect-swift.git", from: "0.0.0")
],
```

Then add the products a target uses to its dependencies, such as `.product(name: "Effect", package: "core-effect-swift")`, and import them. In an Xcode project, choose File > Add Package Dependencies and enter the same URL.

| Product             | For                                                                                                                                                        |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Effect`            | Swift applications: `Effect<Success, Failure, Requirements>`, services and layers, `ManagedRuntime`, the primitives, `Schedule`, and the authoring macros. |
| `EffectTesting`     | Their tests: `TestClock`, `TestRandom`, `TestLogger`, and `runEffectTest`.                                                                                 |
| `CoreEffect`        | CoreScript's compiled code: the erased runtime, `Generator`, `FIFOExecutor`, and `Worker`.                                                                 |
| `CoreEffectTesting` | The erased test runtime that the cross-runtime conformance suite runs on.                                                                                  |

The version above is the latest release; Knope updates it with each one.

## Usage

```swift
import Effect

@Service("shop/CartStore")
protocol CartStore: Sendable {
    func find(id: String) -> Effect<Cart?, StoreError, NoRequirements>
}

@EffectFn
func loadCart(id: String) -> Effect<Cart, LoadCartError, any ProvidesCartStore> {
    let store = #yield(CartStore.self)
    let cart = #yield(store.find(id: id).mapError(LoadCartError.store))
    guard let cart else {
        throw LoadCartError.notFound(id: id)
    }
    return cart
}

let cart = try await Effect.run(loadCart(id: "42").providing(SQLiteCartStore().asLayer()))
```

`Effect.run(loadCart(id: "42"))` without the store does not compile. The [guides](guides/) explain [getting started](guides/getting-started.md), [services and layers](guides/services-and-layers.md), and [testing effects](guides/testing-effects.md). `swift run CartDemo` runs [`Examples/CartDemo`](Examples/CartDemo), a small shop written as a dependent would write it, and `mise run docs` builds the API reference as DocC archives.

## Development

Requirements: macOS with Xcode 27 selected (`xcode-select -p`) and its iOS, tvOS, visionOS, and watchOS platform support installed, plus [mise](https://mise.jdx.dev), which installs everything else from `mise.toml` and `mise.lock`.

```sh
mise trust && mise install
mise run setup     # resolve packages, Beads, git hooks
mise run check     # the blocking gate CI runs
```

| Command                    | Does                                                                                              |
| -------------------------- | ------------------------------------------------------------------------------------------------- |
| `mise run test` (`t`)      | Every Swift Testing suite: the runtime, the typed API, the macros, conformance, and compile-fail. |
| `mise run test:consumer`   | Builds and tests `Consumer/`, a separate package that depends on this one through a version tag.  |
| `mise run build:platforms` | Builds for iOS, tvOS, visionOS, and watchOS at their deployment floors.                           |
| `mise run docs`            | Builds the DocC archives; a DocC warning in this package's sources fails.                         |
| `mise run fmt` (`f`)       | Formats Swift, Markdown, JSON, YAML, and TOML in place.                                           |
| `mise run check` (`c`)     | All of the above, plus lint and record validation.                                                |
| `mise run bench`           | Measures CS-0001's benchmarks in a release build; not part of `check`.                            |
| `swift run CartDemo`       | Runs the example program.                                                                         |

`mise tasks` lists the rest.

CI's `linux` job runs `mise run test` and `mise run test:consumer` in the official `swift:6.4.2-resolute` image. To run the same checks on Linux locally, use Docker (Colima shares only your home directory by default) from the repository root:

```sh
docker run --rm --volume "$PWD:/package" --workdir /package swift:6.4.2-resolute sh -ec '
    git config --global --add safe.directory /package
    swift test --scratch-path .build/linux -Xswiftc -warnings-as-errors
    PATH="$PWD/tools:$PATH" swift-verify-consumer'
```

## Layout

| Path                                                | What it is                                                                                                                                                         |
| --------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `Package.swift`                                     | The manifest. It stays at the repository root so SwiftPM can resolve this repository as a dependency.                                                              |
| `Sources/CoreEffect/`, `Sources/CoreEffectTesting/` | The erased runtime and its test runtime.                                                                                                                           |
| `Sources/Effect/`, `Sources/EffectTesting/`         | The typed API over it, and its testing facade.                                                                                                                     |
| `Sources/EffectMacros/`                             | The macro plugin behind `#effect`, `#yield`, `@EffectFn`, `@Service`, `@Layer`, and the provision macros.                                                          |
| `Tests/`                                            | The test suites, including the vendored [conformance scenarios](https://github.com/corescript/core-effect-conformance) (`mise run conformance:sync` re-pins them). |
| `Examples/CartDemo/`                                | The example program and its tests on virtual time.                                                                                                                 |
| `Benchmarks/`                                       | The benchmark executable `mise run bench` runs.                                                                                                                    |
| `Consumer/`                                         | An external consumer used to verify releases.                                                                                                                      |
| `tools/`                                            | Project Swift scripts, run by name (`swift-verify-consumer`).                                                                                                      |
| `proposals/`, `decisions/`, `policies/`, `guides/`  | The written record of intent and its consequences.                                                                                                                 |

## Releasing

Every pull request carries a change file (`workbench change-files create`) or a `Release-Note: none` trailer. On `main`, Knope keeps a release pull request open with the next version and changelog entry. Merging it runs `mise run check` and the Linux tests on the merged commit, then publishes a GitHub release and tags `v<version>`, which is what SwiftPM resolves. See `CHANGELOG.md` for released versions.

The first release is 0.1.0, whatever its change files say: until a release reaches the repository variable `RELEASE_VERSION` (0.1.0 when unset), the Prepare release workflow uses that variable as the next version. Set it to `1.0.0` to declare a stable release.

## License

MIT. See [LICENSE](LICENSE).
