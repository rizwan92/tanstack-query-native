import XCTest
@testable import QueryNative

/// Ports of TanStack `query.test.tsx`.
@MainActor
final class TQQueryTests: XCTestCase {
    func test_TQ_query_1_cancelledRetryDoesNotPauseReplacement() async throws {
        let env = TestEnv()
        let client = env.client
        let clock = env.clock
        let initial = Task {
            try await client.fetchQuery(QueryOptions<String>(
                queryKey: ["k"], queryFn: { _ in throw TestError("synthetic failure") },
                gcTime: .infinite, retry: 1, retryDelay: 100
            ))
        }
        await waitForSleepers(clock, 1)
        await client.cancelQueries(["k"])
        _ = try? await initial.value
        let replacement = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 200)
                return "fresh"
            }))
        }
        await waitForSleepers(clock, 1)
        await env.advance(100)
        XCTAssertEqual(client.getQueryState(["k"], as: String.self)?.fetchStatus, .fetching)
        await env.advance(100)
        let value = try await replacement.value
        XCTAssertEqual(value, "fresh")
    }

    func test_TQ_query_2_cancelledQueryIsCollectedAfterGcTime() async {
        let env = TestEnv()
        let client = env.client
        let initial = Task {
            try await client.fetchQuery(QueryOptions<String>(
                queryKey: ["k"], queryFn: { _ in throw TestError("synthetic failure") },
                gcTime: 200, retry: 1, retryDelay: 100
            ))
        }
        await waitForSleepers(env.clock, 1)
        await client.cancelQueries(["k"])
        _ = try? await initial.value
        await env.advance(250)
        XCTAssertNil(client.getQueryState(["k"], as: String.self))
    }

    func test_TQ_query_6_cancellingPausedQueryThrowsCancellation() async {
        let env = TestEnv()
        let client = env.client
        let counter = Counter()
        env.online.setOnline(false)
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                throw TestError("error\(counter.increment())")
            }, retry: 3, retryDelay: 1))
        }
        await waitUntil { client.getQueryState(["k"], as: String.self)?.fetchStatus == .paused }
        await client.cancelQueries(["k"])
        do {
            _ = try await fetch.value
            XCTFail("must throw")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_query_7_optInCancelsPausedInitialFetchOnLastUnsubscribe() async {
        let env = TestEnv()
        let counter = Counter()
        env.online.setOnline(false)
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data\(counter.increment())" }, cancelOnUnsubscribe: true
        ))
        let subscription = observer.subscribe()
        let query = observer.query
        XCTAssertEqual(query.state.fetchStatus, .paused)
        XCTAssertEqual(query.state.status, .pending)
        subscription.cancel()
        XCTAssertEqual(query.state.fetchStatus, .idle)
        XCTAssertEqual(query.state.status, .pending)
        env.online.setOnline(true)
        await env.advance(11)
        await settle()
        XCTAssertEqual(query.state.fetchStatus, .idle)
        XCTAssertEqual(query.state.status, .pending)
        XCTAssertEqual(counter.value, 0)
    }

    func test_TQ_query_8_optInCancelOnUnsubscribeGivesFetchQueryOldData() async throws {
        let env = TestEnv()
        let clock = env.clock
        let client = env.client
        let observer = QueryObserver(client: client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, cancelOnUnsubscribe: true
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data == "data" }
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 100)
                return "data2"
            }))
        }
        await waitForSleepers(clock, 1)
        subscription.cancel()
        await env.advance(90)
        let value = try await fetch.value
        XCTAssertEqual(value, "data", "the cancelled caller gets the kept data (D25), no error")
        XCTAssertEqual(client.getQueryData(["k"], as: String.self), "data")
    }

    func test_TQ_query_9_queryFnGetsContextWithKey() async throws {
        let env = TestEnv()
        let seen = Box<QueryKey?>(nil)
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["ctx", 1], queryFn: { context in
            seen.value = context.queryKey
            return "data"
        }))
        XCTAssertEqual(seen.value, ["ctx", 1])
    }

    func test_TQ_query_11_optInCancelStopsFetchWhenLastObserverLeaves() async {
        let env = TestEnv()
        let client = env.client
        let latch = Latch()
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                try await latch.wait()
                return "data"
            }))
        }
        await waitUntil { latch.waiterCount == 1 }
        let observer = QueryObserver(client: client, options: QueryOptions<String>(
            queryKey: ["k"], enabled: false, cancelOnUnsubscribe: true
        ))
        observer.subscribe().cancel()
        _ = try? await fetch.value
        let state = client.getQueryState(["k"], as: String.self)
        XCTAssertNil(state?.data)
        XCTAssertEqual(state?.status, .pending)
        XCTAssertEqual(state?.fetchStatus, .idle)
    }

    func test_TQ_query_12_cancelReachesTheRunningFunctionOnce() async {
        let env = TestEnv()
        let client = env.client
        let counter = Counter()
        let aborted = Counter()
        let latch = Latch()
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                counter.increment()
                do {
                    try await latch.wait()
                } catch {
                    aborted.increment()
                    throw error
                }
                throw TestError()
            }, retry: 3, retryDelay: 10))
        }
        await waitUntil { latch.waiterCount == 1 }
        XCTAssertEqual(aborted.value, 0)
        await client.cancelQueries(["k"])
        await env.advance(100)
        do {
            _ = try await fetch.value
            XCTFail("must throw")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(aborted.value, 1)
        XCTAssertEqual(counter.value, 1, "no retry after cancel")
    }

    func test_TQ_query_13_noRetryAfterExplicitCancel() async {
        let env = TestEnv()
        let client = env.client
        let clock = env.clock
        let counter = Counter()
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                counter.increment()
                try await clock.sleep(milliseconds: 10)
                throw TestError()
            }, gcTime: .infinite, retry: 3, retryDelay: 10))
        }
        await waitForSleepers(clock, 1)
        await client.cancelQueries(["k"])
        await env.advance(100)
        do {
            _ = try await fetch.value
            XCTFail("must throw")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_query_14_resetWhilePendingIsNotAnError() async {
        let env = TestEnv()
        let client = env.client
        let clock = env.clock
        let counter = Counter()
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                counter.increment()
                try await clock.sleep(milliseconds: 10)
                throw TestError()
            }, gcTime: .infinite, retry: 3, retryDelay: 10))
        }
        await waitForSleepers(clock, 1)
        XCTAssertEqual(client.getQueryState(["k"], as: String.self)?.status, .pending)
        await client.resetQueries(["k"])
        await env.advance(100)
        do {
            _ = try await fetch.value
            XCTFail("a reset fetch is cancelled, not reverted")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        let state = client.getQueryState(["k"], as: String.self)
        XCTAssertEqual(counter.value, 1)
        XCTAssertNil(state?.error)
        XCTAssertEqual(state?.fetchStatus, .idle)
        XCTAssertNil(state?.data)
    }

    func test_TQ_query_16_cancelledQueryCanBeRefetched() async throws {
        let env = TestEnv()
        let client = env.client
        let clock = env.clock
        let counter = Counter()
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            counter.increment()
            try await clock.sleep(milliseconds: 50)
            return "data"
        }, gcTime: .infinite)
        let first = Task { try await client.fetchQuery(options) }
        await waitForSleepers(clock, 1)
        await env.advance(10)
        await client.cancelQueries(["k"])
        _ = try? await first.value
        await env.advance(100)
        XCTAssertEqual(counter.value, 1)
        XCTAssertNil(client.getQueryState(["k"], as: String.self)?.error)

        let second = Task { try await client.fetchQuery(options) }
        await waitForSleepers(clock, 1)
        await env.advance(50)
        let value = try await second.value
        XCTAssertEqual(value, "data")
        XCTAssertNil(client.getQueryState(["k"], as: String.self)?.error)
        XCTAssertEqual(counter.value, 2)
    }

    func test_TQ_query_17_cancellingResolvedQueryHasNoEffect() async throws {
        let env = TestEnv()
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        await env.client.cancelQueries(["k"])
        await env.advance(10)
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "data")
    }

    func test_TQ_query_18_cancellingRejectedQueryKeepsItsError() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            throw TestError("error")
        }))
        await env.client.cancelQueries(["k"])
        await env.advance(10)
        let error = env.client.getQueryState(["k"], as: String.self)?.error
        XCTAssertEqual(error as? TestError, TestError("error"))
    }

    func test_TQ_query_20_statusStaysErrorWhileRefetching() async {
        let env = TestEnv()
        let client = env.client
        let clock = env.clock
        _ = try? await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        XCTAssertEqual(client.getQueryState(["k"], as: String.self)?.status, .success)
        _ = try? await client.fetchQuery(QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in throw TestError("reject") }, staleTime: 0
        ))
        XCTAssertEqual(client.getQueryState(["k"], as: String.self)?.status, .error)
        let third = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                throw TestError("reject")
            }))
        }
        await waitUntil { client.getQueryState(["k"], as: String.self)?.fetchStatus == .fetching }
        XCTAssertEqual(client.getQueryState(["k"], as: String.self)?.status, .error)
        await waitForSleepers(clock, 1)
        await env.advance(10)
        _ = try? await third.value
        XCTAssertEqual(client.getQueryState(["k"], as: String.self)?.status, .error)
    }

    /// TanStack resubscribes to its old, removed query object (no refetch). Here a removed query is
    /// replaced in the cache and the observer attaches to the fresh one by the mount rule (D03), so the
    /// second subscription fetches again; both subscriptions leave nothing cached.
    func test_TQ_query_21_gcTimeZeroRemovesOnUnsubscribe() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in
                counter.increment()
                return "data"
            }, staleTime: .infinite, gcTime: 0
        ))
        observer.subscribe().cancel()
        await waitUntil { counter.value == 1 }
        await waitUntil { env.client.queryCache.find(["k"]) == nil }
        observer.subscribe().cancel()
        await waitUntil { counter.value == 2 }
        await waitUntil { env.client.queryCache.find(["k"]) == nil }
        XCTAssertNil(env.client.queryCache.find(["k"]))
    }

    func test_TQ_query_25_observerCountTracksSubscriptions() {
        let env = TestEnv()
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" })
        let observers = (0..<3).map { _ in QueryObserver(client: env.client, options: options) }
        let query = env.client.queryCache.find(["k"])!
        XCTAssertEqual(query.observerCount, 0)
        let subscriptions = observers.map { $0.subscribe() }
        XCTAssertEqual(query.observerCount, 3)
        subscriptions[2].cancel()
        XCTAssertEqual(query.observerCount, 2)
        subscriptions[1].cancel()
        XCTAssertEqual(query.observerCount, 1)
        subscriptions[0].cancel()
        XCTAssertEqual(query.observerCount, 0)
    }

    func test_TQ_query_31_addingAnObserverTwiceCountsOnce() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        let query = env.client.queryCache.query(["k"], as: String.self)!
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"]))
        XCTAssertEqual(query.observerCount, 0)
        query.addObserver(observer)
        XCTAssertEqual(query.observerCount, 1)
        query.addObserver(observer)
        XCTAssertEqual(query.observerCount, 1)
    }

    func test_TQ_query_32_removingUnknownObserverIsHarmless() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        let query = env.client.queryCache.query(["k"], as: String.self)!
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"]))
        let (notifications, subscription) = countNotifications(env.client.queryCache)
        query.removeObserver(observer)
        XCTAssertEqual(query.observerCount, 0)
        XCTAssertEqual(notifications.value, 0)
        subscription.cancel()
    }

    func test_TQ_query_33_remainingObserversNotifiedWhenOneLeavesDuringUpdate() {
        let env = TestEnv()
        let options = QueryOptions<String>(queryKey: ["k"], enabled: false)
        let first = QueryObserver(client: env.client, options: options)
        let second = QueryObserver(client: env.client, options: options)
        let firstBox = Box<QuerySubscription?>(nil)
        firstBox.value = first.subscribe { _ in firstBox.value?.cancel() }
        let secondCalls = Recorder<QueryResult<String>>()
        let secondSubscription = second.subscribe { secondCalls.append($0) }
        env.client.setQueryData(["k"], "data")
        XCTAssertEqual(secondCalls.count, 1)
        XCTAssertEqual(second.result.data, "data")
        XCTAssertFalse(first.isSubscribed)
        secondSubscription.cancel()
    }

    func test_TQ_query_34_secondInvalidateChangesNothing() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        await env.client.invalidateQueries(["k"])
        XCTAssertEqual(env.client.getQueryState(["k"], as: String.self)?.isInvalidated, true)
        let (notifications, subscription) = countNotifications(env.client.queryCache)
        await env.client.invalidateQueries(["k"])
        XCTAssertEqual(notifications.value, 0)
        subscription.cancel()
    }

    func test_TQ_query_35_joiningRunningFetchEmitsNoExtraUpdate() async {
        let env = TestEnv()
        let clock = env.clock
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            try await clock.sleep(milliseconds: 10)
            return "data"
        }, gcTime: .infinite)
        let first = Task { [client = env.client] in try await client.fetchQuery(options) }
        await waitForSleepers(clock, 1)
        await env.advance(10)
        _ = try? await first.value
        let query = env.client.queryCache.query(["k"], as: String.self)!
        let resolved = env.client.resolve(options)
        let (notifications, subscription) = countNotifications(env.client.queryCache)
        let fetch = query.fetch(options: resolved)
        let joined = query.fetch(options: resolved)
        await waitForSleepers(clock, 1)
        await env.advance(10)
        _ = try? await fetch.value
        _ = try? await joined.value
        XCTAssertEqual(notifications.value, 2, "one update for the fetch start, one for the success")
        subscription.cancel()
    }

    func test_TQ_query_41_initialDataUpdatedAtZeroIsKept() async throws {
        let env = TestEnv()
        _ = try await env.client.fetchQuery(QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, staleTime: .infinite,
            initialData: "initial", initialDataUpdatedAt: 0
        ))
        let state = env.client.getQueryState(["k"], as: String.self)
        XCTAssertEqual(state?.data, "initial")
        XCTAssertEqual(state?.status, .success)
        XCTAssertEqual(state?.dataUpdatedAt, 0)
    }

    func test_TQ_query_42_neverFetchedQueryIsCollected() async {
        let env = TestEnv()
        env.client.setQueryDefaults(["k"], QueryDefaults(gcTime: 10))
        let (notifications, subscription) = countNotifications(env.client.queryCache)
        env.client.setQueryData(["k"], "data")
        XCTAssertNotNil(env.client.queryCache.find(["k"]))
        let before = notifications.value
        await env.advance(10)
        XCTAssertGreaterThan(notifications.value, before, "removal is notified")
        XCTAssertTrue(env.client.queryCache.queries.isEmpty)
        subscription.cancel()
    }

    func test_TQ_query_43_optInCancelRevertsToIdleAndNextObserverRefetches() async {
        let env = TestEnv()
        let clock = env.clock
        let server = Box([1])
        let calls = Counter()
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            calls.increment()
            let snapshot = server.value
            try await clock.sleep(milliseconds: 50)
            return snapshot.map(String.init).joined(separator: " - ")
        }, cancelOnUnsubscribe: true)
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await waitForSleepers(clock, 1)
        await env.advance(50)
        await waitUntil { observer.result.data == "1" }
        XCTAssertEqual(observer.result.fetchStatus, .idle)

        server.value = [1, 2]
        let client = env.client
        let firstInvalidation = Task { await client.invalidateQueries(["k"]) }
        await waitForSleepers(clock, 1)
        await env.advance(5)
        let secondInvalidation = Task { await client.invalidateQueries(["k"]) }
        await waitUntil { calls.value == 3 && clock.workSleeperCount == 1 }
        await env.advance(5)
        subscription.cancel()
        await env.advance(5)
        await firstInvalidation.value
        await secondInvalidation.value
        let state = client.getQueryState(["k"], as: String.self)
        XCTAssertEqual(state?.status, .success)
        XCTAssertEqual(state?.data, "1")
        XCTAssertEqual(state?.fetchStatus, .idle)

        let next = QueryObserver(client: client, options: options)
        let seen = Recorder<String?>()
        let nextSubscription = next.subscribe { seen.append($0.data) }
        await waitForSleepers(clock, 1)
        await env.advance(60)
        await waitUntil { seen.values.contains("1 - 2") }
        nextSubscription.cancel()
    }

    func test_TQ_query_54_revertAfterUnsubscribeDoesNotOverrideNewFetch() async {
        let env = TestEnv()
        let clock = env.clock
        let counter = Counter()
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            let n = counter.increment() - 1
            try await clock.sleep(milliseconds: 50)
            return "data\(n)"
        }, cancelOnUnsubscribe: true)
        let observer1 = QueryObserver(client: env.client, options: options)
        let subscription1 = observer1.subscribe()
        let query = observer1.query
        let firstFetch = query.fetch()
        await waitForSleepers(clock, 1)
        await env.advance(10)
        subscription1.cancel()
        let observer2 = QueryObserver(client: env.client, options: options)
        let subscription2 = observer2.subscribe()
        do {
            _ = try await firstFetch.value
            XCTFail("the cancelled first fetch has no data to return")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        await waitForSleepers(clock, 1)
        await env.advance(50)
        await waitUntil { query.state.fetchStatus == .idle }
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(query.state.status, .success)
        XCTAssertEqual(query.state.data, "data1")
        subscription2.cancel()
    }

    func test_TQ_query_55_initialDataDoesNotCountAsDataUpdate() async {
        let env = TestEnv()
        let latch = Latch()
        let calls = Counter()
        let client = env.client
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            if calls.increment() == 1 { try await latch.wait() }
            return "fetched-data"
        })
        let prefetch = Task { try await client.fetchQuery(options) }
        await waitUntil { latch.waiterCount == 1 }
        let query = client.queryCache.query(["k"], as: String.self)!
        XCTAssertNil(query.state.data)
        XCTAssertEqual(query.state.dataUpdateCount, 0)

        var withInitial = options
        withInitial.initialData = "initial-data"
        let observer = QueryObserver(client: client, options: withInitial)
        XCTAssertEqual(query.state.fetchStatus, .fetching, "the prefetch is still running")
        XCTAssertEqual(query.state.data, "initial-data", "D11: initialData fills the query while it fetches")
        XCTAssertEqual(query.state.dataUpdateCount, 0)
        XCTAssertEqual(observer.result.data, "initial-data")
        XCTAssertFalse(observer.result.isFetched)
        XCTAssertFalse(observer.result.isFetchedAfterMount)

        await observer.refetch()
        XCTAssertEqual(query.state.dataUpdateCount, 1)
        XCTAssertEqual(query.state.data, "fetched-data")
        XCTAssertTrue(observer.result.isFetched)
        XCTAssertTrue(observer.result.isFetchedAfterMount)
        latch.open()
        _ = try? await prefetch.value
    }
}
