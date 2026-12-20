import XCTest
@testable import QueryNative

/// Ports of TanStack `queryCache.test.tsx`.
@MainActor
final class TQQueryCacheTests: XCTestCase {
    func test_TQ_queryCache_9_filtersMatchCorrectly() async {
        let env = TestEnv()
        let client = env.client
        let clock = env.clock
        func options(_ key: QueryKey, _ value: String, delay: Int64 = 100) -> QueryOptions<String> {
            QueryOptions(queryKey: key, queryFn: { _ in
                try await clock.sleep(milliseconds: delay)
                return value
            }, gcTime: .infinite)
        }
        let keys: [QueryKey] = [["key1"], ["key2"], [["a": "a", "b": "b"]], ["posts", 1]]
        let fetches = keys.enumerated().map { index, key in
            Task { try await client.fetchQuery(options(key, "data\(index + 1)")) }
        }
        await waitForSleepers(clock, 4)
        await env.advance(100)
        for fetch in fetches { _ = try? await fetch.value }
        await client.invalidateQueries(["key2"])
        let queries = keys.map { client.queryCache.find($0)! }
        let (query1, query2, query3, query4) = (queries[0], queries[1], queries[2], queries[3])

        func found(_ filters: QueryFilters) -> Set<ObjectIdentifier> {
            Set(client.queryCache.findAll(filters).map { ObjectIdentifier($0) })
        }
        func ids(_ queries: (any AnyQuery)...) -> Set<ObjectIdentifier> { Set(queries.map { ObjectIdentifier($0) }) }

        XCTAssertEqual(found(QueryFilters(queryKey: ["key1"])), ids(query1))
        XCTAssertEqual(found(QueryFilters(queryKey: [["key1"]])), ids())
        XCTAssertEqual(found(QueryFilters()), ids(query1, query2, query3, query4))
        XCTAssertEqual(found(QueryFilters(queryKey: ["key1"], type: .inactive)), ids(query1))
        XCTAssertEqual(found(QueryFilters(queryKey: ["key1"], type: .active)), ids())
        XCTAssertEqual(found(QueryFilters(queryKey: ["key1"], stale: true)), ids())
        XCTAssertEqual(found(QueryFilters(queryKey: ["key1"], stale: false)), ids(query1))
        XCTAssertEqual(found(QueryFilters(queryKey: ["key1"], type: .active, stale: false)), ids())
        XCTAssertEqual(found(QueryFilters(queryKey: ["key1"], type: .inactive, stale: false)), ids(query1))
        XCTAssertEqual(found(QueryFilters(queryKey: ["key1"], exact: true, type: .inactive, stale: false)), ids(query1))

        XCTAssertEqual(found(QueryFilters(queryKey: ["key2"])), ids(query2))
        XCTAssertEqual(found(QueryFilters(queryKey: ["key2"], stale: true)), ids(query2))
        XCTAssertEqual(found(QueryFilters(queryKey: ["key2"], stale: false)), ids())
        XCTAssertEqual(found(QueryFilters(queryKey: [["b": "b"]])), ids(query3))
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a"]], exact: false)), ids(query3))
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a"]], exact: true)), ids())
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a", "b": "b"]], exact: true)), ids(query3))
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a", "b": "b"]])), ids(query3))
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a", "b": "b", "c": "c"]])), ids())
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a"]], stale: false)), ids(query3))
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a"]], stale: true)), ids())
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a"]], type: .active)), ids())
        XCTAssertEqual(found(QueryFilters(queryKey: [["a": "a"]], type: .inactive)), ids(query3))
        XCTAssertEqual(found(QueryFilters(predicate: { $0 === query3 })), ids(query3))
        XCTAssertEqual(found(QueryFilters(queryKey: ["posts"])), ids(query4))
        XCTAssertEqual(found(QueryFilters(fetchStatus: .idle)), ids(query1, query2, query3, query4))

        let fetching = Task { try await client.fetchQuery(options(["fetching"], "dataFetching", delay: 20)) }
        await waitForSleepers(clock, 1)
        XCTAssertEqual(found(QueryFilters(fetchStatus: .fetching)), ids(client.queryCache.find(["fetching"])!))
        await env.advance(20)
        _ = try? await fetching.value
        XCTAssertEqual(found(QueryFilters(fetchStatus: .fetching)), ids())
    }

    func test_TQ_queryCache_15_removingStaleInstanceIsNoOp() {
        let env = TestEnv()
        let cache = env.client.queryCache
        let resolved = env.client.resolve(QueryOptions<String>(queryKey: ["k"]))
        let stale = cache.build(resolved)
        cache.remove(stale)
        let current = cache.build(resolved)
        XCTAssertFalse(current === stale)
        let (notifications, subscription) = countNotifications(cache)
        cache.remove(stale)
        XCTAssertTrue(cache.find(["k"]) === current)
        XCTAssertEqual(notifications.value, 0)
        subscription.cancel()
    }
}
