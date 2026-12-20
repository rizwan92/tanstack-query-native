import XCTest
@testable import QueryNative

/// Wave 2 ports of TanStack `query.test.tsx` (SPEC §12).
@MainActor
final class TQQueryWave2Tests: XCTestCase {
    func test_TQ_query_4_retryContinuesAfterFocusReturns() async throws {
        let env = TestEnv()
        env.focus.setFocused(false)
        let counter = Counter()
        let client = env.client
        let result = Box<String?>(nil)
        let fetch = Task {
            let data = try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                let count = counter.increment()
                if count == 3 { return "data\(count)" }
                throw TestError("error\(count)")
            }, gcTime: .infinite, retry: 3, retryDelay: 1))
            result.value = data
            return data
        }
        await waitForSleepers(env.clock, 1)
        await env.advance(50)
        await settle()
        XCTAssertNil(result.value)
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.fetchStatus, .paused)
        env.focus.setFocused(true)
        XCTAssertNil(result.value)
        for _ in 0..<3 {
            await settle()
            await env.advance(1)
        }
        let value = try await fetch.value
        XCTAssertEqual(value, "data3")
    }

    func test_TQ_query_26_queryStoresMeta() async throws {
        let env = TestEnv()
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }, meta: ["it": "works"]))
        XCTAssertEqual(env.client.queryCache.find(["k"])?.meta?["it"] as? String, "works")
    }

    func test_TQ_query_27_metaReplacedByLaterOptions() async throws {
        let env = TestEnv()
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }, meta: ["it": "works"]))
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        XCTAssertNil(env.client.queryCache.find(["k"])?.meta)
    }

    func test_TQ_query_28_metaFromQueryDefaults() async throws {
        let env = TestEnv()
        env.client.setQueryDefaults(["k"], QueryDefaults(meta: ["it": "works"]))
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        XCTAssertEqual(env.client.queryCache.find(["k"])?.meta?["it"] as? String, "works")
    }

    func test_TQ_query_29_metaInQueryFunctionContext() async throws {
        let env = TestEnv()
        let received = Box<String?>(nil)
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { context in
            received.value = context.meta?["it"] as? String
            return "data"
        }, meta: ["it": "works"]))
        XCTAssertEqual(received.value, "works")
    }

    func test_TQ_query_40_initialDataUpdatedAtFunctionIsCalled() async throws {
        let env = TestEnv()
        let calls = Counter()
        _ = try await env.client.fetchQuery(QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, initialData: "initial",
            initialDataUpdatedAt: .function { calls.increment(); return nil }
        ))
        XCTAssertEqual(calls.value, 1)
    }

    func test_TQ_query_48_throwingStructuralSharingGivesErrorStatus() async {
        let env = TestEnv()
        let counter = Counter()
        let clock = env.clock
        let client = env.client
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                counter.increment()
                try await clock.sleep(milliseconds: 10)
                return "data"
            }, gcTime: .infinite, structuralSharing: .custom { _, _ in throw TestError("Any error") }))
        }
        await waitForSleepers(env.clock, 1)
        XCTAssertEqual(counter.value, 1)
        await env.advance(10)
        _ = try? await fetch.value
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.status, .error)
    }

    func test_TQ_query_52_initialDataFunctionCalledOnce() {
        let env = TestEnv()
        let calls = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, enabled: false,
            initialData: .function { calls.increment(); return "initial data" }
        ))
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "initial data")
        XCTAssertEqual(observer.result.data, "initial data")
    }
}

/// Wave 2 ports of TanStack `queryCache.test.tsx`.
@MainActor
final class TQQueryCacheWave2Tests: XCTestCase {
    func test_TQ_queryCache_13_queryHashComputedFromKey() {
        let env = TestEnv()
        let key: QueryKey = ["k", ["page": 1]]
        env.client.setQueryData(key, "data")
        XCTAssertEqual(env.client.queryCache.find(key)?.queryHash, key.hash)
    }

