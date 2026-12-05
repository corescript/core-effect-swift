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

Four more properties of Swift 6.4 shape the lowering:

- Swift rejects a macro whose expansion uses the same macro ("recursive expansion of macro 'effect'"), so a block nested in another block's body is lowered by the outer block, and no macro declaration types it.
- A chain of continuations that are each a single `return` expression is one expression to the type checker. A closure of several statements inside it is checked again for every combination of overloads the checker tries in the expression around it. The testing guide's retry example, a nested `#effect` forked with `.forkChild()` around `Ref.make(0)`, `updateAndGet { $0 + 1 }` and `if attempt < 3`, took 27.8 s and then failed with "unable to type-check this expression in reasonable time"; its innermost `if` was checked about 50 times.
- A closure of several statements is checked only once its parameter types are known, and it cannot give an enclosing call a generic parameter through its `return` statements. A nested block's success type therefore cannot come from its lowered continuations once they are checked one at a time.
- Implicit `self` in an escaping closure of a class, an actor, or a `mutating` method is allowed only when that closure itself captures `self`, nested closures included. Swift 6.4 fails to type-check a capture list on the outermost closure of a macro expansion ("failed to produce diagnostic for expression"), but not one on a closure nested in it.

## Decision

`EffectGenMacro` expands a block into a call that fixes all three channels once and checks every step against them, one statement per `#yield`:

```swift
Effect.__gen { (__scope: __EffectGenScope<Success, Failure, Requirements>) in
    let __effect_0 = __scope.lift(__resolveYield(<yielded>), { $0 })
    return __scope.bind(__effect_0) { <pattern> in
        <the rest of the block, lowered>
    }
}
```

Every continuation returns `Effect<Success, Failure, Requirements>`. Each yielded effect is a statement of its own, so Swift checks it, and then the continuation after it, with every type before it already known. `lift` returns the yielded effect as an effect of the block's failure and requirements. It has one overload per legal failure conversion: the same failure, `Never`, and any failure when the block fails with `any Error`. `{ $0 }` is the requirement proof: it compiles only when the block's requirements convert to the yielded effect's. `bind` has a single overload, which takes the lifted effect. `return e` lowers to `__scope.succeed(e)` and `throw e` to `__scope.fail(e)`, so a thrown value of the wrong type is a compile error at the `throw`. A `return #yield(e)` at the block's own level, or a block that is only `#yield(e)`, lowers to `return __scope.lift(__resolveYield(e), { $0 })`, with no continuation that only passes the value on. `#scoped` and `#scopedEffect` use a scope type whose `lift` also accepts `ScopedEffect`; the unscoped scope's does not, which rejects a `ScopedEffect` yielded inside `#effect`.

A nested block lowers to `__nestedBlock(success:failing:requiring:_:)`. `success` is the block's body as written, with each `#yield(x)` replaced by `__yieldPlaceholder(x)` and each block nested in it by `__blockPlaceholder` or `__scopedBlockPlaceholder`. Swift infers the block's success type from that closure, as it does for the macro; it never runs. A channel the nested block does not name, with `failing:` or `requiring:`, is the enclosing block's, `__scope.failureType` or `__scope.requirementsType`. A block at the top level that names neither takes them from its contextual type, or `Never` and `NoRequirements` without one. To resolve without a contextual type, `#effect`, `#scoped` and `#scopedEffect` each declare an overload with `failing:` only and one with `requiring:` only. `Effect.__gen`, `Effect.__scopedGen` and `ScopedEffect.__gen` each have a single overload: their channels always come from the macro's type, the function's return type, or `__nestedBlock`.

A block whose closure captures `self`, as `[self]` or `[unowned self]`, passes the capture on to every closure the lowering creates, each of which uses it (`_ = self`) so that Swift does not warn about an unused capture; its code may then use `self` implicitly in every continuation, as the block's own code may. `@EffectFn` on an instance method of a class, an actor or an extension, or on a `mutating` method, makes the body `#__effectFnBody` (or `#__scopedEffectFnBody` for a `ScopedEffect`), a block that captures `[self]` so. A block with a capture list expands to a closure, applied at once, that returns the `__gen` call carrying the list.

A `switch` case or a `catch` clause whose guard contains `#yield` splits its `switch` in two. The first matches the cases before it as written and that case's pattern with `where true`; when the pattern matches, the guard's `#yield` runs, then the case's statements if the guard holds. Otherwise a second `switch`, a join continuation, matches the cases after it, with the earlier cases' unguarded patterns as cases that trap, which keep it exhaustive. Patterns are tried in order, and a guard runs only when its pattern matched, as in Swift; the subject is evaluated once, into a constant, even when it is a name, which may be a computed property. A `for` loop's `var` bindings that a continuation uses, including those of a `for case` pattern and those a `#yield` in its `where` clause crosses, live in boxes like other variables.

The macro declarations drop `@_disfavoredOverload`. Their body closures are `() async throws -> Success`, not CS-0001's `() throws -> Success`, so that Swift's first type-check accepts `await` and `try` and the macro reports each with its rewrite (`Effect.async`, `Effect.try`); the closure never runs. `defer { … }` lowers to a finalizer of the statements after it, which runs whether they succeed, fail or are interrupted; unlike CS-0001's `Effect.sync` wrapping, its body may `#yield`.

## Consequences

- A missing requirement, a wrong failure type, or a scoped effect in an unscoped block is reported by the Swift compiler at the `lift` of that `#yield`, as in the spike: `cannot convert value of type 'any ProvidesLogger' to closure result type 'any ProvidesCartStore'`. The error points into the macro expansion, with a note at the effect block.
- Blocks type-check in time that grows with their length rather than their nesting. The testing guide's retry example compiles with no expression over 10 ms. In the end-to-end tests, no expression from an effect block's expansion takes 10 ms or more, and none takes over 20 ms in all; before this lowering the slowest took 29 ms.
- A `#yield` is checked without the continuation after it. Its effect's types come from the expression itself and the block's failure and requirements, not from how the value is used later: `let x: Int64 = #yield(Effect.succeed(1))` needs `Effect.succeed(Int64(1))`.
- `return #yield(e)` needs `e`'s success type to be the block's; a value that converts, such as `Int` for `Int?`, needs `let value = #yield(e)` and `return value`.
- A nested block used where another failure or requirements type is expected must name it. In a block that fails, `work.ensuring(#effect { … })` does not compile, because `ensuring` needs a finalizer that cannot fail; it takes `#effect(failing: Never.self) { … }`.
- An `@EffectFn` method of a class, an actor or an extension, or a `mutating` method, captures `self` in `@Sendable` closures, so its type must be `Sendable` even when the body does not use `self`. A `mutating` method's effect reads `self` as it was when the method was called and cannot change it.
- When a `#yield` in a case guard does not hold, the `~=` of an earlier case's unguarded expression pattern runs again in the second `switch`. A `~=` that answers differently when evaluated again, matching there after it did not match before, stops the program with a fatal error at that case: "pattern '~=' answered differently when re-evaluated after a #yield guard". A case with several patterns cannot have a `#yield` in a guard; the macro reports it.
- A `#yield` in an argument of a function's `@autoclosure` parameter runs whether or not the function evaluates the argument: the macro cannot see which parameters are autoclosures.
- A nested block's body is type-checked twice, as `success` and as the lowered block, and appears twice in the expansion.
- The helpers `__gen`, `__EffectGenScope`, `__resolveYield`, `__nestedBlock`, the placeholders and their loop and error-handling counterparts are public, because expanded code in a dependent's module calls them. Their double-underscore names mark them as not part of the API a person writes.
