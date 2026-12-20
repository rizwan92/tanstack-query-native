import XCTest
@testable import QueryNative

private struct Count: Equatable, Sendable {
    let count: Int
}

private struct MyCount: Equatable, Sendable {
    let myCount: Int
}

private struct Item: Equatable, Sendable {
    let value: String
}

/// Ports of TanStack `queryObserver.test.tsx`.
@MainActor
final class TQQueryObserverTests: XCTestCase {
    func test_TQ_queryObserver_3_goesThroughPendingEvenForInstantFunction() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: countingOptions(["k"], counter: counter) { _ -> String in "data" })
        let subscription = observer.subscribe()
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .fetching)
        XCTAssertNil(observer.result.data)
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(observer.result.fetchStatus, .idle)
        XCTAssertEqual(observer.result.data, "data")
        XCTAssertEqual(counter.value, 1)
        subscription.cancel()
    }

    func test_TQ_queryObserver_4_readsLatestDataAfterSubscribing() {
        let env = TestEnv()
        env.client.setQueryData(["k"], "data")
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], enabled: false))
        let subscription = observer.subscribe()
        XCTAssertEqual(observer.result.status, .success)
        XCTAssertEqual(observer.result.data, "data")
        subscription.cancel()
    }

    private func disabledObserver(_ env: TestEnv, counter: Counter) -> QueryObserver<String, String> {
        let clock = env.clock
        return QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                counter.increment()
                return "data"
            }, enabled: false, staleTime: .infinite
        ))
    }

    func test_TQ_queryObserver_6_disabledIsNotRefetchedByInvalidateAll() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = disabledObserver(env, counter: counter)
        let subscription = observer.subscribe()
        await env.client.invalidateQueries(["k"], refetchType: .all)
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .idle)
        XCTAssertNil(observer.result.data)
        await env.advance(10)
        XCTAssertEqual(counter.value, 0)
        subscription.cancel()
    }

    func test_TQ_queryObserver_8_enabledWhileUnsubscribedFetchesOnResubscribe() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = disabledObserver(env, counter: counter)
        var subscription = observer.subscribe()
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .idle)
        subscription.cancel()

        var enabled = observer.options
        enabled.enabled = true
        observer.setOptions(enabled)
        subscription = observer.subscribe()
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .fetching)
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { counter.value == 1 }
        subscription.cancel()
    }

    func test_TQ_queryObserver_12_resubscribeReadsLatestDataWithoutRefetch() async {
        let env = TestEnv()
        let clock = env.clock
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                counter.increment()
                return "data"
            }, staleTime: .infinite
        ))
        var subscription = observer.subscribe()
        subscription.cancel()
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .fetching)
        await waitForSleepers(clock, 1)
        await env.advance(10)
        await waitUntil { counter.value == 1 }
        await settle()

        subscription = observer.subscribe()
        XCTAssertEqual(observer.result.status, .success)
        XCTAssertEqual(observer.result.data, "data")
        XCTAssertEqual(counter.value, 1)
        subscription.cancel()
    }

    func test_TQ_queryObserver_13_notifiesWhenSwitchingQuery() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["k1"], queryFn: { _ in 1 }))
        let (results, subscription) = recordResults(observer)
        await waitUntil { observer.result.data == 1 }
        observer.setOptions(QueryOptions<Int>(queryKey: ["k2"], queryFn: { _ in 2 }))
        await waitUntil { observer.result.data == 2 }
        subscription.cancel()
        XCTAssertEqual(results.values.map(\.data), [nil, 1, nil, 2])
        XCTAssertEqual(results.values.map(\.status), [.pending, .success, .pending, .success])
    }

    func test_TQ_queryObserver_15_refetchReturnsSelectedData() async {
        let env = TestEnv()
        let observer = QueryObserver(
            client: env.client, options: QueryOptions<Count>(queryKey: ["k"], queryFn: { _ in Count(count: 1) }),
            select: { MyCount(myCount: $0.count) }
        )
        let result = await observer.refetch()
        XCTAssertEqual(result.data, MyCount(myCount: 1))
    }

    func test_TQ_queryObserver_17_selectorRunsAgainWhenDataChanges() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(
            client: env.client,
            options: QueryOptions<Count>(queryKey: ["k"], queryFn: { _ in Count(count: counter.increment()) }),
            select: { MyCount(myCount: $0.count) }
        )
        let first = await observer.refetch()
        let second = await observer.refetch()
        XCTAssertEqual(first.data, MyCount(myCount: 1))
        XCTAssertEqual(second.data, MyCount(myCount: 2))
    }

    func test_TQ_queryObserver_18_selectorRunsAgainWhenSelectorChanges() async {
        let env = TestEnv()
        let options = QueryOptions<Count>(queryKey: ["k"], queryFn: { _ in Count(count: 1) })
        let observer = QueryObserver(client: env.client, options: options, select: { MyCount(myCount: $0.count) })
        let (results, subscription) = recordResults(observer)
        await waitUntil { observer.result.isSuccess }
        observer.setOptions(options, select: { _ in MyCount(myCount: 99) })
        await observer.refetch()
        subscription.cancel()
        XCTAssertEqual(results.count, 5)
        XCTAssertEqual(results.values.map(\.status), [.pending, .success, .success, .success, .success])
        XCTAssertEqual(results.values.map(\.isFetching), [true, false, false, true, false])
        XCTAssertEqual(results.values.map(\.data), [
            nil, MyCount(myCount: 1), MyCount(myCount: 99), MyCount(myCount: 99), MyCount(myCount: 99),
        ])
    }

    func test_TQ_queryObserver_31_constructingDoesNotFetch() async {
        let env = TestEnv()
        let counter = Counter()
        _ = QueryObserver(client: env.client, options: countingOptions(["k"], counter: counter) { _ -> String in "data" })
        await settle()
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_queryObserver_32_watchesQueryWithoutQueryFunction() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], enabled: false))
        let calls = Recorder<QueryResult<String>>()
        let subscription = observer.subscribe { calls.append($0) }
        _ = try? await env.client.fetchQuery(countingOptions(["k"], counter: counter) { _ -> String in "data" })
        await settle()
        subscription.cancel()
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(calls.count, 2, "fetch start and success")
        XCTAssertEqual(calls.last?.data, "data")
    }

    func test_TQ_queryObserver_33_setOptionsOnDisabledObserverThenExternalFetch() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], enabled: false))
        let calls = Recorder<QueryResult<String>>()
        let subscription = observer.subscribe { calls.append($0) }
        observer.setOptions(QueryOptions<String>(queryKey: ["k"], enabled: false, staleTime: 10))
        _ = try? await env.client.fetchQuery(countingOptions(["k"], counter: counter) { _ -> String in "data" })
        await settle()
        subscription.cancel()
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.values.map(\.isStale), [false, false])
        XCTAssertEqual(calls.values.map(\.data), [nil, "data"])
    }

    func test_TQ_queryObserver_35_unsubscribingStopsRetries() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in
            counter.increment()
            throw TestError("reject")
        }, retry: 10, retryDelay: 50))
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.advance(50)
        await waitUntil { counter.value == 2 && env.clock.workSleeperCount == 1 }
        subscription.cancel()
        await env.advance(50)
        await settle()
        XCTAssertEqual(counter.value, 2)
    }

    func test_TQ_queryObserver_44_exposesItsCurrentQuery() {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k", 1], queryFn: { _ in "data" }))
        XCTAssertEqual(observer.query.queryKey, ["k", 1])
    }

    func test_TQ_queryObserver_46_noPollingInBackground() async {
        let env = TestEnv()
        let counter = Counter()
        env.focus.setFocused(false)
        var options = countingOptions(["k"], counter: counter) { _ -> String in "data" }
        options.refetchInterval = 10
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await waitUntil { counter.value == 1 }
        await env.advance(30)
        await settle()
        XCTAssertEqual(counter.value, 1)
        subscription.cancel()
    }

    func test_TQ_queryObserver_50_placeholderFunctionGetsPreviousRawDataWithSelect() async {
        let env = TestEnv()
        let observer = QueryObserver<Item, String>(
            client: env.client,
            options: QueryOptions<Item>(
                queryKey: ["k1"], queryFn: { _ in Item(value: "data1") }, placeholderData: .keepPreviousData
            ),
            select: { $0.value }
        )
        let (results, subscription) = recordResults(observer)
        await waitUntil { observer.result.data == "data1" && !observer.result.isFetching }
        observer.setOptions(
            QueryOptions<Item>(queryKey: ["k2"], queryFn: { _ in Item(value: "data2") }, placeholderData: .keepPreviousData),
            select: { $0.value }
        )
        await waitUntil { observer.result.data == "data2" }
        subscription.cancel()
        XCTAssertEqual(results.values.map(\.data), [nil, "data1", "data1", "data2"])
        XCTAssertEqual(results.values.map(\.status), [.pending, .success, .success, .success])
        XCTAssertEqual(results.values.map(\.fetchStatus), [.fetching, .idle, .fetching, .idle])
        XCTAssertEqual(results.values.map(\.isPlaceholderData), [false, false, true, false])
    }

    func test_TQ_queryObserver_53_disabledObserverIsNotStale() {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], enabled: false))
        XCTAssertFalse(observer.result.isStale)
    }

    func test_TQ_queryObserver_54_disabledObserverSchedulesNoTimers() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], "data")
        await env.advance(20)
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, enabled: false, staleTime: 10, refetchInterval: 10
        ))
        let subscription = observer.subscribe()
        await settle()
        XCTAssertEqual(env.clock.sleeperCount, 0)
        await env.advance(100)
        XCTAssertEqual(env.clock.sleeperCount, 0)
        subscription.cancel()
    }

    func test_TQ_queryObserver_72_focusRefetchesAfterBackgroundError() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            switch counter.increment() {
            case 1: return "data"
            case 2: throw TestError("background error")
            default: return "new data"
            }
        }, staleTime: 1000, retry: 0, refetchOnFocus: true))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data == "data" }
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(observer.result.status, .success)
        await observer.refetch()
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(observer.result.status, .error)
        XCTAssertEqual(observer.result.data, "data")
        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await waitUntil { counter.value == 3 }
        subscription.cancel()
    }

    func test_TQ_queryObserver_77_resubscribeMidFetchCallsFunctionOnce() async {
        let env = TestEnv()
        let clock = env.clock
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            counter.increment()
            try await clock.sleep(milliseconds: 50)
            return "data"
        }))
        let first = observer.subscribe()
        await waitForSleepers(clock, 1)
        await env.advance(5)
        first.cancel()
        await env.advance(5)
        let second = observer.subscribe()
        await env.advance(40)
        await waitUntil { env.client.getQueryData(["k"], as: String.self) == "data" }
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.status, .success)
        XCTAssertEqual(counter.value, 1)
        second.cancel()
    }

    func test_TQ_queryObserver_78_optInCancelRefetchesOnResubscribe() async {
        let env = TestEnv()
        let clock = env.clock
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            let n = counter.increment()
            try await clock.sleep(milliseconds: 50)
            return "data\(n)"
        }, cancelOnUnsubscribe: true))
        let first = observer.subscribe()
        await waitForSleepers(clock, 1)
        await env.advance(5)
        first.cancel()
        await env.advance(5)
        let second = observer.subscribe()
        await waitUntil { counter.value == 2 }
        await waitForSleepers(clock, 1)
        await env.advance(50)
        await waitUntil { env.client.getQueryData(["k"], as: String.self) == "data2" }
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.status, .success)
        XCTAssertEqual(counter.value, 2)
        second.cancel()
    }

    func test_TQ_queryObserver_79_placeholderKeptWhenSelectMapsToNil() async {
        let env = TestEnv()
        func options(_ id: String) -> QueryOptions<[String]> {
            QueryOptions(queryKey: ["k", .string(id)], queryFn: { _ in [id] }, enabled: .value(id != ""),
                         placeholderData: .keepPreviousData)
        }
        func select(_ id: String) -> @Sendable ([String]) -> String? {
            { items in items.first { $0 == id } }
        }
        let observer = QueryObserver(client: env.client, options: options("a"), select: select("a"))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data == .some("a") }

        for id in ["b", ""] {
            for _ in 0..<2 {
                observer.setOptions(options(id), select: select(id))
                XCTAssertEqual(observer.result.status, .success, id)
                XCTAssertTrue(observer.result.isPlaceholderData, id)
                XCTAssertTrue(observer.result.data.map { $0 == nil } ?? false, "placeholder kept, selected to nil (\(id))")
            }
            await settle()
        }

        var noPlaceholder = options("")
        noPlaceholder.placeholderData = .function { _, _ in nil }
        observer.setOptions(noPlaceholder, select: select(""))
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertFalse(observer.result.isPlaceholderData)
        XCTAssertTrue(observer.result.data == nil)
        subscription.cancel()
    }
}