    /// TanStack passes `queryHash` directly; here a `queryKeyHashFn` returns it.
    func test_TQ_queryCache_14_providedHashIsUsed() async throws {
        let env = TestEnv()
        let key: QueryKey = ["k"]
        _ = try await env.client.fetchQuery(QueryOptions<String>(
            queryKey: key, queryFn: { _ in "data" }, queryKeyHashFn: { _ in "custom-hash" }
        ))
        let query = env.client.queryCache.find(queryHash: "custom-hash")
        XCTAssertEqual(query?.queryHash, "custom-hash")
        XCTAssertNotEqual(query?.queryHash, key.hash)
    }
}

/// Wave 2 ports of TanStack `infiniteQueryObserver.test.tsx`.
@MainActor
final class TQInfiniteQueryObserverWave2Tests: XCTestCase {
    /// The `select` part is left out (D16: no select on infinite observers).
    func test_TQ_infiniteQueryObserver_2_metaPassedToQueryFn() async {
        let env = TestEnv()
        let received = Box<String?>(nil)
        let clock = env.clock
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["k"], initialPageParam: 1, getNextPageParam: { _, _, _, _ in 2 }, meta: ["it": "works"]
        ) { context in
            received.value = context.meta?["it"] as? String
            try await clock.sleep(milliseconds: 10)
            return 1
        })
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.base.data != nil }
        subscription.cancel()
        XCTAssertEqual(observer.result.base.data, InfiniteData(pages: [1], pageParams: [1]))
        XCTAssertEqual(received.value, "works")
    }
}

/// Wave 2 ports of TanStack `mutation.test.tsx` and `mutationObserver.test.tsx`.
@MainActor
final class TQMutationWave2Tests: XCTestCase {
    func test_TQ_mutation_11_retryWaitsWhileUnfocused() async {
        let env = TestEnv()
        env.focus.setFocused(false)
        let counter = Counter()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: ["k"], mutationFn: { _, _ in
                counter.increment()
                throw TestError("error")
            }, retry: 1, retryDelay: 10, networkMode: .always
        ))
        observer.mutate("vars")
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.isPaused }
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(env.client.mutationCache.findAll(MutationFilters(mutationKey: ["k"])).first?.isPaused, true)
        let client = env.client
        let resume = Task { await client.resumePausedMutations() }
        await settle()
        XCTAssertEqual(counter.value, 1)
        env.focus.setFocused(true)
        await waitUntil { counter.value == 2 }
        await resume.value
    }

    private func metaValue(_ mutation: (any AnyMutation)?) -> Int? { mutation?.meta?["a"] as? Int }

    private func observer(
        _ env: TestEnv, fails: Bool = false, delay: Int64 = 5
    ) -> MutationObserver<String, String, Void> {
        let clock = env.clock
        return MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationFn: { text, _ in
                try await clock.sleep(milliseconds: delay)
                if fails { throw TestError("err") }
                return text
            }, meta: ["a": 1]
        ))
    }

    private func withMeta(_ observer: MutationObserver<String, String, Void>, _ env: TestEnv, _ a: Int, fails: Bool = false) {
        let clock = env.clock
        observer.setOptions(MutationOptions<String, String, Void>(mutationFn: { text, _ in
            try await clock.sleep(milliseconds: 5)
            if fails { throw TestError("err") }
            return text
        }, meta: ["a": a]))
    }

    func test_TQ_mutationObserver_8_metaChangeLeavesSuccessfulMutation() async {
        let env = TestEnv()
        let observer = observer(env)
        let subscription = observer.subscribe { _ in }
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        await waitUntil { observer.isSuccess }
        let mutation = env.client.mutationCache.findAll(MutationFilters()).first
        XCTAssertEqual(metaValue(mutation), 1)
        withMeta(observer, env, 2)
        XCTAssertEqual(metaValue(env.client.mutationCache.findAll(MutationFilters()).first), 1)
        XCTAssertEqual(mutation?.status, .success)
        XCTAssertEqual(observer.data, "input")
        subscription.cancel()
    }

    func test_TQ_mutationObserver_9_metaUpdatedBetweenMutationsIsPerMutation() async {
        let env = TestEnv()
        let observer = observer(env)
        let subscription = observer.subscribe { _ in }
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        await waitUntil { observer.isSuccess }
        withMeta(observer, env, 2)
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        await waitUntil { observer.isSuccess && env.client.mutationCache.findAll(MutationFilters()).count == 2 }
        let mutations = env.client.mutationCache.findAll(MutationFilters())
        XCTAssertEqual(mutations.map { metaValue($0) }, [1, 2])
        XCTAssertEqual(mutations.map(\.status), [.success, .success])
        subscription.cancel()
    }

    func test_TQ_mutationObserver_10_metaChangeLeavesRejectedMutation() async {
        let env = TestEnv()
        let observer = observer(env, fails: true)
        let subscription = observer.subscribe { _ in }
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        await waitUntil { observer.isError }
        XCTAssertEqual(metaValue(env.client.mutationCache.findAll(MutationFilters()).first), 1)
        withMeta(observer, env, 2, fails: true)
        let mutation = env.client.mutationCache.findAll(MutationFilters()).first
        XCTAssertEqual(metaValue(mutation), 1)
        XCTAssertEqual(mutation?.status, .error)
        subscription.cancel()
    }

    func test_TQ_mutationObserver_11_metaChangeUpdatesPendingMutation() async {
        let env = TestEnv()
        let observer = observer(env, delay: 20)
        let subscription = observer.subscribe { _ in }
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        var mutation = env.client.mutationCache.findAll(MutationFilters()).first
        XCTAssertEqual(metaValue(mutation), 1)
        XCTAssertEqual(mutation?.status, .pending)
        withMeta(observer, env, 2)
        mutation = env.client.mutationCache.findAll(MutationFilters()).first
        XCTAssertEqual(metaValue(mutation), 2)
        XCTAssertEqual(mutation?.status, .pending)
        await env.advance(15)
        await waitUntil { observer.isSuccess }
        subscription.cancel()
    }
}

