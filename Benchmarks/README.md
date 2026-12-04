# Benchmarks

`mise run bench` measures the baselines [CS-0001](https://github.com/corescript/evolution/pull/5)'s fifth gate asks for, in a release build, and prints the median of five runs per case as a Markdown table. They are not part of `mise run check`; run them on an idle machine.

| Case                                 | What it runs                                                                                                                       |
| ------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------- |
| `CoreEffect.Generator` state machine | A one-million-step loop as the hand-written state machine CoreScript compiles a TypeScript `function*` to, driven by `Effect.gen`. |
| `#effect` block continuations        | The same loop as an `#effect` block with a `for` loop, which the macro lowers to continuations.                                    |
| `CoreEffect` flatMap chain           | The same loop as a chain of erased `flatMap`s built one step at a time.                                                            |
| Swift async/await                    | The same loop awaiting an `async` function once per step: the floor.                                                               |
| fork + join                          | Ten thousand fibers forked and joined in turn, on Swift's cooperative pool and on a `FIFOExecutor`.                                |

## Baseline

Apple M4 (10 cores, 32 GB), macOS 27.3, Swift 6.4.2 (Xcode 27.2), measured on 2026-12-04:

| Case                               |   Steps | Median total |  Per step |
| ---------------------------------- | ------: | -----------: | --------: |
| CoreEffect.Generator state machine | 1000000 |        79 ms |   79.4 ns |
| #effect block continuations        | 1000000 |       636 ms |  635.6 ns |
| CoreEffect flatMap chain           | 1000000 |       134 ms |  133.8 ns |
| Swift async/await                  | 1000000 |         8 ms |    8.2 ns |
| fork + join, cooperative pool      |   10000 |        24 ms | 2391.5 ns |
| fork + join, FIFOExecutor          |   10000 |        17 ms | 1680.6 ns |

No step of any loop suspends the fiber's task: each runs on the runtime's synchronous trampoline. A step of an `#effect` loop costs about five times a `flatMap` step, because each iteration builds several erased effects and casts its loop-control value from `Any`.
