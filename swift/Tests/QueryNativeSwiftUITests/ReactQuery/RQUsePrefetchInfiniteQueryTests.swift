import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Three string pages; the function sleeps 10 ms and counts its calls.
private func prefInfOptions(
    _ key: QueryKey, _ clock: ManualQueryClock, data: [String], calls: Counter, staleTime: StaleTime? = nil
) -> InfiniteQueryOptions<String, Int> {
    InfiniteQueryOptions(
        queryKey: key, initialPageParam: 0,
        getNextPageParam: { _, all, _, _ in all.count < data.count ? all.count : nil },
        staleTime: staleTime.map { .value($0) }
    ) { context in
        calls.increment()
        try await clock.sleep(milliseconds: 10)
        return data[context.pageParam]
    }
}

/// Ports of react-query `usePrefetchInfiniteQuery.test.tsx` (commit 40991b1) to `.prefetchInfiniteQuery(_:pages:)`.
/// Suspense is N/A on native: a child `@InfiniteQuery` stands in for `useSuspenseInfiniteQuery`, and its pending
/// state stands in for the Suspense fallback.
@MainActor
final class RQUsePrefetchInfiniteQueryTests: XCTestCase {
    func test_RQ_usePrefetchInfiniteQuery_1_prefetchesWhenQueryStateDoesNotExist() async {
        let env = SUIEnv()
        let data = ["Do you fetch on render?", "Or do you render as you fetch?", "Either way, Tanstack Query helps you!"]
        let calls = Counter()
        let options = prefInfOptions(["prefInf1"], env.clock, data: data, calls: calls)
        let log = RenderLog<[String]?>()
        var observer: InfiniteQueryObserver<String, Int>?
        let host = await env.mount {
            VStack {
                InfiniteProbe(options) { result, current in
                    observer = current
                    log.append(result.data?.pages)
                }
            }
            .prefetchInfiniteQuery(options, pages: data.count)
        }
        await env.advance(30, host: host)
        XCTAssertEqual(log.last, data, "all prefetched pages are shown")
        XCTAssertEqual(log.distinct { $0 }, [nil, data], "one loading state (the fallback), then every page at once")

        // No next page is left, so neither call fetches (nothing waits on the clock).
        for _ in 0..<2 {
            let next = Task { @MainActor in await observer?.fetchNextPage() }
            await env.advance(11, host: host)
            await next.value
        }
        XCTAssertEqual(log.last, data)
        XCTAssertEqual(calls.value, 3)
    }

    func test_RQ_usePrefetchInfiniteQuery_2_showsCachedPagesWithoutLoading() async {
        let env = SUIEnv()
        let data = ["Prefetch rocks!", "No waterfalls, boy!", "Tanstack Query #ftw"]
        let calls = Counter()
        let key: QueryKey = ["prefInf2"]
        let fill = Task { [client = env.client, clock = env.clock] in
            _ = try? await client.fetchInfiniteQuery(prefInfOptions(key, clock, data: data, calls: calls), pages: 3)
        }
        await env.advance(30)
        await fill.value
        let callsBefore = calls.value

        // TanStack's suspense hook applies a minimum staleTime of 1 s; the native child sets it explicitly.
        let options = prefInfOptions(key, env.clock, data: data, calls: calls, staleTime: 1000)
        let log = RenderLog<[String]?>()
        var observer: InfiniteQueryObserver<String, Int>?
        let host = await env.mount {
            VStack {
                InfiniteProbe(options) { result, current in
                    observer = current
                    log.append(result.data?.pages)
                }
            }
            .prefetchInfiniteQuery(options)
        }
        XCTAssertEqual(log.values.first ?? nil, data, "the first frame already shows the cached pages")
        // No next page is left, so neither call fetches (nothing waits on the clock).
        for _ in 0..<2 {
            let next = Task { @MainActor in await observer?.fetchNextPage() }
            await env.advance(11, host: host)
            await next.value
        }
        XCTAssertEqual(log.last, data)
        XCTAssertFalse(log.values.contains { $0 == nil }, "no loading state")
        XCTAssertEqual(calls.value, callsBefore, "nothing was fetched")
    }
}
