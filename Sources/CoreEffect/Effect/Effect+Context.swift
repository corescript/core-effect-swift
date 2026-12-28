extension Effect {
    /// An effect that succeeds with the fiber's ``Context``.
    public static let context = Effect(.context)

    /// An effect that succeeds with the service stored under `id`, and dies with a
    /// ``MissingServiceDefect`` when none is.
    public static func service(_ id: String) -> Effect {
        Effect(
            .withLoop { loop in
                guard let service = loop.context[id] else {
                    return .die(MissingServiceDefect(id: id))
                }
                return .succeed(service)
            }
        )
    }

    /// An effect that succeeds with the service stored under `id` as an `Optional<Any>`, `nil`
    /// when none is.
    public static func optionalService(_ id: String) -> Effect {
        Effect(.withLoop { loop in .succeed(loop.context[id] as Any) })
    }

    /// An effect that succeeds with the value of `reference`: the one provided, or its default.
    public static func reference(_ reference: Reference) -> Effect {
        Effect(.withLoop { loop in .succeed(loop.context[reference]) })
    }

    /// Runs this effect with `value` stored under the service ID `id`.
    public func providingService(_ id: String, _ value: Any) -> Effect {
        let value = Box(value)
        return updateContext { $0.adding(id, value.value) }
    }

    /// Runs this effect with `reference` set to `value`.
    public func locally(_ reference: Reference, _ value: Any) -> Effect {
        providingService(reference.id, value)
    }

    /// Runs this effect with every value of `context` added to the fiber's context.
    public func providingContext(_ context: Context) -> Effect {
        updateContext { $0.merging(context) }
    }

    /// Runs this effect with the context `transform` returns for the fiber's context; the
    /// fiber's context is restored when the effect ends.
    public func updateContext(_ transform: @escaping @Sendable (Context) throws -> Context)
        -> Effect
    {
        Effect(.updateContext(transform), child: self)
    }
}

/// The defect raised when an effect reads a service that no context provides.
public struct MissingServiceDefect: Error, Sendable, Equatable, CustomStringConvertible {
    /// The ID of the missing service.
    public let id: String

    /// Describes the missing service with ID `id`.
    public init(id: String) {
        self.id = id
    }

    /// A sentence naming the missing service.
    public var description: String {
        "Service not found: \(id)"
    }
}