/// Wave 2 ports of TanStack `retryer.test.tsx`, through queries (the retry loop is internal).
@MainActor
final class TQRetryerWave2Tests: XCTestCase {
    private func cancelledRetryDoesNotPause(_ makeUnavailable: (TestEnv) -> Void) async {
        let env = TestEnv()
        let counter = Counter()
        let client = env.client
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                counter.increment()
                throw TestError("synthetic failure")
            }, gcTime: .infinite, retry: 1, retryDelay: 100, networkMode: .online))
        }
        // The first attempt failed and the retry delay is running (a gc timer may also sleep on the clock).
        await waitUntil { env.client.getQueryState(["k"], as: String.self)?.failureCount == 1 }
        await settle()
        await env.client.cancelQueries(["k"])
        do {
            _ = try await fetch.value
            XCTFail("expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        makeUnavailable(env)
        await env.advance(100)
        await settle()
        XCTAssertNotEqual(env.client.getQueryState(["k"], as: String.self)?.fetchStatus, .paused)
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_retryer_1_cancelledRetryDoesNotPauseOffline() async {
        await cancelledRetryDoesNotPause { $0.online.setOnline(false) }
    }

    func test_TQ_retryer_1_cancelledRetryDoesNotPauseUnfocused() async {
        await cancelledRetryDoesNotPause { $0.focus.setFocused(false) }
    }

    func test_TQ_retryer_12_offlineFirstRunsOnceThenPausesRetry() async {
        let env = TestEnv()
        env.online.setOnline(false)
        let counter = Counter()
        let client = env.client
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                if counter.increment() == 1 { throw TestError("failed") }
                return "success"
            }, gcTime: .infinite, retry: 1, networkMode: .offlineFirst))
        }
        await waitUntil { counter.value == 1 }
        await waitForSleepers(env.clock, 1)
        await env.advance(5000)
        await settle()
        XCTAssertEqual(counter.value, 1)
        let state = env.client.getQueryState(["k"], as: String.self)
        XCTAssertEqual(state?.fetchStatus, .paused)
        XCTAssertEqual(state?.status, .pending)
        fetch.cancel()
        await env.client.cancelQueries(["k"])
        _ = try? await fetch.value
    }

    func test_TQ_retryer_13_canFetchFollowsNetworkAndMode() {
        let env = TestEnv()
        env.client.setQueryData(["k"], "data")
        let query = env.client.queryCache.query(["k"], as: String.self)!
        env.online.setOnline(false)
        XCTAssertFalse(query.canFetch(networkMode: .online))
        XCTAssertTrue(query.canFetch(networkMode: .offlineFirst))
        XCTAssertTrue(query.canFetch(networkMode: .always))
        env.online.setOnline(true)
        XCTAssertTrue(query.canFetch(networkMode: .online))
    }
}

