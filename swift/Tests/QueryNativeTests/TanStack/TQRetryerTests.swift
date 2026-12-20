import XCTest
@testable import QueryNative

/// Ports of TanStack `retryer.test.tsx`, through queries (the retry loop is internal).
@MainActor
final class TQRetryerTests: XCTestCase {
    func test_TQ_retryer_4_synchronousThrowIsRetried() async throws {
        let env = TestEnv()
        let counter = Counter()
        let client = env.client
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["sync"], queryFn: { _ in
                if counter.increment() == 1 { throw TestError("sync throw") }
                return "success"
            }, gcTime: .infinite, retry: 1))
        }
        await waitForSleepers(env.clock, 1)
        await env.advance(5000)
        let value = try await fetch.value
        XCTAssertEqual(value, "success")
        XCTAssertEqual(counter.value, 2)
    }

    func test_TQ_retryer_5_defaultBackoffIsExponentialCappedAt30s() async throws {
        let env = TestEnv()
        let counter = Counter()
        let client = env.client
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["backoff"], queryFn: { _ in
                if counter.increment() < 7 { throw TestError("failed") }
                return "success"
            }, gcTime: .infinite, retry: .predicate { _, _ in true }))
        }
        for (index, delay) in [Int64(1000), 2000, 4000, 8000, 16000, 30000].enumerated() {
            await waitForSleepers(env.clock, 1)
            XCTAssertEqual(counter.value, index + 1)
            await env.advance(delay - 1)
            XCTAssertEqual(counter.value, index + 1, "retry \(index) waits \(delay) ms")
            await env.advance(1)
            await waitUntil { counter.value == index + 2 }
        }
        let value = try await fetch.value
        XCTAssertEqual(value, "success")
    }

    func test_TQ_retryer_7_cancelAfterSuccessIsNoOp() async throws {
        let env = TestEnv()
        let value = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["done"], queryFn: { _ in "success" }))
        XCTAssertEqual(value, "success")
        await env.client.cancelQueries(["done"])
        let state = env.client.getQueryState(["done"], as: String.self)
        XCTAssertEqual(state?.data, "success")
        XCTAssertEqual(state?.status, .success)
        XCTAssertEqual(state?.fetchStatus, .idle)
    }

    func test_TQ_retryer_8_leavingRejectsPendingRetryWithLastError() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["stop"], queryFn: { _ in
            counter.increment()
            throw TestError("failed")
        }, retry: 1))
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        XCTAssertEqual(counter.value, 1)
        subscription.cancel()
        await env.advance(5000)
        await settle()
        let state = env.client.getQueryState(["stop"], as: Int.self)
        XCTAssertEqual(state?.error as? TestError, TestError("failed"))
        XCTAssertEqual(state?.status, .error)
        XCTAssertEqual(counter.value, 1)
    }

    func test_TQ_retryer_9_resubscribingBeforeTheRetryContinuesIt() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["again"], queryFn: { _ in
            if counter.increment() == 1 { throw TestError("failed") }
            return "success"
        }, retry: 1))
        let first = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        first.cancel()
        let second = observer.subscribe()
        await env.advance(5000)
        await waitUntil { observer.result.data == "success" }
        XCTAssertEqual(counter.value, 2)
        second.cancel()
    }
}
