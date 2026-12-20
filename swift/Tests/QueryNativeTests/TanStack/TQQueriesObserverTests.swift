import XCTest
@testable import QueryNative

private final class CombinedRef: Sendable {
    let count: Int
    init(count: Int) { self.count = count }
}

/// Ports of TanStack `queriesObserver.test.tsx` (Wave 4).
///
/// Native difference used throughout: a `QueriesObserver` starts with the optimistic result of every entry
/// (`fetching` when subscribing would fetch), so TanStack's `idle → fetching` emissions do not happen.
@MainActor
final class TQQueriesObserverTests: XCTestCase {
    private func sleeping(_ key: QueryKey, _ env: TestEnv, delay: Int64, counter: Counter? = nil, _ value: Int) -> QueryOptions<Int> {
        sleepingOptions(key, env.clock, delay: delay, counter: counter, value)
    }

    private func record<C>(_ observer: QueriesObserver<Int, C>) -> (Recorder<[QueryResult<Int>]>, QuerySubscription) {
        let recorder = Recorder<[QueryResult<Int>]>()
        recorder.append(observer.result)
        let subscription = observer.subscribe { recorder.append($0) }
        return (recorder, subscription)
    }

    private func failing(_ key: QueryKey, _ env: TestEnv, throwOnError: ThrowOnError<CachedQuery<String>>? = nil) -> QueryOptions<String> {
        let clock = env.clock
        return QueryOptions<String>(queryKey: key, queryFn: { _ in
            try await clock.sleep(milliseconds: 10)
            throw TestError("error")
        }, throwOnError: throwOnError)
    }

    private static let dataOf = QueriesCombine<String, [String?]> { $0.map(\.data) }

    func test_TQ_queriesObserver_1_optimisticReadForAnotherListKeepsCurrentSnapshot() {
        let env = TestEnv()
        let first = QueryOptions<Int>(queryKey: ["a"], enabled: false, placeholderData: .value(1))
        let second = QueryOptions<Int>(queryKey: ["b"], enabled: false, placeholderData: .value(2))
        let third = QueryOptions<Int>(queryKey: ["c"], enabled: false, placeholderData: .value(3))
        let observer = QueriesObserver(client: env.client, queries: [first, second])
        let current = observer.result

        var changed = first
        changed.placeholderData = .value(4)
        let optimistic = observer.getOptimisticResult([changed, third])

        XCTAssertEqual(optimistic.results.map(\.data), [4, 3])
        XCTAssertEqual(observer.result.map(\.data), current.map(\.data))
        XCTAssertEqual(observer.result.map(\.data), [1, 2])
    }

    func test_TQ_queriesObserver_2_returnsAllResults() async {
        let env = TestEnv()
        let observer = QueriesObserver(client: env.client, queries: [
            sleeping(["k1"], env, delay: 10, 1), sleeping(["k2"], env, delay: 10, 2),
        ])
        let (recorder, subscription) = record(observer)
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await waitUntil { recorder.last?.map(\.data) == [1, 2] }
        subscription.cancel()
        XCTAssertEqual(recorder.last?.map(\.status), [.success, .success])
    }

    func test_TQ_queriesObserver_3_queriesReturnsCurrentQueries() async {
        let env = TestEnv()
        let observer = QueriesObserver(client: env.client, queries: [
            QueryOptions<Int>(queryKey: ["k1"], queryFn: { _ in 1 }),
            QueryOptions<Int>(queryKey: ["k2"], queryFn: { _ in 2 }),
        ])
        let subscription = observer.subscribe()
        await waitUntil { observer.result.allSatisfy(\.isSuccess) }
        let queries = observer.queries
        XCTAssertEqual(queries.count, 2)
        XCTAssertEqual(queries[0].queryKey, ["k1"])
        XCTAssertEqual(queries[1].queryKey, ["k2"])
        subscription.cancel()
    }

