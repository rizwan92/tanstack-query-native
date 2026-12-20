import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Ports of react-query `useQuery.test.tsx` rows 56-110 (commit 40991b1) to `@Query`.
@MainActor
final class RQUseQueryPart2Tests: XCTestCase {
    // MARK: Retries across unmount / remount

    func test_RQ_useQuery_64_continuesRetriesWhenObserversRemountDuringRetryWait() async {
        let env = SUIEnv()
        let clock = env.clock
        let calls = Counter()
        let show = Props(true)
        let log = RenderLog<QueryResult<String>>()
        let options = QueryOptions<String>(queryKey: ["uq2-64"], queryFn: { _ in
            calls.increment()
            try await clock.sleep(milliseconds: 10)
            throw TestError("some error")
        }, retry: 2, retryDelay: 100)
        let host = await env.mount {
            Driven(props: show) { show in
                if show { QueryProbe(options) { result, _ in log.append(result) } }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.failureCount, 1)
        XCTAssertEqual(uq2Message(log.last?.failureReason), "some error")
        XCTAssertNil(log.last?.error)
        await env.advance(90, host: host)
        show.value = false
        await host.render()
        await env.advance(11, host: host)
        show.value = true
        await host.render()
        await env.advance(11, host: host)
        await env.advance(110, host: host)
        await env.advance(110, host: host)
        XCTAssertEqual(uq2Message(log.last?.error), "some error")
        XCTAssertEqual(calls.value, 4)
    }

    func test_RQ_useQuery_65_restartsWhenRemountedAfterCancelDuringRetryWait() async {
        let env = SUIEnv()
        let clock = env.clock
        let calls = Counter()
        let show = Props(true)
        let log = RenderLog<QueryResult<String>>()
        let key: QueryKey = ["uq2-65"]
        let options = QueryOptions<String>(queryKey: key, queryFn: { _ in
            calls.increment()
            try await clock.sleep(milliseconds: 10)
            throw TestError("some error")
        }, retry: 2, retryDelay: 100)
        let host = await env.mount {
            Driven(props: show) { show in
                if show { QueryProbe(options) { result, _ in log.append(result) } }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.failureCount, 1)
        XCTAssertEqual(uq2Message(log.last?.failureReason), "some error")
        show.value = false
        await host.render()
        await env.client.cancelQueries(key)
        await env.advance(1, host: host)
        show.value = true
        await host.render()
        await env.advance(11, host: host)
        await env.advance(110, host: host)
        await env.advance(110, host: host)
        XCTAssertEqual(uq2Message(log.last?.error), "some error")
        // The first fetch (cancelled), then the remount's fetch and its 2 retries.
        XCTAssertEqual(calls.value, 4)
    }

    // MARK: initialData

    func test_RQ_useQuery_71_keepsInitialDataWhenTheQueryKeyChanges() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<Int?>()
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(QueryOptions<Int>(
                    queryKey: QueryKey("uq2-71", count), queryFn: { _ in 10 },
                    staleTime: .infinite, initialData: .function { count }
                )) { result, _ in log.append(result.data) }
            }
        }
        await env.advance(10, host: host)
        count.value = 1
        await host.render()
        XCTAssertEqual(log.distinct { $0 }, [0, 1])
    }

    func test_RQ_useQuery_85_initializesStateProperlyWhenInitialDataIsFalsy() async {
        let env = SUIEnv()
        let log = RenderLog<QueryResult<Int>>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(["uq2-85"], env.clock, delay: 10) { _ in 1 }.uq2With { $0.initialData = 0 }) {
                result, _ in log.append(result)
            }
        }
        await env.advance(11, host: host)
        let states = log.distinct { "\($0.data ?? -1)/\($0.isFetching)" }.map { "\($0.data ?? -1)/\($0.isFetching)" }
        XCTAssertEqual(states, ["0/true", "1/false"])
        XCTAssertEqual(log.values.first?.status, .success)
    }

    func test_RQ_useQuery_86_showsCorrectDataWhenSwitchingKeysWithInitialAndPlaceholderData() async {
        let env = SUIEnv()
        let all = [UQ2Todo(name: "todo A", priority: "high"), UQ2Todo(name: "todo B", priority: "medium")]
        let filter = Props("")
        let log = RenderLog<(filter: String, todos: [UQ2Todo]?)>()
        let host = await env.mount {
            Driven(props: filter) { filter in
                QueryProbe(QueryOptions<[UQ2Todo]>(
                    queryKey: QueryKey("uq2-86", filter),
                    queryFn: { _ in all.filter { filter.isEmpty || $0.priority == filter } },
                    staleTime: .milliseconds(5000),
                    initialData: .function { filter.isEmpty ? all : nil },
                    placeholderData: .keepPreviousData
                )) { result, _ in log.append((filter, result.data)) }
            }
        }
        XCTAssertEqual(log.last?.filter, "")
        XCTAssertEqual(log.last?.todos, all)
        filter.value = "high"
        await host.render()
        await waitUntil("high data", host: host) { log.last?.todos == [all[0]] }
        XCTAssertEqual(log.last?.filter, "high")
        filter.value = ""
        await host.render()
        XCTAssertEqual(log.last?.filter, "")
        XCTAssertEqual(log.last?.todos, all, "todo B - medium is shown again")
    }

    // MARK: retry state

    func test_RQ_useQuery_81_resetsFailureCountOnSuccessfulFetch() async {
        let env = SUIEnv()
        let calls = Counter()
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(QueryOptions<String>(queryKey: ["uq2-81"], queryFn: { _ in
                if calls.increment() <= 2 { throw TestError("error") }
                return "data"
            }, retry: 3, retryDelay: 10)) { result, _ in log.append(result) }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.failureCount, 2)
        XCTAssertEqual(uq2Message(log.last?.failureReason), "error")
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.failureCount, 0)
        XCTAssertNil(log.last?.failureReason)
        XCTAssertEqual(log.last?.data, "data")
    }

    func test_RQ_useQuery_74_doesNotRetryIfRetryFunctionReturnsFalse() async {
        let env = SUIEnv()
        let calls = Counter()
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(QueryOptions<String>(queryKey: ["uq2-74"], queryFn: { _ in
                throw TestError(calls.increment() == 1 ? "Error test Tanner" : "NoRetry")
            }, retry: .predicate { _, error in (error as? TestError)?.message != "NoRetry" }, retryDelay: 1)) {
                result, _ in log.append(result)
            }
        }
        XCTAssertEqual(log.values.first?.status, .pending)
        await env.advance(2, host: host)
        XCTAssertEqual(log.last?.status, .error)
        XCTAssertEqual(log.last?.failureCount, 2)
        XCTAssertEqual(uq2Message(log.last?.failureReason), "NoRetry")
        XCTAssertEqual(uq2Message(log.last?.error), "NoRetry")
        XCTAssertEqual(calls.value, 2)
    }

    func test_RQ_useQuery_75_extractsRetryDelayFromError() async {
        let env = SUIEnv()
        let calls = Counter()
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(QueryOptions<String>(queryKey: ["uq2-75"], queryFn: { _ in
                calls.increment()
                throw UQ2DelayError(delay: 50)
            }, retry: 1, retryDelay: .custom { _, error in .milliseconds((error as? UQ2DelayError)?.delay ?? 0) })) {
                result, _ in log.append(result)
            }
        }
        await env.advance(0, host: host)
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual((log.last?.failureReason as? UQ2DelayError)?.delay, 50)
        await env.advance(49, host: host)
        XCTAssertEqual(calls.value, 1, "waits the delay the error gives")
        await env.advance(2, host: host)
        XCTAssertEqual(log.last?.failureCount, 2)
        XCTAssertEqual(calls.value, 2)
    }

    // MARK: enabled / dependent queries

    func test_RQ_useQuery_82_usesPrefetchedDataForDependentQuery() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq2-82"]
        let calls = Counter()
        let enabled = Props(false)
        let log = RenderLog<String?>()
        let host = await env.mount {
            Driven(props: enabled) { enabled in
                QueryProbe(QueryOptions<String>(queryKey: key, queryFn: { [clock = env.clock] _ in
                    let call = calls.increment()
                    try await clock.sleep(milliseconds: 10)
                    return "\(call)"
                }, enabled: .value(enabled))) { result, _ in log.append(result.data) }
            }
        }
        await env.client.prefetchQuery(QueryOptions<String>(queryKey: key, queryFn: { _ in "prefetched data" }))
        await host.render()
        enabled.value = true
        await host.render()
        XCTAssertEqual(log.last, "prefetched data")
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "1")
        XCTAssertEqual(calls.value, 1)
    }

    func test_RQ_useQuery_83_supportsDependentQueriesViaEnabled() async {
        let env = SUIEnv()
        let shouldFetch = Props(false)
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            Driven(props: shouldFetch) { shouldFetch in
                QueryProbe(sleepingOptions(["uq2-83"], env.clock) { _ in "data" }.uq2With {
                    $0.enabled = .value(shouldFetch)
                }) { result, _ in log.append(result) }
            }
        }
        XCTAssertEqual(log.last?.fetchStatus, .idle)
        XCTAssertNil(log.last?.data)
        shouldFetch.value = true
        await host.render()
        XCTAssertEqual(log.last?.fetchStatus, .fetching)
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.fetchStatus, .idle)
        XCTAssertEqual(log.last?.data, "data")
    }

    func test_RQ_useQuery_87_persistsDataWhenEnabledChangesToFalse() async {
        let env = SUIEnv()
        let shouldFetch = Props(true)
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            Driven(props: shouldFetch) { shouldFetch in
                QueryProbe(QueryOptions<String>(
                    queryKey: ["uq2-87"], queryFn: { _ in "fetched data" }, enabled: .value(shouldFetch),
                    initialData: .value(shouldFetch ? "initial" : "initial falsy")
                )) { result, _ in log.append(result) }
            }
        }
        await waitUntil("fetched", host: host) { log.last?.data == "fetched data" }
        shouldFetch.value = false
        await host.render()
        let key: (QueryResult<String>) -> String = { "\($0.data ?? "nil")/\($0.isStale)" }
        XCTAssertEqual(log.distinct(by: key).map(key), [
            "initial/true", "fetched data/true",
            "fetched data/false", // disabled observers are not stale
        ])
    }

    func test_RQ_useQuery_89_initsToPendingIdleWhenDisabled() async {
        let env = SUIEnv()
        let calls = Counter()
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(QueryOptions<String>(queryKey: ["uq2-89"], queryFn: { _ in calls.increment(); return "data" },
                                            enabled: false)) { result, _ in log.append(result) }
        }
        await env.advance(0, host: host)
        XCTAssertEqual(log.values.first?.status, .pending)
        XCTAssertEqual(log.values.first?.fetchStatus, .idle)
        XCTAssertEqual(log.last?.status, .pending)
        XCTAssertEqual(log.last?.fetchStatus, .idle)
        XCTAssertEqual(calls.value, 0)
    }

    func test_RQ_useQuery_98_refetchesIfAnyQueryInstanceBecomesEnabled() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq2-98"]
        let calls = Counter()
        let queryFn: @Sendable (QueryFunctionContext) async throws -> String = { _ in calls.increment(); return "data" }
        let enabled = Props(false)
        let log = RenderLog<String?>()
        let host = await env.mount {
            VStack {
                QueryProbe(QueryOptions<String>(queryKey: key, queryFn: queryFn, enabled: false)) { _, _ in }
                Driven(props: enabled) { enabled in
                    QueryProbe(QueryOptions<String>(queryKey: key, queryFn: queryFn, enabled: .value(enabled))) {
                        result, _ in log.append(result.data)
                    }
                }
            }
        }
        XCTAssertEqual(calls.value, 0)
        enabled.value = true
        await host.render()
        await waitUntil("data", host: host) { log.last == "data" }
        XCTAssertEqual(calls.value, 1)
    }

    // MARK: garbage collection

    func test_RQ_useQuery_91_schedulesGarbageCollectionWhenGcTimeIsFinite() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq2-91"]
        let log = RenderLog<String?>()
        let host = await env.mount {
            QueryProbe(QueryOptions<String>(queryKey: key, queryFn: { _ in "fetched data" }, gcTime: .minutes(10))) {
                result, _ in log.append(result.data)
            }
        }
        await waitUntil("fetched", host: host) { log.last == "fetched data" }
        host.unmount()
        await host.render()
        XCTAssertEqual(env.observerCount(key), 0)
        await env.advance(10 * 60 * 1000 - 1, host: host)
        XCTAssertNotNil(env.client.queryCache.find(key), "kept until gcTime passes")
        await env.advance(2, host: host)
        XCTAssertNil(env.client.queryCache.find(key), "collected after the 10 minute gcTime")
    }

    // MARK: data identity

    func test_RQ_useQuery_92_doesNotCauseMemoChurnWhenDataDoesNotChange() async {
        let env = SUIEnv()
        let calls = Counter()
        let log = RenderLog<QueryResult<UQ2Payload>>()
        let observer = Box<QueryObserver<UQ2Payload, UQ2Payload>?>(nil)
        let host = await env.mount {
            QueryProbe(sleepingOptions(["uq2-92"], env.clock, counter: calls) { _ in UQ2Payload("data") }) {
                result, obs in
                log.append(result)
                observer.value = obs
            }
        }
        XCTAssertEqual(log.last?.status, .pending)
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.status, .success)
        let refetch = Task { await observer.value?.refetch() }
        await host.render()
        XCTAssertEqual(log.last?.isFetching, true)
        await env.advance(11, host: host)
        _ = await refetch.value
        XCTAssertEqual(log.last?.isFetching, false)
        XCTAssertEqual(calls.value, 2)
        // A memo keyed on the data instance runs for "no data" and for the first data only.
        let identities = log.distinct { $0.data.map(ObjectIdentifier.init) }
        XCTAssertEqual(identities.count, 2)
    }

    // MARK: refetchInterval

    func test_RQ_useQuery_93_updatesDataUponIntervalChanges() async {
        let env = SUIEnv()
        let calls = Counter()
        let interval = Props<Int64>(200)
        let log = RenderLog<Int?>()
        let host = await env.mount {
            Driven(props: interval) { interval in
                QueryProbe(QueryOptions<Int>(queryKey: ["uq2-93"], queryFn: { _ in calls.increment() - 1 },
                                             refetchInterval: .milliseconds(interval))) { result, _ in
                    log.append(result.data)
                }
            }
        }
        await waitUntil("count 0", host: host) { log.last == 0 }
        await env.advance(201, host: host)
        XCTAssertEqual(log.last, 1)
        await env.advance(201, host: host)
        XCTAssertEqual(log.last, 2)
        // React's effect sets the interval to 0 once data is 2; polling stops.
        interval.value = 0
        await host.render()
        await env.advance(1000, host: host)
        XCTAssertEqual(log.last, 2)
        XCTAssertEqual(calls.value, 3)
    }

    // MARK: placeholderData

    func test_RQ_useQuery_99_usesPlaceholderDataWhileTheQueryLoads() async {
        let env = SUIEnv()
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(["uq2-99"], env.clock) { _ in "data" }.uq2With {
                $0.placeholderData = .value("placeholder")
            }) { result, _ in log.append(result) }
        }
        await env.advance(11, host: host)
        let key: (QueryResult<String>) -> String = { "\($0.isSuccess)/\($0.isPlaceholderData)/\($0.data ?? "nil")" }
        XCTAssertEqual(log.distinct(by: key).map(key), ["true/true/placeholder", "true/false/data"])
    }

    func test_RQ_useQuery_100_usesPlaceholderDataEvenForDisabledQueries() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<(count: Int, result: QueryResult<String>)>()
        let host = await env.mount {
            Driven(props: count) { count in
                QueryProbe(sleepingOptions(["uq2-100"], env.clock) { _ in "data" }.uq2With {
                    $0.placeholderData = .value("placeholder")
                    $0.enabled = .value(count == 0)
                }) { result, _ in log.append((count, result)) }
            }
        }
        count.value = 1
        await host.render()
        await env.advance(11, host: host)
        let key: ((count: Int, result: QueryResult<String>)) -> String = {
            "\($0.count)/\($0.result.isSuccess)/\($0.result.isPlaceholderData)/\($0.result.data ?? "nil")"
        }
        XCTAssertEqual(log.distinct(by: key).map(key), [
            "0/true/true/placeholder", "1/true/true/placeholder", "1/true/false/data",
        ])
    }

    // MARK: select

    func test_RQ_useQuery_104_alwaysReturnsTheCorrectStateFromSelect() async {
        let env = SUIEnv()
        let props = Props((count: 2, force: 1))
        let log = RenderLog<(force: Int, data: String?)>()
        let host = await env.mount {
            Driven(props: props) { props in
                QueryProbe(
                    sleepingOptions(["uq2-104"], env.clock) { _ in 0 }.uq2With { $0.placeholderData = .value(99) },
                    select: { [count = props.count] in "selected \($0 + count)" }
                ) { result, _ in log.append((props.force, result.data)) }
            }
        }
        XCTAssertEqual(log.last?.data, "selected 101")
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, "selected 2")
        props.value.count += 1
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, "selected 3")
        props.value.force += 1
        await host.render()
        XCTAssertEqual(log.last?.force, 2)
        XCTAssertEqual(log.last?.data, "selected 3")
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, "selected 3", "still 3 after an independent re-render")
    }

    // MARK: cancellation

    func test_RQ_useQuery_106_cancelsTheQueryFunctionWhenNoSubscriptionsRemain() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq2-106"]
        let cancelled = Box(false)
        let show = Props(true)
        let options = QueryOptions<String>(queryKey: key, queryFn: { [clock = env.clock] _ in
            do {
                try await clock.sleep(milliseconds: 20)
                return "OK"
            } catch {
                cancelled.value = true
                throw error
            }
        }, cancelOnUnsubscribe: true)
        let host = await env.mount {
            Driven(props: show) { show in
                if show { QueryProbe(options) { _, _ in } } else { Text(verbatim: "off") }
            }
        }
        await env.advance(5, host: host)
        show.value = false
        await host.render()
        await waitUntil("cancelled", host: host) { cancelled.value }
        let state = env.client.getQueryState(key, as: String.self)
        XCTAssertEqual(state?.status, .pending)
        XCTAssertEqual(state?.fetchStatus, .idle)
        XCTAssertNil(state?.data)
    }

    // MARK: key switching

    func test_RQ_useQuery_108_refetchesWhenQuicklySwitchingToAFailedQuery() async {
        let env = SUIEnv()
        let id = Props(1)
        let log = RenderLog<(id: Int, result: QueryResult<String>)>()
        let host = await env.mount {
            Driven(props: id) { id in
                QueryProbe(sleepingOptions(QueryKey("uq2-108", id), env.clock, delay: 50) { _ in "OK" }) {
                    result, _ in log.append((id, result))
                }
            }
        }
        id.value = 2
        await host.render()
        id.value = 1
        await host.render()
        await env.advance(51, host: host)
        let key: ((id: Int, result: QueryResult<String>)) -> String = {
            "\($0.id)/\($0.result.status)/\($0.result.error == nil)"
        }
        XCTAssertEqual(log.distinct(by: key).map(key), [
            "1/pending/true", "2/pending/true", "1/pending/true", "1/success/true",
        ])
    }

    // MARK: resetQueries

    func test_RQ_useQuery_109_updatesStateAndRefetchesWhenResetWithResetQueries() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq2-109"]
        let calls = Counter()
        let log = RenderLog<QueryResult<Int>>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(key, env.clock) { _ in calls.increment() }.uq2With { $0.staleTime = .infinite }) {
                result, _ in log.append(result)
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, 1)
        let reset = Task { await env.client.resetQueries(QueryFilters(queryKey: key)) }
        await host.render()
        await env.advance(11, host: host)
        await reset.value
        XCTAssertEqual(log.last?.data, 2)
        XCTAssertEqual(calls.value, 2)
        let describe: (QueryResult<Int>) -> String = {
            "\($0.data.map(String.init) ?? "nil")/\($0.isPending)/\($0.isFetching)/\($0.isSuccess)/\($0.isStale)"
        }
        XCTAssertEqual(log.distinct(by: describe).map(describe), [
            "nil/true/true/false/true",
            "1/false/false/true/false",
            "nil/true/true/false/true",
            "2/false/false/true/false",
        ])
    }

    func test_RQ_useQuery_110_updatesStateWithoutRefetchWhenResettingADisabledQuery() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq2-110"]
        let calls = Counter()
        let log = RenderLog<QueryResult<Int>>()
        let observer = Box<QueryObserver<Int, Int>?>(nil)
        let host = await env.mount {
            QueryProbe(sleepingOptions(key, env.clock) { _ in calls.increment() }.uq2With {
                $0.staleTime = .infinite
                $0.enabled = false
                $0.notifyOnChangeProps = .all
            }) { result, obs in
                log.append(result)
                observer.value = obs
            }
        }
        XCTAssertNil(log.last?.data)
        let refetch = Task { await observer.value?.refetch() }
        await host.render()
        await env.advance(11, host: host)
        _ = await refetch.value
        XCTAssertEqual(log.last?.data, 1)
        await env.client.resetQueries(QueryFilters(queryKey: key))
        await env.advance(0, host: host)
        XCTAssertNil(log.last?.data)
        XCTAssertEqual(calls.value, 1)
        let describe: (QueryResult<Int>) -> String = {
            "\($0.data.map(String.init) ?? "nil")/\($0.isPending)/\($0.isFetching)/\($0.isSuccess)/\($0.isStale)"
        }
        XCTAssertEqual(log.distinct(by: describe).map(describe), [
            "nil/true/false/false/false",
            "nil/true/true/false/false",
            "1/false/false/true/false",
            "nil/true/false/false/false",
        ])
    }
}

// MARK: Helpers

private struct UQ2Todo: Equatable, Sendable {
    let name: String
    let priority: String
}

/// Reference-typed data so a test can see whether the same instance is kept.
private final class UQ2Payload: Equatable, Sendable {
    let value: String
    init(_ value: String) { self.value = value }
    static func == (lhs: UQ2Payload, rhs: UQ2Payload) -> Bool { lhs.value == rhs.value }
}

private struct UQ2DelayError: Error {
    let delay: Int64
}

private func uq2Message(_ error: (any Error)?) -> String? {
    (error as? TestError)?.message
}

extension QueryOptions {
    /// A copy with `change` applied.
    fileprivate func uq2With(_ change: (inout QueryOptions<T>) -> Void) -> QueryOptions<T> {
        var copy = self
        change(&copy)
        return copy
    }
}
