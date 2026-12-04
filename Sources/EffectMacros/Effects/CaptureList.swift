import SwiftSyntax

/// The capture list of an effect block's `__gen` closure: the block's own, and the `self`
/// capture of the block it is nested in when it does not capture `self` itself.
struct CaptureList {
    /// How every closure of the block captures `self`, such as `self` or `unowned self`; `nil`
    /// when it does not, or captures it `weak`.
    let selfCapture: String?
    /// `[items] ` for the `__gen` closure, or `""`.
    let text: String

    init(_ clause: ClosureCaptureClauseSyntax?, inheriting inherited: String?) {
        let own = clause?.items.map { $0.with(\.trailingComma, nil) } ?? []
        var items = own.map(\.trimmedDescription)
        let ownSelf = own.first { item in
            item.name.tokenKind == .keyword(.self) && item.initializer == nil
        }
        if let ownSelf {
            let isWeak = ownSelf.specifier?.specifier.tokenKind == .keyword(.weak)
            selfCapture = isWeak ? nil : ownSelf.trimmedDescription
        } else {
            selfCapture = inherited
            items += inherited.map { [$0] } ?? []
        }
        text = items.isEmpty ? "" : "[\(items.joined(separator: ", "))] "
    }
}
