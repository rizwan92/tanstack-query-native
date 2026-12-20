import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Ports of react-query `useQuery.test.tsx` (commit 40991b1) rows 111-160 to `@Query`.
@MainActor
final class RQUseQueryPart3Tests: XCTestCase {
    // MARK: Helpers

    /// Options that never refetch by themselves after an error (TanStack `retryOnMount: () => false`,
    /// `refetchOnMount: false`, `refetchOnWindowFocus: false`).
    private func uq3QuietOptions<T: Sendable>(
        _ key: QueryKey, enabled: Bool = true, _ fn: @escaping @Sendable (QueryFunctionContext) async throws -> T
    ) -> QueryOptions<T> {
        QueryOptions(
            queryKey: key, queryFn: fn, enabled: .value(enabled), refetchOnMount: .value(.never),
            refetchOnFocus: .value(.never), retryOnMount: false
        )
    }

    /// "pending" / "error" / "rendered", as the React page prints it.
    private func uq3Label<T>(_ result: QueryResult<T>) -> String {
        if result.isPending { return "pending" }
        if result.error != nil { return "error" }
        return "rendered"
    }

    // MARK: Rows

    func test_RQ_useQuery_111_hashFunctionCalledOncePerRender() async {
        let env = SUIEnv()
        let hashes = Counter()
        let renders = Counter()
        let options = QueryOptions<String>(
            queryKey: ["uq3-hash"], queryFn: { _ in "test" },
            queryKeyHashFn: { key in hashes.increment(); return String(describing: key) }
        )
        let host = await env.mount { QueryProbe(options) { _, _ in renders.increment() } }
        await env.advance(0, host: host)
        XCTAssertGreaterThan(renders.value, 0)
        // At most once per render: a render the parent did not cause does not re-apply the options.
        XCTAssertGreaterThan(hashes.value, 0)
        XCTAssertLessThanOrEqual(hashes.value, renders.value)
    }

