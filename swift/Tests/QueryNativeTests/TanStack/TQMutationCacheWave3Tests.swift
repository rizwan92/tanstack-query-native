import XCTest
@testable import QueryNative

/// Wave 3 ports of TanStack `mutationCache.test.tsx`, `cacheGc.test.tsx` (mutation timers),
/// `mutation.test.tsx` and `mutationObserver.test.tsx` rows that need the public mutation cache.
@MainActor
final class TQMutationCacheWave3Tests: XCTestCase {
    private typealias Hook = (name: String, variables: String?, result: String?, mutation: ObjectIdentifier?, key: QueryKey?)

    private func sleepThen<T: Sendable>(_ clock: ManualQueryClock, _ ms: Int64, _ value: T) -> @Sendable (String, MutationFunctionContext) async throws -> T {
        { _, _ in
            try await clock.sleep(milliseconds: ms)
            return value
        }
    }

    // MARK: global callbacks

    func test_TQ_mutationCache_1_cacheOnErrorAndOnSettledWithMutation() async {
        let hooks = Recorder<Hook>()
        let env = TestEnv(mutationCacheConfig: MutationCacheConfig(
            onSuccess: { _, _, _, _, _ in hooks.append(("success", nil, nil, nil, nil)) },
            onError: { error, variables, result, mutation, context in
                XCTAssertEqual((error as? TestError)?.message, "error")
                XCTAssertNil(context.meta)
                hooks.append(("error", variables as? String, result as? String, ObjectIdentifier(mutation), context.mutationKey))
            },
            onSettled: { data, error, variables, result, mutation, context in
                XCTAssertNil(data)
                XCTAssertNotNil(error)
                hooks.append(("settled", variables as? String, result as? String, ObjectIdentifier(mutation), context.mutationKey))
            }
        ))
        let clock = env.clock
        let mutation = env.client.mutationCache.build(MutationOptions<String, String, String>(
            mutationKey: ["k"],
            mutationFn: { _, _ in
                try await clock.sleep(milliseconds: 10)
                throw TestError("error")
            },
            onMutate: { _, _ in "result" }
        ))
        let run = Task { try await mutation.execute("vars") }
        await waitForSleepers(clock, 2)
        await env.advance(10)
        _ = try? await run.value
        let id = ObjectIdentifier(env.client.mutationCache.getAll()[0])
        XCTAssertEqual(hooks.values.map(\.name), ["error", "settled"])
        for hook in hooks.values {
            XCTAssertEqual(hook.variables, "vars")
            XCTAssertEqual(hook.result, "result")
            XCTAssertEqual(hook.mutation, id)
            XCTAssertEqual(hook.key, ["k"])
        }
    }

    func test_TQ_mutationCache_2_errorCallbacksAreAwaitedBeforeOptionHooks() async {
        let states = Recorder<Int>()
        let clockBox = Box<ManualQueryClock?>(nil)
        let env = TestEnv(mutationCacheConfig: MutationCacheConfig(
            onError: { _, _, _, _, _ in
                try await clockBox.value!.sleep(milliseconds: 10)
                states.append(1); states.append(2)
            },
            onSettled: { _, _, _, _, _, _ in
                try await clockBox.value!.sleep(milliseconds: 10)
                states.append(5); states.append(6)
            }
        ))
        let clock = env.clock
        clockBox.value = clock
        let mutation = env.client.mutationCache.build(MutationOptions<String, String, Void>(
            mutationKey: ["k"],
            mutationFn: { _, _ in
                try await clock.sleep(milliseconds: 10)
                throw TestError("error")
            },
            onError: { _, _, _, _ in
                try await clock.sleep(milliseconds: 10)
                states.append(3); states.append(4)
            },
            onSettled: { _, _, _, _, _ in
                try await clock.sleep(milliseconds: 10)
                states.append(7); states.append(8)
            }
        ))
        let run = Task { try await mutation.execute("vars") }
        await settle()
        await env.advance(50)
        _ = try? await run.value
        XCTAssertEqual(states.values, [1, 2, 3, 4, 5, 6, 7, 8])
    }

