import XCTest
@testable import QueryNative

/// Wave 3 ports of TanStack `queryClient.test.tsx` and `query.test.tsx` (cache API rows).
@MainActor
final class TQQueryClientWave3Tests: XCTestCase {
    private typealias Pages = InfiniteData<String, Int>

    private func pagedOptions(
        _ key: QueryKey, initial: Int = 10, counter: Counter? = nil,
        next: @escaping @Sendable (Int) -> Int?
    ) -> InfiniteQueryOptions<String, Int> {
        InfiniteQueryOptions(
            queryKey: key, initialPageParam: initial,
            getNextPageParam: { _, _, last, _ in
                counter?.increment()
                return next(last)
            },
            queryFn: { "\($0.pageParam)" }
        )
    }

    // MARK: defaults getters

    func test_TQ_queryClient_9_setQueryDefaultsReplacesSameKey() {
        let env = TestEnv()
        env.client.setQueryDefaults(["k"], QueryDefaults(queryFn: { _ in "data" }))
        env.client.setQueryDefaults(["k"], QueryDefaults(retry: 0))
        let defaults = env.client.getQueryDefaults(["k"])
        if case .count(0)? = defaults.retry {} else { XCTFail("retry from the second registration") }
        XCTAssertNil(defaults.queryFn, "the second registration replaced the first")
    }

    /// TanStack merges `suspense` (N/A on native); `gcTime` stands in for it.
    func test_TQ_queryClient_10_getQueryDefaultsMergesMatchingPrefixes() {
        let env = TestEnv()
        env.client.setQueryDefaults(["k", "todo"], QueryDefaults(gcTime: 100))
        env.client.setQueryDefaults(["k", "todo", "detail"], QueryDefaults(staleTime: 5000))
        let defaults = env.client.getQueryDefaults(["k", "todo", "detail"])
        XCTAssertEqual(defaults.gcTime, 100)
        XCTAssertEqual(defaults.staleTime?.fixedValue, .milliseconds(5000))
    }

    func test_TQ_queryClient_12_defaultQueryOptionsDoesNotDefaultNetworkMode() {
        let client = QueryClient(defaultOptions: DefaultOptions(queries: QueryDefaults(staleTime: 1000)), clock: ManualQueryClock())
        XCTAssertNil(client.defaultQueryOptions(QueryOptions<String>(queryKey: ["k"])).networkMode)
    }

    func test_TQ_queryClient_159_setMutationDefaultsReplacesSameKey() {
        let env = TestEnv()
        env.client.setMutationDefaults(["k"], MutationDefaults(mutationFn: { _, _ in "data" }))
        env.client.setMutationDefaults(["k"], MutationDefaults(retry: 0))
        let defaults = env.client.getMutationDefaults(["k"])
        if case .count(0)? = defaults.retry {} else { XCTFail("retry from the second registration") }
        XCTAssertNil(defaults.mutationFn)
    }

    func test_TQ_queryClient_160_getMutationDefaultsReturnsOnlyMatching() {
        let env = TestEnv()
        env.client.setMutationDefaults(["k1"], MutationDefaults(retry: 1))
        env.client.setMutationDefaults(["k2"], MutationDefaults(retry: 2))
        if case .count(1)? = env.client.getMutationDefaults(["k1"]).retry {} else { XCTFail("k1") }
        if case .count(2)? = env.client.getMutationDefaults(["k2"]).retry {} else { XCTFail("k2") }
    }

    // MARK: getQueriesData / setQueriesData

    func test_TQ_queryClient_27_setQueriesDataUpdatesEveryMatch() {
        let env = TestEnv()
        env.client.setQueryData(["key", 1], 1)
        env.client.setQueryData(["key", 2], 2)
        let result = env.client.setQueriesData(QueryFilters(queryKey: ["key"]), as: Int.self) { old in old.map { $0 + 5 } }
        XCTAssertEqual(result.map(\.queryKey), [["key", 1], ["key", 2]])
        XCTAssertEqual(result.map(\.data), [6, 7])
        XCTAssertEqual(env.client.getQueryData(["key", 1], as: Int.self), 6)
        XCTAssertEqual(env.client.getQueryData(["key", 2], as: Int.self), 7)
    }

    func test_TQ_queryClient_28_setQueriesDataAcceptsFilters() {
        let env = TestEnv()
        env.client.setQueryData(["key", 1], 1)
        env.client.setQueryData(["key", 2], 2)
        let query1 = ObjectIdentifier(env.client.queryCache.find(QueryFilters(queryKey: ["key", 1]))!)
        let result = env.client.setQueriesData(
            QueryFilters(predicate: { ObjectIdentifier($0) == query1 }), as: Int.self
        ) { $0! + 5 }
        XCTAssertEqual(result.map(\.queryKey), [["key", 1]])
        XCTAssertEqual(result.map(\.data), [6])
        XCTAssertEqual(env.client.getQueryData(["key", 1], as: Int.self), 6)
        XCTAssertEqual(env.client.getQueryData(["key", 2], as: Int.self), 2)
    }

