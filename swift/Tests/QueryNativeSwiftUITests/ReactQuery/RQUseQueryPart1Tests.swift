import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Ports of react-query `useQuery.test.tsx` (commit 40991b1), rows 1-55, to `@Query`.
@MainActor
final class RQUseQueryPart1Tests: XCTestCase {
    // MARK: Row 3-4: state sequences

    func test_RQ_useQuery_3_correctStatesForSuccessfulQuery() async {
        let env = SUIEnv()
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(["ok"], env.clock, delay: 10) { _ in "test" }) { result, _ in log.append(result) }
        }
        await env.advance(11, host: host)
        let states = log.distinct { uq1Key($0) }
        XCTAssertEqual(states.count, 2)
        let first = states[0]
        XCTAssertNil(first.data)
        XCTAssertEqual(first.dataUpdatedAt, 0)
        XCTAssertNil(first.error)
        XCTAssertEqual(first.errorUpdatedAt, 0)
        XCTAssertEqual(first.failureCount, 0)
        XCTAssertNil(first.failureReason)
        XCTAssertEqual(first.status, .pending)
        XCTAssertEqual(first.fetchStatus, .fetching)
        XCTAssertTrue(first.isPending && first.isLoading && first.isFetching && first.isStale && first.isEnabled)
        XCTAssertFalse(first.isFetched || first.isFetchedAfterMount || first.isPlaceholderData || first.isRefetching)
        let second = states[1]
        XCTAssertEqual(second.data, "test")
        XCTAssertGreaterThan(second.dataUpdatedAt, 0)
        XCTAssertNil(second.error)
        XCTAssertEqual(second.failureCount, 0)
        XCTAssertEqual(second.status, .success)
        XCTAssertEqual(second.fetchStatus, .idle)
        XCTAssertTrue(second.isSuccess && second.isFetched && second.isFetchedAfterMount && second.isStale)
        XCTAssertFalse(second.isPending || second.isLoading || second.isFetching || second.isPlaceholderData)
    }

    func test_RQ_useQuery_4_correctStatesForUnsuccessfulQuery() async {
        let env = SUIEnv()
        let index = Counter()
        let log = RenderLog<QueryResult<String>>()
        let options = QueryOptions<String>(
            queryKey: ["fail"], queryFn: { _ in throw TestError("rejected #\(index.increment())") },
            retry: 1, retryDelay: 1
        )
        let host = await env.mount { QueryProbe(options) { result, _ in log.append(result) } }
        await env.advance(2, host: host)
        await waitUntil(host: host) { log.last?.status == .error }
        let states = log.distinct { uq1Key($0) }
        XCTAssertEqual(states.count, 3)
        XCTAssertEqual(states[0].status, .pending)
        XCTAssertEqual(states[0].fetchStatus, .fetching)
        XCTAssertEqual(states[0].failureCount, 0)
        XCTAssertNil(states[0].failureReason)
        XCTAssertEqual(states[1].status, .pending)
        XCTAssertEqual(states[1].fetchStatus, .fetching)
        XCTAssertEqual(states[1].failureCount, 1)
        XCTAssertEqual(states[1].failureReason as? TestError, TestError("rejected #1"))
        XCTAssertNil(states[1].error)
        XCTAssertFalse(states[1].isFetched)
        XCTAssertEqual(states[2].status, .error)
        XCTAssertEqual(states[2].fetchStatus, .idle)
        XCTAssertEqual(states[2].failureCount, 2)
        XCTAssertEqual(states[2].error as? TestError, TestError("rejected #2"))
        XCTAssertEqual(states[2].failureReason as? TestError, TestError("rejected #2"))
        XCTAssertGreaterThan(states[2].errorUpdatedAt, 0)
        XCTAssertTrue(states[2].isError && states[2].isFetched && states[2].isFetchedAfterMount)
    }

    // MARK: Row 10-11, 20: remount and removal

    func test_RQ_useQuery_10_picksUpQueryWhenRemountingWithGcTimeZero() async {
        let env = SUIEnv()
        let toggle = Props(false)
        let log = RenderLog<QueryResult<String>>()
        let clock = env.clock
        func options(_ value: String) -> QueryOptions<String> {
            var options = sleepingOptions(["remount"], clock, delay: 10) { _ in "data: \(value)" }
            options.gcTime = .zero
            options.notifyOnChangeProps = .all
            return options
        }
        let host = await env.mount {
            Driven(props: toggle) { toggle in
                if toggle {
                    QueryProbe(options("2")) { result, _ in log.append(result) }.id("2")
                } else {
                    QueryProbe(options("1")) { result, _ in log.append(result) }.id("1")
                }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, "data: 1")
        toggle.value = true
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, "data: 2")
        XCTAssertEqual(log.distinct { "\($0.isPending)/\($0.isSuccess)/\($0.isFetching)" }.map(uq1Flags), [
            "pending/fetching", "success/idle", "success/fetching", "success/idle",
        ])
    }

    func test_RQ_useQuery_11_noInfiniteLoopWhenRemovingGcTimeZeroQueryAndRerendering() async {
        let env = SUIEnv()
        let tick = Props(0)
        let log = RenderLog<QueryResult<String>>()
        var options = sleepingOptions(["loop"], env.clock, delay: 5) { _ in "data" }
        options.gcTime = .zero
        options.notifyOnChangeProps = [.isPending, .isSuccess, .data]
        let host = await env.mount {
            Driven(props: tick) { tick in
                QueryProbe(options) { result, _ in log.append(result) }.tag(tick)
            }
        }
        await env.advance(6, host: host)
        XCTAssertEqual(log.last?.data, "data")
        env.client.removeQueries(["loop"])
        tick.value += 1
        await host.render()
        await env.advance(6, host: host)
        XCTAssertEqual(log.last?.data, "data")
        XCTAssertEqual(log.distinct { "\($0.isPending)/\($0.data ?? "-")" }.map { "\($0.isPending)/\($0.data ?? "-")" }, [
            "true/-", "false/data", "true/-", "false/data",
        ])
        let rendersAfter = log.count
        await host.render(20)
        XCTAssertEqual(log.count, rendersAfter, "no render loop")
    }

    func test_RQ_useQuery_20_ableToRemoveAQuery() async {
        let env = SUIEnv()
        let count = Counter()
        let tick = Props(0)
        let log = RenderLog<QueryResult<Int>>()
        var options = QueryOptions<Int>(queryKey: ["remove"], queryFn: { _ in count.increment() })
        options.notifyOnChangeProps = .all
        let host = await env.mount {
            Driven(props: tick) { tick in
                QueryProbe(options) { result, _ in log.append(result) }.tag(tick)
            }
        }
        await waitUntil(host: host) { log.last?.data == 1 }
        env.client.removeQueries(["remove"])
        await host.render()
        tick.value += 1
        await host.render()
        await waitUntil(host: host) { log.last?.data == 2 }
        XCTAssertEqual(log.distinct { "\($0.status)/\($0.data ?? -1)" }.map { "\($0.status)/\($0.data ?? -1)" }, [
            "pending/-1", "success/1", "pending/-1", "success/2",
        ])
    }

    // MARK: Row 14: select

    func test_RQ_useQuery_14_selectsPartOfTheData() async {
        let env = SUIEnv()
        let log = RenderLog<String?>()
        let options = QueryOptions<UQ1Named>(queryKey: ["select"], queryFn: { _ in UQ1Named(name: "test") })
        let host = await env.mount {
            QueryProbe(options, select: { $0.name }) { result, _ in log.append(result.data) }
        }
        await waitUntil(host: host) { log.last == "test" }
        XCTAssertEqual(log.distinct { $0 }, [nil, "test"])
    }

    // MARK: Row 24: invalidation

    func test_RQ_useQuery_24_updatesStaleStateAndRefetchesWhenInvalidated() async {
        let env = SUIEnv()
        let count = Counter()
        var options = sleepingOptions(["invalidate"], env.clock, delay: 10, counter: count) { call in call }
        options.staleTime = .infinite
        let log = RenderLog<String>()
        let host = await env.mount {
            QueryProbe(options) { result, _ in
                log.append("data: \(result.data ?? 0), isStale: \(result.isStale), isFetching: \(result.isFetching)")
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "data: 1, isStale: false, isFetching: false")
        let invalidate = Task { await env.client.invalidateQueries(["invalidate"]) }
        await host.render()
        XCTAssertEqual(log.last, "data: 1, isStale: true, isFetching: true")
        await env.advance(11, host: host)
        await invalidate.value
        XCTAssertEqual(log.last, "data: 2, isStale: false, isFetching: false")
    }

    // MARK: Row 27: switching to a disabled key

    func test_RQ_useQuery_27_doesNotFetchWhenSwitchingToDisabledQuery() async {
        let env = SUIEnv()
        let count = Props(0)
        let calls = Counter()
        let log = RenderLog<QueryResult<Int>>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(QueryOptions<Int>(queryKey: ["switch", .int(count)], queryFn: { _ in
                    calls.increment()
                    try await clock.sleep(milliseconds: 5)
                    return count
                }, enabled: .value(count == 0))) { result, _ in log.append(result) }
            }
        }
        await env.advance(6, host: host)
        XCTAssertEqual(log.last?.data, 0)
        count.value = 1
        await host.render()
        await env.advance(6, host: host)
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(log.distinct { uq1Key($0) }.map { "\($0.data ?? -1)/\($0.isFetching)/\($0.isSuccess)" }, [
            "-1/true/false", "0/false/true", "-1/false/false",
        ])
    }

    // MARK: Row 28-35: placeholderData

    func test_RQ_useQuery_28_keepsPreviousDataWithPlaceholderData() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<QueryResult<Int>>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(uq1CountOptions(["keep", .int(count)], clock, count) { $0 }) { result, _ in log.append(result) }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 0)
        count.value = 1
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.distinct { uq1Placeholder($0) }.map(uq1Placeholder), [
            "-1/fetching/pending/false", "0/idle/success/false", "0/fetching/success/true", "1/idle/success/false",
        ])
    }

    func test_RQ_useQuery_29_keepsPreviousDataWithPlaceholderDataAndSelect() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<QueryResult<Int>>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(uq1CountOptions(["keepSelect", .int(count)], clock, count) { UQ1Count(count: $0) }, select: { $0.count }) {
                    result, _ in log.append(result)
                }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 0)
        count.value = 1
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.distinct { uq1Placeholder($0) }.map(uq1Placeholder), [
            "-1/fetching/pending/false", "0/idle/success/false", "0/fetching/success/true", "1/idle/success/false",
        ])
    }

    func test_RQ_useQuery_31_showsPlaceholderBetweenSeveralPendingQueriesWithSelect() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<QueryResult<Int>>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(uq1CountOptions(["several", .int(count)], clock, count) { UQ1Count(count: $0) }, select: { $0.count }) {
                    result, _ in log.append(result)
                }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 0)
        for next in 1...3 {
            count.value = next
            await host.render()
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 3)
        XCTAssertEqual(log.distinct { uq1Placeholder($0) }.map(uq1Placeholder), [
            "-1/fetching/pending/false", "0/idle/success/false", "0/fetching/success/true", "3/idle/success/false",
        ])
        XCTAssertFalse(log.values.contains { $0.data == 1 || $0.data == 2 }, "no in-between key ever shows its own data")
    }

    func test_RQ_useQuery_32_transitionsToErrorStateWithPlaceholderData() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<QueryResult<Int>>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(uq1CountOptions(["error", .int(count)], clock, count) { value in
                    if value == 2 { throw TestError("Error test") }
                    return value
                }) { result, _ in log.append(result) }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 0)
        count.value = 1
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 1)
        count.value = 2
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.error as? TestError, TestError("Error test"))
        XCTAssertEqual(log.distinct { uq1Placeholder($0) }.map(uq1Placeholder), [
            "-1/fetching/pending/false", "0/idle/success/false", "0/fetching/success/true", "1/idle/success/false",
            "1/fetching/success/true", "-1/idle/error/false",
        ])
    }

    func test_RQ_useQuery_33_doesNotShowInitialDataOfNextQueryAsPlaceholder() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<QueryResult<Int>>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(uq1CountOptions(["initial", .int(count)], clock, count, initialData: 99) { $0 }) { result, _ in
                    log.append(result)
                }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 0)
        count.value = 1
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.distinct { uq1Placeholder($0) }.map(uq1Placeholder), [
            "99/fetching/success/false", "0/idle/success/false", "99/fetching/success/false", "1/idle/success/false",
        ])
    }

    func test_RQ_useQuery_34_keepsPreviousDataOnDisabledQuery() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<QueryResult<Int>>()
        let observer = Box<QueryObserver<Int, Int>?>(nil)
        let clock = env.clock
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(uq1CountOptions(["disabled", .int(count)], clock, count, enabled: false) { $0 }) { result, current in
                    log.append(result)
                    observer.value = current
                }
            }
        }
        XCTAssertNil(log.last?.data)
        let first = Task { await observer.value?.refetch() }
        await host.render()
        await env.advance(11, host: host)
        _ = await first.value
        XCTAssertEqual(log.last?.data, 0)
        count.value = 1
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 0)
        let second = Task { await observer.value?.refetch() }
        await host.render()
        await env.advance(11, host: host)
        _ = await second.value
        XCTAssertEqual(log.distinct { uq1Placeholder($0) }.map(uq1Placeholder), [
            "-1/idle/pending/false", "-1/fetching/pending/false", "0/idle/success/false", "0/idle/success/true",
            "0/fetching/success/true", "1/idle/success/false",
        ])
    }

    func test_RQ_useQuery_35_keepsPreviousDataOnDisabledQueryOverSeveralKeyChanges() async {
        let env = SUIEnv()
        env.client.setQueryData(["many", 10], 10)
        await env.advance(10)
        let count = Props(10)
        let log = RenderLog<QueryResult<Int>>()
        let observer = Box<QueryObserver<Int, Int>?>(nil)
        let clock = env.clock
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(uq1CountOptions(["many", .int(count)], clock, count, enabled: false) { $0 }) { result, current in
                    log.append(result)
                    observer.value = current
                }
            }
        }
        await env.advance(20, host: host)
        count.value = 11
        await env.advance(10, host: host)
        count.value = 12
        await env.advance(10, host: host)
        let refetch = Task { await observer.value?.refetch() }
        await env.advance(11, host: host)
        _ = await refetch.value
        XCTAssertEqual(log.distinct { uq1Placeholder($0) }.map(uq1Placeholder), [
            "10/idle/success/false", "10/idle/success/true", "10/fetching/success/true", "12/idle/success/false",
        ])
    }

    // MARK: Row 36-39: several views on one key

    func test_RQ_useQuery_36_usesCorrectQueryFunctionWithDifferentConfigurations() async {
        let env = SUIEnv()
        let log = RenderLog<Int?>()
        let observer = Box<QueryObserver<Int, Int>?>(nil)
        var first = sleepingOptions(["configs"], env.clock, delay: 10) { _ in 1 }
        first.notifyOnChangeProps = .all
        var second = QueryOptions<Int>(queryKey: ["configs"], queryFn: { _ in 2 })
        second.notifyOnChangeProps = .all
        let host = await env.mount {
            VStack {
                QueryProbe(first) { result, current in
                    log.append(result.data)
                    observer.value = current
                }
                QueryProbe(second) { _, _ in }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, 1)
        let refetch = Task { await observer.value?.refetch() }
        await env.advance(11, host: host)
        _ = await refetch.value
        XCTAssertEqual(log.last, 1, "the refetch uses the first view's query function")
        XCTAssertEqual(log.distinct { $0 }, [nil, 1])
    }

    func test_RQ_useQuery_37_differentStaleTimesForOneQuery() async {
        let env = SUIEnv()
        let clock = env.clock
        let prefetchOptions: QueryOptions<String> = sleepingOptions(["stale"], clock, delay: 10) { _ in "prefetch" }
        let prefetch = Task { _ = try? await env.client.fetchQuery(prefetchOptions) }
        await env.advance(20)
        await prefetch.value
        var one = sleepingOptions(["stale"], clock, delay: 10) { _ in "one" }
        one.staleTime = 100
        var two = sleepingOptions(["stale"], clock, delay: 10) { _ in "two" }
        two.staleTime = 10
        let states1 = RenderLog<String>()
        let states2 = RenderLog<String>()
        let host = await env.mount {
            VStack {
                QueryProbe(one) { result, _ in states1.append("\(result.data ?? "-")/\(result.isStale)") }
                QueryProbe(two) { result, _ in states2.append("\(result.data ?? "-")/\(result.isStale)") }
            }
        }
        for _ in 0..<20 { await env.advance(10, host: host) }
        XCTAssertEqual(states1.distinct { $0 }, ["prefetch/false", "two/false", "two/true"])
        XCTAssertEqual(states2.distinct { $0 }, ["prefetch/true", "two/false", "two/true"])
    }

    func test_RQ_useQuery_38_rerendersWhenQueryBecomesStale() async {
        let env = SUIEnv()
        let log = RenderLog<Bool>()
        let options = QueryOptions<String>(queryKey: ["becomesStale"], queryFn: { _ in "test" }, staleTime: 50)
        let host = await env.mount { QueryProbe(options) { result, _ in log.append(result.isStale) } }
        await waitUntil(host: host) { log.last == false }
        await env.advance(100, host: host)
        XCTAssertEqual(log.distinct { $0 }, [true, false, true])
    }

    func test_RQ_useQuery_39_rerendersDisabledObserverWhenAnotherObserverFetches() async {
        let env = SUIEnv()
        let id = Props<Int?>(nil)
        let status = RenderLog<FetchStatus>()
        let info = RenderLog<String?>()
        let clock = env.clock
        func options(_ id: Int?, enabled: Bool) -> QueryOptions<String> {
            QueryOptions(queryKey: ["user", .int(id ?? -1)], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                return "{\"id\":\(id ?? -1),\"name\":\"John\"}"
            }, enabled: .value(id != nil && enabled))
        }
        let host = await env.mount {
            Driven(props: id) { id in
                VStack {
                    QueryProbe(options(id, enabled: false)) { result, _ in status.append(result.fetchStatus) }
                    QueryProbe(options(id, enabled: true)) { result, _ in info.append(result.data) }
                }
            }
        }
        XCTAssertEqual(status.last, .idle)
        id.value = 42
        await host.render()
        XCTAssertEqual(status.last, .fetching)
        await env.advance(11, host: host)
        XCTAssertEqual(info.last, "{\"id\":42,\"name\":\"John\"}")
        XCTAssertEqual(status.last, .idle)
    }

    // MARK: Row 46-49: rendering

    func test_RQ_useQuery_46_batchesRerenders() async {
        let env = SUIEnv()
        let renders = Counter()
        let host = await env.mount { UQ1TwinQueries(clock: env.clock, renders: renders) }
        let before = renders.value
        await env.advance(16, host: host)
        XCTAssertEqual(renders.value - before, 1, "both results arrive in one render")
    }

    func test_RQ_useQuery_48_startsPendingIdleWhenDisabled() async {
        let env = SUIEnv()
        let first = RenderLog<String>()
        let second = RenderLog<String>()
        var disabled = sleepingOptions(["first"], env.clock, delay: 10) { _ in "data" }
        disabled.enabled = false
        let host = await env.mount {
            VStack {
                QueryProbe(disabled) { result, _ in first.append("\(result.status), \(result.fetchStatus)") }
                QueryProbe(sleepingOptions(["second"], env.clock, delay: 10) { _ in "data" }) { result, _ in
                    second.append("\(result.status), \(result.fetchStatus)")
                }
            }
        }
        XCTAssertEqual(first.last, "pending, idle")
        XCTAssertEqual(second.last, "pending, fetching")
        await env.advance(11, host: host)
        XCTAssertEqual(second.last, "success, idle")
        XCTAssertEqual(first.distinct { $0 }, ["pending, idle"])
    }

    func test_RQ_useQuery_49_pendingByDefault() async {
        let env = SUIEnv()
        let log = RenderLog<QueryStatus>()
        _ = await env.mount {
            QueryProbe(sleepingOptions(["default"], env.clock, delay: 10) { _ in "test" }) { result, _ in
                log.append(result.status)
            }
        }
        XCTAssertEqual(log.values.first, .pending)
        XCTAssertEqual(log.last, .pending)
    }
}