    func test_TQ_mutationCache_3_cacheOnSuccessAndOnSettledWithMutation() async {
        let hooks = Recorder<Hook>()
        let datas = Recorder<Int?>()
        let env = TestEnv(mutationCacheConfig: MutationCacheConfig(
            onSuccess: { data, variables, result, mutation, context in
                datas.append(data as? Int)
                hooks.append(("success", variables as? String, result as? String, ObjectIdentifier(mutation), context.mutationKey))
            },
            onError: { _, _, _, _, _ in hooks.append(("error", nil, nil, nil, nil)) },
            onSettled: { data, error, variables, result, mutation, context in
                datas.append(data as? Int)
                XCTAssertNil(error)
                hooks.append(("settled", variables as? String, result as? String, ObjectIdentifier(mutation), context.mutationKey))
            }
        ))
        let clock = env.clock
        let mutation = env.client.mutationCache.build(MutationOptions<Int, String, String>(
            mutationKey: ["k"], mutationFn: sleepThen(clock, 10, 5), onMutate: { _, _ in "result" }
        ))
        let run = Task { try await mutation.execute("vars") }
        await waitForSleepers(clock, 2)
        await env.advance(10)
        _ = try? await run.value
        let id = ObjectIdentifier(env.client.mutationCache.getAll()[0])
        XCTAssertEqual(hooks.values.map(\.name), ["success", "settled"])
        XCTAssertEqual(datas.values, [5, 5])
        for hook in hooks.values {
            XCTAssertEqual(hook.variables, "vars")
            XCTAssertEqual(hook.result, "result")
            XCTAssertEqual(hook.mutation, id)
            XCTAssertEqual(hook.key, ["k"])
        }
    }

    func test_TQ_mutationCache_4_successCallbacksAreAwaitedBeforeOptionHooks() async {
        let states = Recorder<Int>()
        let clockBox = Box<ManualQueryClock?>(nil)
        let env = TestEnv(mutationCacheConfig: MutationCacheConfig(
            onSuccess: { _, _, _, _, _ in
                try await clockBox.value!.sleep(milliseconds: 10)
                states.append(1); states.append(2)
            },
            onSettled: { _, _, _, _, _, _ in
                try await clockBox.value!.sleep(milliseconds: 10)
                states.append(5); states.append(6)
            }
        ))
        let clock = env.clock
        clockBox.value = clock
        let mutation = env.client.mutationCache.build(MutationOptions<Int, String, Void>(
            mutationKey: ["k"],
            mutationFn: sleepThen(clock, 10, 5),
            onSuccess: { _, _, _, _ in
                try await clock.sleep(milliseconds: 10)
                states.append(3); states.append(4)
            },
            onSettled: { _, _, _, _, _ in
                try await clock.sleep(milliseconds: 10)
                states.append(7); states.append(8)
            }
        ))
        let run = Task { try await mutation.execute("vars") }
        await settle()
        await env.advance(50)
        _ = try? await run.value
        XCTAssertEqual(states.values, [1, 2, 3, 4, 5, 6, 7, 8])
    }

    func test_TQ_mutationCache_5_cacheOnMutateGetsVariablesAndMutation() async {
        let calls = Recorder<Hook>()
        let env = TestEnv(mutationCacheConfig: MutationCacheConfig(
            onMutate: { variables, mutation, context in
                XCTAssertNil(context.meta)
                calls.append(("mutate", variables as? String, nil, ObjectIdentifier(mutation), context.mutationKey))
            }
        ))
        let mutation = env.client.mutationCache.build(MutationOptions<Int, String, String>(
            mutationKey: ["k"], mutationFn: sleepThen(env.clock, 10, 5), onMutate: { _, _ in "result" }
        ))
        let run = Task { try await mutation.execute("vars") }
        await waitUntil { calls.count == 1 }
        XCTAssertEqual(calls.values.first?.variables, "vars")
        XCTAssertEqual(calls.values.first?.mutation, ObjectIdentifier(env.client.mutationCache.getAll()[0]))
        XCTAssertEqual(calls.values.first?.key, ["k"])
        await env.advance(10)
        _ = try? await run.value
    }

