---
title: A Vision for CoreEffect for Swift
updated: 2026-12-04
---

# A Vision for CoreEffect for Swift

## Introduction

`core-effect-swift` is the Swift-first projection of [Effect](https://effect.website) 4. One runtime serves two kinds of user. Teams and agents writing native Apple applications and Swift servers today use the `Effect` library: Effect's architecture (typed failures, statically checked requirements, scoped resources, structured concurrency, and deterministic tests) in idiomatic Swift. CoreScript's Swift back end uses `CoreEffect`, the erased runtime beneath it, as the compile target for TypeScript written against `@corescript/std`. Because both run on the same fibers, contexts, layers and scopes, an application written against `Effect` now moves to CoreScript mechanically later, and hand-written Swift and compiled CoreScript compose in one program.

CoreScript's language and its libraries are governed in [`corescript/evolution`](https://github.com/corescript/evolution). This repository implements what its proposals settle for Swift, the way Swift's own repository implements Swift Evolution proposals, starting with [CS-0001, the Swift-first Effect projection](https://github.com/corescript/evolution/pull/5).

## Goals

- **Effect's semantics, unchanged.** Interruption, finalizers, scopes, layer memoization and scheduling behave as upstream Effect does at a pinned version, checked by ported upstream tests and by the language-neutral suite in [`core-effect-conformance`](https://github.com/corescript/core-effect-conformance) that the TypeScript and Rust projections also pass.
- **All three channels checked by `swiftc`.** A Swift effect states its success, its failure and the services it requires in its type, and a program that runs an effect without providing what it requires does not compile.
- **Native Swift, not a port of TypeScript.** The typed API follows the Swift API Design Guidelines, uses the standard library's `Optional`, `Result` and `Duration`, runs on Swift Concurrency, and reads like Swift at the call site.
- **A compile target CoreScript can trust.** `CoreEffect` gives CoreScript's printer plain, erased entry points, a generator protocol for compiled state machines, and JavaScript's single-threaded turn order where compiled code needs it.

## Minimum viable product

`CoreEffect`, `Effect`, `EffectMacros` and `EffectTesting` cover Effect 4's core: `Effect`, `Cause`, `Exit`, fibers and supervision, `Scope`, `Context`, `Layer`, `ManagedRuntime`, the concurrency primitives, `Schedule`, the authoring macros, and the deterministic test clock. They pass the ported upstream tests and the conformance suite on macOS and Linux, build for every Apple platform the package declares, and a runnable example program written against the public `Effect` API shows them working the way an application developer would use them.

## Design principles

- **Project the API, own the implementation.** Upstream's semantics and tests are the specification; the implementation is ours and is shaped for Swift. Every intended difference is an entry in the proposal's deviation ledger with its reason.
- **Every runtime semantic lives once.** Fiber lifecycle, interruption, finalizers, context and layer sharing live in `CoreEffect`; `Effect` is a typed projection over it that adds no second implementation.
- **Requirements cost nothing at run time.** The requirement channel is a phantom type checked by the compiler; no witness value exists when the program runs.
- **No optimization may weaken a guarantee.** Cancellation, finalizers and interruption masks never become silent no-ops to save time.

## Beyond the minimum

- Streams, sinks and channels; `Schema`; HTTP, SQL and platform service layers; and CoreScript UI hosts for SwiftUI, UIKit and AppKit. Each builds on this foundation and is proposed separately in `corescript/evolution`.

## Non-goals

- **Running TypeScript.** `CoreEffect` is a compile target for code CoreScript has already checked and lowered; it embeds no JavaScript engine.
- **A second Effect runtime beside Swift Concurrency.** Fibers run on Swift tasks and executors, so the runtime keeps Swift's own diagnostics, `@MainActor` integration, and `async` interoperability.

## Revision history

| Date       | Change               | Related proposal                                                                   |
| ---------- | -------------------- | ---------------------------------------------------------------------------------- |
| 2026-12-04 | Created this vision. | [CS-0001 (`corescript/evolution`)](https://github.com/corescript/evolution/pull/5) |
