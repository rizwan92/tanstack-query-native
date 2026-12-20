import XCTest
@testable import QueryNative

/// Ports of TanStack `queryClient.test.tsx`. TanStack's `queryClient.query(...)` / `infiniteQuery(...)`
/// map to `fetchQuery` (with `InfiniteQueryOptions.queryOptions` for infinite queries).
@MainActor
final class TQQueryClientTests: XCTestCase {
    // MARK: defaultOptions, setQueryDefaults

    func test_TQ_queryClient_1_clientDefaultQueryFnIsUsed() async throws {
        let env = TestEnv(queries: QueryDefaults(queryFn: { _ in "data" }, retry: 0))
        let value = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"]))
        XCTAssertEqual(value, "data")
    }

    func test_TQ_queryClient_3_defaultOptionsAreReadable() {
        let env = TestEnv(queries: QueryDefaults(queryFn: { _ in "data" }, staleTime: 10, retry: 0))
        XCTAssertNotNil(env.client.defaultOptions.queries.queryFn)
        XCTAssertEqual(env.client.defaultOptions.queries.staleTime?.fixedValue, 10)
    }

    func test_TQ_queryClient_4_setQueryDefaultsDoesNotFetch() async {
        let env = TestEnv()
        env.client.setQueryDefaults(["k"], QueryDefaults(queryFn: { _ in "data" }))
        await settle()
        XCTAssertNil(env.client.getQueryData(["k"], as: String.self))
        XCTAssertNil(env.client.queryCache.find(["k"]))
    }