    func test_TQ_queryClient_29_setQueriesDataCreatesNoQuery() {
        let env = TestEnv()
        let result = env.client.setQueriesData(QueryFilters(queryKey: ["key"]), "data")
        XCTAssertTrue(result.isEmpty)
        XCTAssertNil(env.client.getQueryData(["key"], as: String.self))
    }

    func test_TQ_queryClient_50_getQueriesDataReturnsMatches() {
        let env = TestEnv()
        env.client.setQueryData(["k1", 1], 1)
        env.client.setQueryData(["k1", 2], 2)
        env.client.setQueryData(["k2", 2], 2)
        let result = env.client.getQueriesData(QueryFilters(queryKey: ["k1"]), as: Int.self)
        XCTAssertEqual(result.map(\.queryKey), [["k1", 1], ["k1", 2]])
        XCTAssertEqual(result.map(\.data), [1, 2])
    }

    func test_TQ_queryClient_51_getQueriesDataEmptyWhenNothingMatches() {
        let env = TestEnv()
        XCTAssertTrue(env.client.getQueriesData(QueryFilters(queryKey: ["k"]), as: Int.self).isEmpty)
    }

    func test_TQ_queryClient_52_getQueriesDataAcceptsFilters() {
        let env = TestEnv()
        env.client.setQueryData(["key", 1], 1)
        env.client.setQueryData(["key", 2], 2)
        let query1 = ObjectIdentifier(env.client.queryCache.find(QueryFilters(queryKey: ["key", 1]))!)
        let result = env.client.getQueriesData(QueryFilters(predicate: { ObjectIdentifier($0) == query1 }), as: Int.self)
        XCTAssertEqual(result.map(\.queryKey), [["key", 1]])
        XCTAssertEqual(result.map(\.data), [1])
    }

    // MARK: ensureQueryData / ensureInfiniteQueryData

    func test_TQ_queryClient_38_ensureQueryDataRevalidatesStaleInBackground() async throws {
        let env = TestEnv()
        env.client.setQueryData(["k", "id"], "old")
        let options = sleepingOptions(["k", "id"], env.clock, delay: 10, "new")
        let first = try await env.client.ensureQueryData(options, revalidateIfStale: true)
        XCTAssertEqual(first, "old")
        await waitForSleepers(env.clock, 1)
        await env.advance(20)
        await waitUntil { env.client.getQueryState(["k", "id"], as: String.self)?.fetchStatus == .idle }
        let second = try await env.client.ensureQueryData(options, revalidateIfStale: true)
        XCTAssertEqual(second, "new")
    }

    func test_TQ_queryClient_45_ensureInfiniteQueryDataReturnsCachedData() async throws {
        let env = TestEnv()
        env.client.setQueryData(["k", "id"], Pages(pages: ["bar"], pageParams: [0]))
        let data = try await env.client.ensureInfiniteQueryData(pagedOptions(["k", "id"], initial: 1) { _ in nil })
        XCTAssertEqual(data, Pages(pages: ["bar"], pageParams: [0]))
    }

    func test_TQ_queryClient_46_ensureInfiniteQueryDataFetchesWhenMissing() async throws {
        let env = TestEnv()
        let options = InfiniteQueryOptions<String, Int>(
            queryKey: ["k", "id"], initialPageParam: 1, getNextPageParam: { _, _, _, _ in nil },
            queryFn: { _ in "data" }
        )
        let data = try await env.client.ensureInfiniteQueryData(options)
        XCTAssertEqual(data, Pages(pages: ["data"], pageParams: [1]))
    }

