extension FiberLoop {
    typealias GeneratorStep = (inout any Generator<Effect, Any, Any>) throws
        -> GeneratorResult<Effect, Any>

    func startGenerator(_ makeGenerator: () throws -> any Generator<Effect, Any, Any>)
        -> Instruction
    {
        let run: GeneratorRun
        do {
            run = GeneratorRun(try makeGenerator())
        } catch {
            return .fail(.defect(error))
        }
        return advance(run, with: ())
    }

    /// Resumes the generator with `value` as the result of its pending `yield`.
    ///
    /// The fiber then runs the effect the generator yields next, or ends with the value it
    /// returns. An error the generator throws is a defect, as an exception in `Effect.gen` is.
    func advance(_ run: GeneratorRun, with value: Any) -> Instruction {
        do {
            switch try run.generator.next(value) {
            case .yielded(let effect):
                stack.append(.generator(run))
                return .evaluate(effect)
            case .returned(let result):
                return .succeed(Box(result))
            }
        } catch {
            return .fail(.defect(error))
        }
    }

    /// Steps a generator that is unwinding for `cause` through its `finally` blocks.
    ///
    /// An effect yielded from a `finally` block runs before the unwinding continues; once the
    /// generator returns, the fiber fails with `cause`. The fiber is uninterruptible meanwhile.
    func unwindGenerator(_ run: GeneratorRun, _ cause: Cause, _ step: GeneratorStep) -> Instruction
    {
        do {
            switch try step(&run.generator) {
            case .yielded(let effect):
                stack.append(.generatorUnwind(run, cause))
                return .evaluate(effect)
            case .returned:
                return .fail(cause)
            }
        } catch {
            return .fail(Cause.combine(cause, .defect(error)).electingDefects())
        }
    }
}