    func test_TQ_queryClient_7_defaultsForLongerKeyDoNotApplyToShorterKey() async {
        let env = TestEnv()
        env.client.setQueryDefaults(["k", "a"], QueryDefaults(queryFn: { _ in "data" }))
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], enabled: false))
        let result = await observer.refetch()
        XCTAssertEqual(result.status, .error)
        guard case .missingQueryFunction? = result.error as? QueryError else {
            return XCTFail("expected missingQueryFunction, got \(String(describing: result.error))")
        }
    }

    func test_TQ_queryClient_8_defaultsApplyToObservers() {
        let env = TestEnv()
        env.client.setQueryDefaults(["k"], QueryDefaults(queryFn: { _ in "data" }, enabled: false))
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"]))
        let subscription = observer.subscribe()
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .idle)
        subscription.cancel()
    }

    // MARK: setQueryData, getQueryData, ensureQueryData

    func test_TQ_queryClient_15_keyWithNullPartCanBeSetTwice() {
        let env = TestEnv()
        env.client.setQueryData(["k", ["userId": nil]], "Old Data")
        env.client.setQueryData(["k", ["userId": nil]], "New Data")
        XCTAssertEqual(env.client.getQueryData(["k", ["userId": nil]], as: String.self), "New Data")
    }

    func test_TQ_queryClient_26_setQueryDataKeepsFetchingStatus() async {
        let env = TestEnv()
        let client = env.client
        let clock = env.clock
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                return 23
            }, gcTime: .infinite))
        }
        await waitForSleepers(clock, 1)
        XCTAssertNil(client.getQueryState(["k"], as: Int.self)?.data)
        XCTAssertEqual(client.getQueryState(["k"], as: Int.self)?.fetchStatus, .fetching)
        client.setQueryData(["k"], 42)
        XCTAssertEqual(client.getQueryState(["k"], as: Int.self)?.data, 42)
        XCTAssertEqual(client.getQueryState(["k"], as: Int.self)?.fetchStatus, .fetching)
        await env.advance(10)
        _ = try? await fetch.value
        XCTAssertEqual(client.getQueryState(["k"], as: Int.self)?.data, 23)
        XCTAssertEqual(client.getQueryState(["k"], as: Int.self)?.fetchStatus, .idle)
    }

    func test_TQ_queryClient_34_getQueryDataIsExact() {
        let env = TestEnv()
        env.client.setQueryData(["k", "id"], "bar")
        XCTAssertNil(env.client.getQueryData(["k"], as: String.self))
    }

    /// null/nil is never data here (D30), so the falsy cached value is `0`.
    func test_TQ_queryClient_36_ensureQueryDataReturnsFalsyCachedData() async throws {
        let env = TestEnv()
        let counter = Counter()
        env.client.setQueryData(["k", "id"], 0)
        let value = try await env.client.ensureQueryData(countingOptions(["k", "id"], counter: counter) { $0 })
        XCTAssertEqual(value, 0)
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_queryClient_39_ensureQueryDataUsesInitialData() async throws {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["k", "id"], counter: counter) { _ -> String in "data" }
        options.initialData = "initial"
        let value = try await env.client.ensureQueryData(options)
        XCTAssertEqual(value, "initial")
        XCTAssertEqual(counter.value, 0)
    }

    // MARK: fetchQuery

    private func gcTimeZeroRemoves(_ env: TestEnv) async throws {
        let client = env.client
        let clock = env.clock
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                return 1
            }, gcTime: 0))
        }
        await waitForSleepers(clock, 1)
        await env.advance(10)
        let value = try await fetch.value
        XCTAssertEqual(value, 1)
        await env.advance(1)
        XCTAssertNil(client.getQueryData(["k"], as: Int.self))
    }

    private func infiniteGcTimeKeeps(_ env: TestEnv) async throws {
        let client = env.client
        let clock = env.clock
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                return 1
            }, gcTime: .infinite))
        }
        await waitForSleepers(clock, 1)
        await env.advance(10)
        let value = try await fetch.value
        XCTAssertEqual(value, 1)
        await env.advance(24 * 60 * 60 * 1000)
        XCTAssertEqual(client.getQueryData(["k"], as: Int.self), 1)
    }

    private func notForced(_ env: TestEnv) async throws {
        env.client.setQueryData(["k"], "og")
        let value = try await env.client.fetchQuery(QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "new" }, staleTime: 100, initialData: "initial"
        ))
        XCTAssertEqual(value, "og")
    }

    private func staleTimeBoundary(_ env: TestEnv) async throws {
        let counter = Counter()
        env.client.setQueryData(["k"], 0)
        let first = try await env.client.fetchQuery(countingOptions(["k"], counter: counter, staleTime: 100) { $0 })
        XCTAssertEqual(first, 0)
        await env.advance(10)
        let second = try await env.client.fetchQuery(countingOptions(["k"], counter: counter, staleTime: 10) { $0 })
        XCTAssertEqual(second, 1)
        let third = try await env.client.fetchQuery(countingOptions(["k"], counter: counter, staleTime: 10) { $0 })
        XCTAssertEqual(third, 1)
        await env.advance(10)
        let fourth = try await env.client.fetchQuery(countingOptions(["k"], counter: counter, staleTime: 10) { $0 })
        XCTAssertEqual(fourth, 2)
    }

    func test_TQ_queryClient_57_fetchQueryWithGcTimeZeroIsRemoved() async throws {
        try await gcTimeZeroRemoves(TestEnv())
    }

    func test_TQ_queryClient_58_fetchQueryWithInfiniteGcTimeIsKept() async throws {
        try await infiniteGcTimeKeeps(TestEnv())
    }

    func test_TQ_queryClient_59_fetchQueryDoesNotForceFetch() async throws {
        try await notForced(TestEnv())
    }

    func test_TQ_queryClient_60_fetchQueryFetchesOnlyWhenOlderThanStaleTime() async throws {
        try await staleTimeBoundary(TestEnv())
    }

    func test_TQ_queryClient_65_fetchQueryIgnoresEnabledFalse() async throws {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["k"], counter: counter) { _ -> String in "data" }
        options.enabled = false
        let value = try await env.client.fetchQuery(options)
        XCTAssertEqual(value, "data")
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_68_staleInitialDataIsFetchedOver() async throws {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["k"], counter: counter) { _ -> String in "fetched-data" }
        options.enabled = false
        options.initialData = "initial-data"
        let value = try await env.client.fetchQuery(options)
        XCTAssertEqual(value, "fetched-data")
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_76_queryWithGcTimeZeroIsRemoved() async throws {
        try await gcTimeZeroRemoves(TestEnv())
    }

    func test_TQ_queryClient_77_queryWithInfiniteGcTimeIsKept() async throws {
        try await infiniteGcTimeKeeps(TestEnv())
    }

    func test_TQ_queryClient_78_queryDoesNotForceFetch() async throws {
        try await notForced(TestEnv())
    }

    func test_TQ_queryClient_79_queryFetchesOnlyWhenOlderThanStaleTime() async throws {
        try await staleTimeBoundary(TestEnv())
    }

    // MARK: infinite queries through fetchQuery

    private func infiniteOptions(counter: Counter? = nil, enabled: Bool? = nil) -> InfiniteQueryOptions<Int, Int> {
        InfiniteQueryOptions(
            queryKey: ["k"], initialPageParam: 10, getNextPageParam: { _, _, _, _ in nil }, enabled: enabled.map { .value($0) },
            queryFn: { context in
                counter?.increment()
                return context.pageParam
            }
        )
    }

    func test_TQ_queryClient_87_fetchInfiniteQueryReturnsFirstPage() async throws {
        let env = TestEnv()
        let result = try await env.client.fetchQuery(infiniteOptions().queryOptions)
        let cached = env.client.getQueryData(["k"], as: InfiniteData<Int, Int>.self)
        XCTAssertEqual(result, InfiniteData(pages: [10], pageParams: [10]))
        XCTAssertEqual(cached, InfiniteData(pages: [10], pageParams: [10]))
    }

    func test_TQ_queryClient_89_infiniteQueryReturnsFirstPage() async throws {
        let env = TestEnv()
        let result = try await env.client.fetchQuery(infiniteOptions().queryOptions)
        XCTAssertEqual(result, InfiniteData(pages: [10], pageParams: [10]))
        XCTAssertEqual(env.client.getQueryData(["k"], as: InfiniteData<Int, Int>.self), result)
    }

    func test_TQ_queryClient_90_infiniteQueryIgnoresEnabledFalse() async throws {
        let env = TestEnv()
        let counter = Counter()
        let result = try await env.client.fetchQuery(infiniteOptions(counter: counter, enabled: false).queryOptions)
        XCTAssertEqual(result, InfiniteData(pages: [10], pageParams: [10]))
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_103_prefetchedInfiniteQueryIsCached() async {
        let env = TestEnv()
        await env.client.prefetchQuery(infiniteOptions().queryOptions)
        XCTAssertEqual(
            env.client.getQueryData(["k"], as: InfiniteData<Int, Int>.self), InfiniteData(pages: [10], pageParams: [10])
        )
    }

    // MARK: garbage collection, removeQueries, cancelQueries

    func test_TQ_queryClient_108_prefetchedQueryIsCollectedAfterGcTime() async {
        let env = TestEnv()
        await env.client.prefetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }, gcTime: 10))
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data")
        await env.advance(15)
        XCTAssertNil(env.client.queryCache.find(["k"]))
    }

    func test_TQ_queryClient_111_fetchedQueryIsCollectedAfterGcTime() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }, gcTime: 10))
        XCTAssertNotNil(env.client.queryCache.find(["k"]))
        await env.advance(15)
        XCTAssertNil(env.client.queryCache.find(["k"]))
    }

    func test_TQ_queryClient_112_removeQueriesWithExact() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data")
        env.client.removeQueries(["k"], exact: true)
        XCTAssertNil(env.client.queryCache.find(["k"]))
    }

    func test_TQ_queryClient_113_cancelRevertsAndCallerGetsOldData() async throws {
        let env = TestEnv()
        let client = env.client
        let clock = env.clock
        client.setQueryData(["k"], "data")
        let pending = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 1000)
                return "data2"
            }))
        }
        await waitForSleepers(clock, 1)
        await env.advance(10)
        await client.cancelQueries()
        let value = try await pending.value
        XCTAssertEqual(value, "data")
        let state = client.getQueryState(["k"], as: String.self)
        XCTAssertEqual(state?.data, "data")
        XCTAssertEqual(state?.status, .success)
    }

    // MARK: refetchQueries

    private func fetchTwo(_ env: TestEnv, _ first: Counter, _ second: Counter) async {
        _ = try? await env.client.fetchQuery(countingOptions(["k1"], counter: first) { _ -> String in "data1" })
        _ = try? await env.client.fetchQuery(countingOptions(["k2"], counter: second) { _ -> String in "data2" })
    }

    func test_TQ_queryClient_116_disabledOnlyObserversAreSkipped() async {
        let env = TestEnv()
        let counter = Counter()
        _ = try? await env.client.fetchQuery(countingOptions(["k"], counter: counter) { _ -> String in "data" })
        var options = countingOptions(["k"], counter: counter) { _ -> String in "data" }
        options.enabled = false
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await env.client.refetchQueries()
        subscription.cancel()
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_117_oneEnabledObserverIsEnough() async {
        let env = TestEnv()
        let counter = Counter()
        _ = try? await env.client.fetchQuery(countingOptions(["k"], counter: counter) { _ -> String in "data" })
        var disabled = countingOptions(["k"], counter: counter) { _ -> String in "data" }
        disabled.enabled = false
        var noMount = countingOptions(["k"], counter: counter) { _ -> String in "data" }
        noMount.refetchOnMount = .never
        let observer1 = QueryObserver(client: env.client, options: disabled)
        let observer2 = QueryObserver(client: env.client, options: noMount)
        let subscriptions = [observer1.subscribe(), observer2.subscribe()]
        await env.client.refetchQueries()
        subscriptions.forEach { $0.cancel() }
        XCTAssertEqual(counter.value, 2)
    }

    func test_TQ_queryClient_118_refetchQueriesWithoutArgumentsRefetchesAll() async {
        let env = TestEnv()
        let first = Counter()
        let second = Counter()
        await fetchTwo(env, first, second)
        var options = countingOptions(["k1"], counter: first, staleTime: .infinite) { _ -> String in "data1" }
        options.initialData = "initial"
        let observers = [QueryObserver(client: env.client, options: options), QueryObserver(client: env.client, options: options)]
        let subscriptions = observers.map { $0.subscribe() }
        await env.client.refetchQueries()
        subscriptions.forEach { $0.cancel() }
        XCTAssertEqual(first.value, 2)
        XCTAssertEqual(second.value, 2)
    }

    func test_TQ_queryClient_119_refetchActiveFreshQueries() async {
        let env = TestEnv()
        let first = Counter()
        let second = Counter()
        await fetchTwo(env, first, second)
        let observer = QueryObserver(
            client: env.client, options: countingOptions(["k1"], counter: first, staleTime: .infinite) { _ -> String in "data1" }
        )
        let subscription = observer.subscribe()
        await env.client.refetchQueries(QueryFilters(type: .active, stale: false))
        subscription.cancel()
        XCTAssertEqual(first.value, 2)
        XCTAssertEqual(second.value, 1)
    }

    func test_TQ_queryClient_120_refetchStaleQueries() async {
        let env = TestEnv()
        let first = Counter()
        let second = Counter()
        let gate = Latch()
        let options = QueryOptions<String>(queryKey: ["k1"], queryFn: { _ in
            if first.increment() > 1 { try await gate.wait() }
            return "data1"
        })
        _ = try? await env.client.fetchQuery(options)
        _ = try? await env.client.fetchQuery(countingOptions(["k2"], counter: second) { _ -> String in "data2" })
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await waitUntil { first.value == 2 }
        let client = env.client
        let invalidation = Task { await client.invalidateQueries(["k1"]) }
        await waitUntil { first.value == 3 }
        let refetch = Task { await client.refetchQueries(QueryFilters(stale: true)) }
        await waitUntil { first.value == 4 }
        gate.open()
        await invalidation.value
        await refetch.value
        subscription.cancel()
        XCTAssertEqual(first.value, 4, "fetchQuery, mount, invalidation (cancels mount), refetch (cancels invalidation)")
        XCTAssertEqual(second.value, 1)
    }

    func test_TQ_queryClient_121_refetchStaleActiveWithoutCancelJoins() async {
        let env = TestEnv()
        let first = Counter()
        let second = Counter()
        await fetchTwo(env, first, second)
        await env.client.invalidateQueries(["k1"])
        let observer = QueryObserver(client: env.client, options: countingOptions(["k1"], counter: first) { _ -> String in "data1" })
        let subscription = observer.subscribe()
        await env.client.refetchQueries(QueryFilters(type: .active, stale: true), cancelRefetch: false)
        subscription.cancel()
        XCTAssertEqual(first.value, 2)
        XCTAssertEqual(second.value, 1)
    }

    func test_TQ_queryClient_122_refetchQueriesWithoutFilterRefetchesActiveAndInactive() async {
        let env = TestEnv()
        let first = Counter()
        let second = Counter()
        await fetchTwo(env, first, second)
        let observer = QueryObserver(
            client: env.client, options: countingOptions(["k1"], counter: first, staleTime: .infinite) { _ -> String in "data1" }
        )
        let subscription = observer.subscribe()
        await env.client.refetchQueries()
        subscription.cancel()
        XCTAssertEqual(first.value, 2)
        XCTAssertEqual(second.value, 2)
    }

    func test_TQ_queryClient_123_refetchQueriesTypeAll() async {
        let env = TestEnv()
        let first = Counter()
        let second = Counter()
        await fetchTwo(env, first, second)
        let observer = QueryObserver(
            client: env.client, options: countingOptions(["k1"], counter: first, staleTime: .infinite) { _ -> String in "data1" }
        )
        let subscription = observer.subscribe()
        await env.client.refetchQueries(QueryFilters(type: .all))
        subscription.cancel()
        XCTAssertEqual(first.value, 2)
        XCTAssertEqual(second.value, 2)
    }

    func test_TQ_queryClient_125_refetchQueriesTypeInactive() async {
        let env = TestEnv()
        let first = Counter()
        let second = Counter()
        await fetchTwo(env, first, second)
        let observer = QueryObserver(
            client: env.client, options: countingOptions(["k1"], counter: first, staleTime: .infinite) { _ -> String in "data1" }
        )
        let subscription = observer.subscribe()
        await env.client.refetchQueries(QueryFilters(type: .inactive))
        subscription.cancel()
        XCTAssertEqual(first.value, 1)
        XCTAssertEqual(second.value, 2)
    }

    func test_TQ_queryClient_127_pausedRefetchReturnsAtOnce() async {
        let env = TestEnv()
        let counter = Counter()
        _ = try? await env.client.fetchQuery(countingOptions(["k1"], counter: counter) { _ -> String in "data1" })
        env.online.setOnline(false)
        await env.client.refetchQueries(["k1"])
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(env.client.getQueryState(["k1"], as: String.self)?.fetchStatus, .paused)
    }

    func test_TQ_queryClient_129_networkModeAlwaysRefetchesOffline() async {
        let env = TestEnv()
        env.client.setQueryDefaults(["k1"], QueryDefaults(networkMode: .always))
        let counter = Counter()
        _ = try? await env.client.fetchQuery(countingOptions(["k1"], counter: counter) { _ -> String in "data1" })
        env.online.setOnline(false)
        await env.client.refetchQueries(["k1"])
        XCTAssertEqual(counter.value, 2)
    }

    // MARK: invalidateQueries, resetQueries

    func test_TQ_queryClient_136_invalidateAllSkipsDisabledInactiveQueries() async {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["k"], counter: counter, staleTime: .infinite) { _ -> String in "data1" }
        options.enabled = false
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe().cancel()
        await env.client.invalidateQueries(refetchType: .all)
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_queryClient_147_resetQueriesWithStateDependentPredicate() async {
        let env = TestEnv()
        let counter = Counter()
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            if counter.increment() == 1 { throw TestError("error") }
            return "data"
        })
        do {
            _ = try await env.client.fetchQuery(options)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("error"))
        }
        var noRetryOnMount = options
        noRetryOnMount.retryOnMount = false
        let observer = QueryObserver(client: env.client, options: noRetryOnMount)
        let subscription = observer.subscribe()
        await env.client.resetQueries(QueryFilters(predicate: { $0.status == .error }))
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data")
        subscription.cancel()
    }

    func test_TQ_queryClient_148_resetQueriesRefetchesActiveEnabledQueries() async {
        let env = TestEnv()
        let first = Counter()
        let second = Counter()
        let observer1 = QueryObserver(client: env.client, options: countingOptions(["k1"], counter: first) { _ -> String in "data1" })
        var disabled = countingOptions(["k2"], counter: second) { _ -> String in "data2" }
        disabled.enabled = false
        let observer2 = QueryObserver(client: env.client, options: disabled)
        let observer3 = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k3"], queryFn: .skip))
        let skipRan = Box(false)
        let subscriptions = [observer1.subscribe(), observer2.subscribe(), observer3.subscribe { _ in skipRan.value = true }]
        await waitUntil { observer1.result.isSuccess }
        await env.client.resetQueries()
        subscriptions.forEach { $0.cancel() }
        XCTAssertEqual(first.value, 2)
        XCTAssertEqual(second.value, 0)
        XCTAssertFalse(skipRan.value)
    }

    // MARK: focusManager and onlineManager

    private func sleepingMutation(
        _ env: TestEnv, _ name: String, _ milliseconds: Int64, scope: String? = nil, orders: Box<[String]>
    ) -> MutationObserver<Int, Int, Void> {
        let clock = env.clock
        return MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { value, _ in
                orders.update { $0.append("\(name)start") }
                try await clock.sleep(milliseconds: milliseconds)
                orders.update { $0.append("\(name)end") }
                return value
            }, scope: scope
        ))
    }

    func test_TQ_queryClient_152_pausedMutationsResumeInParallel() async {
        let env = TestEnv()
        let orders = Box<[String]>([])
        env.online.setOnline(false)
        let observer1 = sleepingMutation(env, "1", 50, orders: orders)
        let observer2 = sleepingMutation(env, "2", 20, orders: orders)
        observer1.mutate(1)
        observer2.mutate(2)
        XCTAssertTrue(observer1.isPaused)
        XCTAssertTrue(observer2.isPaused)
        env.online.setOnline(true)
        await waitForSleepers(env.clock, 2)
        XCTAssertEqual(Set(orders.value), ["1start", "2start"], "both started together")
        await env.advance(20)
        await waitUntil { orders.value.count == 3 }
        XCTAssertEqual(orders.value.last, "2end")
        await env.advance(30)
        await waitUntil { observer1.isSuccess && observer2.isSuccess }
        XCTAssertEqual(orders.value.last, "1end")
    }

    func test_TQ_queryClient_153_sameScopeResumesOneAfterTheOther() async {
        let env = TestEnv()
        let orders = Box<[String]>([])
        env.online.setOnline(false)
        let observer1 = sleepingMutation(env, "1", 50, scope: "scope", orders: orders)
        let observer2 = sleepingMutation(env, "2", 20, scope: "scope", orders: orders)
        observer1.mutate(1)
        observer2.mutate(2)
        XCTAssertTrue(observer1.isPaused)
        XCTAssertTrue(observer2.isPaused)
        env.online.setOnline(true)
        let client = env.client
        let resume = Task { await client.resumePausedMutations() }
        await waitForSleepers(env.clock, 1)
        await env.advance(50)
        await waitForSleepers(env.clock, 1)
        await env.advance(20)
        await resume.value
        await waitUntil { observer1.isSuccess && observer2.isSuccess }
        XCTAssertEqual(orders.value, ["1start", "1end", "2start", "2end"])
    }

    func test_TQ_queryClient_154_resumeWhileOfflineStaysPausedThenRunsOnReconnect() async {
        let env = TestEnv()
        env.online.setOnline(false)
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Void, Void>(mutationFn: { _, _ in 1 }))
        observer.mutate(())
        XCTAssertTrue(observer.isPaused)
        await env.client.resumePausedMutations()
        XCTAssertTrue(observer.isPaused, "still paused because we are still offline")
        env.online.setOnline(true)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(observer.status, .success)
    }

    func test_TQ_queryClient_156_reconnectRefetchesQueriesAfterMutationsSettle() async {
        let env = TestEnv()
        let clock = env.clock
        let results = Box<[String]>([])
        let counter = Counter()
        let queryObserver = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            let n = counter.increment()
            results.update { $0.append("data\(n)") }
            try await clock.sleep(milliseconds: 10)
            return "data\(n)"
        }))
        let subscription = queryObserver.subscribe()
        await waitForSleepers(clock, 1)
        await env.advance(10)
        await waitUntil { env.client.getQueryData(["k"], as: String.self) == "data1" }

        env.online.setOnline(false)
        let observer1 = sleepingMutation(env, "mutation1-", 50, orders: results)
        let observer2 = sleepingMutation(env, "mutation2-", 50, scope: "scope", orders: results)
        let observer3 = sleepingMutation(env, "mutation3-", 50, scope: "scope", orders: results)
        observer1.mutate(1)
        observer2.mutate(2)
        observer3.mutate(3)
        XCTAssertTrue(observer1.isPaused && observer2.isPaused && observer3.isPaused)

        env.online.setOnline(true)
        await waitForSleepers(clock, 2)
        await env.advance(50)
        await waitUntil { results.value.contains("mutation3-start") }
        await waitForSleepers(clock, 1)
        await env.advance(50)
        await waitUntil { results.value.contains("data2") }
        await waitForSleepers(clock, 1)
        await env.advance(10)
        await waitUntil { env.client.getQueryData(["k"], as: String.self) == "data2" }

        let order = results.value
        XCTAssertEqual(order.first, "data1")
        XCTAssertEqual(Set(order[1...2]), ["mutation1-start", "mutation2-start"])
        XCTAssertEqual(order.count, 8)
        XCTAssertLessThan(order.firstIndex(of: "mutation2-end")!, order.firstIndex(of: "mutation3-start")!,
                          "mutation3 starts after mutation2 (same scope)")
        XCTAssertLessThan(order.firstIndex(of: "mutation1-end")!, order.firstIndex(of: "data2")!)
        XCTAssertEqual(Array(order.suffix(2)), ["mutation3-end", "data2"],
                       "the reconnect refetch waits for every paused mutation")
        subscription.cancel()
    }
}