    func test_TQ_queriesObserver_4_updatesWhenAQueryUpdates() async {
        let env = TestEnv()
        let observer = QueriesObserver(client: env.client, queries: [
            sleeping(["k1"], env, delay: 10, 1), sleeping(["k2"], env, delay: 20, 2),
        ])
        let (recorder, subscription) = record(observer)
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await waitUntil { recorder.count == 2 }
        await env.advance(10)
        await waitUntil { recorder.count == 3 }
        env.client.setQueryData(["k2"], 3)
        subscription.cancel()

        XCTAssertEqual(recorder.count, 4)
        XCTAssertEqual(recorder.values[0].map(\.status), [.pending, .pending])
        XCTAssertEqual(recorder.values[0].map(\.fetchStatus), [.fetching, .fetching])
        XCTAssertEqual(recorder.values[1].map(\.status), [.success, .pending])
        XCTAssertEqual(recorder.values[1].map(\.data), [1, nil])
        XCTAssertEqual(recorder.values[1][1].fetchStatus, .fetching)
        XCTAssertEqual(recorder.values[2].map(\.data), [1, 2])
        XCTAssertEqual(recorder.values[3].map(\.data), [1, 3])
        XCTAssertEqual(recorder.values[3].map(\.status), [.success, .success])
    }

    func test_TQ_queriesObserver_5_observersReturnsChildObservers() async {
        let env = TestEnv()
        let observer = QueriesObserver(client: env.client, queries: [
            QueryOptions<Int>(queryKey: ["k1"], queryFn: { _ in 1 }),
            QueryOptions<Int>(queryKey: ["k2"], queryFn: { _ in 2 }),
        ])
        let subscription = observer.subscribe()
        await waitUntil { observer.result.allSatisfy(\.isSuccess) }
        let observers = observer.observers
        XCTAssertEqual(observers.count, 2)
        XCTAssertTrue(observers[0] is QueryObserver<Int, Int>)
        XCTAssertTrue(observers[1] is QueryObserver<Int, Int>)
        subscription.cancel()
    }

    func test_TQ_queriesObserver_6_updatesWhenAQueryIsRemoved() async {
        let env = TestEnv()
        let second = sleeping(["k2"], env, delay: 20, 2)
        let observer = QueriesObserver(client: env.client, queries: [sleeping(["k1"], env, delay: 10, 1), second])
        let (recorder, subscription) = record(observer)
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await waitUntil { recorder.count == 2 }
        await env.advance(10)
        await waitUntil { recorder.count == 3 }
        observer.setQueries([second])

        let cache = env.client.queryCache
        XCTAssertNil(cache.find(QueryFilters(queryKey: ["k1"], type: .active)))
        XCTAssertEqual(cache.find(QueryFilters(queryKey: ["k2"], type: .active))?.queryKey, ["k2"])
        subscription.cancel()
        XCTAssertNil(cache.find(QueryFilters(queryKey: ["k1"], type: .active)))
        XCTAssertNil(cache.find(QueryFilters(queryKey: ["k2"], type: .active)))

        XCTAssertEqual(recorder.count, 4)
        XCTAssertEqual(recorder.values[2].map(\.data), [1, 2])
        XCTAssertEqual(recorder.values[3].map(\.data), [2])
        XCTAssertEqual(recorder.values[3].map(\.status), [.success])
    }

    func test_TQ_queriesObserver_7_updatesWhenAQueryChangedPosition() async {
        let env = TestEnv()
        let first = sleeping(["k1"], env, delay: 10, 1)
        let second = sleeping(["k2"], env, delay: 20, 2)
        let observer = QueriesObserver(client: env.client, queries: [first, second])
        let (recorder, subscription) = record(observer)
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await waitUntil { recorder.count == 2 }
        await env.advance(10)
        await waitUntil { recorder.count == 3 }
        observer.setQueries([second, first])
        subscription.cancel()

        XCTAssertEqual(recorder.count, 4)
        XCTAssertEqual(recorder.values[2].map(\.data), [1, 2])
        XCTAssertEqual(recorder.values[3].map(\.data), [2, 1])
    }

