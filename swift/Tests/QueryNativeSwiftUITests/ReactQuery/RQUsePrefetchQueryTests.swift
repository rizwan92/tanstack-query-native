import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Ports of react-query `usePrefetchQuery.test.tsx` (commit 40991b1) to `.prefetchQuery(options)`.
/// Suspense is React-only; the child here is a plain `@Query` that finds the prefetched query.
@MainActor
final class RQUsePrefetchQueryTests: XCTestCase {
    func test_RQ_usePrefetchQuery_1_prefetchesWhenTheQueryDoesNotExist() async {
        let env = SUIEnv()
        let prefetchCalls = Counter()
        let childCalls = Counter()
        let prefetch = sleepingOptions(["prefetch"], env.clock, delay: 10, counter: prefetchCalls) { _ in "prefetchQuery" }
        let child = sleepingOptions(["prefetch"], env.clock, delay: 10, counter: childCalls) { _ in "useSuspenseQuery" }
        let tick = Props(0)
        let log = RenderLog<String>()
        let host = await env.mount {
            Driven(props: tick) { _ in
                QueryProbe(child) { result, _ in log.append(result.data ?? "loading") }
                    .prefetchQuery(prefetch)
            }
        }
        XCTAssertEqual(log.last, "loading")
        XCTAssertEqual(env.client.getQueryState(["prefetch"], as: String.self)?.fetchStatus, .fetching)
        tick.value = 1
        await host.render()
        await env.advance(10, host: host)
        XCTAssertEqual(log.last, "prefetchQuery")
        XCTAssertEqual(prefetchCalls.value, 1, "prefetch starts once, also across re-renders")
        XCTAssertEqual(childCalls.value, 0, "the child joins the prefetch instead of fetching")
    }

    func test_RQ_usePrefetchQuery_2_doesNotPrefetchWhenTheQueryExists() async {
        let env = SUIEnv()
        let calls = Counter()
        let options = sleepingOptions(["cached"], env.clock, delay: 10, counter: calls) { _ in
            "The usePrefetchQuery hook is smart!"
        }
        Task { await env.client.prefetchQuery(options) }
        await ManualQueryClock.settle(50)
        await env.advance(10)
        XCTAssertEqual(calls.value, 1)
        var childOptions = options
        childOptions.staleTime = .value(.infinite)
        let log = RenderLog<String>()
        let host = await env.mount {
            QueryProbe(childOptions) { result, _ in log.append("\(result.fetchStatus) \(result.data ?? "nil")") }
                .prefetchQuery(options)
        }
        await host.render()
        XCTAssertEqual(log.last, "\(FetchStatus.idle) The usePrefetchQuery hook is smart!")
        XCTAssertEqual(calls.value, 1, "no prefetch for a cached query")
    }

    func test_RQ_usePrefetchQuery_3_doesNotRefetchAFailedQuery() async {
        let env = SUIEnv()
        let calls = Counter()
        let options = sleepingOptions(["failed"], env.clock, delay: 10, counter: calls) { call -> String in
            if call == 1 { throw TestError("Oops! Server error!") }
            return "Not an error"
        }
        Task { _ = try? await env.client.fetchQuery(options) }
        await ManualQueryClock.settle(50)
        await env.advance(10)
        XCTAssertEqual(env.client.getQueryState(["failed"], as: String.self)?.status, .error)
        let host = await env.mount { Text(verbatim: "app").prefetchQuery(options) }
        await env.advance(20, host: host)
        XCTAssertEqual(calls.value, 1, "prefetch leaves an errored query alone")
        XCTAssertEqual(env.client.getQueryState(["failed"], as: String.self)?.status, .error)
    }

    func test_RQ_usePrefetchQuery_6_firesEveryPrefetchAtOnce() async {
        let env = SUIEnv()
        let first = sleepingOptions(["first"], env.clock, delay: 10) { _ in "Prefetch is nice!" }
        let second = sleepingOptions(["second"], env.clock, delay: 10) { _ in "Prefetch is really nice!!" }
        let third = sleepingOptions(["third"], env.clock, delay: 10) { _ in "Prefetch does not create waterfalls!!" }
        // No child queries: every fetch below is started by a prefetch, all on the first render.
        let host = await env.mount {
            Text(verbatim: "Loading...")
                .prefetchQuery(first)
                .prefetchQuery(second)
                .prefetchQuery(third)
        }
        for key: QueryKey in [["first"], ["second"], ["third"]] {
            XCTAssertEqual(env.client.getQueryState(key, as: String.self)?.fetchStatus, .fetching)
        }
        await env.advance(10, host: host)
        XCTAssertEqual(env.client.getQueryData(["first"], as: String.self), "Prefetch is nice!")
        XCTAssertEqual(env.client.getQueryData(["second"], as: String.self), "Prefetch is really nice!!")
        XCTAssertEqual(env.client.getQueryData(["third"], as: String.self), "Prefetch does not create waterfalls!!")
    }
}
