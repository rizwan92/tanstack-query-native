import XCTest
@testable import QueryNative

struct W2Count: Equatable, Sendable { let count: Int }
struct W2Selected: Equatable, Sendable { let selected: Int }
struct W2Item: Equatable, Sendable { let value: String }

/// Wave 2 ports of TanStack `queryObserver.test.tsx` (SPEC §12).
@MainActor
final class TQQueryObserverWave2Tests: XCTestCase {
    private func sleepingCount(_ clock: ManualQueryClock, _ value: Int) -> @Sendable (QueryFunctionContext) async throws -> W2Count {
        { _ in
            try await clock.sleep(milliseconds: 10)
            return W2Count(count: value)
        }
    }

    func test_TQ_queryObserver_1_selectRunsAgainWhenThrowingInputComesBack() {
        let env = TestEnv()
        env.client.setQueryData(["k"], "cached")
        let options = QueryOptions<String>(queryKey: ["k"], enabled: false)
        let observer = QueryObserver(client: env.client, options: options) { (_: String) -> String in
            throw TestError("selection failed")
        }
        XCTAssertEqual((observer.result.error as? TestError)?.message, "selection failed")
        observer.setOptions(QueryOptions<String>(queryKey: ["other"], enabled: false))
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertNil(observer.result.error)
        observer.setOptions(options)
        XCTAssertEqual((observer.result.error as? TestError)?.message, "selection failed")
    }

    // MARK: enabled is a callback that initially returns false