    func test_TQ_queryClient_47_ensureInfiniteQueryDataRevalidatesStaleInBackground() async throws {
        let env = TestEnv()
        env.client.setQueryData(["k", "id"], Pages(pages: ["old"], pageParams: [0]))
        let clock = env.clock
        let options = InfiniteQueryOptions<String, Int>(
            queryKey: ["k", "id"], initialPageParam: 1, getNextPageParam: { _, _, _, _ in nil },
            queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                return "new"
            }
        )
        let first = try await env.client.ensureInfiniteQueryData(options, revalidateIfStale: true)
        XCTAssertEqual(first, Pages(pages: ["old"], pageParams: [0]))
        await waitForSleepers(clock, 1)
        await env.advance(20)
        await waitUntil { env.client.getQueryState(["k", "id"], as: Pages.self)?.fetchStatus == .idle }
        let second = try await env.client.ensureInfiniteQueryData(options, revalidateIfStale: true)
        XCTAssertEqual(second, Pages(pages: ["new"], pageParams: [0]))
    }

    // MARK: prefetchInfiniteQuery / fetchInfiniteQuery with pages

    func test_TQ_queryClient_99_prefetchInfiniteQueryStoresFirstPage() async {
        let env = TestEnv()
        await env.client.prefetchInfiniteQuery(InfiniteQueryOptions<Int, Int>(
            queryKey: ["k"], initialPageParam: 10, getNextPageParam: { _, _, _, _ in nil }, queryFn: { $0.pageParam }
        ))
        XCTAssertEqual(env.client.getQueryData(["k"], as: InfiniteData<Int, Int>.self), InfiniteData(pages: [10], pageParams: [10]))
    }

    func test_TQ_queryClient_100_prefetchInfiniteQueryLoadsPages() async {
        let env = TestEnv()
        await env.client.prefetchInfiniteQuery(pagedOptions(["k"]) { $0 + 5 }, pages: 3)
        XCTAssertEqual(env.client.getQueryData(["k"], as: Pages.self), Pages(pages: ["10", "15", "20"], pageParams: [10, 15, 20]))
    }

    func test_TQ_queryClient_101_prefetchInfiniteQueryStopsAtNilParam() async {
        let env = TestEnv()
        let count = Counter()
        await env.client.prefetchInfiniteQuery(pagedOptions(["k"], counter: count) { $0 >= 20 ? nil : $0 + 5 }, pages: 5)
        XCTAssertEqual(env.client.getQueryData(["k"], as: Pages.self), Pages(pages: ["10", "15", "20"], pageParams: [10, 15, 20]))
        XCTAssertEqual(count.value, 3, "the loop ends early")
    }

    func test_TQ_queryClient_104_fetchInfiniteQueryLoadsPages() async {
        let env = TestEnv()
        _ = try? await env.client.fetchInfiniteQuery(pagedOptions(["k"]) { $0 + 5 }, pages: 3)
        XCTAssertEqual(env.client.getQueryData(["k"], as: Pages.self), Pages(pages: ["10", "15", "20"], pageParams: [10, 15, 20]))
    }

    func test_TQ_queryClient_105_fetchInfiniteQueryStopsAtNilParam() async {
        let env = TestEnv()
        let count = Counter()
        _ = try? await env.client.fetchInfiniteQuery(pagedOptions(["k"], counter: count) { $0 >= 20 ? nil : $0 + 5 }, pages: 5)
        XCTAssertEqual(env.client.getQueryData(["k"], as: Pages.self), Pages(pages: ["10", "15", "20"], pageParams: [10, 15, 20]))
        XCTAssertEqual(count.value, 3)
    }

    // MARK: cancelQueries(revert: false), reset events

    /// D30: TanStack leaves a `CancelledError` (status `error`); we keep the state as it was at cancel time and
    /// end the fetch.
    func test_TQ_queryClient_114_cancelWithoutRevertKeepsCurrentState() async throws {
        let env = TestEnv()
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        var options = sleepingOptions(["k"], env.clock, delay: 1000, "data2")
        options.staleTime = 0
        let fetch = Task { [client = env.client] in try await client.fetchQuery(options) }
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await env.client.cancelQueries(QueryFilters(queryKey: ["k"]), revert: false)
        _ = try? await fetch.value
        let state = env.client.getQueryState(["k"], as: String.self)
        XCTAssertEqual(state?.status, .success)
        XCTAssertEqual(state?.data, "data")
        XCTAssertEqual(state?.fetchStatus, .idle)
        XCTAssertNil(state?.error)
    }

    func test_TQ_queryClient_144_resetSendsUpdatedSetStateEvent() async throws {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        let (events, subscription) = recordQueryEvents(env.client.queryCache)
        await env.client.resetQueries(QueryFilters(queryKey: ["k"]))
        let query = env.client.queryCache.find(QueryFilters(queryKey: ["k"]))
        XCTAssertEqual(events.values.first?.kind, .updated(.setState))
        XCTAssertTrue(events.values.first?.query === query)
        subscription.cancel()
    }

    // MARK: query.test.tsx

    /// TanStack checks `query.promise`; we check that the fetch started from the cache `onSuccess` callback is
    /// a new fetch (the first one has already ended) and that it finishes.
    func test_TQ_query_19_cacheOnSuccessCanStartNewFetch() async {
        let refetch = Box<Task<String, any Error>?>(nil)
        let env = TestEnv(queryCacheConfig: QueryCacheConfig(onSuccess: { _, query in
            guard refetch.value == nil, let typed = query as? CachedQuery<String> else { return }
            refetch.value = typed.fetch()
        }))
        let calls = Counter()
        let fetch = Task { [client = env.client, clock = env.clock] in
            try await client.fetchQuery(sleepingOptions(["k"], clock, delay: 10, counter: calls, "data"))
        }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        _ = try? await fetch.value
        XCTAssertNotNil(refetch.value)
        await waitUntil { calls.value == 2 }
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.fetchStatus, .fetching, "a new fetch runs")
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        _ = try? await refetch.value?.value
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data")
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.fetchStatus, .idle)
    }
}
