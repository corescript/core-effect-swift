import CoreEffect

/// A typed done signal, which the erased runtime knows as `CoreEffect.Cause.Done`.
protocol ErasableDone {
    /// The erased done signal carrying the same value.
    var erasedDone: CoreEffect.Cause.Done { get }
}

extension Done: ErasableDone {
    var erasedDone: CoreEffect.Cause.Done { CoreEffect.Cause.Done(value) }
}

extension Cause {
    /// The erased cause with every typed ``Done`` failure as the erased done signal, which is
    /// what the erased queue recognizes as a normal end.
    var erasingDone: RawCause {
        guard raw.reasons.contains(where: { $0.typedDone != nil }) else { return raw }
        return RawCause(
            reasons: raw.reasons.map { reason in
                reason.typedDone.map { .failure(Box($0.erasedDone)) } ?? reason
            },
            annotations: raw.annotations
        )
    }
}

extension RawCause.Reason {
    fileprivate var typedDone: (any ErasableDone)? {
        guard case .failure(let error) = self else { return nil }
        return error.value as? any ErasableDone
    }
}