    func test_TQ_mutationCache_6_cacheOnMutateIsAwaitedBeforeOptionOnMutate() async {
        let states = Recorder<Int>()
        let clockBox = Box<ManualQueryClock?>(nil)
        let env = TestEnv(mutationCacheConfig: MutationCacheConfig(
            onMutate: { _, _, _ in
                try await clockBox.value!.sleep(milliseconds: 10)
                states.append(1); states.append(2)
            }
        ))
        let clock = env.clock
        clockBox.value = clock
        let mutation = env.client.mutationCache.build(MutationOptions<Int, String, Void>(
            mutationKey: ["k"],
            mutationFn: sleepThen(clock, 10, 5),
            onMutate: { _, _ in
                try await clock.sleep(milliseconds: 10)
                states.append(3); states.append(4)
            }
        ))
        let run = Task { try await mutation.execute("vars") }
        await settle()
        await env.advance(20)
        XCTAssertEqual(states.values, [1, 2, 3, 4])
        await env.advance(10)
        _ = try? await run.value
    }

    // MARK: find / findAll

    func test_TQ_mutationCache_8_findFiltersCorrectly() {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let mutation = cache.build(MutationOptions<Int, String, Void>(mutationKey: ["mutation", "vars"], mutationFn: { _, _ in 1 }))
        XCTAssertTrue(cache.find(MutationFilters(mutationKey: ["mutation", "vars"])) === mutation)
        XCTAssertTrue(cache.find(MutationFilters(mutationKey: ["mutation"], exact: false)) === mutation)
        XCTAssertNil(cache.find(MutationFilters(mutationKey: ["unknown"])))
        XCTAssertTrue(cache.find(MutationFilters(predicate: { $0.mutationKey?.parts.first == "mutation" })) === mutation)
    }

    func test_TQ_mutationCache_9_findAllFiltersCorrectly() {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let first = cache.build(MutationOptions<Int, Int, Void>(mutationKey: ["a", 1], mutationFn: { v, _ in v }))
        let second = cache.build(MutationOptions<Int, Int, Void>(mutationKey: ["a", 2], mutationFn: { v, _ in v }))
        _ = cache.build(MutationOptions<Int, Int, Void>(mutationKey: ["b"], mutationFn: { v, _ in v }))
        XCTAssertEqual(cache.findAll(MutationFilters(mutationKey: ["a"], exact: false)).count, 2)
        XCTAssertTrue(cache.find(MutationFilters(mutationKey: ["a", 1])) === first)
        let byPredicate = cache.findAll(MutationFilters(predicate: { $0.mutationKey?.parts.last == 2 }))
        XCTAssertEqual(byPredicate.count, 1)
        XCTAssertTrue(byPredicate.first === second)
        XCTAssertTrue(cache.findAll(MutationFilters(mutationKey: ["unknown"])).isEmpty)
    }

    // MARK: gcTime