    func test_RQ_useQuery_114_refetchOnKeyChangeAfterError() async {
        let env = SUIEnv()
        let id = Props(1)
        let log = RenderLog<String>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: id) { id in
                QueryProbe(self.uq3QuietOptions(["uq3-114", .int(id)]) { _ -> String in
                    try await clock.sleep(milliseconds: 10)
                    if id % 2 == 1 { throw TestError("Error") }
                    return "data"
                }) { result, _ in log.append(self.uq3Label(result)) }
            }
        }
        XCTAssertEqual(log.last, "pending")
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "error")

        id.value = 2
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "rendered")

        id.value = 3
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "error")
    }

    func test_RQ_useQuery_116_noErrorInPendingStateWhenRefetchingAfterError() async {
        let env = SUIEnv()
        let count = Counter()
        let clock = env.clock
        let log = RenderLog<String>()
        var observer: QueryObserver<Int, Int>?
        let options = QueryOptions<Int>(queryKey: ["uq3-116"], queryFn: { _ in
            try await clock.sleep(milliseconds: 10)
            if count.increment() == 1 { throw TestError("oops") }
            return 5
        })
        let host = await env.mount {
            QueryProbe(options) { result, obs in
                observer = obs
                log.append("\(result.status)/\(result.data.map(String.init) ?? "nil")/\(result.error != nil)")
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "error/nil/true")

        let refetching = observer
        Task { _ = await refetching?.refetch() }
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "success/5/false")
        XCTAssertEqual(log.distinct { $0 }, ["pending/nil/false", "error/nil/true", "pending/nil/false", "success/5/false"])
    }

    func test_RQ_useQuery_117_onlineQueryDoesNotStartWhileOffline() async {
        let env = SUIEnv()
        env.online.setOnline(false)
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(["uq3-117"], env.clock, delay: 10) { _ in "data" }) { result, _ in log.append(result) }
        }
        XCTAssertEqual(log.last?.status, .pending)
        XCTAssertEqual(log.last?.isPaused, true)

        env.online.setOnline(true)
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.status, .success)
        XCTAssertEqual(log.last?.isPaused, false)
        XCTAssertEqual(log.last?.data, "data")
        XCTAssertEqual(log.distinct { $0.fetchStatus }.map(\.fetchStatus), [.paused, .fetching, .idle])
    }

    func test_RQ_useQuery_118_onlineQueryDoesNotRefetchWhileOffline() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq3-118"]
        let count = Counter()
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(key, env.clock, delay: 10, counter: count) { call in "data\(call)" }) { result, _ in
                log.append(result)
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.data, "data1")

        env.online.setOnline(false)
        let client = env.client
        Task { await client.invalidateQueries(key) }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.status, .success)
        XCTAssertEqual(log.last?.fetchStatus, .paused)
        XCTAssertEqual(log.last?.failureCount, 0)
        XCTAssertNil(log.last?.failureReason)

        env.online.setOnline(true)
        await host.render()
        XCTAssertEqual(log.last?.status, .success)
        XCTAssertEqual(log.last?.fetchStatus, .fetching)
        XCTAssertEqual(log.last?.failureCount, 0)
        XCTAssertNil(log.last?.failureReason)
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.fetchStatus, .idle)
        XCTAssertEqual(log.last?.failureCount, 0)
        XCTAssertNil(log.last?.failureReason)
        XCTAssertEqual(log.last?.data, "data2")
    }

    /// TanStack cancels the paused initial fetch on unmount because the query function read its abort signal;
    /// here that is the `cancelOnUnsubscribe: true` opt-in.
    func test_RQ_useQuery_124_pausedInitialLoadNotFetchedAfterUnmount() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq3-124"]
        let count = Counter()
        let show = Props(true)
        let log = RenderLog<QueryResult<String>>()
        let clock = env.clock
        var options = QueryOptions<String>(queryKey: key, queryFn: { _ in
            let call = count.increment()
            try await clock.sleep(milliseconds: 10)
            return "signal\(call)"
        })
        options.cancelOnUnsubscribe = true
        env.online.setOnline(false)
        let host = await env.mount {
            Driven(props: show) { show in
                if show { QueryProbe(options) { result, _ in log.append(result) } }
            }
        }
        XCTAssertEqual(log.last?.status, .pending)
        XCTAssertEqual(log.last?.fetchStatus, .paused)

        show.value = false
        await host.render()
        env.online.setOnline(true)
        await env.advance(11, host: host)
        let state = env.client.getQueryState(key, as: String.self)
        XCTAssertEqual(state?.fetchStatus, .idle)
        XCTAssertEqual(state?.status, .pending)
        XCTAssertEqual(count.value, 0)
    }

    func test_RQ_useQuery_125_pausedRefetchStillRunsOnlineAfterUnmount() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq3-125"]
        let count = Counter()
        let show = Props(true)
        let log = RenderLog<QueryResult<String>>()
        env.client.setQueryData(key, "initial")
        env.online.setOnline(false)
        let options = sleepingOptions(key, env.clock, delay: 10, counter: count) { call in "data\(call)" }
        let host = await env.mount {
            Driven(props: show) { show in
                if show { QueryProbe(options) { result, _ in log.append(result) } }
            }
        }
        XCTAssertEqual(log.last?.status, .success)
        XCTAssertEqual(log.last?.fetchStatus, .paused)

        show.value = false
        await host.render()
        env.online.setOnline(true)
        await env.advance(11, host: host)
        let state = env.client.getQueryState(key, as: String.self)
        XCTAssertEqual(state?.fetchStatus, .idle)
        XCTAssertEqual(state?.status, .success)
        XCTAssertEqual(count.value, 1)
    }

    func test_RQ_useQuery_127_uncancelledPausedRefetchRunsOnlineAfterUnmount() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq3-127"]
        let count = Counter()
        let show = Props(true)
        let log = RenderLog<QueryResult<String>>()
        let options = QueryOptions<String>(queryKey: key, queryFn: { _ in "data\(count.increment())" })
        let host = await env.mount {
            Driven(props: show) { show in
                if show { QueryProbe(options) { result, _ in log.append(result) } }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.status, .success)
        XCTAssertEqual(log.last?.fetchStatus, .idle)

        env.online.setOnline(false)
        let client = env.client
        Task { await client.invalidateQueries(key) }
        await env.advance(0, host: host)
        XCTAssertEqual(log.last?.status, .success)
        XCTAssertEqual(log.last?.fetchStatus, .paused)

        show.value = false
        await host.render()
        env.online.setOnline(true)
        await env.advance(11, host: host)
        let state = env.client.getQueryState(key, as: String.self)
        XCTAssertEqual(state?.fetchStatus, .idle)
        XCTAssertEqual(state?.status, .success)
        XCTAssertEqual(count.value, 2)
    }

    func test_RQ_useQuery_135_statusErrorOnMountWhenQueryHasFailed() async throws {
        let env = SUIEnv()
        let key: QueryKey = ["uq3-135"]
        let fn: @Sendable (QueryFunctionContext) async throws -> String = { _ in throw TestError("oops") }
        do {
            _ = try await env.client.fetchQuery(QueryOptions(queryKey: key, queryFn: fn))
            XCTFail("expected the fetch to fail")
        } catch {}
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(QueryOptions(queryKey: key, queryFn: fn, retryOnMount: false)) { result, _ in log.append(result) }
        }
        await env.advance(0, host: host)
        let distinct = log.distinct { "\($0.status)/\($0.fetchStatus)" }
        XCTAssertEqual(distinct.count, 1)
        XCTAssertEqual(distinct.first?.status, .error)
        XCTAssertEqual(distinct.first?.error as? TestError, TestError("oops"))
    }

    func test_RQ_useQuery_137_errorUpdateCountIncreasesOnEachFailure() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq3-137"]
        let log = RenderLog<Int>()
        var observer: QueryObserver<String, String>?
        let client = env.client
        let options = QueryOptions<String>(queryKey: key, queryFn: { _ in throw TestError("oops") })
        let host = await env.mount {
            QueryProbe(options) { _, obs in
                observer = obs
                log.append(client.getQueryState(key, as: String.self)?.errorUpdateCount ?? -1)
            }
        }
        await env.advance(0, host: host)
        XCTAssertEqual(log.last, 1)

        _ = await observer?.refetch()
        await env.advance(0, host: host)
        XCTAssertEqual(log.last, 2)

        _ = await observer?.refetch()
        await env.advance(0, host: host)
        XCTAssertEqual(log.last, 3)
    }

    func test_RQ_useQuery_140_reusesDataReferenceWhenKeyChangesBackToCachedData() async {
        let env = SUIEnv()
        let id = Props(1)
        let log = RenderLog<UQ3Current?>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: id) { id in
                QueryProbe(
                    QueryOptions<UQ3Numbers>(queryKey: ["uq3-140", "user", .int(id)], queryFn: { _ in
                        try await clock.sleep(milliseconds: 5)
                        return UQ3Numbers(current: UQ3Current(id: id))
                    }),
                    select: { $0.current }
                ) { result, _ in log.append(result.data) }
            }
        }
        await env.advance(6, host: host)
        XCTAssertEqual(log.last??.id, 1)
        let first = log.last!!

        id.value = 2
        await host.render()
        await env.advance(6, host: host)
        XCTAssertEqual(log.last??.id, 2)
        let second = log.last!!

        id.value = 1
        await host.render()
        await env.advance(6, host: host)
        XCTAssertTrue(log.last!! === first)

        id.value = 2
        await host.render()
        await env.advance(6, host: host)
        XCTAssertTrue(log.last!! === second)

        let identities = log.distinct { $0.map(ObjectIdentifier.init) }.map { $0.map(ObjectIdentifier.init) }
        XCTAssertEqual(identities, [
            nil, ObjectIdentifier(first), nil, ObjectIdentifier(second), ObjectIdentifier(first),
            ObjectIdentifier(second),
        ])
    }

    func test_RQ_useQuery_141_reusesDataReferenceWithPlaceholderData() async {
        let env = SUIEnv()
        let id = Props(1)
        let log = RenderLog<UQ3Current?>()
        let clock = env.clock
        let placeholder = UQ3Numbers(current: UQ3Current(id: 99))
        let host = await env.mount {
            Driven(props: id) { id in
                QueryProbe(
                    QueryOptions<UQ3Numbers>(queryKey: ["uq3-141", "user", .int(id)], queryFn: { _ in
                        try await clock.sleep(milliseconds: 5)
                        return UQ3Numbers(current: UQ3Current(id: id))
                    }, placeholderData: .value(placeholder)),
                    select: { $0.current }
                ) { result, _ in log.append(result.data) }
            }
        }
        XCTAssertEqual(log.last??.id, 99)
        await env.advance(6, host: host)
        XCTAssertEqual(log.last??.id, 1)
        let first = log.last!!

        id.value = 2
        await host.render()
        XCTAssertEqual(log.last??.id, 99)
        await env.advance(6, host: host)
        XCTAssertEqual(log.last??.id, 2)
        let second = log.last!!

        id.value = 1
        await host.render()
        await env.advance(6, host: host)
        XCTAssertTrue(log.last!! === first)

        id.value = 2
        await host.render()
        await env.advance(6, host: host)
        XCTAssertTrue(log.last!! === second)

        let ids = log.distinct { $0.map(ObjectIdentifier.init) }.map { $0?.id }
        XCTAssertEqual(ids, [99, 1, 99, 2, 1, 2])
    }

    func test_RQ_useQuery_143_keepsPreviousDataWithPlaceholderAndCache() async {
        let env = SUIEnv()
        let steps = [0, 1, 0, 2]
        let step = Props(0)
        let log = RenderLog<String>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: step) { count in
                QueryProbe(QueryOptions<Int>(
                    queryKey: ["uq3-143", .int(steps[count])],
                    queryFn: { _ in try await clock.sleep(milliseconds: 10); return steps[count] },
                    staleTime: .value(.duration(.infinite)), placeholderData: .keepPreviousData
                )) { result, _ in
                    log.append(
                        "\(result.data.map(String.init) ?? "nil")/\(result.isFetching)/\(result.isSuccess)/\(result.isPlaceholderData)"
                    )
                }
            }
        }
        await env.advance(11, host: host)
        for next in 1...3 {
            step.value = next
            await host.render()
            await env.advance(11, host: host)
        }
        XCTAssertEqual(log.distinct { $0 }, [
            "nil/true/false/false",
            "0/false/true/false",
            "0/true/true/true",
            "1/false/true/false",
            "0/false/true/false",
            "0/true/true/true",
            "2/false/true/false",
        ])
    }

    func test_RQ_useQuery_145_fetchesWhenSkipTokenIsTakenAway() async {
        let env = SUIEnv()
        let enabled = Props(false)
        let log = RenderLog<QueryResult<String>>()
        let clock = env.clock
        let key: QueryKey = ["uq3-145"]
        let host = await env.mount {
            Driven(props: enabled) { enabled in
                QueryProbe(
                    enabled
                        ? self.uq3QuietOptions(key) { _ in try await clock.sleep(milliseconds: 10); return "data" }
                        : QueryOptions<String>(
                            queryKey: key, queryFn: .skip, refetchOnMount: .value(.never),
                            refetchOnFocus: .value(.never), retryOnMount: false
                        )
                ) { result, _ in log.append(result) }
            }
        }
        XCTAssertEqual(log.last?.status, .pending)
        XCTAssertEqual(log.last?.fetchStatus, .idle)

        enabled.value = true
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.status, .success)
        XCTAssertEqual(log.last?.data, "data")
    }

    func test_RQ_useQuery_147_correctOptimisticResultWhenFetchingAfterError() async {
        let env = SUIEnv()
        let key: QueryKey = ["uq3-147"]
        let show = Props(true)
        let log = RenderLog<UQ3Snapshot>()
        let clock = env.clock
        let client = env.client
        let options = QueryOptions<String>(queryKey: key, queryFn: { _ in
            try await clock.sleep(milliseconds: 10)
            throw TestError("oh no")
        })
        let host = await env.mount {
            Driven(props: show) { show in
                if show {
                    QueryProbe(options) { result, _ in
                        log.append(UQ3Snapshot(
                            result, errorUpdateCount: client.getQueryState(key, as: String.self)?.errorUpdateCount ?? 0
                        ))
                    }
                }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.status, .error)
        XCTAssertEqual(log.last?.fetchStatus, .idle)

        show.value = false
        await host.render()
        show.value = true
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.status, .error)
        XCTAssertEqual(log.last?.fetchStatus, .idle)

        let states = log.distinct { $0 }
        XCTAssertEqual(states.map(\.key), [
            "pending/fetching/noError/loading:true/failures:0/noReason/errors:0",
            "error/idle/error/loading:false/failures:1/reason/errors:1",
            "pending/fetching/noError/loading:true/failures:0/noReason/errors:1",
            "error/idle/error/loading:false/failures:1/reason/errors:2",
        ])
        XCTAssertEqual(states.first?.errorUpdatedAt, 0)
        XCTAssertTrue(states.dropFirst().allSatisfy { $0.errorUpdatedAt > 0 })
    }

    func test_RQ_useQuery_157_noFetchWhileRestoring() async {
        let env = SUIEnv()
        env.client.isRestoring = true
        let calls = Counter()
        let log = RenderLog<QueryResult<String>>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(["uq3-157"], env.clock, delay: 10, counter: calls) { _ in "data" }) { result, _ in
                log.append(result)
            }
        }
        await env.advance(0, host: host)
        XCTAssertEqual(log.last?.status, .pending)
        XCTAssertEqual(log.last?.fetchStatus, .idle)
        XCTAssertNil(log.last?.data)
        XCTAssertEqual(calls.value, 0)

        await env.advance(11, host: host)
        XCTAssertEqual(log.last?.status, .pending)
        XCTAssertEqual(log.last?.fetchStatus, .idle)
        XCTAssertNil(log.last?.data)
        XCTAssertEqual(calls.value, 0)

        // Restore-aware adapter: when restoring ends, the view fetches by the mount rule.
        env.client.isRestoring = false
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(log.last?.data, "data")
    }

    func test_RQ_useQuery_159_noLoopWithSelectKeepPreviousDataAndDisabled() async {
        let env = SUIEnv()
        let id = Props("a")
        let labels = RenderLog<String>()
        let host = await env.mount {
            Driven(props: id) { id in
                QueryProbe(
                    QueryOptions<[String]>(
                        queryKey: ["uq3-159", .string(id)], queryFn: { _ in [id] }, enabled: .value(!id.isEmpty),
                        placeholderData: .keepPreviousData
                    ),
                    select: { items in items.first { $0 == id } }
                ) { result, _ in labels.append("picked: \((result.data ?? nil) ?? "none")") }
            }
        }
        await env.advance(0, host: host)
        XCTAssertEqual(labels.last, "picked: a")

        id.value = ""
        await host.render()
        await env.advance(0, host: host)
        XCTAssertEqual(labels.last, "picked: none")
        let settled = labels.count
        await host.render()
        XCTAssertEqual(labels.count, settled, "the view stops redrawing once settled")
    }
}

