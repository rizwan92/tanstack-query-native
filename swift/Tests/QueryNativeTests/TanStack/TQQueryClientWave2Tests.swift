import XCTest
@testable import QueryNative

/// A reference type, so tests can check which instance the cache keeps.
final class W2Box: Sendable {
    let value: String
    init(_ value: String) { self.value = value }
}

private func isMissingQueryFunction(_ error: any Error) -> Bool {
    if case QueryError.missingQueryFunction = error { return true }
    return false
}

/// Wave 2 ports of TanStack `queryClient.test.tsx` (SPEC §12).
@MainActor
final class TQQueryClientWave2Tests: XCTestCase {
    private func infinite(
        _ key: QueryKey, counter: Counter = Counter(), staleTime: QueryOptionValue<StaleTime, CachedQuery<InfiniteData<String, Int>>>? = nil
    ) -> InfiniteQueryOptions<String, Int> {
        InfiniteQueryOptions<String, Int>(
            queryKey: key, initialPageParam: 1, getNextPageParam: { _, _, _, _ in nil }, staleTime: staleTime
        ) { _ in
            counter.increment()
            return "data"
        }
    }

    private func skipInfinite(_ key: QueryKey) -> InfiniteQueryOptions<String, Int> {
        InfiniteQueryOptions<String, Int>(
            queryKey: key, initialPageParam: 0, getNextPageParam: { _, _, _, _ in nil }, staleTime: .static, queryFn: .skip
        )
    }

    // MARK: queryKeyHashFn and structural sharing

    func test_TQ_queryClient_16_setQueryDataUsesDefaultKeyHashFn() {
        let env = TestEnv(queries: QueryDefaults(retry: 0, queryKeyHashFn: { _ in "someKey" }))
        env.client.setQueryData(["k"], "data")
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data")
        XCTAssertTrue(env.client.queryCache.find(["k"]) === env.client.queryCache.find(queryHash: "someKey"))
    }

    func test_TQ_queryClient_24_structuralSharingFalseStoresNewInstance() {
        let env = TestEnv(queries: QueryDefaults(retry: 0, structuralSharing: .disabled))
        let old = Ref("same")
        let new = Ref("same")
        env.client.setQueryData(["k"], old)
        env.client.setQueryData(["k"], new)
        XCTAssertTrue(env.client.getQueryData(["k"], as: Ref.self) === new)
    }

    func test_TQ_queryClient_25_customStructuralSharingFunction() {
        let share = StructuralSharing<any Sendable>.custom { old, new in
            guard let old = old as? Ref, let new = new as? Ref else { return new }
            return old.value == new.value ? old : new
        }
        let env = TestEnv(queries: QueryDefaults(retry: 0, structuralSharing: share))
        let old = Ref("2022-07-19")
        env.client.setQueryData(["k"], old)
        env.client.setQueryData(["k"], Ref("2022-07-19"))
        XCTAssertTrue(env.client.getQueryData(["k"], as: Ref.self) === old)
        let distinct = Ref("2021-12-25")
        env.client.setQueryData(["k"], distinct)
        XCTAssertTrue(env.client.getQueryData(["k"], as: Ref.self) === distinct)
    }

    // MARK: static staleTime

    func test_TQ_queryClient_40_ensureQueryDataReturnsCachedData() async throws {
        let env = TestEnv()
        env.client.setQueryData(["k", "id"], "bar")
        let data = try await env.client.ensureQueryData(QueryOptions<String>(queryKey: ["k", "id"], queryFn: { _ in "data" }))
        XCTAssertEqual(data, "bar")
    }

    /// DIFFERS: TanStack caches `null`; `setQueryData` with nil is a no-op here (B25), so a falsy value is used.
    func test_TQ_queryClient_41_ensureQueryDataReturnsFalsyCachedData() async throws {
        let env = TestEnv()
        env.client.setQueryData(["k", "id"], 0)
        let data = try await env.client.ensureQueryData(QueryOptions<Int>(queryKey: ["k", "id"], queryFn: { _ in 1 }))
        XCTAssertEqual(data, 0)
    }

