import XCTest
@testable import QueryNative

/// SPEC §14 (Wave 4: many queries).
@MainActor
final class Wave4Tests: XCTestCase {
    func test_W4_01_setQueriesAddsRemovesReordersAndSharesEqualKeys() async {
        let env = TestEnv()
        let counters = (a: Counter(), b: Counter(), c: Counter())
        let a = countingOptions(["a"], counter: counters.a, staleTime: .infinite) { _ in 1 }
        let b = countingOptions(["b"], counter: counters.b, staleTime: .infinite) { _ in 2 }
        let c = countingOptions(["c"], counter: counters.c, staleTime: .infinite) { _ in 3 }
        let observer = QueriesObserver(client: env.client, queries: [a, b, a])
        let subscription = observer.subscribe()
        await waitUntil { observer.result.allSatisfy(\.isSuccess) }
        XCTAssertEqual(observer.result.map(\.data), [1, 2, 1])
        XCTAssertEqual(counters.a.value, 1, "equal keys share one query")
        XCTAssertEqual(env.client.queryCache.find(["a"])?.observerCount, 2)
        let observerOfB = observer.observers[1]

        observer.setQueries([c, b])
        XCTAssertTrue(observer.observers[1] === observerOfB, "a kept entry keeps its observer")
        XCTAssertEqual(env.client.queryCache.find(["a"])?.observerCount, 0, "removed entries unsubscribe")
        await waitUntil { observer.result[0].isSuccess }
        XCTAssertEqual(observer.result.map(\.data), [3, 2])

        observer.setQueries([b, c])
        XCTAssertEqual(observer.result.map(\.data), [2, 3])
        XCTAssertEqual(counters.b.value, 1)
        XCTAssertEqual(counters.c.value, 1)

        subscription.cancel()
        XCTAssertEqual(env.client.queryCache.find(["b"])?.observerCount, 0)
        XCTAssertEqual(env.client.queryCache.find(["c"])?.observerCount, 0)
    }

    func test_W4_02_combineRunsOnlyWhenResultsOrCombineChange() async {
        let env = TestEnv()
        let calls = Counter()
        let combine = QueriesCombine<Int, Int> { results in
            calls.increment()
            return results.compactMap(\.data).reduce(0, +)
        }
        let a = QueryOptions<Int>(queryKey: ["a"], queryFn: { _ in 1 }, staleTime: .infinite)
        let b = QueryOptions<Int>(queryKey: ["b"], queryFn: { _ in 2 }, staleTime: .infinite)
        let observer = QueriesObserver(client: env.client, queries: [a, b], combine: combine)
        let notified = Recorder<Int>()
        let subscription = observer.subscribe { _ in notified.append(observer.combinedResult) }
        await waitUntil { observer.combinedResult == 3 }

        let before = calls.value
        observer.setQueries([a, b], combine: combine)
        _ = observer.getOptimisticResult([a, b], combine: combine).combined()
        XCTAssertEqual(calls.value, before, "same results and combine: memoised")

        let notifications = notified.count
        env.client.setQueryData(["a"], 1)
        XCTAssertEqual(notified.count, notifications, "an equal combined value is not a change")

        env.client.setQueryData(["a"], 10)
        XCTAssertEqual(observer.combinedResult, 12)
        XCTAssertEqual(notified.last, 12)

        let doubled = QueriesCombine<Int, Int> { $0.compactMap(\.data).reduce(0, +) * 2 }
        observer.setQueries([a, b], combine: doubled)
        XCTAssertEqual(observer.combinedResult, 24)
        XCTAssertEqual(notified.last, 24)
        subscription.cancel()
    }

    func test_W4_03_watchQueriesStreamsCombinedValues() async {
        let env = TestEnv()
        let clock = env.clock
        let options = [1, 2].map { id in
            QueryOptions<Int>(queryKey: ["user", .int(id)], queryFn: { _ in
                try await clock.sleep(milliseconds: Int64(10 * id))
                return id * 100
            })
        }
        let stream = env.client.watchQueries(options) { results in results.compactMap(\.data) }
        let values = Recorder<[Int]>()
        let task = Task { @MainActor in
            for await value in stream { values.append(value) }
        }
        await waitUntil { values.count == 1 }
        XCTAssertEqual(values.last, [])
        await waitForSleepers(clock, 2)
        await env.advance(10)
        await waitUntil { values.last == [100] }
        await env.advance(10)
        await waitUntil { values.last == [100, 200] }
        XCTAssertEqual(values.values, [[], [100], [100, 200]])
        task.cancel()
        await waitUntil { env.client.queryCache.find(["user", 1])?.observerCount == 0 }

        let raw = env.client.watchQueries(options)
        for await results in raw {
            XCTAssertEqual(results.map(\.data), [100, 200])
            break
        }
    }

    func test_W4_04_eachEntryKeepsSingleQueryRules() async {
        let env = TestEnv()
        let counter = Counter()
        env.client.setQueryData(["fresh"], 1)
        let fresh = countingOptions(["fresh"], counter: counter, staleTime: .infinite) { _ in 99 }
        let disabled = QueryOptions<Int>(queryKey: ["off"], queryFn: { _ in 5 }, enabled: false, placeholderData: .value(7))
        let selected = QueriesEntry(QueryOptions<String>(queryKey: ["s"], queryFn: { _ in "abc" }), select: { $0.count })
        let observer = QueriesObserver(client: env.client, queries: [QueriesEntry(fresh), QueriesEntry(disabled), selected])
        let subscription = observer.subscribe()
        await waitUntil { observer.result[2].isSuccess }
        await settle()

        XCTAssertEqual(counter.value, 0, "fresh data is not refetched on mount")
        XCTAssertEqual(observer.result[0].data, 1)
        XCTAssertTrue(observer.result[1].isPlaceholderData)
        XCTAssertEqual(observer.result[1].data, 7)
        XCTAssertEqual(observer.result[1].fetchStatus, .idle)
        XCTAssertFalse(observer.result[1].isEnabled)
        XCTAssertEqual(observer.result[2].data, 3)
        XCTAssertEqual(env.client.getQueryData(["s"]) as String?, "abc")
        subscription.cancel()
    }
}