    func test_TQ_queriesObserver_8_doesNotUpdateWhenNothingChanged() async {
        let env = TestEnv()
        let first = sleeping(["k1"], env, delay: 10, 1)
        let second = sleeping(["k2"], env, delay: 20, 2)
        let observer = QueriesObserver(client: env.client, queries: [first, second])
        let (recorder, subscription) = record(observer)
        await waitForSleepers(env.clock, 2)
        await env.advance(20)
        await waitUntil { recorder.last?.map(\.data) == [1, 2] }
        let count = recorder.count
        observer.setQueries([first, second])
        subscription.cancel()

        XCTAssertEqual(recorder.count, count)
        XCTAssertEqual(recorder.last?.map(\.status), [.success, .success])
    }

    func test_TQ_queriesObserver_9_subscribeTriggersEveryFetch() async {
        let env = TestEnv()
        let counter1 = Counter()
        let counter2 = Counter()
        let observer = QueriesObserver(client: env.client, queries: [
            countingOptions(["k1"], counter: counter1) { _ in 1 },
            countingOptions(["k2"], counter: counter2) { _ in 2 },
        ])
        let subscription = observer.subscribe()
        subscription.cancel()
        await waitUntil { counter1.value == 1 && counter2.value == 1 }
        await settle()
        XCTAssertEqual(counter1.value, 1)
        XCTAssertEqual(counter2.value, 1)
    }

    func test_TQ_queriesObserver_10_observerSurvivesWhileASubscriptionRemains() async {
        let env = TestEnv()
        let observer = QueriesObserver(client: env.client, queries: [sleeping(["k1"], env, delay: 20, 1)])
        let handler1 = Recorder<[QueryResult<Int>]>()
        let handler2 = Recorder<[QueryResult<Int>]>()
        let subscription1 = observer.subscribe { handler1.append($0) }
        let subscription2 = observer.subscribe { handler2.append($0) }
        subscription1.cancel()
        await waitForSleepers(env.clock, 1)
        await env.advance(20)
        await waitUntil { handler2.count == 1 }

        // TanStack's first handler sees the `idle → fetching` change; ours starts optimistic (fetching).
        XCTAssertEqual(handler1.count, 0)
        XCTAssertEqual(handler2.count, 1)
        XCTAssertEqual(handler2.last?.map(\.data), [1])
        subscription2.cancel()
    }

    func test_TQ_queriesObserver_11_duplicateKeysInDifferentPositions() async {
        let env = TestEnv()
        let counter1 = Counter()
        let counter2 = Counter()
        let first = sleeping(["k1"], env, delay: 10, counter: counter1, 1)
        let second = sleeping(["k2"], env, delay: 20, counter: counter2, 2)
        let observer = QueriesObserver(client: env.client, queries: [first, second, first])
        let recorder = Recorder<[QueryResult<Int>]>()
        recorder.append(observer.getOptimisticResult([first, second, first]).results)
        let subscription = observer.subscribe { recorder.append($0) }
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await waitUntil { recorder.count == 3 }
        await env.advance(10)
        await waitUntil { recorder.count == 4 }
        subscription.cancel()

        XCTAssertEqual(recorder.count, 4)
        XCTAssertEqual(recorder.values[0].map(\.status), [.pending, .pending, .pending])
        XCTAssertEqual(recorder.values[0].map(\.fetchStatus), [.fetching, .fetching, .fetching])
        XCTAssertEqual(recorder.values[1].map(\.data), [1, nil, nil])
        XCTAssertEqual(recorder.values[1][2].fetchStatus, .fetching)
        XCTAssertEqual(recorder.values[2].map(\.data), [1, nil, 1])
        XCTAssertEqual(recorder.values[2].map(\.fetchStatus), [.idle, .fetching, .idle])
        XCTAssertEqual(recorder.values[3].map(\.data), [1, 2, 1])
        XCTAssertEqual(recorder.values[3].map(\.status), [.success, .success, .success])
        XCTAssertEqual(counter1.value, 1)
        XCTAssertEqual(counter2.value, 1)
        XCTAssertEqual(env.client.queryCache.findAll(QueryFilters(queryKey: ["k1"])).count, 1)
    }

