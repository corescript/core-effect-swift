import SwiftSyntax

/// The access modifier, with a trailing space, that declarations generated for `decl` take:
/// its own, except that `private` becomes `fileprivate` so the generated declarations stay
/// visible beside it, and `open` becomes `public`.
func generatedAccess(of decl: some WithModifiersSyntax) -> String {
    for modifier in decl.modifiers {
        switch modifier.name.tokenKind {
        case .keyword(.public), .keyword(.open): return "public "
        case .keyword(.package): return "package "
        case .keyword(.fileprivate), .keyword(.private): return "fileprivate "
        case .keyword(.internal): return ""
        default: continue
        }
    }
    return ""
}

/// The access modifier for members `decl` must expose to satisfy public requirements: its own
/// when it is `public` or `package`, and none otherwise.
func memberAccess(of decl: some WithModifiersSyntax) -> String {
    let access = generatedAccess(of: decl)
    return access == "fileprivate " ? "" : access
}
