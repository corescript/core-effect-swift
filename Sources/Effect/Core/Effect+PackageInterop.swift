package import CoreEffect

// The unchecked wrappers, for the package's other typed modules (`EffectTesting`), which build
// typed values over erased ones the way this module does.

extension Effect {
    /// Wraps an erased effect whose values, failures and requirements the caller vouches for.
    package init(core: CoreEffect.Effect) {
        self.init(raw: core)
    }
}

extension Exit {
    /// Projects an erased exit, as the typed entry points do.
    package init(core: CoreEffect.Exit) {
        self.init(raw: core)
    }
}

extension Layer {
    /// Wraps an erased layer whose output, failures and requirements the caller vouches for.
    package init(core: CoreEffect.Layer) {
        self.init(raw: core)
    }
}