// MARK: File-private helpers (prefixed uq1 / UQ1)

private struct UQ1Named: Sendable, Equatable { let name: String }
private struct UQ1Count: Sendable, Equatable { let count: Int }

/// One view with two `@Query` on one key (row 46).
private struct UQ1TwinQueries: View {
    @Query<String, String> var first: QueryResult<String>
    @Query<String, String> var second: QueryResult<String>
    let renders: Counter

    init(clock: ManualQueryClock, renders: Counter) {
        let options = sleepingOptions(["twins"], clock, delay: 15) { _ in "data" }
        _first = Query(options)
        _second = Query(options)
        self.renders = renders
    }

    var body: some View {
        renders.increment()
        return Text(verbatim: "\(first.data ?? "") \(second.data ?? "")")
    }
}

/// Options for `[key, count]` that sleep 10 ms and keep the previous data as placeholder.
private func uq1CountOptions<T: Sendable>(
    _ key: QueryKey, _ clock: ManualQueryClock, _ count: Int, initialData: T? = nil, enabled: Bool? = nil,
    _ value: @escaping @Sendable (Int) throws -> T
) -> QueryOptions<T> {
    var options = QueryOptions<T>(queryKey: key, queryFn: { _ in
        try await clock.sleep(milliseconds: 10)
        return try value(count)
    })
    options.placeholderData = .keepPreviousData
    options.notifyOnChangeProps = .all
    if let initialData { options.initialData = .value(initialData) }
    if let enabled { options.enabled = .value(enabled) }
    return options
}

private func uq1Key<T>(_ result: QueryResult<T>) -> String {
    "\(result.status)/\(result.fetchStatus)/\(String(describing: result.data))/\(result.isPlaceholderData)/"
        + "\(result.failureCount)/\(result.isStale)"
}

private func uq1Flags<T>(_ result: QueryResult<T>) -> String {
    "\(result.isPending ? "pending" : result.isSuccess ? "success" : "error")/\(result.isFetching ? "fetching" : "idle")"
}

private func uq1Placeholder(_ result: QueryResult<Int>) -> String {
    "\(result.data ?? -1)/\(result.fetchStatus)/\(result.status)/\(result.isPlaceholderData)"
}