    func test_TQ_queryClient_42_staticFetchesWhenMissing() async throws {
        let env = TestEnv()
        let counter = Counter()
        let data = try await env.client.fetchQuery(countingOptions(["k"], counter: counter, staleTime: .static) { _ in "data" })
        XCTAssertEqual(data, "data")
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_43_staticWithInitialDataDoesNotFetch() async throws {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["k", "id"], counter: counter, staleTime: .static) { _ in "data" }
        options.initialData = "initial"
        let data = try await env.client.fetchQuery(options)
        XCTAssertEqual(data, "initial")
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_queryClient_44_secondCallWithZeroStaleTimeRevalidatesStaticData() async throws {
        let env = TestEnv()
        let counter = Counter()
        let value = Box("data-1")
        let first = try await env.client.fetchQuery(countingOptions(["k"], counter: counter, staleTime: .static) { _ in value.value })
        XCTAssertEqual(first, "data-1")
        XCTAssertEqual(counter.value, 1)
        value.value = "data-2"
        _ = try await env.client.fetchQuery(countingOptions(["k"], counter: counter, staleTime: 0) { _ in value.value })
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data-2")
    }

    func test_TQ_queryClient_48_staticInfiniteReturnsCachedData() async throws {
        let env = TestEnv()
        let counter = Counter()
        let cached = InfiniteData<String, Int>(pages: ["bar"], pageParams: [1])
        env.client.setQueryData(["k", "id"], cached)
        let data = try await env.client.ensureQueryData(infinite(["k", "id"], counter: counter, staleTime: .static).queryOptions)
        XCTAssertEqual(data, cached)
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_queryClient_49_staticInfiniteFetchesWhenMissing() async throws {
        let env = TestEnv()
        let data = try await env.client.fetchQuery(infinite(["k", "id"], staleTime: .static).queryOptions)
        XCTAssertEqual(data, InfiniteData(pages: ["data"], pageParams: [1]))
    }

    private func staticReadsCacheAfterInvalidate(_ env: TestEnv) async throws {
        let counter = Counter()
        let options = countingOptions(["k"], counter: counter, staleTime: .static) { _ in W2Box("data") }
        let first = try await env.client.fetchQuery(options)
        XCTAssertEqual(first.value, "data")
        XCTAssertEqual(counter.value, 1)
        await env.client.invalidateQueries(QueryFilters(queryKey: ["k"]), refetchType: .none)
        let second = try await env.client.fetchQuery(options)
        XCTAssertEqual(counter.value, 1)
        XCTAssertTrue(second === first)
    }

    func test_TQ_queryClient_56_fetchQueryStaticIgnoresInvalidation() async throws {
        try await staticReadsCacheAfterInvalidate(TestEnv())
    }

    func test_TQ_queryClient_75_queryStaticIgnoresInvalidation() async throws {
        try await staticReadsCacheAfterInvalidate(TestEnv())
    }

    func test_TQ_queryClient_96_infiniteStaticIgnoresInvalidation() async throws {
        let env = TestEnv()
        let counter = Counter()
        let options = infinite(["k"], counter: counter, staleTime: .static).queryOptions
        let first = try await env.client.fetchQuery(options)
        await env.client.invalidateQueries(QueryFilters(queryKey: ["k"]), refetchType: .none)
        let second = try await env.client.fetchQuery(options)
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(second, first)
    }

    // MARK: meta

    private func metaPassedToQueryFn(_ env: TestEnv) async throws {
        func options(_ foo: Bool) -> QueryOptions<Bool?> {
            QueryOptions(queryKey: ["k"], queryFn: { context in context.meta?["foo"] as? Bool }, meta: ["foo": foo])
        }
        let first = try await env.client.fetchQuery(options(true))
        XCTAssertEqual(first, true)
        let second = try await env.client.fetchQuery(options(false))
        XCTAssertEqual(second, false)
    }

    func test_TQ_queryClient_61_fetchQueryAllowsNewMeta() async throws {
        try await metaPassedToQueryFn(TestEnv())
    }

    func test_TQ_queryClient_81_queryAllowsNewMeta() async throws {
        try await metaPassedToQueryFn(TestEnv())
    }

    // MARK: enabled, select and skip on fetchQuery

    func test_TQ_queryClient_66_fetchesWhenDisabledByCallback() async throws {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["k"], counter: counter) { _ in "data" }
        options.enabled = .function { _ in false }
        let data = try await env.client.fetchQuery(options)
        XCTAssertEqual(data, "data")
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_67_fetchesWhenDisabledAndAppliesSelect() async throws {
        let env = TestEnv()
        let counter = Counter()
        env.client.setQueryData(["k"], "cached-data")
        var options = countingOptions(["k"], counter: counter, staleTime: 0) { _ in "fetched-data" }
        options.enabled = false
        await env.advance(1)
        let result = try await env.client.fetchQuery(options, select: { "\($0)-selected" })
        XCTAssertEqual(result, "fetched-data-selected")
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_69_skipWithoutCacheThrowsAndDoesNotSelect() async {
        let env = TestEnv()
        let selects = Counter()
        do {
            _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: .skip), select: { data -> Int in
                selects.increment()
                return data.count
            })
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(isMissingQueryFunction(error))
        }
        XCTAssertEqual(selects.value, 0)
    }

    func test_TQ_queryClient_70_skipReturnsCachedDataWithSelect() async throws {
        let env = TestEnv()
        env.client.setQueryData(["k"], "cached-data")
        let result = try await env.client.fetchQuery(
            QueryOptions<String>(queryKey: ["k"], queryFn: .skip, staleTime: .static), select: { $0.count }
        )
        XCTAssertEqual(result, "cached-data".count)
    }

    func test_TQ_queryClient_71_skipAndDisabledReturnCachedData() async throws {
        let env = TestEnv()
        env.client.setQueryData(["k"], W2Item(value: "cached-data"))
        let result = try await env.client.fetchQuery(
            QueryOptions<W2Item>(queryKey: ["k"], queryFn: .skip, enabled: false, staleTime: .static),
            select: { $0.value.uppercased() }
        )
        XCTAssertEqual(result, "CACHED-DATA")
    }

    func test_TQ_queryClient_72_skipWithoutCacheThrows() async {
        let env = TestEnv()
        do {
            _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: .skip))
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(isMissingQueryFunction(error))
        }
    }

    func test_TQ_queryClient_73_fetchesWhenEnabledCallbackReturnsFalse() async throws {
        let env = TestEnv()
        let counter = Counter()
        env.client.setQueryData(["k"], "cached-data")
        await env.advance(1)
        var options = countingOptions(["k"], counter: counter) { _ in "fetched-data" }
        options.enabled = .function { _ in false }
        let result = try await env.client.fetchQuery(options)
        XCTAssertEqual(result, "fetched-data")
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_74_fetchesWhenEnabledCallbackTrueAndStale() async throws {
        let env = TestEnv()
        let counter = Counter()
        env.client.setQueryData(["k"], "old-data")
        await env.advance(1)
        var options = countingOptions(["k"], counter: counter, staleTime: 0) { _ in "new-data" }
        options.enabled = .function { _ in true }
        let result = try await env.client.fetchQuery(options)
        XCTAssertEqual(result, "new-data")
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_80_staleTimeFunctionEvaluatedOnce() async throws {
        let env = TestEnv()
        let counter = Counter()
        let staleCalls = Counter()
        env.client.setQueryData(["k"], "old-data")
        await env.advance(1)
        var options = countingOptions(["k"], counter: counter) { _ in "new-data" }
        options.staleTime = .function { _ in
            staleCalls.increment()
            return 0
        }
        let result = try await env.client.fetchQuery(options)
        XCTAssertEqual(result, "new-data")
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(staleCalls.value, 1)
    }

    func test_TQ_queryClient_84_selectAppliedToFreshCachedData() async throws {
        let env = TestEnv()
        let counter = Counter()
        env.client.setQueryData(["k"], "cached-data")
        let result = try await env.client.fetchQuery(
            countingOptions(["k"], counter: counter, staleTime: .infinite) { _ in "fetched-data" }, select: { "\($0)-selected" }
        )
        XCTAssertEqual(result, "cached-data-selected")
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_queryClient_85_selectAppliedToFetchedData() async throws {
        let env = TestEnv()
        let counter = Counter()
        let result = try await env.client.fetchQuery(
            countingOptions(["k"], counter: counter) { _ in W2Item(value: "fetched-data") }, select: { $0.value.uppercased() }
        )
        XCTAssertEqual(result, "FETCHED-DATA")
        XCTAssertEqual(counter.value, 1)
    }

    // MARK: infinite queries

    /// D16: no `select` on infinite observers; `fetchQuery(_:select:)` covers the imperative call.
    func test_TQ_queryClient_91_infiniteFetchesWhenDisabledAndAppliesSelect() async throws {
        let env = TestEnv()
        let counter = Counter()
        env.client.setQueryData(["k"], InfiniteData<String, Int>(pages: ["cached-data"], pageParams: [1]))
        await env.advance(1)
        var options = infinite(["k"], counter: counter, staleTime: 0)
        options.enabled = false
        let result = try await env.client.fetchQuery(options.queryOptions, select: { "\($0.pages[0])-selected" })
        XCTAssertEqual(result, "data-selected")
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_queryClient_92_infiniteSkipReturnsCachedDataWithSelect() async throws {
        let env = TestEnv()
        env.client.setQueryData(["k"], InfiniteData<String, Int>(pages: ["cached-data"], pageParams: [0]))
        let result = try await env.client.fetchQuery(skipInfinite(["k"]).queryOptions, select: { $0.pages[0].count })
        XCTAssertEqual(result, "cached-data".count)
    }

    func test_TQ_queryClient_93_infiniteSkipWithoutCacheThrowsAndDoesNotSelect() async {
        let env = TestEnv()
        let selects = Counter()
        do {
            _ = try await env.client.fetchQuery(skipInfinite(["k"]).queryOptions, select: { data -> Int in
                selects.increment()
                return data.pages.count
            })
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(isMissingQueryFunction(error))
        }
        XCTAssertEqual(selects.value, 0)
    }

    func test_TQ_queryClient_94_infiniteSkipWithoutCacheThrows() async {
        let env = TestEnv()
        do {
            _ = try await env.client.fetchQuery(skipInfinite(["k"]).queryOptions)
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(isMissingQueryFunction(error))
        }
    }

    func test_TQ_queryClient_95_infiniteStaleTimeFunctionRefetchesWhenStale() async throws {
        struct Page: Equatable, Sendable { let value: String; let staleTime: Int64 }
        let env = TestEnv()
        env.client.setQueryData(["k"], InfiniteData<Page, Int>(pages: [Page(value: "old-page", staleTime: 0)], pageParams: [0]))
        await env.advance(1)
        let counter = Counter()
        let staleCalls = Counter()
        let options = InfiniteQueryOptions<Page, Int>(
            queryKey: ["k"], initialPageParam: 0, getNextPageParam: { _, _, _, _ in nil },
            staleTime: .function { query in
                staleCalls.increment()
                return .milliseconds(query.state.data?.pages.first?.staleTime ?? 0)
            }
        ) { context in
            counter.increment()
            return Page(value: "new-page-\(context.pageParam)", staleTime: 0)
        }
        let result = try await env.client.fetchQuery(options.queryOptions)
        XCTAssertEqual(result, InfiniteData(pages: [Page(value: "new-page-0", staleTime: 0)], pageParams: [0]))
        XCTAssertGreaterThanOrEqual(staleCalls.value, 1)
        XCTAssertEqual(counter.value, 1)
    }

    /// D16: no `select` on infinite observers; `fetchQuery(_:select:)` covers the imperative call.
    func test_TQ_queryClient_97_selectOnInfiniteQueryData() async throws {
        let env = TestEnv()
        let options = InfiniteQueryOptions<Int, Int>(
            queryKey: ["k"], initialPageParam: 10, getNextPageParam: { _, _, _, _ in nil }
        ) { context in context.pageParam }
        let result = try await env.client.fetchQuery(options.queryOptions, select: { $0.pages.map { $0 * 2 } })
        XCTAssertEqual(result, [20])
    }

    // MARK: refetchQueries, invalidateQueries, resetQueries

    func test_TQ_queryClient_126_refetchQueriesThrowsWithThrowOnError() async {
        let env = TestEnv()
        let options = QueryOptions<String>(queryKey: ["k1"], queryFn: { _ in throw TestError("error") })
        _ = try? await env.client.fetchQuery(options)
        do {
            try await env.client.refetchQueries(QueryFilters(queryKey: ["k1"]), throwOnError: true)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("error"))
        }
    }

    func test_TQ_queryClient_128_pausedRefetchWithThrowOnErrorThenClearIsSilent() async throws {
        let env = TestEnv()
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k1"], queryFn: { _ in "data1" }))
        env.online.setOnline(false)
        try await env.client.refetchQueries(QueryFilters(queryKey: ["k1"]), throwOnError: true)
        XCTAssertEqual(env.client.getQueryState(["k1"], as: String.self)?.fetchStatus, .paused)
        env.client.clear()
        await settle()
        XCTAssertNil(env.client.queryCache.find(["k1"]))
    }

    func test_TQ_queryClient_130_refetchQueriesSkipsStaticQueries() async throws {
        let env = TestEnv()
        let counter = Counter()
        _ = try await env.client.fetchQuery(countingOptions(["k"], counter: counter) { _ in "data1" })
        XCTAssertEqual(counter.value, 1)
        let observer = QueryObserver(client: env.client, options: countingOptions(["k"], counter: counter, staleTime: .static) { _ in "data1" })
        let subscription = observer.subscribe()
        await env.client.refetchQueries()
        XCTAssertEqual(counter.value, 1)
        subscription.cancel()
    }

    func test_TQ_queryClient_137_invalidateAllSkipsInactiveSkipQueries() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: .skip, staleTime: .infinite
        ))
        env.client.setQueryData(["k"], "data1")
        observer.subscribe().cancel()
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.dataUpdateCount, 1)
        await env.client.invalidateQueries(refetchType: .all)
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.dataUpdateCount, 1)
    }

    func test_TQ_queryClient_140_invalidateRefetchesStaticQueryWithoutData() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in
                if counter.increment() == 1 { throw TestError("error") }
                return "data"
            }, staleTime: .static, retry: 0
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isError }
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.status, .error)
        await env.client.invalidateQueries(QueryFilters(queryKey: ["k"]))
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data")
        subscription.cancel()
    }

    func test_TQ_queryClient_141_invalidateSkipsStaticQueries() async throws {
        let env = TestEnv()
        let counter = Counter()
        _ = try await env.client.fetchQuery(countingOptions(["k"], counter: counter) { _ in "data1" })
        let observer = QueryObserver(client: env.client, options: countingOptions(["k"], counter: counter, staleTime: .static) { _ in "data1" })
        let subscription = observer.subscribe()
        await env.client.invalidateQueries()
        XCTAssertEqual(counter.value, 1)
        subscription.cancel()
    }

    func test_TQ_queryClient_142_resetRefetchesActiveStaticQueries() async throws {
        let env = TestEnv()
        let counter = Counter()
        _ = try await env.client.fetchQuery(countingOptions(["k"], counter: counter) { _ in "data" })
        let observer = QueryObserver(client: env.client, options: countingOptions(["k"], counter: counter, staleTime: .static) { _ in "data" })
        let subscription = observer.subscribe()
        XCTAssertEqual(counter.value, 1)
        await env.client.resetQueries(QueryFilters(queryKey: ["k"]))
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data")
        subscription.cancel()
    }

    func test_TQ_queryClient_143_resetToInitialDataDoesNotRefetchStatic() async {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["k"], counter: counter, staleTime: .static) { _ in 1 }
        options.initialData = 0
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        env.client.setQueryData(["k"], 2)
        await env.client.resetQueries(QueryFilters(queryKey: ["k"]))
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(env.client.getQueryData(["k"], as: Int.self), 0)
        subscription.cancel()
    }
}
