import XCTest
@testable import QueryNative

/// Ports of TanStack `removable.test.tsx` (gcTime and the garbage-collection timer of a query).
@MainActor
final class TQRemovableTests: XCTestCase {
    func test_TQ_removable_1_defaultGcTimeIsFiveMinutes() {
        let env = TestEnv()
        env.client.setQueryData(["k"], 1)
        XCTAssertEqual(env.client.queryCache.query(["k"], as: Int.self)?.options.gcTime, .minutes(5))
    }

    func test_TQ_removable_3_explicitSmallerGcTimeIsUsed() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in 1 }, gcTime: 1000))
        XCTAssertEqual(env.client.queryCache.query(["k"], as: Int.self)?.options.gcTime, .milliseconds(1000))
        await env.advance(1000)
        XCTAssertNil(env.client.queryCache.find(["k"]))
    }

    func test_TQ_removable_7_infiniteGcTimeSchedulesNothing() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<Int>(queryKey: ["k"], queryFn: { _ in 1 }, gcTime: .infinite))
        let query = env.client.queryCache.query(["k"], as: Int.self)!
        XCTAssertFalse(query.hasGcTimer)
        XCTAssertEqual(env.clock.sleeperCount, 0)
        await env.advance(24 * 60 * 60 * 1000)
        XCTAssertNotNil(env.client.queryCache.find(["k"]))
    }

    func test_TQ_removable_8_rescheduleReplacesThePreviousTimer() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(
            queryKey: ["k"], queryFn: { _ in 1 }, staleTime: .infinite, gcTime: 1000
        ))
        observer.subscribe().cancel()
        await waitUntil { env.client.getQueryData(["k"], as: Int.self) == 1 }
        await env.advance(500)
        observer.subscribe().cancel()
        await settle()
        XCTAssertEqual(env.clock.sleeperCount, 1, "the second schedule cleared the first timer")
        await env.advance(600)
        XCTAssertNotNil(env.client.queryCache.find(["k"]))
        await env.advance(400)
        XCTAssertNil(env.client.queryCache.find(["k"]))
    }

    func test_TQ_removable_12_removedQueryClearsItsTimer() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], 1)
        let query = env.client.queryCache.query(["k"], as: Int.self)!
        await settle()
        XCTAssertTrue(query.hasGcTimer)
        env.client.removeQueries(["k"])
        await settle()
        XCTAssertFalse(query.hasGcTimer)
        XCTAssertEqual(env.clock.sleeperCount, 0)
    }
}
