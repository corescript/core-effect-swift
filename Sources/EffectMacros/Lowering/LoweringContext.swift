/// A level of continuation scope the lowered code is in.
///
/// Each nested scope has its own `__scope` whose `Success` wraps the enclosing scope's, so a
/// value leaving several scopes is wrapped once per scope it leaves.
enum ScopeFrame {
    /// The block's own scope.
    case top
    /// A loop body, whose `Success` is `__LoopControl<Enclosing>`.
    case loop
    /// A `do` body, a `catch` handler, or the statements a `defer` guards, whose `Success` is
    /// `Enclosing?`: `nil` continues after the statement.
    case region
}

/// A statement that `break` or `continue` can target.
struct JumpTarget {
    enum Kind {
        /// A loop: `break` and `continue` succeed with `.break` and `.continue` in its body.
        case loop
        /// A `switch`, labeled `if`, or plain `do`: `break` runs `breakCode` in the same scope.
        case block(breakCode: String)
        /// A labeled `do` with `catch` clauses: `break` succeeds with `nil` in its region.
        case region
    }

    let label: String?
    let kind: Kind
    let frameIndex: Int
    let takesUnlabeledBreak: Bool
}

/// What runs when control falls off the end of a lowered statement list.
enum ListTail {
    /// This code, which returns the effect that continues the program.
    case code(String)
    /// Nothing: the list always leaves through a statement of its own.
    case unreachable
}

/// Where a statement list is being lowered.
struct LoweringContext {
    var frames: [ScopeFrame] = [.top]
    var targets: [JumpTarget] = []
    var tail: ListTail
    /// The variables lifted into boxes that are in scope.
    var boxed: Set<String> = []
    /// Whether a list holding a single expression returns its value, as the sole expression of
    /// a closure and the branches of an `if` or `switch` expression do.
    var implicitReturn = false

    var innermostFrame: Int { frames.count - 1 }

    /// `value`, a value of the scope at `frameIndex`, wrapped to leave every scope inside it.
    func wrapping(_ value: String, from frameIndex: Int) -> String {
        frames[(frameIndex + 1)...].reduce(value) { wrapped, frame in
            switch frame {
            case .top: wrapped
            case .loop: ".return(\(wrapped))"
            case .region: ".some(\(wrapped))"
            }
        }
    }

    /// The context of a nested scope's statements.
    func entering(_ frame: ScopeFrame, tail: ListTail) -> LoweringContext {
        var context = self
        context.frames.append(frame)
        context.tail = tail
        context.implicitReturn = false
        return context
    }

    /// The context with `tail` for the end of the list.
    func ending(with tail: ListTail) -> LoweringContext {
        var context = self
        context.tail = tail
        return context
    }

    /// The context after declarations of `names`, which shadow any boxed variables of theirs.
    func shadowing(_ names: some Sequence<String>) -> LoweringContext {
        var context = self
        context.boxed.subtract(names)
        return context
    }

    func targeting(_ target: JumpTarget) -> LoweringContext {
        var context = self
        context.targets.append(target)
        return context
    }

    func explicit() -> LoweringContext {
        var context = self
        context.implicitReturn = false
        return context
    }
}

/// `return __scope.succeed(value)`.
func succeedCode(_ value: String) -> String {
    "return __scope.succeed(\(value))"
}

/// The code a list ends with, or `""` when nothing can reach its end.
func tailCode(_ tail: ListTail) -> String {
    switch tail {
    case .code(let code): code
    case .unreachable: ""
    }
}

/// The body of a `then:` closure that continues with `tail`.
///
/// A closure must return, so an unreachable continuation traps.
func closureTailCode(_ tail: ListTail) -> String {
    switch tail {
    case .code(let code): code
    case .unreachable: "fatalError()"
    }
}
