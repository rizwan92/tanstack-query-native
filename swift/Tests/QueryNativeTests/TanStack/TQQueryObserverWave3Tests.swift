import XCTest
@testable import QueryNative

/// Wave 3 ports of TanStack `queryObserver.test.tsx` and `infiniteQueryObserver.test.tsx`
/// (`notifyOnChangeProps`, options events, optimistic results).
@MainActor
final class TQQueryObserverWave3Tests: XCTestCase {
    // MARK: notifyOnChangeProps

    func test_TQ_queryObserver_39_functionPropsThatChangedNotify() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], "data")
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { [clock = env.clock] _ in
                try await clock.sleep(milliseconds: 10)
                return "new data"
            },
            staleTime: .infinite, notifyOnChangeProps: .function { [.data] }
        ))
        let calls = Counter()
        let subscription = observer.subscribe { _ in calls.increment() }
        let refetch = Task { _ = await observer.refetch() }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await refetch.value
        XCTAssertEqual(calls.value, 1)
        subscription.cancel()
    }

    func test_TQ_queryObserver_40_functionPropsThatDidNotChangeDoNotNotify() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], "data")
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { [clock = env.clock] _ in
                try await clock.sleep(milliseconds: 10)
                return "data"
            },
            staleTime: .infinite, notifyOnChangeProps: .function { [.data] }
        ))
        let calls = Counter()
        let subscription = observer.subscribe { _ in calls.increment() }
        let refetch = Task { _ = await observer.refetch() }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await refetch.value
        XCTAssertEqual(calls.value, 0)
        subscription.cancel()
    }

    /// TanStack tracks the props a render reads (`trackResult`); here the read props are given as
    /// `notifyOnChangeProps`. With `throwOnError`, `error` is watched too.
    func test_TQ_queryObserver_67_errorIsWatchedWithThrowOnError() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in throw TestError("error") }, retry: 0, throwOnError: true,
            notifyOnChangeProps: [.data, .status]
        ))
        let results = Recorder<QueryResult<String>>()
        let subscription = observer.subscribe { results.append($0) }
        await waitUntil { observer.result.isError }
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.values.first?.status, .error)
        XCTAssertEqual(results.values.first?.error as? TestError, TestError("error"))
        subscription.cancel()
    }

    func test_TQ_queryObserver_68_errorIsNotWatchedWithoutThrowOnError() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in throw TestError("error") }, retry: 0, notifyOnChangeProps: [.data]
        ))
        let results = Recorder<QueryResult<String>>()
        let subscription = observer.subscribe { results.append($0) }
        await waitUntil { observer.result.isError }
        await settle()
        XCTAssertEqual(results.count, 0, "only data is watched and it stayed nil")
        subscription.cancel()
    }

    // MARK: cache events

    func test_TQ_queryObserver_52_setOptionsSendsOptionsUpdatedEvent() {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], enabled: false))
        let (events, subscription) = recordQueryEvents(env.client.queryCache)
        observer.setOptions(QueryOptions<String>(queryKey: ["k"], enabled: false, refetchInterval: 10))
        let query = env.client.queryCache.find(QueryFilters(queryKey: ["k"]))
        XCTAssertEqual(events.values.map(\.kind), [.observerOptionsUpdated])
        XCTAssertTrue(events.values.first?.query === query)
        XCTAssertTrue(events.values.first?.observer === observer)
        subscription.cancel()
    }

    // MARK: fetchOptimistic / getOptimisticResult

    func test_TQ_queryObserver_64_fetchOptimisticReturnsResult() async throws {
        let env = TestEnv()
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" })
        let observer = QueryObserver(client: env.client, options: options)
        let result = try await observer.fetchOptimistic(options)
        XCTAssertEqual(result.status, .success)
        XCTAssertEqual(result.data, "data")
    }

    func test_TQ_queryObserver_65_fetchOptimisticUsesGivenQueryFnAfterQueryRecreated() async {
        let env = TestEnv()
        let calls = Counter()
        let options = QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in calls.increment(); throw TestError("401 Unauthorized") },
            staleTime: .infinite, retry: 0
        )
        env.client.setQueryData(["k"], "data")
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe { _ in }
        env.client.removeQueries(QueryFilters(queryKey: ["k"]))
        _ = env.client.queryCache.build(QueryOptions<String>(queryKey: ["k"], retry: 0))
        do {
            _ = try await observer.fetchOptimistic(options)
            XCTFail("expected the query function's error")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("401 Unauthorized"))
        }
        XCTAssertEqual(calls.value, 1)
        subscription.cancel()
    }

    func test_TQ_queryObserver_66_fetchOptimisticResolvesWithDataWrittenDuringFetch() async throws {
        let env = TestEnv()
        let options = sleepingOptions(["k"], env.clock, delay: 100, "fetched")
        let observer = QueryObserver(client: env.client, options: options)
        let pending = Task { try await observer.fetchOptimistic(options) }
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        env.client.setQueryData(["k"], "cached")
        let result = try await pending.value
        XCTAssertEqual(result.data, "cached")
        XCTAssertEqual(result.status, .success)
        XCTAssertEqual(result.fetchStatus, .fetching)
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.fetchStatus, .fetching)
        await env.advance(100)
        await waitUntil { env.client.getQueryState(["k"], as: String.self)?.fetchStatus == .idle }
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "fetched")
    }

    func test_TQ_queryObserver_76_getOptimisticResultFollowsCacheChanges() {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }
        ))
        let defaulted = env.client.defaultQueryOptions(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        XCTAssertNil(observer.getOptimisticResult(defaulted).data)
        env.client.setQueryData(["k"], "updated")
        XCTAssertEqual(observer.getOptimisticResult(defaulted).data, "updated")
        XCTAssertEqual(observer.result.data, "updated")
    }

    // MARK: infiniteQueryObserver.test.tsx

    /// Our optimistic result shows the fetch subscribing would start (`isFetching` true; TanStack gives the
    /// raw result unless its adapter asks for the optimistic one). The paging flags match.
    func test_TQ_infiniteQueryObserver_7_getOptimisticResultGivesInitialState() {
        let env = TestEnv()
        let options = InfiniteQueryOptions<Int, Int>(
            queryKey: ["k"], initialPageParam: 1, getNextPageParam: { _, _, _, _ in 2 },
            refetchOnReconnect: false, queryFn: { [clock = env.clock] _ in
                try await clock.sleep(milliseconds: 10)
                return 1
            }
        )
        let observer = InfiniteQueryObserver(client: env.client, options: options)
        let result = observer.getOptimisticResult(options)
        XCTAssertNil(result.data)
        XCTAssertFalse(result.hasNextPage)
        XCTAssertFalse(result.hasPreviousPage)
        XCTAssertTrue(result.isFetching)
        XCTAssertFalse(result.isFetchingNextPage)
        XCTAssertFalse(result.isFetchingPreviousPage)
        XCTAssertFalse(result.isError)
        XCTAssertFalse(result.isRefetching)
    }

    func test_TQ_infiniteQueryObserver_8_fetchOptimisticUsesGivenOptionsAfterQueryRecreated() async throws {
        let env = TestEnv()
        let clock = env.clock
        let options = InfiniteQueryOptions<String, Int>(
            queryKey: ["k"], initialPageParam: 0, getNextPageParam: { _, all, _, _ in all.count },
            staleTime: .infinite, queryFn: { context in
                try await clock.sleep(milliseconds: 10)
                return "page-\(context.pageParam)"
            }
        )
        let observer = InfiniteQueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe { _ in }
        await waitForSleepers(clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.isSuccess }

        env.client.removeQueries(QueryFilters(queryKey: ["k"]))
        // Re-created with a plain function before the observer updates (same data type: one key, one type).
        _ = env.client.queryCache.build(QueryOptions<InfiniteData<String, Int>>(queryKey: ["k"], queryFn: { _ in
            try await clock.sleep(milliseconds: 10)
            return InfiniteData(pages: ["recreated-page"], pageParams: [0])
        }))
        let pending = Task { try await observer.fetchOptimistic(observer.options) }
        await settle()
        await env.advance(10)
        let result = try await pending.value
        XCTAssertEqual(result.data, InfiniteData(pages: ["page-0"], pageParams: [0]))
        subscription.cancel()
    }
}