    func test_TQ_queriesObserver_12_notifiesWhenSetQueriesChangesResults() async {
        let env = TestEnv()
        env.client.setQueryData(["k1"], 1)
        env.client.setQueryData(["k2"], 2)
        let first = QueryOptions<Int>(queryKey: ["k1"], queryFn: { _ in 1 })
        let second = QueryOptions<Int>(queryKey: ["k2"], queryFn: { _ in 2 })
        let observer = QueriesObserver(client: env.client, queries: [first, second])
        let (recorder, subscription) = record(observer)
        let baseline = recorder.count

        observer.setQueries([
            QueriesEntry(first, select: { $0 + 100 }),
            QueriesEntry(second, select: { $0 + 100 }),
        ])
        await waitUntil { observer.result.allSatisfy { !$0.isFetching } }
        await settle()
        subscription.cancel()

        XCTAssertGreaterThan(recorder.count, baseline)
        XCTAssertEqual(recorder.last?.map(\.status), [.success, .success])
        XCTAssertEqual(recorder.last?.map(\.data), [101, 102])
    }

    func test_TQ_queriesObserver_13_addedQueriesRecomputeCombinedWithStableCombine() {
        let env = TestEnv()
        let calls = Counter()
        let combine = QueriesCombine<Int, Int> { results in
            calls.increment()
            return results.count
        }
        let first = QueryOptions<Int>(queryKey: ["k1"], queryFn: { _ in 1 })
        let second = QueryOptions<Int>(queryKey: ["k2"], queryFn: { _ in 2 })
        let observer = QueriesObserver(client: env.client, queries: [first], combine: combine)

        XCTAssertEqual(observer.getOptimisticResult([first], combine: combine).combined(), 1)
        XCTAssertEqual(observer.getOptimisticResult([first, second], combine: combine).combined(), 2)
    }

