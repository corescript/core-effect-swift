---
id: guide.getting-started
title: Getting Started
---

# Getting Started

## What it does

The `Effect` library brings [Effect](https://effect.website) 4 to Swift. An `Effect<Success, Failure, Requirements>` describes work that succeeds with a `Success`, fails with a `Failure`, and requires the services in `Requirements`. Describing work does not run it, so the same effect can be retried, raced, timed out, run concurrently, or run with different services without changing the code that describes it. Failures are values in the type, and resources are released however an effect ends, including when it is interrupted.

Effects run on Swift Concurrency. Cancelling the Swift task that awaits an effect interrupts it, and the effect's finalizers, including asynchronous ones, run to completion before the await returns.

[CS-0001](https://github.com/corescript/evolution/pull/5) specifies the library. The documentation comments in [`Sources/Effect`](../Sources/Effect) state the precise behavior of every type and method; `mise run docs` builds them into a DocC archive.

## How to use it

1. Add the package and the `Effect` product to a target:

   ```swift
   dependencies: [
       .package(url: "https://github.com/corescript/core-effect-swift.git", from: "0.1.0")
   ],
   targets: [
       .target(name: "Shop", dependencies: [.product(name: "Effect", package: "core-effect-swift")])
   ]
   ```

   Then `import Effect`. Add `EffectTesting` to test targets ([Testing Effects](testing-effects.md)).

2. Write all three type parameters. An effect that needs no services has the requirements `NoRequirements`; `PureEffect<Success>` is `Effect<Success, Never, NoRequirements>` and `IOEffect<Success, Failure>` is `Effect<Success, Failure, NoRequirements>`.

3. Describe work as ordinary Swift inside `#effect { … }`, or mark a function that returns an `Effect` with `@EffectFn`. `#yield(effect)` runs another effect and gives you its value; if that effect fails, the block stops there with its failure. `return` succeeds and `throw` fails with the block's `Failure`. `if`, `guard`, `switch`, loops, `do`/`catch` and `defer` work as they do anywhere else. `@EffectFn` names the effect's span after the module, type and function (`Shop::loadCart`); `@EffectFn("loadCart")` names it explicitly, and `@EffectFn(span: .none)` runs it in no span, for helpers on a hot path.

4. Compose effects with methods: `map`, `flatMap`, `zip`, `mapError`, `catch`, `orElse`, `tap`, `timeout(after:)`, `retry(_:)`, `repeat(_:)` and `forkChild()`, and with the collection runners `Effect.all`, `Effect.forEach` and `Effect.race`, which take a `concurrency:` of `.sequential` (the default), `.bounded(n)` or `.unbounded`.

5. Acquire resources with `Effect.acquireRelease(acquire:release:)` inside `#scoped { … }`, or with `Effect.acquireUseRelease(acquire:release:use:)`. Each release runs exactly once, in reverse order of acquisition, when the scope closes: on success, on failure, and on interruption.

6. Run the effect at the edge of the program. `try await Effect.run(effect)` returns its value. It throws the effect's `Failure` for a typed failure, `CancellationError` when the effect was only interrupted, and a `CauseError` holding the whole `Cause` for a defect or several failures at once. `await Effect.runExit(effect)` returns the `Exit` without throwing, and `Effect.runSync(effect)` runs an effect that never waits, without suspending the caller.

## Worked example

Fetch the prices of several items, four at a time, and retry a failed batch twice:

```swift
import Effect

enum FetchError: Error, Equatable {
    case notFound(item: Int)
}

@EffectFn
func fetchPrice(of item: Int) -> Effect<Int, FetchError, NoRequirements> {
    guard item != 0 else {
        throw FetchError.notFound(item: item)
    }
    #yield(Effect.sleep(for: .milliseconds(10)))
    return item * 100
}

@EffectFn
func total(of items: [Int]) -> Effect<Int, FetchError, NoRequirements> {
    let prices = #yield(Effect.forEach(items, concurrency: .bounded(4)) { fetchPrice(of: $0) })
    return prices.reduce(0, +)
}

let sum = try await Effect.run(total(of: [1, 2, 3]).retry(times: 2))  // 600

do {
    _ = try await Effect.run(total(of: [1, 0]))
} catch FetchError.notFound(let item) {
    print("No price for item \(item)")  // No price for item 0
}
```

`total(of: [1, 2, 3])` builds the effect without fetching anything; `Effect.run` fetches the three prices concurrently and returns `600`. The second run fails with the typed `notFound(item: 0)`, and `Effect.run` throws it.

## Limits and edge cases

- `#yield` works only directly inside `#effect`, `#scoped`, `#scopedEffect` and `@EffectFn` bodies. Inside a closure passed to another function, such as `items.map { #yield(…) }`, it is a compile error: use `Effect.forEach` or a `for` loop.
- A `#yield` inside an expression runs before the rest of that statement, in reading order. Where Swift would evaluate it only sometimes, after `&&`, `||`, `??` or `?.`, in one branch of `?:`, or in a branch of an `if` or `switch` expression, the macro rejects it: move it into an `if` statement. The macro cannot see an `@autoclosure` parameter of a function you call, so `assert(#yield(isValid()))` runs `isValid()` every time, even in builds where `assert` does nothing; put a check that must not always run in an `if` statement of your own.
- Do not `await` inside an effect block, which the compiler rejects. Wrap Swift `async` work with `Effect.async { … }` and `#yield` it; interrupting the effect cancels that task.
- Do not call a throwing Swift function with `try` inside an effect block, which the compiler also rejects: the block's failure type could not be checked. Wrap the call with `Effect.try { … }`, which fails with the thrown error, and `#yield` it.
- A block can mutate a `var` it declares across `#yield`s. A `var` declared outside the block cannot be mutated across a `#yield`, which is a compile error; use a `Ref`. Closures inside the block may still mutate their own parameters, as in `counter.withLock { $0 += 1 }`.
- A block nested inside another block takes any channel it doesn't name, its failure or its requirements, from the enclosing block. Name the channel when the nested block needs a different one: a finalizer passed to `ensuring` must not fail, so inside a failing block write `.ensuring(#effect(failing: Never.self) { … })`.
- `return #yield(e)` needs `e`'s success type to be exactly the block's. When it isn't, such as an `Int` returned as `Int?`, bind it first: `let value = #yield(e); return value`.
- An effect's failure is one Swift type. Combine the failures of different effects into an enum with `mapError`, or widen the failure to `any Error`.
- Effects that cross fibers (`forkChild`, the concurrent forms of `Effect.all` and `Effect.forEach`, `Deferred`, `Queue`, `Ref`) need a `Sendable` success value, as does running an effect with `Effect.run`.
- A defect, such as a failed `TypeMismatchDefect` at an interop boundary or an error raised with `Effect.die`, is not caught by `catch`, `retry` or `orElse`. Handle it with `catchDefect` or `catchCause`.
- `Effect.run` accepts only effects whose requirements are all provided; [Services and Layers](services-and-layers.md) explains how to provide them. [Testing Effects](testing-effects.md) explains how to test effects that sleep, draw random numbers or log.
