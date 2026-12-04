import SwiftSyntax
import SwiftSyntaxBuilder

/// Lowers the statements of one effect block into a chain of continuations over `__scope`.
///
/// Every lowered statement list is code that returns the effect running the rest of the
/// program: a `#yield` becomes `let __effect_N = __scope.lift(…)` followed by
/// `return __scope.bind(__effect_N) { value in <the rest> }`, `return` becomes
/// `return __scope.succeed(…)`, and statements without effects stay as they are.
final class BlockLowering {
    /// Lowers an effect block nested in this one, reporting into the log it is given.
    typealias NestedLowering = (MacroExpansionExprSyntax, inout DiagnosticLog) -> String?

    var log = DiagnosticLog()
    let analysis = ControlFlowAnalysis()
    /// How the block's closure captures `self`, such as `self` for `[self]`, which every closure
    /// the lowering creates captures the same way.
    let selfCapture: String?
    private let lowerNested: NestedLowering
    /// The lowered blocks nested in this one, by their source.
    private var nestedBlocks: [String: ExprSyntax] = [:]
    private var temporaryCount = 0
    private var joinCount = 0

    init(selfCapture: String?, lowerNested: @escaping NestedLowering) {
        self.selfCapture = selfCapture
        self.lowerNested = lowerNested
    }

    /// The start of a closure the lowering creates, `{ parameters in`.
    ///
    /// Swift allows implicit `self` in an escaping closure only when the closure itself captures
    /// `self`, so each one repeats the block's `[self]`, and uses it, so that Swift does not warn
    /// about a capture the closure's own code never uses.
    func closureHead(_ parameters: String = "") -> String {
        guard let selfCapture else {
            return parameters.isEmpty ? "{" : "{ \(parameters) in"
        }
        let head = parameters.isEmpty ? "[\(selfCapture)]" : "[\(selfCapture)] \(parameters)"
        return "{ \(head) in\n_ = self"
    }

    /// The body of the closure the block's `__gen` call runs, for the block's `statements`.
    func lowerBody(_ statements: CodeBlockItemListSyntax) -> String {
        log = BlockScanner.scan(statements, log: log)
        log = TryScanner.scan(statements, analysis: analysis, log: log)
        for nested in NestedBlockFinder.blocks(in: statements) {
            if let code = lowerNested(nested, &log) {
                nestedBlocks[nested.trimmedDescription] = formattedExpression(code)
            }
        }
        var context = LoweringContext(tail: .code(succeedCode("()")))
        context.implicitReturn = statements.count == 1
        return lower(Array(statements)[...], context)
    }

    /// The code for `items` and everything after them.
    func lower(_ items: ArraySlice<CodeBlockItemSyntax>, _ context: LoweringContext) -> String {
        guard let item = items.first else {
            return tailCode(context.tail)
        }
        let rest = items.dropFirst()
        let parsed = Statement(item)
        if context.implicitReturn, rest.isEmpty, let value = implicitValue(of: parsed) {
            return lowerImplicitReturn(value, context)
        }
        let node = parsed.node
        let label = parsed.label
        let explicit = context.explicit()
        switch node.as(SyntaxEnum.self) {
        case .deferStmt(let statement):
            return lowerDefer(statement, rest: rest, explicit)
        case .variableDecl(let decl):
            return lowerVariable(decl, binding: decl.bindings.startIndex, rest: rest, explicit)
        case .returnStmt(let statement):
            return lowerReturn(statement, explicit)
        case .throwStmt(let statement):
            return lowerThrow(statement, explicit)
        case .breakStmt(let statement):
            return lowerJump(
                statement.breakKeyword,
                label: statement.label,
                isBreak: true,
                explicit
            )
        case .continueStmt(let statement):
            return lowerJump(
                statement.continueKeyword,
                label: statement.label,
                isBreak: false,
                explicit
            )
        case .fallThroughStmt(let statement):
            log.report(.fallthroughInLoweredSwitch, at: statement)
            return ""
        case .guardStmt(let statement):
            return lowerGuard(statement, rest: rest, explicit)
        case .ifExpr(let expression) where context.implicitReturn || needsLowering(expression):
            return lowerIf(expression, label: label, rest: rest, context)
        case .switchExpr(let expression) where context.implicitReturn || needsLowering(expression):
            return lowerSwitch(expression, label: label, rest: rest, context)
        case .forStmt(let loop) where needsLowering(loop):
            return lowerFor(loop, label: label, rest: rest, explicit)
        case .whileStmt(let loop) where needsLowering(loop):
            return lowerWhile(loop, label: label, rest: rest, explicit)
        case .repeatStmt(let loop) where needsLowering(loop):
            return lowerRepeat(loop, label: label, rest: rest, explicit)
        case .doStmt(let statement) where needsLowering(statement):
            return lowerDo(statement, label: label, rest: rest, explicit)
        case .ifConfigDecl(let decl) where needsLowering(decl):
            log.report(.ifConfigInBlock, at: decl)
            return lower(rest, explicit)
        default:
            if analysis.containsYield(node) {
                return lowerExpressionStatement(item, rest: rest, explicit)
            }
            return unchanged(item, rest: rest, explicit)
        }
    }