    func test_TQ_queriesObserver_16_throwOnErrorFailureNotifiesThoughCombinedUnchanged() async {
        let env = TestEnv()
        let query = failing(["k"], env, throwOnError: true)
        let observer = QueriesObserver(client: env.client, queries: [query], combine: Self.dataOf)
        observer.setQueries([query], combine: Self.dataOf)
        XCTAssertEqual(observer.getOptimisticResult([query], combine: Self.dataOf).combined(), [nil])

        let results = Recorder<[QueryResult<String>]>()
        let subscription = observer.subscribe { results.append($0) }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { results.count == 1 }
        await settle()

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.values[0][0].status, .error)
        XCTAssertEqual(results.values[0][0].error as? TestError, TestError("error"))
        subscription.cancel()
    }

    func test_TQ_queriesObserver_17_failureWithoutThrowOnErrorDoesNotNotify() async {
        let env = TestEnv()
        let query = failing(["k"], env)
        let observer = QueriesObserver(client: env.client, queries: [query], combine: Self.dataOf)
        observer.setQueries([query], combine: Self.dataOf)
        XCTAssertEqual(observer.getOptimisticResult([query], combine: Self.dataOf).combined(), [nil])

        let listener = Counter()
        let subscription = observer.subscribe { _ in listener.increment() }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result[0].isError }
        await settle()

        XCTAssertEqual(listener.value, 0)
        XCTAssertEqual(observer.combinedResult, [nil])
        subscription.cancel()
    }

    private func throwOnErrorFunction(returning answer: Bool) async {
        let env = TestEnv()
        let calls = Recorder<(error: any Error, query: CachedQuery<String>)>()
        let query = failing(["k"], env, throwOnError: .function { error, query in
            calls.append((error, query))
            return answer
        })
        let observer = QueriesObserver(client: env.client, queries: [query], combine: Self.dataOf)
        observer.setQueries([query], combine: Self.dataOf)
        XCTAssertEqual(observer.getOptimisticResult([query], combine: Self.dataOf).combined(), [nil])

        let listener = Counter()
        let subscription = observer.subscribe { _ in listener.increment() }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result[0].isError }
        await settle()

        XCTAssertEqual(listener.value, answer ? 1 : 0)
        XCTAssertFalse(calls.values.isEmpty)
        XCTAssertEqual(calls.last?.error as? TestError, TestError("error"))
        XCTAssertTrue(calls.last?.query === env.client.queryCache.find(["k"]))
        subscription.cancel()
    }

    func test_TQ_queriesObserver_18_throwOnErrorFunctionTrueNotifies() async {
        await throwOnErrorFunction(returning: true)
    }

    func test_TQ_queriesObserver_19_throwOnErrorFunctionFalseDoesNotNotify() async {
        await throwOnErrorFunction(returning: false)
    }

    func test_TQ_queriesObserver_20_noNotificationWhileFailedThrowOnErrorQueryRefetches() async {
        let env = TestEnv()
        let clock = env.clock
        let count = Counter()
        let query = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            try await clock.sleep(milliseconds: 10)
            if count.increment() == 1 { return "data" }
            throw TestError("error")
        }, throwOnError: true, notifyOnChangeProps: .all)
        let observer = QueriesObserver(client: env.client, queries: [query], combine: Self.dataOf)
        observer.setQueries([query], combine: Self.dataOf)
        XCTAssertEqual(observer.getOptimisticResult([query], combine: Self.dataOf).combined(), [nil])

        let listener = Recorder<[QueryResult<String>]>()
        let subscription = observer.subscribe { listener.append($0) }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { listener.count == 1 }
        XCTAssertEqual(listener.last?[0].status, .success)
        XCTAssertEqual(listener.last?[0].data, "data")

        let client = env.client
        Task { await client.refetchQueries(["k"]) }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { listener.count == 2 }
        XCTAssertEqual(listener.last?[0].status, .error)
        XCTAssertEqual(listener.last?[0].fetchStatus, .idle)
        XCTAssertEqual(listener.last?[0].data, "data")

        Task { await client.refetchQueries(["k"]) }
        await waitForSleepers(env.clock, 1)
        XCTAssertEqual(observer.result[0].status, .error)
        XCTAssertEqual(observer.result[0].fetchStatus, .fetching)
        XCTAssertEqual(listener.count, 2)

        await env.advance(10)
        await waitUntil { listener.count == 3 }
        XCTAssertEqual(listener.last?[0].status, .error)
        XCTAssertEqual(listener.last?[0].fetchStatus, .idle)
        await settle()
        XCTAssertEqual(listener.count, 3)
        subscription.cancel()
    }

    func test_TQ_queriesObserver_21_removedQueriesRecomputeCombinedWithStableCombine() {
        let env = TestEnv()
        let combine = QueriesCombine<Int, Int> { $0.count }
        let first = QueryOptions<Int>(queryKey: ["k1"], queryFn: { _ in 1 })
        let second = QueryOptions<Int>(queryKey: ["k2"], queryFn: { _ in 2 })
        let observer = QueriesObserver(client: env.client, queries: [first, second], combine: combine)

        XCTAssertEqual(observer.getOptimisticResult([first, second], combine: combine).combined(), 2)
        XCTAssertEqual(observer.getOptimisticResult([first], combine: combine).combined(), 1)
    }

    func test_TQ_queriesObserver_22_noStaleCombinedWhenQueryUpdatesBeforeSetQueries() async {
        let env = TestEnv()
        let combine = QueriesCombine<Int, Int> { $0.count }
        let queries1 = [sleeping(["k1"], env, delay: 10, 1)]
        let queries2 = queries1 + [sleeping(["k2"], env, delay: 10, 2)]
        let observer = QueriesObserver(client: env.client, queries: queries1, combine: combine)
        let subscription = observer.subscribe()
        observer.setQueries(queries1, combine: combine)

        let first = observer.getOptimisticResult(queries2, combine: combine)
        XCTAssertEqual(first.combined(first.results), 2)

        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result[0].isSuccess }

        let second = observer.getOptimisticResult(queries2, combine: combine)
        XCTAssertEqual(second.combined(second.results), 2)
        XCTAssertEqual(second.results[0].data, 1)
        subscription.cancel()
    }

    func test_TQ_queriesObserver_23_replacedQueriesSameLengthRecomputeCombined() {
        let env = TestEnv()
        let combine = QueriesCombine<String, [QueryStatus]> { $0.map(\.status) }
        env.client.setQueryData(["k1"], "cached-1")
        let first = QueryOptions<String>(queryKey: ["k1"], queryFn: { _ in "1" })
        let second = QueryOptions<String>(queryKey: ["k2"], queryFn: { _ in "2" })
        let observer = QueriesObserver(client: env.client, queries: [first], combine: combine)

        XCTAssertEqual(observer.getOptimisticResult([first], combine: combine).combined(), [.success])
        XCTAssertEqual(observer.getOptimisticResult([second], combine: combine).combined(), [.pending])
    }

    func test_TQ_queriesObserver_24_newCombineFunctionRecomputes() {
        let env = TestEnv()
        let combine1 = QueriesCombine<Int, Int> { $0.count }
        let combine2 = QueriesCombine<Int, Int> { $0.count * 4 }
        let queries = [
            QueryOptions<Int>(queryKey: ["k1"], queryFn: { _ in 1 }),
            QueryOptions<Int>(queryKey: ["k2"], queryFn: { _ in 2 }),
        ]
        let observer = QueriesObserver(client: env.client, queries: queries, combine: combine1)

        let first = observer.getOptimisticResult(queries, combine: combine1)
        let second = observer.getOptimisticResult(queries, combine: combine2)
        XCTAssertEqual(first.combined(first.results), 2)
        XCTAssertEqual(second.combined(second.results), 8)
    }

    func test_TQ_queriesObserver_25_combinedWithoutResultsUsesOptimisticResults() {
        let env = TestEnv()
        let combine = QueriesCombine<Int, Int> { $0.count }
        let query = QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in 1 })
        let observer = QueriesObserver(client: env.client, queries: [query], combine: combine)
        XCTAssertEqual(observer.getOptimisticResult([query], combine: combine).combined(), 1)
    }

    /// Native analog: there is no tracking proxy; with `notifyOnChangeProps` the entry's own result is used and
    /// only changes of the listed properties reach the `QueriesObserver` (W4-04).
    func test_TQ_queriesObserver_26_notifyOnChangePropsEntryResultIsUsedDirectly() async {
        let env = TestEnv()
        let clock = env.clock
        let query = QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in
            try await clock.sleep(milliseconds: 10)
            return 1
        }, notifyOnChangeProps: [.data])
        let observer = QueriesObserver(client: env.client, queries: [query])
        let optimistic = observer.getOptimisticResult([query])
        XCTAssertEqual(optimistic.results.count, 1)

        let listener = Recorder<[QueryResult<Int>]>()
        let subscription = observer.subscribe { listener.append($0) }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { listener.count == 1 }
        XCTAssertEqual(listener.last?[0].data, 1)

        let client = env.client
        Task { await client.refetchQueries(["k"]) }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { client.queryCache.find(["k"])?.fetchStatus == .idle }
        await settle()
        XCTAssertEqual(listener.count, 1)
        subscription.cancel()
    }

    func test_TQ_queriesObserver_27_cachedCombinedWhenNothingChanged() {
        let env = TestEnv()
        let calls = Counter()
        let combine = QueriesCombine<Int, CombinedRef> { results in
            calls.increment()
            return CombinedRef(count: results.count)
        }
        let queries = [QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in 1 })]
        let observer = QueriesObserver(client: env.client, queries: queries, combine: combine)
        calls.reset()

        let first = observer.getOptimisticResult(queries, combine: combine)
        let combined1 = first.combined(first.results)
        let second = observer.getOptimisticResult(queries, combine: combine)
        let combined2 = second.combined(second.results)

        XCTAssertTrue(combined1 === combined2)
        XCTAssertLessThanOrEqual(calls.value, 1)
    }

    private func assertFalsyCombinedIsCached<C: Sendable>(_ value: C, file: StaticString = #filePath, line: UInt = #line) {
        let env = TestEnv()
        let calls = Counter()
        let combine = QueriesCombine<Int, C> { _ in
            calls.increment()
            return value
        }
        let queries = [QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in 1 })]
        let other = QueriesCombine<Int, C> { _ in value }
        let observer = QueriesObserver(client: env.client, queries: queries, combine: other)

        let first = observer.getOptimisticResult(queries, combine: combine)
        _ = first.combined(first.results)
        let second = observer.getOptimisticResult(queries, combine: combine)
        _ = second.combined(second.results)

        XCTAssertEqual(calls.value, 1, file: file, line: line)
    }

    func test_TQ_queriesObserver_28_falsyCombinedValuesAreCached() {
        assertFalsyCombinedIsCached(0)
        assertFalsyCombinedIsCached(-0.0)
        assertFalsyCombinedIsCached(Double.nan)
        assertFalsyCombinedIsCached(false)
        assertFalsyCombinedIsCached("")
        assertFalsyCombinedIsCached(String?.none)
        assertFalsyCombinedIsCached(Int?.none)
        assertFalsyCombinedIsCached(Int64(0))
    }

    func test_TQ_queriesObserver_30_queryAddedWhileSubscribedIsSubscribed() async {
        let env = TestEnv()
        let first = sleeping(["k1"], env, delay: 10, 1)
        let second = sleeping(["k2"], env, delay: 10, 2)
        let third = sleeping(["k3"], env, delay: 10, 3)
        let observer = QueriesObserver(client: env.client, queries: [first, second])
        let (recorder, subscription) = record(observer)
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await waitUntil { recorder.last?.map(\.data) == [1, 2] }

        observer.setQueries([first, second, third])
        XCTAssertEqual(env.client.queryCache.find(["k3"])?.observerCount, 1)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { recorder.last?.map(\.data) == [1, 2, 3] }
        subscription.cancel()

        XCTAssertEqual(recorder.last?.map(\.status), [.success, .success, .success])
    }

    /// Native analog of the WeakRef/gc check: a query the observer moved off is released once removed.
    func test_TQ_queriesObserver_31_movedOffQueryIsReleasedAfterRemoval() async {
        let env = TestEnv()
        let observer = QueriesObserver(client: env.client, queries: [
            QueryOptions<Int>(queryKey: ["old"], queryFn: { _ in 1 }),
        ])
        let subscription = observer.subscribe()
        await waitUntil { observer.result[0].isSuccess }
        weak let oldQuery = env.client.queryCache.find(["old"])
        XCTAssertNotNil(oldQuery)

        observer.setQueries([QueryOptions<Int>(queryKey: ["new"], queryFn: { _ in 2 })])
        XCTAssertEqual(oldQuery?.observerCount, 0)
        env.client.removeQueries(["old"])
        await settle()

        XCTAssertNil(oldQuery)
        subscription.cancel()
    }
}
