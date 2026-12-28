---
default: minor
---

# Add the Swift-first Effect 4 projection

core-effect-swift brings [Effect](https://effect.website) 4.1.7 to Swift 6.4 on Apple platforms and Linux, as [CS-0001](https://github.com/corescript/evolution/pull/5) specifies. Four products ship:

- `Effect`, for Swift applications. `Effect<Success, Failure, Requirements>` carries a typed failure and the services it needs, and `Effect.run` accepts only effects whose services are all provided. It includes services declared with `@Service`, layers composed with `@Layer` and `#mergeLayers`, and `ManagedRuntime`. Effect blocks are written with `#effect`, `#yield`, `@EffectFn` and `#scoped`. It also has `Ref`, `Deferred`, `Queue`, `PubSub`, `Semaphore`, `Latch`, the fiber collections, `Schedule` with cron, structured concurrency on Swift tasks, interruption that runs cleanup to completion, logging and tracing.
- `EffectTesting`, for their tests: `runEffectTest` runs an effect on a virtual `TestClock` with a seeded `TestRandom` and a `TestLogger`, so an hour of retries takes no real time.
- `CoreEffect`, the erased fiber runtime that CoreScript's Swift back end compiles TypeScript against. It passes the cross-runtime conformance scenarios shared with the TypeScript and Rust runtimes.
- `CoreEffectTesting`, the erased test runtime those scenarios run on.

The minimum deployment targets are iOS 18, macOS 15, tvOS 18, visionOS 2 and watchOS 11. `swift run CartDemo` in a checkout runs an example shop that uses the whole typed API.
