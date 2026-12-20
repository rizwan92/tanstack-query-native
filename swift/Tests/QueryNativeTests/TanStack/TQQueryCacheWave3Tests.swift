import XCTest
@testable import QueryNative

/// Wave 3 ports of TanStack `queryCache.test.tsx` (events, find, global callbacks).
@MainActor
final class TQQueryCacheWave3Tests: XCTestCase {
    func test_TQ_queryCache_1_listenerGetsAddedEventWithQuery() {
        let env = TestEnv()
        let (events, subscription) = recordQueryEvents(env.client.queryCache)
        env.client.setQueryData(["k"], "foo")
        let query = env.client.queryCache.find(QueryFilters(queryKey: ["k"]))
        XCTAssertEqual(events.values.first?.kind, .added)
        XCTAssertTrue(events.values.first?.query === query)
        subscription.cancel()
    }

    func test_TQ_queryCache_2_addedEventOnFirstFetch() async {
        let env = TestEnv()
        let (events, subscription) = recordQueryEvents(env.client.queryCache)
        let fetch = Task { [client = env.client, clock = env.clock] in
            try await client.fetchQuery(sleepingOptions(["k"], clock, delay: 100, "data"))
        }
        await waitForSleepers(env.clock, 1)
        await env.advance(100)
        _ = try? await fetch.value
        XCTAssertEqual(events.values.first?.kind, .added)
        XCTAssertTrue(events.values.first?.query === env.client.queryCache.find(QueryFilters(queryKey: ["k"])))
        subscription.cancel()
    }

