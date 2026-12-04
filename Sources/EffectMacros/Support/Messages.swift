/// Every diagnostic the effect macros report, worded for the person who wrote the code.
extension EffectMacroMessage {
    // MARK: Effect blocks

    static let yieldOutsideBlock = Self(
        "yieldOutsideBlock",
        "'#yield' may only be used inside '#effect', '#scoped', '#scopedEffect', or '@EffectFn'"
    )

    static let yieldInNestedClosure = Self(
        "yieldInNestedClosure",
        """
        '#yield' cannot be used inside a closure or function nested in an effect block; run the \
        effects with 'Effect.forEach' or a 'for' loop
        """
    )

    static let awaitInBlock = Self(
        "awaitInBlock",
        """
        'await' cannot be used inside an effect block; wrap the asynchronous work in \
        '#yield(Effect.async { … })'
        """
    )

    static let tryInBlock = Self(
        "tryInBlock",
        """
        an error thrown by 'try' cannot leave an effect block; wrap the call in \
        '#yield(Effect.try { … })' so its error becomes the effect's failure, or use 'try?' or \
        'try!'
        """
    )

    static let missingBody = Self(
        "missingBody",
        "an effect block needs its statements in a trailing closure"
    )

    static let yieldInExpressionBranch = Self(
        "yieldInExpressionBranch",
        """
        '#yield' in a branch of an 'if' or 'switch' expression would run unconditionally; use \
        an 'if' or 'switch' statement instead
        """
    )

    static let fallthroughInLoweredSwitch = Self(
        "fallthroughInLoweredSwitch",
        """
        'fallthrough' is not supported in a 'switch' that contains '#yield', 'return', or \
        'throw'; repeat the next case's statements instead
        """
    )

    static let ifConfigInBlock = Self(
        "ifConfigInBlock",
        """
        '#if' cannot surround '#yield', 'return', or 'throw' inside an effect block; move the \
        condition outside the block
        """
    )

    static let unsupportedVariable = Self(
        "unsupportedVariable",
        """
        this variable is used across '#yield' but cannot be lifted into a box; declare each \
        variable on its own, as 'var name = value'
        """
    )

    static func outerMutation(_ name: String) -> Self {
        Self(
            "outerMutation",
            """
            cannot mutate '\(name)', which is declared outside the effect block: the block runs \
            as '@Sendable' continuations; use a 'Ref', or a local 'var' declared inside the block
            """
        )
    }

    static func conditionalYield(after operatorText: String) -> Self {
        Self(
            "conditionalYield",
            """
            '#yield' after '\(operatorText)' would run unconditionally; move it into an 'if' \
            statement
            """
        )
    }

    static func yieldReordersCall(_ call: String) -> Self {
        Self(
            "yieldReordersCall",
            """
            '\(call)' would run after a '#yield' that follows it in the same statement; bind \
            its result to a 'let' first
            """
        )
    }

    static let yieldInGuardOfSeveralPatterns = Self(
        "yieldInGuardOfSeveralPatterns",
        """
        '#yield' in the 'where' clause of a case with several patterns is not supported; give \
        the pattern a case of its own
        """
    )

    static func patternVariableAcrossYield(_ name: String) -> Self {
        Self(
            "patternVariableAcrossYield",
            """
            '\(name)' is bound with 'var' in a pattern and used across '#yield'; bind it with \
            'let' and copy it into a local 'var'
            """
        )
    }

    static func jumpAcrossScope(_ keyword: String) -> Self {
        Self(
            "jumpAcrossScope",
            """
            '\(keyword)' cannot leave this statement from inside a 'do', 'catch', or 'defer' \
            scope that contains '#yield'; restructure it with a 'return' or a flag
            """
        )
    }

    // MARK: @EffectFn

    static let effectFnInBlock = Self(
        "effectFnInBlock",
        """
        '@EffectFn' cannot be applied to a function declared inside an effect block; return a \
        nested '#effect' from it instead
        """
    )

    static let effectFnNotFunction = Self(
        "effectFnNotFunction",
        "'@EffectFn' can only be applied to a function"
    )

    static let effectFnWithoutBody = Self(
        "effectFnWithoutBody",
        "'@EffectFn' requires a function with a body"
    )

    static let effectFnReturnType = Self(
        "effectFnReturnType",
        "'@EffectFn' requires the function to return an 'Effect' or a 'ScopedEffect'"
    )

    // MARK: Services and layers

    static let serviceDeclaration = Self(
        "serviceDeclaration",
        "'@Service' can only be applied to a protocol or a struct"
    )

    static let genericService = Self(
        "genericService",
        "a '@Service' struct cannot be generic: a service is one type under one identifier"
    )

    static let nestedServiceProtocol = Self(
        "nestedServiceProtocol",
        "a '@Service' protocol must be declared at file scope"
    )

    static let layerDeclaration = Self(
        "layerDeclaration",
        "'@Layer' can only be applied to a struct"
    )

    static let layerWithoutServices = Self(
        "layerWithoutServices",
        """
        '@Layer' requires the struct to conform to at least one 'Provides…' protocol, such as \
        'struct AppLayer: ProvidesCartStore, ProvidesLogger {}'
        """
    )

    static let genericLayer = Self(
        "genericLayer",
        "a '@Layer' struct cannot be generic: it names one set of services"
    )

    static func genericContext(_ macro: String) -> Self {
        Self(
            "genericContext",
            """
            '#\(macro)' cannot be used in a generic context, because its expansion declares a \
            local type; move it into a non-generic function, or merge layers with '@Layer'
            """
        )
    }

    static let mergedComposition = Self(
        "mergedComposition",
        """
        'as:' must name a composition of 'Provides…' protocols, such as \
        '(any ProvidesCartStore & ProvidesLogger).self'
        """
    )

    static let remainingComposition = Self(
        "remainingComposition",
        """
        'remaining:' must name a composition of 'Provides…' protocols, such as \
        '(any ProvidesLogger).self', or 'NoRequirements.self'
        """
    )

    static let serviceType = Self(
        "serviceType",
        """
        the service must be named by its type, such as 'CartStore.self' or \
        '(any CartStore).self'
        """
    )

    static let provideNeedsServices = Self(
        "provideNeedsServices",
        """
        '#provide' with 'remaining:' needs 'as:' naming the services the layer provides, such as \
        'as: (any ProvidesCartStore).self'
        """
    )

    static func duplicateService(_ name: String) -> Self {
        Self("duplicateService", "service '\(name)' is listed more than once")
    }

    static func layerCount(expected: Int, found: Int) -> Self {
        Self(
            "layerCount",
            """
            '#mergeLayers' takes one layer per protocol in 'as:', in the same order: expected \
            \(expected), found \(found)
            """
        )
    }
}
