import Testing

// CS-0001 gate 1 for layers and the managed runtime. The tests extend the suite, so they share
// its serialization: every test builds in the same scratch package.
extension CompileFailTests {
    @Test("a layer and runtime program that meets every requirement compiles")
    func runtimeControl() throws {
        let build = try ScratchPackage().build(RuntimeSnippets.control)
        #expect(build.succeeded, "\(build.output)")
    }

    @Test("a missing service is rejected at ManagedRuntime.run")
    func runtimeMissingService() throws {
        try expectRejection(
            RuntimeSnippets.runMissingService,
            "instance method 'run' requires the types 'any ProvidesCartStore' and "
                + "'any ProvidesCartLogger & ProvidesCartStore' be equivalent"
        )
    }

    @Test("a missing service is rejected at ManagedRuntime.run's proof")
    func runtimeProofMissingService() throws {
        try expectRejection(
            RuntimeSnippets.runProofMissingService,
            "cannot convert value of type 'any ProvidesCartStore' to closure result type "
                + "'any ProvidesCartLogger & ProvidesCartStore'"
        )
    }

    @Test("a missing service in #mergeLayers is rejected")
    func mergeMissingService() throws {
        try expectRejection(
            RuntimeSnippets.mergeMissingService,
            "'#mergeLayers' takes one layer per protocol in 'as:', in the same order: "
                + "expected 2, found 1"
        )
    }

    @Test("a layer of the wrong service in @Layer is rejected")
    func layerWrongService() throws {
        try expectRejection(
            RuntimeSnippets.layerWrongService,
            "cannot convert value of type 'Layer<any ProvidesCartConfig, Never, NoRequirements>' "
                + "(aka 'Layer<any ProvidesCartConfig, Never, Any>') to expected argument type "
                + "'Layer<any ProvidesCartLogger, Never, NoRequirements>'"
        )
    }

    @Test("a layer missing a service is rejected at providing")
    func providingWrongLayer() throws {
        try expectRejection(
            RuntimeSnippets.providingWrongLayer,
            "to expected argument type "
                + "'Layer<any ProvidesCartLogger & ProvidesCartStore, Never, NoRequirements>'"
        )
    }

    @Test("a dependency of the wrong service is rejected at Layer.providing")
    func wiringWrongDependency() throws {
        try expectRejection(
            RuntimeSnippets.wiringWrongDependency,
            "cannot convert value of type 'Layer<any ProvidesCartConfig, Never, NoRequirements>' "
                + "(aka 'Layer<any ProvidesCartConfig, Never, Any>') to expected argument type "
                + "'Layer<any ProvidesCartStore, Never, NoRequirements>'"
        )
    }

    @Test("a dependency of the wrong service is rejected at Layer.providing's proof")
    func wiringProofWrongDependency() throws {
        try expectRejection(
            RuntimeSnippets.wiringProofWrongDependency,
            "cannot convert value of type 'any ProvidesCartConfig' to closure result type "
                + "'any ProvidesCartStore'"
        )
    }

    private func expectRejection(
        _ snippet: String,
        _ diagnostic: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let build = try ScratchPackage().build(snippet)
        #expect(!build.succeeded, "the snippet compiled", sourceLocation: sourceLocation)
        #expect(
            build.output.contains(diagnostic),
            "\(build.output)",
            sourceLocation: sourceLocation
        )
    }
}
