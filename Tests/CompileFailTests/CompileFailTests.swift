import Testing

/// CS-0001 gate 1, "Context, Requirements, & Layer", first bullet: programs that leave a
/// requirement unmet, or a failure mistyped, do not compile.
///
/// Each test builds a snippet in a scratch package that depends on this one, as a dependent
/// would, and expects the build to fail with the given diagnostic. The tests share the scratch
/// package, so they run one at a time.
@Suite("Compile-time requirement enforcement", .serialized, .timeLimit(.minutes(20)))
struct CompileFailTests {
    private let package: ScratchPackage

    init() throws {
        package = try ScratchPackage()
    }

    @Test("a program that meets every requirement compiles")
    func control() throws {
        let build = try package.build(Snippets.control)
        #expect(build.succeeded, "\(build.output)")
    }

    @Test("a missing service protocol is rejected at #yield")
    func missingService() throws {
        try expectFailure(
            Snippets.missingService,
            "cannot convert value of type 'any ProvidesCartLogger' to closure result type "
                + "'any ProvidesCartStore'"
        )
    }

    @Test("#yield of a type that is neither a service nor a reference is rejected")
    func yieldNonService() throws {
        try expectFailure(Snippets.yieldNonService, "requires that 'Cart' conform to")
    }

    @Test("running an unprovided effect is rejected at Effect.run")
    func unprovidedRun() throws {
        try expectFailure(
            Snippets.unprovidedRun,
            "to expected argument type 'Effect<Cart, LoadCartError, NoRequirements>'"
        )
    }

    @Test("running a scoped effect is rejected at Effect.run")
    func scopedRun() throws {
        try expectFailure(Snippets.scopedRun, "and 'Unscoped' be equivalent")
    }

    @Test("#provide leaving a requirement neither the layer nor remaining covers is rejected")
    func provideUncovered() throws {
        try expectFailure(
            Snippets.provideUncovered,
            "to closure result type 'any ProvidesCartConfig & ProvidesCartLogger & ProvidesCartStore'"
        )
    }

    @Test("#provideService with a value that is not the service is rejected")
    func provideServiceWrongService() throws {
        try expectFailure(
            Snippets.provideServiceWrongService,
            "argument type 'CartConfig' does not conform to expected type 'CartStore'"
        )
    }

    @Test("a wrong failure type is rejected at #yield")
    func wrongFailureAtYield() throws {
        try expectFailure(
            Snippets.wrongFailureAtYield,
            "to expected argument type 'Effect<Cart?, LoadCartError, NoRequirements>'"
        )
    }

    @Test("a wrong failure type is rejected at throw")
    func wrongFailureAtThrow() throws {
        try expectFailure(
            Snippets.wrongFailureAtThrow,
            "cannot convert value of type 'StoreError' to expected argument type 'LoadCartError'"
        )
    }

    @Test("a ScopedEffect is rejected inside #effect")
    func scopedInEffect() throws {
        try expectFailure(Snippets.scopedInEffect, "ScopedEffect<Int, Never, NoRequirements>")
    }

    @Test("a ServiceWitness cannot be forged in another module")
    func forgedWitness() throws {
        try expectFailure(Snippets.forgedWitness, "ServiceWitness<CartStoreService>")
    }

    @Test("#provideService leaving an unlisted requirement is rejected")
    func unlistedRequirement() throws {
        try expectFailure(
            Snippets.unlistedRequirement,
            "cannot convert value of type '__ProvidedRequirements' to closure result type"
        )
    }

    @Test("a missing service in @Layer is rejected")
    func layerMissingService() throws {
        try expectFailure(Snippets.layerMissingService, "missing argument for parameter #2 in call")
    }

    @Test("a wrong layer in #mergeLayers is rejected")
    func mergeWrongLayer() throws {
        try expectFailure(
            Snippets.mergeWrongLayer,
            "value of type 'any ProvidesCartConfig' has no member '_witness_CartLogger'"
        )
    }

    @Test("a nested finalizer block in a failing block must name its Never failure")
    func failingFinalizer() throws {
        try expectFailure(
            Snippets.failingFinalizer,
            "cannot convert value of type 'Effect<Void, LoadCartError, any ProvidesCartLogger & ProvidesCartStore>' to expected argument type 'Effect<Void, Never,"
        )
    }

    private func expectFailure(
        _ snippet: String,
        _ diagnostic: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let build = try package.build(snippet)
        #expect(!build.succeeded, "the snippet compiled", sourceLocation: sourceLocation)
        #expect(
            build.output.contains(diagnostic),
            "\(build.output)",
            sourceLocation: sourceLocation
        )
    }
}