// MARK: Fixtures

private final class UQ3Current: Sendable, Equatable {
    let id: Int
    init(id: Int) { self.id = id }
    static func == (lhs: UQ3Current, rhs: UQ3Current) -> Bool { lhs.id == rhs.id }
}

private final class UQ3Numbers: Sendable, Equatable {
    let current: UQ3Current
    init(current: UQ3Current) { self.current = current }
    static func == (lhs: UQ3Numbers, rhs: UQ3Numbers) -> Bool { lhs.current == rhs.current }
}

/// The fields react-query row 147 checks on each rendered result.
private struct UQ3Snapshot: Equatable {
    let status: QueryStatus
    let fetchStatus: FetchStatus
    let errorUpdatedAt: Int64
    let key: String

    @MainActor
    init(_ result: QueryResult<String>, errorUpdateCount: Int) {
        status = result.status
        fetchStatus = result.fetchStatus
        errorUpdatedAt = result.errorUpdatedAt
        key = [
            "\(result.status)", "\(result.fetchStatus)", result.error == nil ? "noError" : "error",
            "loading:\(result.isLoading)", "failures:\(result.failureCount)",
            result.failureReason == nil ? "noReason" : "reason", "errors:\(errorUpdateCount)",
        ].joined(separator: "/")
    }

    static func == (lhs: UQ3Snapshot, rhs: UQ3Snapshot) -> Bool { lhs.key == rhs.key }
}