    private func enabledCallbackSetup(_ env: TestEnv) -> (QueryObserver<String, String>, Box<Bool>, Counter) {
        let enabled = Box(false)
        let counter = Counter()
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                counter.increment()
                return "data"
            }, enabled: .function { _ in enabled.value }, staleTime: .infinite
        ))
        return (observer, enabled, counter)
    }

    func test_TQ_queryObserver_9_enabledCallbackFlippedThenUnsubscribedIsNotRefetched() async {
        let env = TestEnv()
        let (observer, enabled, counter) = enabledCallbackSetup(env)
        let subscription = observer.subscribe()
        enabled.value = true
        subscription.cancel()
        await env.client.invalidateQueries(QueryFilters(queryKey: ["k"]), refetchType: .active)
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .idle)
        XCTAssertNil(observer.result.data)
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_queryObserver_10_enabledCallbackFlippedWhileSubscribedIsRefetched() async {
        let env = TestEnv()
        let (observer, enabled, counter) = enabledCallbackSetup(env)
        let subscription = observer.subscribe()
        enabled.value = true
        let client = env.client
        let invalidate = Task { await client.invalidateQueries(QueryFilters(queryKey: ["k"]), refetchType: .active) }
        await waitUntil { observer.result.isFetching }
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertNil(observer.result.data)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await invalidate.value
        XCTAssertEqual(counter.value, 1)
        subscription.cancel()
    }

    func test_TQ_queryObserver_11_enabledCallbackIsReadOnEveryInvalidation() async {
        let env = TestEnv()
        let (observer, enabled, counter) = enabledCallbackSetup(env)
        let subscription = observer.subscribe()
        enabled.value = true
        await env.client.invalidateQueries(QueryFilters(queryKey: ["k"]), refetchType: .inactive)
        await env.advance(10)
        await settle()
        XCTAssertEqual(counter.value, 0, "active query, only inactive refetched")
        let client = env.client
        let active = Task { await client.invalidateQueries(QueryFilters(queryKey: ["k"]), refetchType: .active) }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await active.value
        XCTAssertEqual(counter.value, 1)
        enabled.value = false
        await env.client.invalidateQueries(QueryFilters(queryKey: ["k"]), refetchType: .active)
        await env.advance(10)
        await settle()
        XCTAssertEqual(counter.value, 1, "disabled now: not refetched")
        subscription.cancel()
    }

    // MARK: select memoisation and errors

    func test_TQ_queryObserver_19_selectNotRerunWhenDataAndSelectUnchanged() async {
        let env = TestEnv()
        let calls = Counter()
        let options = QueryOptions<W2Count>(queryKey: ["k"], queryFn: { _ in W2Count(count: 1) })
        let observer = QueryObserver(client: env.client, options: options) { (data: W2Count) -> W2Selected in
            calls.increment()
            return W2Selected(selected: data.count)
        }
        let (results, subscription) = recordResults(observer)
        await waitUntil { observer.result.isSuccess }
        observer.setOptions(options)
        await observer.refetch()
        subscription.cancel()
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(results.values.map(\.status), [.pending, .success, .success, .success])
        XCTAssertEqual(results.values.map(\.isFetching), [true, false, true, false])
        XCTAssertEqual(results.values.map(\.data), [nil, W2Selected(selected: 1), W2Selected(selected: 1), W2Selected(selected: 1)])
    }

    func test_TQ_queryObserver_20_selectNotRerunWhenRefetchedDataIsEqual() async {
        let env = TestEnv()
        let calls = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<W2Count>(
            queryKey: ["k"], queryFn: { _ in W2Count(count: 1) }
        )) { (data: W2Count) -> W2Selected in
            calls.increment()
            return W2Selected(selected: data.count)
        }
        let first = await observer.refetch()
        let second = await observer.refetch()
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(first.data, W2Selected(selected: 1))
        XCTAssertEqual(second.data, W2Selected(selected: 1))
    }

    func test_TQ_queryObserver_21_cachedSelectErrorKeepsResultStable() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], enabled: false, initialData: "data"
        )) { (_: String) -> String in throw TestError("selector error") }
        let (results, subscription) = recordResults(observer)
        let result = observer.result
        XCTAssertEqual(result.status, .error)
        XCTAssertEqual(result.error as? TestError, TestError("selector error"))
        await env.advance(1)
        observer.queryDidUpdate()
        XCTAssertEqual(results.count, 1, "no new result")
        XCTAssertEqual(observer.result.errorUpdatedAt, result.errorUpdatedAt)
        subscription.cancel()
    }

    func test_TQ_queryObserver_22_throwingSelectStaysErrorAcrossRefetch() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<W2Count>(
            queryKey: ["k"], queryFn: sleepingCount(env.clock, 1)
        )) { (_: W2Count) -> W2Count in throw TestError("selector error") }
        let (results, subscription) = recordResults(observer)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.isError && !observer.result.isFetching }
        let refetch = Task { await observer.refetch() }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        _ = await refetch.value
        subscription.cancel()
        XCTAssertEqual(results.values.map(\.status), [.pending, .error, .error, .error])
        XCTAssertEqual(results.values.map(\.isFetching), [true, false, true, false])
        XCTAssertTrue(results.values.allSatisfy { $0.data == nil })
    }

    func test_TQ_queryObserver_23_throwingSelectOnPlaceholderIsNotPlaceholder() {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<W2Count>(
            queryKey: ["k"], queryFn: sleepingCount(env.clock, 1), placeholderData: .value(W2Count(count: 0))
        )) { (_: W2Count) -> W2Count in throw TestError("selector error") }
        XCTAssertTrue(observer.result.isError)
        XCTAssertFalse(observer.result.isPlaceholderData)
        XCTAssertNil(observer.result.data)
    }

    func test_TQ_queryObserver_24_selectErrorKeepsLastSelectedData() async {
        let env = TestEnv()
        let shouldError = Box(false)
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(
            queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                return shouldError.value ? 2 : 1
            }, retry: 0
        )) { (value: Int) -> String in
            if shouldError.value { throw TestError("select error") }
            shouldError.value = true
            return String(value)
        }
        let (results, subscription) = recordResults(observer)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.isSuccess && !observer.result.isFetching }
        let refetch = Task { await observer.refetch() }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        _ = await refetch.value
        subscription.cancel()
        XCTAssertEqual(results.values.map(\.status), [.pending, .success, .success, .error])
        XCTAssertEqual(results.values.map(\.isFetching), [true, false, true, false])
        XCTAssertEqual(results.values.map(\.data), [nil, "1", "1", "1"])
        XCTAssertNil(results.values[2].error)
        XCTAssertEqual(results.values[3].error as? TestError, TestError("select error"))
    }

    func test_TQ_queryObserver_25_selectErrorDoesNotLeakIntoAnotherQuery() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<W2Count>(
            queryKey: ["k1"], queryFn: sleepingCount(env.clock, 1)
        )) { (_: W2Count) -> W2Count in throw TestError("selector error") }
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.isError }
        observer.setOptions(QueryOptions<W2Count>(queryKey: ["k2"], queryFn: sleepingCount(env.clock, 2)), select: { $0 })
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertNil(observer.result.data)
        XCTAssertNil(observer.result.error)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.isSuccess }
        subscription.cancel()
        XCTAssertEqual(observer.result.data, W2Count(count: 2))
        XCTAssertNil(observer.result.error)
    }

    func test_TQ_queryObserver_26_selectErrorDoesNotLeakThroughPlaceholder() async {
        let env = TestEnv()
        let placeholder = PlaceholderData<W2Count>.value(W2Count(count: 0))
        let select: @Sendable (W2Count) throws -> W2Selected = { W2Selected(selected: $0.count) }
        let observer = QueryObserver(client: env.client, options: QueryOptions<W2Count>(
            queryKey: ["a"], queryFn: sleepingCount(env.clock, 1), placeholderData: placeholder
        ), select: select)
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.data == W2Selected(selected: 1) && !observer.result.isPlaceholderData }
        observer.setOptions(QueryOptions<W2Count>(
            queryKey: ["b"], queryFn: sleepingCount(env.clock, 2), placeholderData: placeholder
        ), select: { _ in throw TestError("selector error") })
        XCTAssertEqual(observer.result.status, .error)
        observer.setOptions(QueryOptions<W2Count>(
            queryKey: ["c"], queryFn: sleepingCount(env.clock, 3), placeholderData: placeholder
        ), select: select)
        XCTAssertEqual(observer.result.status, .success)
        XCTAssertEqual(observer.result.data, W2Selected(selected: 0))
        XCTAssertNil(observer.result.error)
        XCTAssertTrue(observer.result.isPlaceholderData)
        await waitForSleepers(env.clock, 2)
        await env.advance(10)
        await waitUntil { observer.result.data == W2Selected(selected: 3) }
        subscription.cancel()
        XCTAssertNil(observer.result.error)
    }

    func test_TQ_queryObserver_27_resetClearsSelectError() async {
        let env = TestEnv()
        let shouldThrow = Box(true)
        let observer = QueryObserver(client: env.client, options: QueryOptions<W2Count>(
            queryKey: ["k"], queryFn: sleepingCount(env.clock, 1)
        )) { (data: W2Count) -> W2Count in
            if shouldThrow.value { throw TestError("selector error") }
            return data
        }
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.isError }
        shouldThrow.value = false
        let client = env.client
        let reset = Task { await client.resetQueries(QueryFilters(queryKey: ["k"])) }
        await waitUntil { observer.result.isFetching }
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertNil(observer.result.data)
        XCTAssertNil(observer.result.error)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await reset.value
        subscription.cancel()
        XCTAssertEqual(observer.result.status, .success)
        XCTAssertEqual(observer.result.data, W2Count(count: 1))
        XCTAssertNil(observer.result.error)
    }

    func test_TQ_queryObserver_30_enabledCallbackFalseDoesNotFetch() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in counter.increment(); return "data" }, enabled: .function { _ in false }
        ))
        let subscription = observer.subscribe()
        await settle()
        subscription.cancel()
        XCTAssertEqual(counter.value, 0)
    }

    // MARK: function options

    func test_TQ_queryObserver_37_refetchIntervalFunction() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in counter.increment(); return "data" }, refetchInterval: .function { _ in 10 }
        ))
        let subscription = observer.subscribe()
        await waitUntil { counter.value == 1 && !observer.result.isFetching }
        await env.advance(10)
        await waitUntil { counter.value == 2 }
        subscription.cancel()
    }

    func test_TQ_queryObserver_38_refetchIntervalFunctionGetsTheQuery() async {
        let env = TestEnv()
        let received = Recorder<ObjectIdentifier>()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: sleepingString(env.clock), refetchInterval: .function { query in
                received.append(ObjectIdentifier(query))
                return 10
            }
        ))
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        let query = env.client.queryCache.query(["k"], as: String.self)!
        XCTAssertFalse(received.values.isEmpty)
        XCTAssertTrue(received.values.allSatisfy { $0 == ObjectIdentifier(query) })
        subscription.cancel()
    }

    private func sleepingString(_ clock: ManualQueryClock) -> @Sendable (QueryFunctionContext) async throws -> String {
        { _ in
            try await clock.sleep(milliseconds: 10)
            return "data"
        }
    }

    func test_TQ_queryObserver_45_refetchThrowsWithThrowOnError() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in throw TestError("error") }, retry: 0
        ))
        do {
            try await observer.refetch(throwOnError: true)
            XCTFail("expected a throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("error"))
        }
    }

    func test_TQ_queryObserver_49_placeholderFunctionGetsPreviousQueryWithSelect() async {
        let env = TestEnv()
        let keys = Recorder<QueryKey?>()
        func options(_ key: QueryKey, _ value: String) -> QueryOptions<W2Item> {
            QueryOptions(queryKey: key, queryFn: { _ in W2Item(value: value) }, placeholderData: .function { previous, query in
                keys.append(query?.queryKey)
                return previous
            })
        }
        let observer = QueryObserver(client: env.client, options: options(["k1"], "data1")) { $0.value }
        let (results, subscription) = recordResults(observer)
        await waitUntil { observer.result.data == "data1" }
        observer.setOptions(options(["k2"], "data2"), select: { $0.value })
        await waitUntil { observer.result.data == "data2" }
        subscription.cancel()
        XCTAssertEqual(results.values.map(\.data), [nil, "data1", "data1", "data2"])
        XCTAssertEqual(results.values.map(\.fetchStatus), [.fetching, .idle, .fetching, .idle])
        XCTAssertEqual(keys.values.first, .some(nil), "first query: no previous query")
        XCTAssertEqual(keys.last, ["k1"], "second query: the previous query is the first one")
    }

    func test_TQ_queryObserver_51_memoisedSelectAcrossQueriesWithPreviousPlaceholder() async {
        let env = TestEnv()
        let selected = Recorder<W2Item>()
        let select: @Sendable (W2Item) -> String = { item in
            MainActor.assumeIsolated { selected.append(item) }
            return item.value
        }
        func options(_ key: QueryKey, _ value: String) -> QueryOptions<W2Item> {
            QueryOptions(queryKey: key, queryFn: { _ in W2Item(value: value) }, placeholderData: .keepPreviousData)
        }
        let observer = QueryObserver(client: env.client, options: options(["k1"], "data1"), select: select)
        let (results, subscription) = recordResults(observer)
        await waitUntil { observer.result.data == "data1" }
        observer.setOptions(options(["k2"], "data2"))
        await waitUntil { observer.result.data == "data2" }
        subscription.cancel()
        XCTAssertEqual(results.values.map(\.data), [nil, "data1", "data1", "data2"])
        XCTAssertEqual(results.values.map(\.isPlaceholderData), [false, false, true, false])
        XCTAssertEqual(selected.values, [W2Item(value: "data1"), W2Item(value: "data2")])
    }

    func test_TQ_queryObserver_56_staleTimeFunction() async {
        let env = TestEnv()
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<[String: Int]>(
            queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 5)
                return ["staleTime": 20]
            }, staleTime: .function { query in .milliseconds(Int64(query.state.data?["staleTime"] ?? 0)) }
        ))
        let results = Recorder<QueryResult<[String: Int]>>()
        let subscription = observer.subscribe { if $0.data != nil { results.append($0) } }
        await waitForSleepers(clock, 1)
        await env.advance(25)
        XCTAssertEqual(results.values.first?.isStale, false)
        await env.advance(1)
        await waitUntil { results.count >= 2 }
        XCTAssertEqual(results.values[1].isStale, true)
        subscription.cancel()
    }

    func test_TQ_queryObserver_57_staticStaleTimeIsNeverStale() async {
        let env = TestEnv()
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 5)
                return "data"
            }, staleTime: .static
        ))
        XCTAssertTrue(observer.result.isStale, "no data = stale")
        let results = Recorder<QueryResult<String>>()
        let subscription = observer.subscribe { if $0.data != nil { results.append($0) } }
        await waitForSleepers(clock, 1)
        await env.advance(5)
        await waitUntil { results.count >= 1 }
        XCTAssertEqual(results.values.first?.isStale, false)
        subscription.cancel()
    }

    private func focusFunctionObserver(
        _ env: TestEnv, staleTime: StaleTime = .zero, _ value: RefetchTrigger, received: Recorder<ObjectIdentifier>
    ) -> QueryObserver<String, String> {
        QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, staleTime: .value(staleTime), refetchOnFocus: .function { query in
                received.append(ObjectIdentifier(query))
                return value
            }
        ))
    }

    func test_TQ_queryObserver_61_focusFunctionReturningTrue() {
        let env = TestEnv()
        let received = Recorder<ObjectIdentifier>()
        let observer = focusFunctionObserver(env, .ifStale, received: received)
        XCTAssertTrue(observer.wantsFocusRefetch)
        XCTAssertEqual(received.last, ObjectIdentifier(env.client.queryCache.query(["k"], as: String.self)!))
    }

    func test_TQ_queryObserver_62_focusFunctionReturningFalse() {
        let env = TestEnv()
        let received = Recorder<ObjectIdentifier>()
        let observer = focusFunctionObserver(env, .never, received: received)
        XCTAssertFalse(observer.wantsFocusRefetch)
        XCTAssertEqual(received.last, ObjectIdentifier(env.client.queryCache.query(["k"], as: String.self)!))
    }

    func test_TQ_queryObserver_63_focusFunctionReturningAlwaysEvenWhenFresh() async throws {
        let env = TestEnv()
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        let received = Recorder<ObjectIdentifier>()
        let observer = focusFunctionObserver(env, staleTime: .infinite, .always, received: received)
        XCTAssertTrue(observer.wantsFocusRefetch)
        XCTAssertEqual(received.last, ObjectIdentifier(env.client.queryCache.query(["k"], as: String.self)!))
    }

    func test_TQ_queryObserver_69_retryOnMountFalseDoesNotRefetchErroredQuery() async {
        let env = TestEnv()
        let counter = Counter()
        let fn: @Sendable (QueryFunctionContext) async throws -> String = { _ in
            counter.increment()
            throw TestError("error")
        }
        let first = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], queryFn: fn, retry: 0))
        let firstSubscription = first.subscribe()
        await waitUntil { first.result.isError }
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.status, .error)
        firstSubscription.cancel()
        let second = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: fn, retry: 0, retryOnMount: false
        ))
        let secondSubscription = second.subscribe()
        await settle()
        XCTAssertEqual(counter.value, 1)
        secondSubscription.cancel()
    }

    func test_TQ_queryObserver_70_staticBlocksRefetchOnMountAlways() async {
        let env = TestEnv()
        let counter = Counter()
        env.client.setQueryData(["k"], "initial")
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in counter.increment(); return "data" }, staleTime: .static, refetchOnMount: .always
        ))
        let subscription = observer.subscribe()
        await settle()
        XCTAssertEqual(counter.value, 0)
        subscription.cancel()
    }

    func test_TQ_queryObserver_71_staticBlocksFocusRefetchAfterBackgroundError() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in
                if counter.increment() == 1 { return "data" }
                throw TestError("background error")
            }, staleTime: .static, retry: 0, refetchOnFocus: true
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(observer.result.data, "data")
        await observer.refetch()
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(observer.result.status, .error)
        XCTAssertEqual(observer.result.data, "data")
        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await settle()
        XCTAssertEqual(counter.value, 2)
        subscription.cancel()
    }

    func test_TQ_queryObserver_74_isEnabledFollowsEnabledFunction() {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, enabled: .function { _ in false }
        ))
        XCTAssertFalse(observer.result.isEnabled)
    }

    func test_TQ_queryObserver_75_isEnabledIsTrueByDefault() {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        XCTAssertTrue(observer.result.isEnabled)
    }
}