/// Wave 2 ports of TanStack `utils.test.tsx`.
@MainActor
final class TQUtilsWave2Tests: XCTestCase {
    func test_TQ_utils_1_customHashFunctionFromOptions() async throws {
        let env = TestEnv()
        _ = try await env.client.fetchQuery(QueryOptions<String>(
            queryKey: ["test-key"], queryFn: { _ in "data" }, queryKeyHashFn: { _ in "custom-hash" }
        ))
        XCTAssertEqual(env.client.queryCache.find(queryHash: "custom-hash")?.queryKey, ["test-key"])
        XCTAssertNil(env.client.queryCache.find(queryHash: QueryKey(["test-key"]).hash))
    }

    private func sharing<T: Sendable>(_ previous: T, _ next: T) -> T? {
        let env = TestEnv()
        env.client.setQueryData(["k"], previous)
        env.client.setQueryData(["k"], next)
        return env.client.getQueryData(["k"], as: T.self)
    }

    func test_TQ_utils_35_equalArrayKeepsPrevious() {
        let previous = [Ref("1"), Ref("2")]
        let result = sharing(previous, [Ref("1"), Ref("2")])
        XCTAssertTrue(result?[0] === previous[0])
        XCTAssertTrue(result?[1] === previous[1])
    }

    /// Partial sharing (reusing equal elements inside a changed array) is not planned (SPEC §13).
    func test_TQ_utils_36_subsetArrayIsNew() {
        let next = [Ref("1")]
        let result = sharing([Ref("1"), Ref("2")], next)
        XCTAssertEqual(result, next)
        XCTAssertTrue(result?[0] === next[0])
    }

    func test_TQ_utils_37_supersetArrayIsNew() {
        let next = [Ref("1"), Ref("2"), Ref("3")]
        let result = sharing([Ref("1"), Ref("2")], next)
        XCTAssertEqual(result, next)
        XCTAssertTrue(result?[2] === next[2])
    }

    func test_TQ_utils_38_equalEmptyArrayKeepsPrevious() {
        let result = sharing([Ref](), [Ref]())
        XCTAssertEqual(result, [])
    }

    func test_TQ_utils_39_equalEmptyObjectKeepsPrevious() {
        let result = sharing([String: Ref](), [String: Ref]())
        XCTAssertEqual(result, [:])
    }

    func test_TQ_utils_40_equalObjectKeepsPrevious() {
        let previous = ["a": Ref("1"), "b": Ref("2")]
        let result = sharing(previous, ["a": Ref("1"), "b": Ref("2")])
        XCTAssertTrue(result?["a"] === previous["a"])
        XCTAssertTrue(result?["b"] === previous["b"])
    }

    /// A negative duration would stop the app (W2-15), so the check itself is tested.
    func test_TQ_utils_74_negativeTimeoutIsInvalid() {
        XCTAssertFalse(QueryDuration.milliseconds(-1).isValid)
        XCTAssertTrue(QueryDuration.zero.isValid)
        XCTAssertTrue(QueryDuration.infinite.isValid)
    }

    func test_TQ_utils_81_skipQueryFunctionGivesMissingQueryFnError() async {
        let env = TestEnv()
        do {
            _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: .skip))
            XCTFail("expected an error")
        } catch {
            guard case QueryError.missingQueryFunction(let key) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(key, ["k"])
        }
    }
}
