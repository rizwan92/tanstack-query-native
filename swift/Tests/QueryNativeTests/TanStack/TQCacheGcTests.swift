import XCTest
@testable import QueryNative

/// Ports of TanStack `cacheGc.test.tsx` (garbage collection after cache removal).
@MainActor
final class TQCacheGcTests: XCTestCase {
    private func makeEnv() -> TestEnv {
        TestEnv(queries: QueryDefaults(gcTime: 1000, retry: 0), mutations: MutationDefaults(gcTime: 1000))
    }

    func test_TQ_cacheGc_4_onlyReplacementTimerAfterRemovedFetchSettles() async {
        let env = makeEnv()
        let client = env.client
        let latch = Latch()
        let pending = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["replacement"], queryFn: { _ in
                try await latch.wait()
                return "late"
            }))
        }
        await waitUntil { latch.waiterCount == 1 }
        let removed = client.queryCache.query(["replacement"], as: String.self)!
        client.clear()
        client.setQueryData(["replacement"], "replacement")
        do {
            _ = try await pending.value
            XCTFail("the removed fetch must be cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        await settle()
        XCTAssertEqual(client.getQueryData(["replacement"], as: String.self), "replacement")
        XCTAssertFalse(removed.hasGcTimer)
        XCTAssertEqual(env.clock.sleeperCount, 1, "only the replacement query's timer")
        await env.advance(1000)
        XCTAssertTrue(client.queryCache.queries.isEmpty)
    }

    func test_TQ_cacheGc_5_unsubscribeAfterClearLeavesRemovedQueryWithoutTimer() async {
        let env = makeEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["observed"], queryFn: { _ in "data" }))
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["observed"], queryFn: { _ in "data" }, staleTime: .infinite
        ))
        let subscription = observer.subscribe()
        await settle()
        XCTAssertEqual(env.clock.sleeperCount, 0)
        let removed = env.client.queryCache.query(["observed"], as: String.self)!

        env.client.clear()
        subscription.cancel()
        await settle()
        XCTAssertFalse(removed.hasGcTimer, "the removed query schedules no timer")
        XCTAssertTrue(env.client.queryCache.queries.allSatisfy { $0 !== removed })
    }

    func test_TQ_cacheGc_6_unsubscribeInsideCancellationDuringClearLeavesNoTimer() async {
        let env = makeEnv()
        let latch = Latch()
        let subscriptionBox = Box<QuerySubscription?>(nil)
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["aborted"], queryFn: { _ in
            do {
                try await latch.wait()
            } catch {
                let subscription = subscriptionBox.value
                await MainActor.run { subscription?.cancel() }
                throw error
            }
            return "data"
        }))
        subscriptionBox.value = observer.subscribe()
        await waitUntil { latch.waiterCount == 1 }
        let removed = observer.query
        XCTAssertEqual(env.clock.sleeperCount, 0)

        env.client.clear()
        XCTAssertFalse(removed.hasGcTimer)
        await waitUntil { !observer.isSubscribed }
        await settle()
        XCTAssertFalse(removed.hasGcTimer, "unsubscribing from the cancellation schedules nothing on the removed query")
        latch.open()
    }
}