    /// Our observer starts with the optimistic first result (already `fetching`), so the "result updated →
    /// fetching" event of TanStack's list is not sent: 7 events instead of 8.
    func test_TQ_queryCache_3_eventsInOrderUntilQueryBecomesStale() async {
        let env = TestEnv()
        let (events, subscription) = recordQueryEvents(env.client.queryCache)
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, staleTime: 10
        ))
        let observed = observer.subscribe { _ in }
        await waitUntil { observer.result.isSuccess }
        await env.advance(11)
        XCTAssertEqual(events.values.map(\.kind), [
            .added,
            .observerResultsUpdated,  // optimistic first result: pending, fetching
            .observerAdded,
            .updated(.fetch),
            .observerResultsUpdated,  // success
            .updated(.success),
            .observerResultsUpdated,  // stale
        ])
        let cached = env.client.queryCache.find(QueryFilters(queryKey: ["k"]))
        XCTAssertTrue(events.values.allSatisfy { $0.query === cached })
        subscription.cancel()
        observed.cancel()
    }

    func test_TQ_queryCache_4_addedEventCarriesTheQuery() async {
        let env = TestEnv()
        let (events, subscription) = recordQueryEvents(env.client.queryCache)
        let fetch = Task { [client = env.client, clock = env.clock] in
            try await client.fetchQuery(sleepingOptions(["k"], clock, delay: 100, "data"))
        }
        await waitForSleepers(env.clock, 1)
        await env.advance(100)
        _ = try? await fetch.value
        let query = env.client.queryCache.find(QueryFilters(queryKey: ["k"]))
        XCTAssertNotNil(query)
        XCTAssertEqual(events.values.first?.kind, .added)
        XCTAssertTrue(events.values.first?.query === query)
        subscription.cancel()
    }

    func test_TQ_queryCache_5_addedEventForQueryWithInitialData() async {
        let env = TestEnv()
        let (events, subscription) = recordQueryEvents(env.client.queryCache)
        var options = sleepingOptions(["k"], env.clock, delay: 100, "data")
        options.initialData = "initial"
        let fetch = Task { [client = env.client] in try await client.fetchQuery(options) }
        await settle()
        await env.advance(100)
        _ = try? await fetch.value
        XCTAssertEqual(events.values.first?.kind, .added)
        XCTAssertTrue(events.values.first?.query === env.client.queryCache.find(QueryFilters(queryKey: ["k"])))
        subscription.cancel()
    }

    func test_TQ_queryCache_6_listenerCanLimitCacheSize() async {
        let env = TestEnv()
        let cache = env.client.queryCache
        let subscription = cache.subscribe { (event: QueryCacheEvent) in
            guard event.kind == .added, cache.getAll().count > 2 else { return }
            let added = ObjectIdentifier(event.query)
            cache.findAll(QueryFilters(type: .inactive, predicate: { ObjectIdentifier($0) != added }))
                .forEach { cache.remove($0) }
        }
        let clock = env.clock
        var fetches: [Task<String, any Error>] = []
        for (index, key) in ["key1", "key2", "key3"].enumerated() {
            fetches.append(Task { [client = env.client] in
                try await client.fetchQuery(sleepingOptions([.string(key)], clock, delay: 100, "data\(index + 1)"))
            })
            await waitUntil { cache.find([QueryKeyPart.string(key)]) != nil }
            if index < 2 { XCTAssertEqual(cache.findAll().count, index + 1) }
        }
        await env.advance(100)
        for fetch in fetches { _ = try? await fetch.value }
        XCTAssertEqual(cache.findAll().count, 1)
        XCTAssertEqual((cache.findAll().first as? CachedQuery<String>)?.state.data, "data3")
        subscription.cancel()
    }

    func test_TQ_queryCache_7_findByKey() async {
        let env = TestEnv()
        let fetch = Task { [client = env.client, clock = env.clock] in
            try await client.fetchQuery(sleepingOptions(["k"], clock, delay: 100, "data1"))
        }
        await waitForSleepers(env.clock, 1)
        await env.advance(100)
        _ = try? await fetch.value
        let query = env.client.queryCache.find(QueryFilters(queryKey: ["k"])) as? CachedQuery<String>
        XCTAssertEqual(query?.state.data, "data1")
    }

    func test_TQ_queryCache_8_findWithExactFalse() async {
        let env = TestEnv()
        let fetch = Task { [client = env.client, clock = env.clock] in
            try await client.fetchQuery(sleepingOptions(["k"], clock, delay: 100, "data1"))
        }
        await waitForSleepers(env.clock, 1)
        await env.advance(100)
        _ = try? await fetch.value
        let query = env.client.queryCache.find(QueryFilters(queryKey: ["k"], exact: false)) as? CachedQuery<String>
        XCTAssertEqual(query?.state.data, "data1")
    }

    func test_TQ_queryCache_11_cacheOnErrorAndOnSettledOnError() async {
        let successes = Counter()
        let errors = Recorder<(String, ObjectIdentifier)>()
        let settled = Recorder<(String?, String?, ObjectIdentifier)>()
        let env = TestEnv(queryCacheConfig: QueryCacheConfig(
            onSuccess: { _, _ in successes.increment() },
            onError: { error, query in errors.append(((error as? TestError)?.message ?? "", ObjectIdentifier(query))) },
            onSettled: { data, error, query in
                settled.append((data as? String, (error as? TestError)?.message, ObjectIdentifier(query)))
            }
        ))
        let clock = env.clock
        let fetch = Task { [client = env.client] in
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 100)
                throw TestError("error")
            }))
        }
        await waitForSleepers(clock, 1)
        await env.advance(100)
        _ = try? await fetch.value
        let query = ObjectIdentifier(env.client.queryCache.find(QueryFilters(queryKey: ["k"]))!)
        XCTAssertEqual(errors.values.map(\.0), ["error"])
        XCTAssertEqual(errors.values.first?.1, query)
        XCTAssertEqual(successes.value, 0)
        XCTAssertEqual(settled.count, 1)
        XCTAssertNil(settled.values.first?.0)
        XCTAssertEqual(settled.values.first?.1, "error")
        XCTAssertEqual(settled.values.first?.2, query)
    }

    func test_TQ_queryCache_12_cacheOnSuccessAndOnSettledOnSuccess() async {
        let successes = Recorder<(Int?, ObjectIdentifier)>()
        let errors = Counter()
        let settled = Recorder<(Int?, Bool, ObjectIdentifier)>()
        let env = TestEnv(queryCacheConfig: QueryCacheConfig(
            onSuccess: { data, query in successes.append((data as? Int, ObjectIdentifier(query))) },
            onError: { _, _ in errors.increment() },
            onSettled: { data, error, query in settled.append((data as? Int, error == nil, ObjectIdentifier(query))) }
        ))
        let fetch = Task { [client = env.client, clock = env.clock] in
            try await client.fetchQuery(sleepingOptions(["k"], clock, delay: 100, 5))
        }
        await waitForSleepers(env.clock, 1)
        await env.advance(100)
        _ = try? await fetch.value
        let query = ObjectIdentifier(env.client.queryCache.find(QueryFilters(queryKey: ["k"]))!)
        XCTAssertEqual(successes.count, 1)
        XCTAssertEqual(successes.values.first?.0, 5)
        XCTAssertEqual(successes.values.first?.1, query)
        XCTAssertEqual(errors.value, 0)
        XCTAssertEqual(settled.count, 1)
        XCTAssertEqual(settled.values.first?.0, 5)
        XCTAssertEqual(settled.values.first?.1, true)
        XCTAssertEqual(settled.values.first?.2, query)
    }
}