    func test_TQ_mutationCache_10_unusedMutationRemovedAfterGcTime() async {
        let env = TestEnv()
        let successes = Counter()
        let clock = env.clock
        let mutation = env.client.mutationCache.build(MutationOptions<Int, Int, Void>(
            mutationKey: ["a", 1],
            mutationFn: { v, _ in
                try await clock.sleep(milliseconds: 10)
                return v
            },
            onSuccess: { _, _, _, _ in successes.increment() },
            gcTime: 10
        ))
        let run = Task { try await mutation.execute(1) }
        await waitForSleepers(clock, 2)
        await env.advance(10)
        _ = try? await run.value
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1)
        await env.advance(10)
        XCTAssertEqual(env.client.mutationCache.getAll().count, 0)
        XCTAssertEqual(successes.value, 1)
    }

    func test_TQ_mutationCache_11_notRemovedWhileObserverSubscribed() async {
        let env = TestEnv()
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { [clock = env.clock] v, _ in
                try await clock.sleep(milliseconds: 10)
                return v
            }, gcTime: 10
        ))
        let unsubscribe = observer.subscribe { _ in }
        XCTAssertEqual(env.client.mutationCache.getAll().count, 0)
        observer.mutate(1)
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1)
        unsubscribe.cancel()
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1)
        await env.advance(10)
        XCTAssertEqual(env.client.mutationCache.getAll().count, 0)
    }

    func test_TQ_mutationCache_12_pendingMutationCollectedAfterItFinishes() async {
        let env = TestEnv()
        let successes = Counter()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, Int, Void>(
            mutationFn: { [clock = env.clock] _, _ in
                try await clock.sleep(milliseconds: 10)
                return "data"
            }, onSuccess: { _, _, _, _ in successes.increment() }, gcTime: 10
        ))
        let unsubscribe = observer.subscribe { _ in }
        observer.mutate(1)
        unsubscribe.cancel()
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { successes.value == 1 }
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1, "not removed while pending")
        await env.advance(10)
        XCTAssertEqual(env.client.mutationCache.getAll().count, 0, "removed gcTime after it finished")
        XCTAssertEqual(successes.value, 1)
    }

    func test_TQ_mutationCache_13_gcTimeZeroStillRunsCallbacks() async {
        let env = TestEnv()
        let successes = Counter()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, Int, Void>(
            mutationFn: { [clock = env.clock] _, _ in
                try await clock.sleep(milliseconds: 10)
                return "data"
            }, onSuccess: { _, _, _, _ in successes.increment() }, gcTime: 0
        ))
        let unsubscribe = observer.subscribe { _ in }
        observer.mutate(1)
        unsubscribe.cancel()
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { env.client.mutationCache.getAll().isEmpty }
        XCTAssertEqual(successes.value, 1)
    }

    // MARK: events, remove, clear

    func test_TQ_mutationCache_14_clearSendsRemovedPerMutationAfterAllAreGone() {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let first = cache.build(MutationOptions<Int, Int, Void>())
        let second = cache.build(MutationOptions<Int, Int, Void>())
        let seen = Recorder<(MutationCacheEvent.Kind, ObjectIdentifier?, Int)>()
        let subscription = cache.subscribe { (event: MutationCacheEvent) in
            seen.append((event.kind, event.mutation.map { ObjectIdentifier($0) }, cache.getAll().count))
        }
        cache.clear()
        XCTAssertEqual(seen.values.map(\.0), [.removed, .removed])
        XCTAssertEqual(seen.values.map(\.1), [ObjectIdentifier(first), ObjectIdentifier(second)])
        XCTAssertEqual(seen.values.map(\.2), [0, 0])
        XCTAssertTrue(cache.getAll().isEmpty)
        subscription.cancel()
    }

    func test_TQ_mutationCache_15_mutationsAddedByRemovalListenersSurviveClear() {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let original = cache.build(MutationOptions<Int, Int, Void>())
        let originalID = ObjectIdentifier(original)
        let subscription = cache.subscribe { (event: MutationCacheEvent) in
            if event.kind == .removed, event.mutation.map({ ObjectIdentifier($0) }) == originalID {
                _ = cache.build(MutationOptions<Int, Int, Void>(mutationKey: ["new"]))
            }
        }
        cache.clear()
        XCTAssertEqual(cache.getAll().count, 1)
        XCTAssertEqual(cache.getAll().first?.mutationKey, ["new"])
        subscription.cancel()
    }

    func test_TQ_mutationCache_16_removeDropsOnlyThatMutationFromItsScope() {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let first = cache.build(MutationOptions<String, Int, Void>(mutationFn: { _, _ in "data1" }, scope: "scope1"))
        let second = cache.build(MutationOptions<String, Int, Void>(mutationFn: { _, _ in "data2" }, scope: "scope1"))
        XCTAssertEqual(cache.getAll().count, 2)
        XCTAssertFalse(cache.isFirstInScope(second))
        cache.remove(first)
        XCTAssertEqual(cache.getAll().count, 1)
        XCTAssertTrue(cache.getAll().first === second)
        XCTAssertTrue(cache.isFirstInScope(second), "the next one in the scope can run")
    }

    func test_TQ_mutationCache_17_removingOnlyScopedMutationDeletesScope() async throws {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let mutation = cache.build(MutationOptions<String, Int, Void>(mutationFn: { _, _ in "data" }, scope: "scope1"))
        XCTAssertEqual(cache.getAll().count, 1)
        cache.remove(mutation)
        XCTAssertEqual(cache.getAll().count, 0)
        let next = cache.build(MutationOptions<String, Int, Void>(mutationFn: { _, _ in "next" }, scope: "scope1"))
        let value = try await next.execute(1)
        XCTAssertEqual(value, "next", "a later mutation of the scope is not blocked")
    }

    func test_TQ_mutationCache_18_removingAbsentMutationStillSendsRemoved() {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let mutation = cache.build(MutationOptions<String, Int, Void>(mutationFn: { _, _ in "data" }))
        cache.remove(mutation)
        XCTAssertEqual(cache.getAll().count, 0)
        let (events, subscription) = recordMutationEvents(cache)
        cache.remove(mutation)
        XCTAssertEqual(cache.getAll().count, 0)
        XCTAssertEqual(events.values.map(\.kind), [.removed])
        XCTAssertTrue(events.values.first?.mutation === mutation)
        subscription.cancel()
    }

    // MARK: cacheGc (mutation timers)

    func test_TQ_cacheGc_1_clearCancelsMutationTimer() async {
        let env = TestEnv()
        _ = env.client.mutationCache.build(MutationOptions<Int, Int, Void>())
        await settle()
        XCTAssertEqual(env.clock.sleeperCount, 1)
        env.client.mutationCache.clear()
        await settle()
        XCTAssertTrue(env.client.mutationCache.getAll().isEmpty)
        XCTAssertEqual(env.clock.sleeperCount, 0)
    }

    func test_TQ_cacheGc_2_removeCancelsMutationTimer() async {
        let env = TestEnv()
        let mutation = env.client.mutationCache.build(MutationOptions<Int, Int, Void>())
        await settle()
        XCTAssertEqual(env.clock.sleeperCount, 1)
        env.client.mutationCache.remove(mutation)
        await settle()
        XCTAssertTrue(env.client.mutationCache.getAll().isEmpty)
        XCTAssertEqual(env.clock.sleeperCount, 0)
    }

    func test_TQ_cacheGc_3_resetAfterClearSchedulesNoTimer() async throws {
        let env = TestEnv()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, Void, Void>(
            mutationFn: { _, _ in "done" }
        ))
        _ = try await observer.mutateAsync(())
        await settle()
        XCTAssertEqual(env.clock.sleeperCount, 0)
        env.client.clear()
        observer.reset()
        await settle()
        XCTAssertEqual(env.clock.sleeperCount, 0)
    }

    // MARK: mutation.test.tsx

    func test_TQ_mutation_6_addingSameObserverTwiceSendsOneEvent() {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>())
        let mutation = cache.build(MutationOptions<Int, Int, Void>())
        let (events, subscription) = recordMutationEvents(cache)
        mutation.addObserver(observer)
        mutation.addObserver(observer)
        XCTAssertEqual(events.values.map(\.kind), [.observerAdded])
        subscription.cancel()
    }

    func test_TQ_mutation_25_throwingGlobalOnSuccessRunsOnErrorPath() async {
        let results = Recorder<String>()
        let mutationError = TestError("mutation-error")
        let env = TestEnv(mutationCacheConfig: MutationCacheConfig(onSuccess: { _, _, _, _, _ in throw mutationError }))
        let clock = env.clock
        let mutation = env.client.mutationCache.build(MutationOptions<String, String, String>(
            mutationKey: ["k"],
            mutationFn: { _, _ in "success" },
            onMutate: { _, _ in
                results.append("onMutate-async")
                try await clock.sleep(milliseconds: 10)
                return "backup"
            },
            onSuccess: { _, _, _, _ in
                results.append("onSuccess-async-start")
                try await clock.sleep(milliseconds: 10)
                throw mutationError
            },
            onError: { _, _, _, _ in
                results.append("onError-async-start")
                try await clock.sleep(milliseconds: 10)
                results.append("onError-async-end")
            },
            onSettled: { _, _, _, _, _ in results.append("onSettled-promise") }
        ))
        let run = Task { try await mutation.execute("vars") }
        await settle()
        await env.advance(30)
        let error: (any Error)?
        do { _ = try await run.value; error = nil } catch let thrown { error = thrown }
        XCTAssertEqual(results.values, ["onMutate-async", "onError-async-start", "onError-async-end", "onSettled-promise"])
        XCTAssertEqual(error as? TestError, mutationError)
    }

    func test_TQ_mutation_27_throwingGlobalOnSettledRunsGlobalOnSettledTwice() async {
        let results = Recorder<String>()
        let reported = Recorder<String>()
        let mutationError = TestError("mutation-error")
        let clockBox = Box<ManualQueryClock?>(nil)
        let env = TestEnv(
            mutationCacheConfig: MutationCacheConfig(onSettled: { _, _, _, _, _, _ in
                results.append("global-onSettled")
                try await clockBox.value!.sleep(milliseconds: 10)
                throw mutationError
            }),
            errorHandler: { reported.append(($0 as? TestError)?.message ?? "\($0)") }
        )
        let clock = env.clock
        clockBox.value = clock
        let mutation = env.client.mutationCache.build(MutationOptions<String, String, String>(
            mutationKey: ["k"],
            mutationFn: { _, _ in "success" },
            onMutate: { _, _ in
                results.append("onMutate-async")
                try await clock.sleep(milliseconds: 10)
                return "backup"
            },
            onSuccess: { _, _, _, _ in
                results.append("onSuccess-async-start")
                try await clock.sleep(milliseconds: 10)
                results.append("onSuccess-async-end")
            },
            onError: { _, _, _, _ in
                results.append("onError-async-start")
                try await clock.sleep(milliseconds: 10)
                results.append("onError-async-end")
            },
            onSettled: { _, _, _, _, _ in results.append("local-onSettled") }
        ))
        let run = Task { try await mutation.execute("vars") }
        await settle()
        await env.advance(50)
        let error: (any Error)?
        do { _ = try await run.value; error = nil } catch let thrown { error = thrown }
        XCTAssertEqual(results.values, [
            "onMutate-async", "onSuccess-async-start", "onSuccess-async-end", "global-onSettled",
            "onError-async-start", "onError-async-end", "global-onSettled", "local-onSettled",
        ])
        XCTAssertEqual(reported.values, ["mutation-error"], "the second throw is reported, not thrown")
        XCTAssertEqual(error as? TestError, mutationError)
    }

    /// D21: hook errors on the error path go to the client's `errorHandler`, in order; the mutation keeps
    /// the error of `onMutate`.
    func test_TQ_mutation_29_errorPathHookErrorsAreReportedSeparately() async {
        let results = Recorder<String>()
        let reported = Recorder<String>()
        let env = TestEnv(
            mutationCacheConfig: MutationCacheConfig(
                onError: { _, _, _, _, _ in throw TestError("global-error-error") },
                onSettled: { _, _, _, _, _, _ in throw TestError("global-settled-error") }
            ),
            errorHandler: { reported.append(($0 as? TestError)?.message ?? "\($0)") }
        )
        let clock = env.clock
        let mutation = env.client.mutationCache.build(MutationOptions<String, String, String>(
            mutationKey: ["k"],
            mutationFn: { _, _ in "success" },
            onMutate: { _, _ in
                results.append("onMutate-async")
                try await clock.sleep(milliseconds: 10)
                throw TestError("mutation-error")
            },
            onSuccess: { _, _, _, _ in results.append("onSuccess-async-start") },
            onError: { _, _, _, _ in
                results.append("onError-async-start")
                try await clock.sleep(milliseconds: 10)
                throw TestError("error-error")
            },
            onSettled: { _, _, _, _, _ in
                results.append("onSettled-promise")
                try await clock.sleep(milliseconds: 10)
                throw TestError("settled-error")
            }
        ))
        let run = Task { try await mutation.execute("vars") }
        await settle()
        await env.advance(30)
        let error: (any Error)?
        do { _ = try await run.value; error = nil } catch let thrown { error = thrown }
        XCTAssertEqual(results.values, ["onMutate-async", "onError-async-start", "onSettled-promise"])
        XCTAssertEqual((error as? TestError)?.message, "mutation-error")
        XCTAssertEqual(reported.values, ["global-error-error", "error-error", "global-settled-error", "settled-error"])
    }

    func test_TQ_mutation_30_keptWhileAnotherObserverRemains() async {
        let env = TestEnv()
        let clock = env.clock
        let options = MutationOptions<String, Void, Void>(mutationFn: { _, _ in
            try await clock.sleep(milliseconds: 10)
            return "data"
        }, gcTime: 10)
        let first = MutationObserver(client: env.client, options: options)
        let unsubscribe = first.subscribe { _ in }
        first.mutate(())
        await waitForSleepers(clock, 1)
        await env.advance(10)
        await waitUntil { first.isSuccess }
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1)
        let mutation = env.client.mutationCache.getAll()[0] as! CachedMutation<String, Void, Void>
        let second = MutationObserver(client: env.client, options: options)
        mutation.addObserver(second)
        unsubscribe.cancel()
        await env.advance(10)
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1)
    }

    // MARK: mutationObserver.test.tsx

    func test_TQ_mutationObserver_2_unsubscribeLetsMutationBeCollected() async {
        let env = TestEnv()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationFn: { [clock = env.clock] text, _ in
                try await clock.sleep(milliseconds: 5)
                return text
            }, gcTime: 10
        ))
        let unsubscribe = observer.subscribe { _ in }
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(env.client.mutationCache.findAll().count, 1)
        unsubscribe.cancel()
        await env.advance(10)
        XCTAssertEqual(env.client.mutationCache.findAll().count, 0)
    }

    func test_TQ_mutationObserver_5_resetLetsMutationBeCollected() async {
        let env = TestEnv()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationFn: { [clock = env.clock] text, _ in
                try await clock.sleep(milliseconds: 5)
                return text
            }, gcTime: 10
        ))
        let unsubscribe = observer.subscribe { _ in }
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(env.client.mutationCache.findAll().count, 1)
        observer.reset()
        await env.advance(10)
        XCTAssertEqual(env.client.mutationCache.findAll().count, 0)
        unsubscribe.cancel()
    }

    func test_TQ_mutationObserver_7_keyChangeLeavesExistingMutationAlone() async {
        let env = TestEnv()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: ["k", "1"],
            mutationFn: { [clock = env.clock] text, _ in
                try await clock.sleep(milliseconds: 5)
                return text
            }
        ))
        let unsubscribe = observer.subscribe { _ in }
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        await waitUntil { observer.isSuccess }
        func first() -> CachedMutation<String, String, Void>? {
            env.client.mutationCache.find(MutationFilters(mutationKey: ["k", "1"])) as? CachedMutation<String, String, Void>
        }
        XCTAssertEqual(first()?.mutationKey, ["k", "1"])
        XCTAssertEqual(first()?.state.status, .success)
        XCTAssertEqual(first()?.state.data, "input")
        observer.setOptions(MutationOptions<String, String, Void>(mutationKey: ["k", "2"]))
        XCTAssertEqual(first()?.mutationKey, ["k", "1"])
        XCTAssertEqual(first()?.state.status, .success)
        XCTAssertEqual(first()?.state.data, "input")
        unsubscribe.cancel()
    }

    func test_TQ_mutationObserver_16_sameOptionsSendNoOptionsEvent() {
        let env = TestEnv()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationFn: { text, _ in text }
        ))
        let unsubscribe = observer.subscribe { _ in }
        let (events, subscription) = recordMutationEvents(env.client.mutationCache)
        observer.setOptions(MutationOptions<String, String, Void>(mutationFn: observer.options.mutationFn))
        XCTAssertFalse(events.values.contains { $0.kind == .observerOptionsUpdated })
        subscription.cancel()
        unsubscribe.cancel()
    }

    func test_TQ_mutationObserver_17_noEventOnCreationOneOnChangedOptions() {
        let env = TestEnv()
        let (events, subscription) = recordMutationEvents(env.client.mutationCache)
        let mutationFn: @Sendable (String, MutationFunctionContext) async throws -> String = { text, _ in text }
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(mutationFn: mutationFn))
        XCTAssertTrue(events.values.isEmpty)
        observer.setOptions(MutationOptions<String, String, Void>(mutationFn: mutationFn, meta: ["a": 1]))
        XCTAssertEqual(events.values.map(\.kind), [.observerOptionsUpdated])
        XCTAssertNil(events.values.first?.mutation)
        XCTAssertTrue(events.values.first?.observer === observer)
        subscription.cancel()
    }
}
