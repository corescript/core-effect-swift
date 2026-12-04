---
id: decision.0001
title: The authoring macros lower to a typed continuation scope
status: proposed
---

# The authoring macros lower to a typed continuation scope

## Context

CS-0001 specifies `#effect { … }`, `#scoped`, `#scopedEffect` and `@EffectFn`, whose bodies use `#yield(…)` and are rewritten into a stack-safe chain of continuations with no `async` suspension per step. It relies on three properties of Swift 6.4 that a spike on Xcode 27.2 (Swift 6.4.2, swift-syntax 604.0.0) confirmed:

- A freestanding expression macro's arguments are type-checked before expansion, and the macros nested in them are not expanded: `YieldMacro`'s "only inside `#effect`" diagnostic fires for a `#yield` outside an effect block and never for one inside.
- The expansion is type-checked against the type the macro use resolved to, so a `#effect` returned from a function declared `-> Effect<Cart, LoadCartError, any ProvidesCartStore>` expands into code checked against exactly that type, and an unannotated `#effect { 40 + 2 }` resolves to `Effect<Int, Never, NoRequirements>`.
- `@attached(body)` macros need no experimental flag, and a body macro may return a body that uses `#effect`.

The spike also found that `@_disfavoredOverload`, which the proposal's macro declarations carry, cannot be applied to a macro. The overloads resolve without it: a metatype argument matches only `yield<Service>(_: Service.Type)`, and an effect block without a contextual type matches only the `Effect<Success, Never, NoRequirements>` overload of `#effect`, because the other cannot infer `Failure` and `Requirements`.

## Decision

`EffectGenMacro` expands a block into a call that fixes all three channels once and checks every step against them:

```swift
Effect.__gen { (__scope: __EffectGenScope<Success, Failure, Requirements>) in
    return __scope.bind(__resolveYield(<yielded>), { $0 }) { <pattern> in
        <the rest of the block, lowered>
    }
}
```

Every continuation returns `Effect<Success, Failure, Requirements>`, so the only types the checker infers per step are the yielded effect's success and requirements. `{ $0 }` is the requirement proof: it compiles only when the block's requirements convert to the yielded effect's. `bind` has one overload per legal failure conversion: the same failure, `Never`, and any failure when the block fails with `any Error`. `return e` lowers to `__scope.succeed(e)` and `throw e` to `__scope.fail(e)`, so a thrown value of the wrong type is a compile error at the `throw`. `#scoped` and `#scopedEffect` use a scope type whose `bind` also accepts `ScopedEffect`; the unscoped scope does not, which rejects a `ScopedEffect` yielded inside `#effect`.

The macro declarations drop `@_disfavoredOverload`.

## Consequences

- A missing requirement, a wrong failure type, or a scoped effect in an unscoped block is reported by the Swift compiler, as in the spike: `cannot convert value of type 'any ProvidesLogger' to closure result type 'any ProvidesCartStore'`. The error points into the macro expansion, with a note at the effect block.
- The helpers `__gen`, `__EffectGenScope`, `__resolveYield` and their loop and error-handling counterparts are public, because expanded code in a dependent's module calls them. Their double-underscore names mark them as not part of the API a person writes.
