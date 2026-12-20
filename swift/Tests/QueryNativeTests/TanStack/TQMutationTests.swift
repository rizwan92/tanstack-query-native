import XCTest
@testable import QueryNative

/// Ports of TanStack `mutation.test.tsx`.
@MainActor
final class TQMutationTests: XCTestCase {
    private func cached<Data, Variables, Context>(
        _ env: TestEnv, key: QueryKey, as _: CachedMutation<Data, Variables, Context>.Type
    ) -> CachedMutation<Data, Variables, Context>? {
        env.client.mutationCache.mutations.first { $0.mutationKey == key } as? CachedMutation<Data, Variables, Context>
    }

    /// Advances the clock 10 ms at a time until `done` holds (functions and hooks sleep on the clock).
    private func drive(_ env: TestEnv, step: Int64 = 10, until done: () -> Bool) async {
        for _ in 0..<100 {
            await waitUntil { done() || env.clock.workSleeperCount > 0 }
            if done() { return }
            await env.advance(step)
        }
        XCTFail("drive did not finish")
    }

    func test_TQ_mutation_1_nilVariablesArePassedThrough() async {
        let env = TestEnv()
        let seen = Box<[Int?]>([])
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int?, Int?, Void>(
            mutationFn: { variables, _ in
                seen.update { $0.append(variables) }
                return variables
            }
        ))
        observer.mutate(nil)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(seen.value, [nil])
    }

    func test_TQ_mutation_3_successStateSequence() async {
        let env = TestEnv()
        let clock = env.clock
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, String>(
            mutationFn: { text, _ in
                try await clock.sleep(milliseconds: 10)
                return text
            },
            onMutate: { text, _ in text }
        ))
        XCTAssertTrue(observer.isIdle)
        XCTAssertNil(observer.data)
        XCTAssertNil(observer.error)
        XCTAssertNil(observer.variables)
        XCTAssertNil(observer.state.context)
        XCTAssertEqual(observer.state.failureCount, 0)
        XCTAssertNil(observer.state.failureReason)
        XCTAssertFalse(observer.isPaused)
        XCTAssertEqual(observer.state.submittedAt, 0)

        let states = Recorder<MutationState<String, String, String>>()
        let subscription = observer.subscribe { states.append($0) }
        observer.mutate("todo")
        XCTAssertEqual(states.count, 1)
        XCTAssertEqual(states.values[0].status, .pending)
        XCTAssertEqual(states.values[0].variables, "todo")
        XCTAssertNil(states.values[0].context)
        XCTAssertGreaterThan(states.values[0].submittedAt, 0)
        await waitForSleepers(clock, 1)
        XCTAssertEqual(states.count, 2)
        XCTAssertEqual(states.values[1].status, .pending)
        XCTAssertEqual(states.values[1].context, "todo")
        XCTAssertFalse(states.values[1].isPaused)
        await env.advance(10)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(states.count, 3)
        XCTAssertEqual(states.values[2].status, .success)
        XCTAssertEqual(states.values[2].data, "todo")
        XCTAssertEqual(states.values[2].context, "todo")
        XCTAssertEqual(states.values[2].variables, "todo")
        XCTAssertNil(states.values[2].error)
        XCTAssertEqual(states.values[2].failureCount, 0)
        subscription.cancel()
    }

    /// D01: the state also updates after the last failed attempt (pending, failureCount 2) before `error`.
    func test_TQ_mutation_4_errorStateSequence() async {
        let env = TestEnv()
        let clock = env.clock
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, String>(
            mutationFn: { _, _ in
                try await clock.sleep(milliseconds: 20)
                throw TestError("err")
            },
            onMutate: { text, _ in text },
            retry: 1,
            retryDelay: 10
        ))
        let states = Recorder<MutationState<String, String, String>>()
        let subscription = observer.subscribe { states.append($0) }
        observer.mutate("todo")
        await waitForSleepers(clock, 1)
        XCTAssertEqual(states.values[0].status, .pending)
        XCTAssertNil(states.values[0].context)
        XCTAssertEqual(states.values[1].context, "todo")
        await drive(env) { observer.isError }
        XCTAssertEqual(states.values[2].status, .pending)
        XCTAssertEqual(states.values[2].failureCount, 1)
        XCTAssertEqual(states.values[2].failureReason as? TestError, TestError("err"))
        XCTAssertNil(states.values[2].error)
        let last = states.values.last!
        XCTAssertEqual(last.status, .error)
        XCTAssertEqual(last.error as? TestError, TestError("err"))
        XCTAssertEqual(last.failureCount, 2)
        XCTAssertEqual(last.failureReason as? TestError, TestError("err"))
        XCTAssertEqual(last.context, "todo")
        XCTAssertEqual(last.variables, "todo")
        subscription.cancel()
    }

    func test_TQ_mutation_10_runningMutationSeesUpdatedHooks() async {
        let env = TestEnv()
        let clock = env.clock
        let calls = Recorder<Int>()
        let fn: @Sendable (Void, MutationFunctionContext) async throws -> String = { _, _ in
            try await clock.sleep(milliseconds: 100)
            return "update"
        }
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, Void, Void>(
            mutationFn: fn, onSuccess: { _, _, _, _ in calls.append(1) }
        ))
        observer.mutate(())
        observer.setOptions(MutationOptions(mutationFn: fn, onSuccess: { _, _, _, _ in calls.append(2) }))
        await waitForSleepers(clock, 1)
        await env.advance(100)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(calls.values, [2])
    }

    private func scoped(
        _ env: TestEnv, key: QueryKey? = nil, name: String, scope: String, networkMode: NetworkMode? = nil,
        results: Box<[String]>
    ) -> MutationObserver<String, String, Void> {
        let clock = env.clock
        return MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: key,
            mutationFn: { _, _ in
                results.update { $0.append("start-\(name)") }
                try await clock.sleep(milliseconds: 10)
                results.update { $0.append("finish-\(name)") }
                return name
            },
            networkMode: networkMode, scope: scope
        ))
    }

    func test_TQ_mutation_13_nextScopedMutationStartsWhileUnfocused() async {
        let env = TestEnv()
        let results = Box<[String]>([])
        env.focus.setFocused(false)
        let a = scoped(env, key: ["a"], name: "A", scope: "scope", networkMode: .always, results: results)
        let b = scoped(env, key: ["b"], name: "B", scope: "scope", networkMode: .always, results: results)
        a.mutate("vars1")
        b.mutate("vars2")
        await drive(env) { b.isSuccess }
        XCTAssertEqual(results.value, ["start-A", "finish-A", "start-B", "finish-B"])
        let second = cached(env, key: ["b"], as: CachedMutation<String, String, Void>.self)
        XCTAssertEqual(second?.state.status, .success)
        XCTAssertEqual(second?.state.isPaused, false)
    }

    func test_TQ_mutation_14_nextScopedMutationWaitsWhileOffline() async {
        let env = TestEnv()
        let results = Box<[String]>([])
        let a = scoped(env, key: ["a"], name: "A", scope: "scope", results: results)
        let b = scoped(env, key: ["b"], name: "B", scope: "scope", results: results)
        a.mutate("vars1")
        b.mutate("vars2")
        await waitForSleepers(env.clock, 1)
        XCTAssertEqual(results.value, ["start-A"])
        env.online.setOnline(false)
        await env.advance(10)
        await waitUntil { a.isSuccess }
        await settle()
        XCTAssertEqual(results.value, ["start-A", "finish-A"])
        let second = cached(env, key: ["b"], as: CachedMutation<String, String, Void>.self)
        XCTAssertEqual(second?.state.status, .pending)
        XCTAssertEqual(second?.state.isPaused, true)
        env.online.setOnline(true)
        await drive(env) { b.isSuccess }
        XCTAssertEqual(results.value, ["start-A", "finish-A", "start-B", "finish-B"])
    }

    func test_TQ_mutation_15_resumeDoesNotStartQueuedScopedMutationEarly() async {
        let env = TestEnv()
        let results = Box<[String]>([])
        let a = scoped(env, key: ["a"], name: "A", scope: "scope", results: results)
        let b = scoped(env, key: ["b"], name: "B", scope: "scope", results: results)
        a.mutate("vars1")
        b.mutate("vars2")
        await waitForSleepers(env.clock, 1)
        XCTAssertEqual(results.value, ["start-A"])
        XCTAssertTrue(b.isPaused)
        let client = env.client
        let resume = Task { await client.resumePausedMutations() }
        await settle()
        XCTAssertEqual(results.value, ["start-A"])
        await drive(env) { b.isSuccess }
        await resume.value
        XCTAssertEqual(results.value, ["start-A", "finish-A", "start-B", "finish-B"])
    }

    func test_TQ_mutation_16_queuedMutationStaysPausedWhenOnMutateEndsEarly() async {
        let env = TestEnv()
        let clock = env.clock
        let pausedValues = Recorder<Bool>()
        let cache = env.client.mutationCache
        let subscription = cache.subscribe {
            let second = cache.mutations
                .compactMap { $0 as? CachedMutation<String, String, Void> }
                .first { $0.state.variables == "vars2" }
            if let second { pausedValues.append(second.state.isPaused) }
        }
        let first = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationFn: { _, _ in
                try await clock.sleep(milliseconds: 20)
                return "a"
            }, scope: "scope"
        ))
        let second = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationFn: { _, _ in
                try await clock.sleep(milliseconds: 10)
                return "b"
            },
            onMutate: { _, _ in try await clock.sleep(milliseconds: 10) },
            scope: "scope"
        ))
        first.mutate("vars1")
        second.mutate("vars2")
        XCTAssertEqual(pausedValues.values, [true])
        await waitForSleepers(clock, 2)
        await env.advance(15)
        await settle()
        XCTAssertFalse(pausedValues.values.contains(false), "still waiting for its turn")
        XCTAssertTrue(second.isPaused)
        subscription.cancel()
    }

    func test_TQ_mutation_17_unpausesWhenBackOnlineDuringOnMutate() async {
        let env = TestEnv()
        let clock = env.clock
        let counter = Counter()
        env.online.setOnline(false)
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: ["k"],
            mutationFn: { _, _ in
                counter.increment()
                try await clock.sleep(milliseconds: 20)
                return "data"
            },
            onMutate: { _, _ in try await clock.sleep(milliseconds: 10) }
        ))
        observer.mutate("vars")
        let mutation = cached(env, key: ["k"], as: CachedMutation<String, String, Void>.self)!
        XCTAssertEqual(mutation.state.status, .pending)
        XCTAssertTrue(mutation.state.isPaused)
        env.online.setOnline(true)
        await waitForSleepers(clock, 1)
        await env.advance(10)
        await waitUntil { counter.value == 1 }
        await waitForSleepers(clock, 1)
        await env.advance(10)
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(mutation.state.status, .pending)
        XCTAssertFalse(mutation.state.isPaused)
        await env.advance(10)
        await waitUntil { mutation.state.status == .success }
    }

    func test_TQ_mutation_19_scopesRunInParallelSerialWithin() async {
        let env = TestEnv()
        let results = Box<[String]>([])
        let a1 = scoped(env, name: "A1", scope: "1", results: results)
        let b1 = scoped(env, name: "B1", scope: "1", results: results)
        let a2 = scoped(env, name: "A2", scope: "2", results: results)
        let b2 = scoped(env, name: "B2", scope: "2", results: results)
        a1.mutate("vars1")
        b1.mutate("vars2")
        a2.mutate("vars1")
        b2.mutate("vars2")
        await waitForSleepers(env.clock, 2)
        XCTAssertEqual(Set(results.value), ["start-A1", "start-A2"])
        await env.advance(10)
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await waitUntil { b1.isSuccess && b2.isSuccess }
        let order = results.value
        XCTAssertEqual(order.count, 8)
        func index(_ event: String) -> Int { order.firstIndex(of: event)! }
        XCTAssertLessThan(index("finish-A1"), index("start-B1"))
        XCTAssertLessThan(index("finish-A2"), index("start-B2"))
        XCTAssertLessThan(index("start-A2"), index("finish-A1"), "the scopes run in parallel")
        XCTAssertLessThan(index("start-B1"), index("finish-B2"))
    }

    func test_TQ_mutation_26_throwingOnSuccessRunsOnError() async {
        let env = TestEnv()
        let clock = env.clock
        let results = Recorder<String>()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, String>(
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
                throw TestError("mutation-error")
            },
            onError: { _, _, _, _ in
                results.append("onError-async-start")
                try await clock.sleep(milliseconds: 10)
                results.append("onError-async-end")
            },
            onSettled: { _, _, _, _, _ in results.append("onSettled-promise") }
        ))
        let call = Task { try await observer.mutateAsync("vars") }
        await drive(env) { observer.isError }
        do {
            _ = try await call.value
            XCTFail("must throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("mutation-error"))
        }
        XCTAssertEqual(results.values, [
            "onMutate-async", "onSuccess-async-start", "onError-async-start", "onError-async-end", "onSettled-promise",
        ])
    }

    func test_TQ_mutation_28_throwingOnSettledRunsErrorPathAndReportsSecondThrow() async {
        let env = TestEnv()
        let clock = env.clock
        let results = Recorder<String>()
        let reported = Recorder<String>()
        env.client.errorHandler = { reported.append(($0 as? TestError)?.message ?? "?") }
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, String>(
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
            onSettled: { _, _, _, _, _ in
                results.append("onSettled-async-promise")
                try await clock.sleep(milliseconds: 10)
                throw TestError("mutation-error")
            }
        ))
        let call = Task { try await observer.mutateAsync("vars") }
        await drive(env) { observer.isError }
        do {
            _ = try await call.value
            XCTFail("must throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("mutation-error"))
        }
        XCTAssertEqual(results.values, [
            "onMutate-async", "onSuccess-async-start", "onSuccess-async-end", "onSettled-async-promise",
            "onError-async-start", "onError-async-end", "onSettled-async-promise",
        ])
        XCTAssertEqual(reported.values, ["mutation-error"], "the second onSettled throw goes to the error handler")
    }

    func test_TQ_mutation_33_settledMutationIsNotReExecuted() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, Void, Void>(
            mutationFn: { _, _ in
                counter.increment()
                return "data"
            }
        ))
        observer.mutate(())
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(counter.value, 1)
        await env.client.resumePausedMutations()
        await settle()
        XCTAssertEqual(counter.value, 1)
        XCTAssertTrue(observer.isSuccess)
    }
}
