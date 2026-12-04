---
default: minor
---

# Add the Swift-first Effect 4 projection

core-effect-swift brings Effect 4.1.7 to Swift 6.4 on Apple platforms and Linux. `CoreEffect` is the erased fiber runtime CoreScript's Swift back end compiles against; `Effect` is the typed `Effect<Success, Failure, Requirements>` API for hand-written Swift, with services and layers whose requirements the compiler checks; `EffectTesting` runs time-dependent effects deterministically under a virtual clock. The minimum deployment targets are iOS 18, macOS 15, tvOS 18, visionOS 2 and watchOS 11.