    /// `item` as written, followed by the rest of the list.
    func unchanged(
        _ item: CodeBlockItemSyntax,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        let text = render(item, context)
        if rest.isEmpty && !mayFallThrough([item]) {
            return text
        }
        return text + "\n" + lower(rest, context.shadowing(declaredNames(by: item)))
    }

    // MARK: Building blocks

    func needsLowering(_ node: some SyntaxProtocol) -> Bool {
        analysis.needsLowering(node)
    }

    /// `node` with its `#yield`s replaced by temporaries, and those `#yield`s in the order they
    /// run.
    func lift(_ node: some SyntaxProtocol, _ context: LoweringContext) -> LiftedNode {
        guard analysis.containsYield(node) else {
            return LiftedNode(yields: [], node: Syntax(node))
        }
        log = YieldOrderChecker.check(node, log: log)
        let lifter = YieldLifter { [unowned self] in makeYieldIndex() }
        let rewritten = lifter.rewrite(node)
        return LiftedNode(yields: lifter.yields, node: rewritten)
    }

    /// A fresh index for the temporary and the effect of a lifted `#yield`.
    func makeYieldIndex() -> Int {
        defer { temporaryCount += 1 }
        return temporaryCount
    }

    /// `body` run after each of `yields` in turn, each bound to its temporary, or the last one to
    /// `finalParameter` when given.
    ///
    /// Each yielded effect is a statement of its own, so Swift type-checks it, and the
    /// continuation after it, once its own types are known rather than as part of one expression
    /// spanning the rest of the block.
    func emitBinds(
        _ yields: some Collection<LiftedYield>,
        finalParameter: String? = nil,
        body: String,
        _ context: LoweringContext
    ) -> String {
        var code = body
        for (index, lifted) in yields.enumerated().reversed() {
            let isLast = index == yields.count - 1
            let parameter = isLast ? finalParameter ?? lifted.temporary : lifted.temporary
            code = """
                let \(lifted.effect) = \(liftCode(lifted, context))
                return __scope.bind(\(lifted.effect)) \(closureHead(parameter))
                \(code)
                }
                """
        }
        return code
    }

    /// `__scope.lift(…)` of the effect `lifted` yields, which type-checks only when the block can
    /// yield it: its failure converts to the block's, and the block's requirements include its.
    func liftCode(_ lifted: LiftedYield, _ context: LoweringContext) -> String {
        "__scope.lift(__resolveYield(\(render(lifted.argument, context))), { $0 })"
    }

    /// The source of `node` with its boxed variables read through their boxes and its nested
    /// effect blocks lowered.
    func render(_ node: some SyntaxProtocol, _ context: LoweringContext) -> String {
        guard !context.boxed.isEmpty || !nestedBlocks.isEmpty else {
            return node.trimmedDescription
        }
        let renamer = BoxRenamer(boxed: context.boxed, nestedBlocks: nestedBlocks)
        return renamer.rewrite(node).trimmedDescription
    }

    /// A fresh name for a join continuation, with `prefix`.
    func makeJoinName(_ prefix: String = "__join") -> String {
        defer { joinCount += 1 }
        return "\(prefix)_\(joinCount)"
    }

    /// `let name = __scope.join { <code> }`, declaring a continuation several branches call.
    func joinDeclaration(_ name: String, _ code: String) -> String {
        "let \(name) = __scope.join \(closureHead())\n\(code)\n}\n"
    }
}

/// A node with its `#yield`s lifted out.
struct LiftedNode {
    let yields: [LiftedYield]
    let node: Syntax

    var expression: ExprSyntax {
        node.as(ExprSyntax.self) ?? ExprSyntax("\(raw: node.trimmedDescription)")
    }
}

/// The value a statement produces when it is the last of a list that returns it implicitly.
private func implicitValue(of statement: Statement) -> ExprSyntax? {
    guard statement.label == nil, let expression = statement.node.as(ExprSyntax.self) else {
        return nil
    }
    if expression.is(IfExprSyntax.self) || expression.is(SwitchExprSyntax.self) {
        return nil
    }
    return expression
}
