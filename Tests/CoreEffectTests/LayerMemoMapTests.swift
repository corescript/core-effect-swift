import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Layer.test.ts`, describe "MemoMap".
@Suite("Layer MemoMap", .timeLimit(.minutes(1)))
struct LayerMemoMapTests {
    typealias Fixtures = LayerFixtures

    /// Operation budgets that make a fiber yield after every few operations, so that sweeping
    /// them moves an interruption through every step of a build.
    private static let budgets = 3..<64

    @Test("retrying a buildWithMemoMap effect keeps the resource alive until its scope closes")
    func retriedBuildKeepsItsResource() async throws {
        let attempts = Fixtures.Counter()
        let layer = Layer.effect(
            "Resource",
            .suspend {
                guard attempts.increment() > 1 else { return .fail("transient") }
                return .acquireRelease(acquire: .sync { Ref(true) }) { resource, _ in
                    (resource as! Ref).set(false)
                }
            }
        )
        let owner = Scope()
        let build = Layer.build(layer, in: owner, memoMap: MemoMap())
        let context = try await value(build.catch { _ in build }, as: Context.self)
        let resource = try #require(context["Resource"] as? Ref)
        #expect(resource.getSync() as? Bool == true)
        _ = try await run(owner.close(.void))
        #expect(resource.getSync() as? Bool == false)
    }

    @Test("memoizes composed layers by identity")
    func memoizesComposedLayers() async throws {
        let builds = Fixtures.Counter()
        let probe = Layer { _, _ in
            .sync {
                builds.increment()
                return Context().adding("Probe", "x")
            }
        }
        let dep = Layer.succeed("Dep", 1)
        let provided = probe.providing(dep)
        _ = try await run(Fixtures.buildScoped(.merge([provided, provided])))
        #expect(builds.value == 1)

        let merged = Layer.merge([probe, dep])
        _ = try await run(Fixtures.buildScoped(.merge([merged, merged])))
        #expect(builds.value == 2)

        _ = try await run(Fixtures.buildScoped(.merge([provided, .fresh(provided)])))
        #expect(builds.value == 4)
    }

    @Test("interrupting a build does not hang current or later requesters")
    func interruptedBuildDoesNotHang() async throws {
        for ops in Self.budgets {
            let memoMap = MemoMap()
            let layer = Layer.effect("Shared", .succeed(1))
            let first = try await forkImmediately(
                Layer.build(layer, in: Scope(), memoMap: memoMap)
                    .locally(References.maxOpsBeforeYield, ops)
            )
            let waiter = try await forkImmediately(
                Layer.build(layer, in: Scope(), memoMap: memoMap)
            )
            _ = try await run(first.interrupt)
            let later = try await forkImmediately(Layer.build(layer, in: Scope(), memoMap: memoMap))
            _ = await waiter.awaitExit()
            _ = await later.awaitExit()
        }
    }

    @Test("an interrupted reuse does not keep the shared layer alive", arguments: [false, true])
    func interruptedReuseReleases(closed: Bool) async throws {
        for ops in Self.budgets {
            let released = Ref(0)
            let memoMap = MemoMap()
            let layer = Fixtures.releaseCounted(released)
            let (scope1, scope2) = (Scope(), Scope())
            _ = try await run(Layer.build(layer, in: scope1, memoMap: memoMap))
            if closed { _ = try await run(scope2.close(.void)) }
            let reuse = try await forkImmediately(
                Layer.build(layer, in: scope2, memoMap: memoMap)
                    .locally(References.maxOpsBeforeYield, ops)
            )
            _ = try await run(reuse.interrupt)
            if !closed { _ = try await run(scope2.close(.void)) }
            _ = try await run(scope1.close(.void))
            #expect(released.getSync() as? Int == 1, "closed scope: \(closed), \(ops) ops")
        }
    }

    @Test("running a get effect twice does not release the shared layer early")
    func reusedGetKeepsTheLayer() async throws {
        let released = Ref(0)
        let memoMap = MemoMap()
        let layer = Fixtures.releaseCounted(released)
        let (scope1, scope2) = (Scope(), Scope())
        _ = try await run(Layer.build(layer, in: scope1, memoMap: memoMap))
        let reuse = try #require(memoMap.existingBuild(of: layer, in: scope2))
        _ = try await run(reuse.andThen(reuse))
        _ = try await run(scope2.close(.void))
        #expect(released.getSync() as? Int == 0)
        _ = try await run(scope1.close(.void))
        #expect(released.getSync() as? Int == 1)
    }

    @Test("a get effect that never runs does not keep the shared layer alive")
    func unrunGetReleases() async throws {
        let released = Ref(0)
        let memoMap = MemoMap()
        let layer = Fixtures.releaseCounted(released)
        let (scope1, scope2) = (Scope(), Scope())
        _ = try await run(Layer.build(layer, in: scope1, memoMap: memoMap))
        #expect(memoMap.existingBuild(of: layer, in: scope2) != nil)
        _ = try await run(scope2.close(.void))
        _ = try await run(scope1.close(.void))
        #expect(released.getSync() as? Int == 1)
    }

    @Test("does not memoize a build before its Effect executes")
    func buildIsLazy() {
        let memoMap = MemoMap()
        let layer = Layer.discarding(.void)
        _ = Layer.build(layer, in: Scope(), memoMap: memoMap)
        #expect(memoMap.existingBuild(of: layer, in: Scope()) == nil)
    }

    @Test("memoizes suspend across builds")
    func memoizesSuspend() async throws {
        let log = Log()
        let evaluated = Fixtures.Counter()
        let layer = Layer.suspend {
            evaluated.increment()
            return Fixtures.module(1, log)
        }
        let memoMap = MemoMap()
        let (scope1, scope2) = (Scope(), Scope())
        _ = try await run(Layer.build(layer, in: scope1, memoMap: memoMap))
        _ = try await run(Layer.build(layer, in: scope2, memoMap: memoMap))
        _ = try await run(scope2.close(.void))
        #expect(evaluated.value == 1)
        #expect(log.entries == [Fixtures.acquiring(1)])
        _ = try await run(scope1.close(.void))
        #expect(log.entries == [Fixtures.acquiring(1), Fixtures.releasing(1)])
    }

    @Test("memoizes layer across builds")
    func memoizesAcrossBuilds() async throws {
        let log = Log()
        let layer1 = Fixtures.module(1, log)
        let layer2 = Fixtures.module(2, log).providing(layer1)
        let memoMap = MemoMap()
        let (scope1, scope2) = (Scope(), Scope())
        _ = try await run(Layer.build(layer1, in: scope1, memoMap: memoMap))
        _ = try await run(Layer.build(layer2, in: scope2, memoMap: memoMap))
        _ = try await run(scope2.close(.void))
        _ = try await run(Layer.build(layer2, in: scope1, memoMap: memoMap))
        _ = try await run(scope1.close(.void))
        #expect(
            log.entries == [
                Fixtures.acquiring(1), Fixtures.acquiring(2), Fixtures.releasing(2),
                Fixtures.acquiring(2), Fixtures.releasing(2), Fixtures.releasing(1),
            ]
        )
    }

    @Test("layers are not released early")
    func notReleasedEarly() async throws {
        let log = Log()
        let layer1 = Fixtures.module(1, log)
        let layer2 = Fixtures.module(2, log).providing(layer1)
        let memoMap = MemoMap()
        let (scope1, scope2) = (Scope(), Scope())
        _ = try await run(Layer.build(layer1, in: scope1, memoMap: memoMap))
        _ = try await run(Layer.build(layer2, in: scope2, memoMap: memoMap))
        _ = try await run(scope1.close(.void))
        _ = try await run(scope2.close(.void))
        #expect(
            log.entries == [
                Fixtures.acquiring(1), Fixtures.acquiring(2),
                Fixtures.releasing(2), Fixtures.releasing(1),
            ]
        )
    }

    @Test("forked memo maps reuse parent layers but isolate child layers")
    func forkedMemoMapsIsolateChildLayers() async throws {
        let log = Log()
        let parent = try await value(MemoMap.make(), as: MemoMap.self)
        let child = try await value(parent.fork(), as: MemoMap.self)
        let (scope1, scope2) = (Scope(), Scope())
        let parentLayer = Fixtures.module(1, log)
        let childLayer = Fixtures.module(2, log)
        _ = try await run(Layer.build(parentLayer, in: scope1, memoMap: parent))
        _ = try await run(Layer.build(parentLayer, in: scope2, memoMap: child))
        _ = try await run(Layer.build(childLayer, in: scope2, memoMap: child))
        _ = try await run(Layer.build(childLayer, in: scope1, memoMap: parent))
        _ = try await run(scope2.close(.void))
        _ = try await run(scope1.close(.void))
        #expect(
            log.entries == [
                Fixtures.acquiring(1), Fixtures.acquiring(2), Fixtures.acquiring(2),
                Fixtures.releasing(2), Fixtures.releasing(2), Fixtures.releasing(1),
            ]
        )
    }

    @Test("forked memo maps build fresh layers again but reuse other parent layers")
    func forkedMemoMapsRebuildFreshLayers() async throws {
        let log = Log()
        let freshLayer = Fixtures.module(1, log)
        let sharedLayer = Fixtures.module(2, log)
        let parent = MemoMap()
        let child = parent.forkSync(fresh: [freshLayer])
        let (scope1, scope2) = (Scope(), Scope())
        _ = try await run(Layer.build(freshLayer, in: scope1, memoMap: parent))
        _ = try await run(Layer.build(sharedLayer, in: scope1, memoMap: parent))
        _ = try await run(Layer.build(freshLayer, in: scope2, memoMap: child))
        _ = try await run(Layer.build(sharedLayer, in: scope2, memoMap: child))
        _ = try await run(scope2.close(.void))
        _ = try await run(scope1.close(.void))
        #expect(
            log.entries == [
                Fixtures.acquiring(1), Fixtures.acquiring(2), Fixtures.acquiring(1),
                Fixtures.releasing(1), Fixtures.releasing(2), Fixtures.releasing(1),
            ]
        )
    }
}
