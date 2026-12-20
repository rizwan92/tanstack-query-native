import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Holds the latest `@InfiniteQuery` observer a probe rendered (the test's "buttons" call it).
@MainActor
private final class InfQObserverRef<Page: Sendable, Param: Sendable> {
    var observer: InfiniteQueryObserver<Page, Param>?

    /// Runs `action` on the observer in a task (like a click handler that does not await).
    @discardableResult
    func run(_ action: @escaping @MainActor (InfiniteQueryObserver<Page, Param>) async -> Void) -> Task<Void, Never> {
        let observer = observer
        return Task { @MainActor in
            if let observer { await action(observer) }
        }
    }
}

/// Int pages whose function sleeps `delay` ms, records the page param, then returns `transform(pageParam)`.
private func infQIntOptions(
    _ key: QueryKey, _ clock: ManualQueryClock, delay: Int64 = 10, start: Int = 0,
    calls: Box<[Int]>? = nil,
    next: @escaping @Sendable (Int, [Int], Int, [Int]) -> Int? = { last, _, _, _ in last + 1 },
    previous: InfiniteQueryOptions<Int, Int>.PreviousParam? = nil,
    retry: RetryPolicy? = nil, retryDelay: RetryDelay? = nil, staleTime: StaleTime? = nil,
    cancelOnUnsubscribe: Bool? = nil,
    transform: @escaping @Sendable (Int) throws -> Int = { $0 }
) -> InfiniteQueryOptions<Int, Int> {
    InfiniteQueryOptions(
        queryKey: key, initialPageParam: start, getNextPageParam: next, getPreviousPageParam: previous,
        staleTime: staleTime.map { .value($0) }, retry: retry, retryDelay: retryDelay,
        cancelOnUnsubscribe: cancelOnUnsubscribe
    ) { context in
        if let calls { calls.value.append(context.pageParam) }
        try await clock.sleep(milliseconds: delay)
        return try transform(context.pageParam)
    }
}

/// One line per rendered state: pages plus the paging flags most rows assert.
private func infQLine<Page, Param>(_ result: InfiniteQueryResult<Page, Param>) -> String {
    let pages = result.data.map { "\($0.pages)" } ?? "nil"
    return "\(pages) fetching=\(result.isFetching) next=\(result.isFetchingNextPage) "
        + "prev=\(result.isFetchingPreviousPage) success=\(result.isSuccess) hasNext=\(result.hasNextPage)"
}

/// A cursor page for rows 24 and 25.
private struct InfQCursorPage: Sendable, Equatable {
    let items: [Int]
    let nextId: Int?
    let ts: Int
}

/// Row 25: pages of ten items; no next page after `max`, or after `max - 1` once the last page is removed.
private func infQFalsyOptions(
    _ key: QueryKey, _ clock: ManualQueryClock, max: Int, removed: Bool, fetchCount: Counter
) -> InfiniteQueryOptions<InfQCursorPage, Int> {
    InfiniteQueryOptions(
        queryKey: key, initialPageParam: 0, getNextPageParam: { last, _, _, _ in last.nextId }
    ) { context in
        let param = context.pageParam
        let noNext = param == max || (param == max - 1 && removed)
        let ts = fetchCount.increment() - 1
        try await clock.sleep(milliseconds: 10)
        return InfQCursorPage(items: (0..<10).map { param * 10 + $0 }, nextId: noNext ? nil : param + 1, ts: ts)
    }
}

/// Ports of react-query `useInfiniteQuery.test.tsx` (commit 40991b1) to `@InfiniteQuery`.
@MainActor
final class RQUseInfiniteQueryTests: XCTestCase {
    func test_RQ_useInfiniteQuery_1_returnsCorrectStatesForSuccessfulQuery() async {
        let env = SUIEnv()
        let log = RenderLog<InfiniteQueryResult<Int, Int>>()
        let host = await env.mount {
            InfiniteProbe(infQIntOptions(["inf1"], env.clock)) { result, _ in log.append(result) }
        }
        await env.advance(11, host: host)
        let states = log.distinct { infQLine($0) }
        XCTAssertEqual(states.count, 2)
        let first = states[0]
        XCTAssertNil(first.data)
        XCTAssertEqual(first.dataUpdatedAt, 0)
        XCTAssertNil(first.error)
        XCTAssertEqual(first.errorUpdatedAt, 0)
        XCTAssertEqual(first.failureCount, 0)
        XCTAssertNil(first.failureReason)
        XCTAssertFalse(first.hasNextPage)
        XCTAssertFalse(first.hasPreviousPage)
        XCTAssertFalse(first.isError)
        XCTAssertFalse(first.isFetched)
        XCTAssertFalse(first.isFetchedAfterMount)
        XCTAssertTrue(first.isFetching)
        XCTAssertFalse(first.isPaused)
        XCTAssertFalse(first.isFetchNextPageError)
        XCTAssertFalse(first.isFetchingNextPage)
        XCTAssertFalse(first.isFetchPreviousPageError)
        XCTAssertFalse(first.isFetchingPreviousPage)
        XCTAssertTrue(first.isLoading)
        XCTAssertTrue(first.isPending)
        XCTAssertFalse(first.isPlaceholderData)
        XCTAssertFalse(first.isRefetching)
        XCTAssertTrue(first.isStale)
        XCTAssertFalse(first.isSuccess)
        XCTAssertTrue(first.isEnabled)
        XCTAssertEqual(first.status, .pending)
        XCTAssertEqual(first.fetchStatus, .fetching)

        let second = states[1]
        XCTAssertEqual(second.data?.pages, [0])
        XCTAssertEqual(second.data?.pageParams, [0])
        XCTAssertGreaterThan(second.dataUpdatedAt, 0)
        XCTAssertNil(second.error)
        XCTAssertEqual(second.failureCount, 0)
        XCTAssertTrue(second.hasNextPage)
        XCTAssertFalse(second.hasPreviousPage)
        XCTAssertFalse(second.isError)
        XCTAssertTrue(second.isFetched)
        XCTAssertTrue(second.isFetchedAfterMount)
        XCTAssertFalse(second.isFetching)
        XCTAssertFalse(second.isFetchingNextPage)
        XCTAssertFalse(second.isFetchingPreviousPage)
        XCTAssertFalse(second.isLoading)
        XCTAssertFalse(second.isPending)
        XCTAssertFalse(second.isPlaceholderData)
        XCTAssertFalse(second.isRefetching)
        XCTAssertTrue(second.isStale)
        XCTAssertTrue(second.isSuccess)
        XCTAssertEqual(second.status, .success)
        XCTAssertEqual(second.fetchStatus, .idle)
    }

    func test_RQ_useInfiniteQuery_2_fetchNextPageErrorDoesNotThrow() async {
        let env = SUIEnv()
        let ref = InfQObserverRef<Int, Int>()
        let options = infQIntOptions(["inf2"], env.clock, start: 1, retry: 1, retryDelay: 10, transform: { param in
            if param == 2 { throw TestError("error") }
            return param
        })
        let host = await env.mount { InfiniteProbe(options) { _, observer in ref.observer = observer } }
        await env.advance(20, host: host)
        let done = Box(false)
        // `fetchNextPage()` is non-throwing: an error lands in the result, never in the caller.
        let task = ref.run { await $0.fetchNextPage(); done.value = true }
        await env.advance(30, host: host)
        await task.value
        XCTAssertTrue(done.value)
        let result = ref.observer?.result
        XCTAssertEqual(result?.data?.pages, [1])
        XCTAssertTrue(result?.isFetchNextPageError ?? false)
    }

    func test_RQ_useInfiniteQuery_3_keepsPreviousDataWithPlaceholderData() async {
        let env = SUIEnv()
        let order = Props("desc")
        let ref = InfQObserverRef<String, Int>()
        let log = RenderLog<String>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: order) { order in
                InfiniteProbe(InfiniteQueryOptions<String, Int>(
                    queryKey: ["inf3", .string(order)], initialPageParam: 0, getNextPageParam: { _, _, _, _ in 1 },
                    placeholderData: .keepPreviousData
                ) { context in
                    try await clock.sleep(milliseconds: 10)
                    return "\(context.pageParam)-\(order)"
                }) { result, observer in
                    ref.observer = observer
                    let pages = result.data.map { "\($0.pages)" } ?? "nil"
                    log.append("\(pages) fetching=\(result.isFetching) next=\(result.isFetchingNextPage) "
                        + "success=\(result.isSuccess) placeholder=\(result.isPlaceholderData)")
                }
            }
        }
        await env.advance(11, host: host)
        let task = ref.run { await $0.fetchNextPage() }
        await host.render()
        await env.advance(11, host: host)
        await task.value
        order.value = "asc"
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.distinct { $0 }, [
            "nil fetching=true next=false success=false placeholder=false",
            "[\"0-desc\"] fetching=false next=false success=true placeholder=false",
            "[\"0-desc\"] fetching=true next=true success=true placeholder=false",
            "[\"0-desc\", \"1-desc\"] fetching=false next=false success=true placeholder=false",
            "[\"0-desc\", \"1-desc\"] fetching=true next=false success=true placeholder=true",
            "[\"0-asc\"] fetching=false next=false success=true placeholder=false",
        ])
    }

    func test_RQ_useInfiniteQuery_7_fetchesPreviousPage() async {
        let env = SUIEnv()
        let ref = InfQObserverRef<Int, Int>()
        let log = RenderLog<String>()
        let options = infQIntOptions(["inf7"], env.clock, start: 10, previous: { first, _, _, _ in first - 1 })
        let host = await env.mount {
            InfiniteProbe(options) { result, observer in
                ref.observer = observer
                log.append(infQLine(result) + " hasPrev=\(result.hasPreviousPage)")
            }
        }
        await env.advance(11, host: host)
        let task = ref.run { await $0.fetchPreviousPage() }
        await host.render()
        await env.advance(11, host: host)
        await task.value
        XCTAssertEqual(log.distinct { $0 }, [
            "nil fetching=true next=false prev=false success=false hasNext=false hasPrev=false",
            "[10] fetching=false next=false prev=false success=true hasNext=true hasPrev=true",
            "[10] fetching=true next=false prev=true success=true hasNext=true hasPrev=true",
            "[9, 10] fetching=false next=false prev=false success=true hasNext=true hasPrev=true",
        ])
    }

    func test_RQ_useInfiniteQuery_14_secondFetchNextPageDoesNotCancelTheFirst() async {
        // Native `fetchNextPage()` always behaves like TanStack `cancelRefetch: false` (B37).
        let env = SUIEnv()
        let ref = InfQObserverRef<Int, Int>()
        let calls = Box<[Int]>([])
        let cancelled = Counter()
        let clock = env.clock
        let options = InfiniteQueryOptions<Int, Int>(
            queryKey: ["inf14"], initialPageParam: 10, getNextPageParam: { last, _, _, _ in last + 1 }
        ) { context in
            calls.value.append(context.pageParam)
            do { try await clock.sleep(milliseconds: 50) } catch { cancelled.increment(); throw error }
            return context.pageParam
        }
        let host = await env.mount { InfiniteProbe(options) { _, observer in ref.observer = observer } }
        await env.advance(100, host: host)
        let first = ref.run { await $0.fetchNextPage() }
        await env.advance(10, host: host)
        let second = ref.run { await $0.fetchNextPage() }
        await env.advance(50, host: host)
        await first.value
        await second.value
        XCTAssertEqual(calls.value, [10, 11])
        XCTAssertEqual(cancelled.value, 0)
        XCTAssertEqual(ref.observer?.result.data?.pages, [10, 11])
    }

    func test_RQ_useInfiniteQuery_15_keepsFetchingFirstPageWhenFetchMoreIsTriggered() async {
        let env = SUIEnv()
        let ref = InfQObserverRef<Int, Int>()
        let log = RenderLog<String>()
        let calls = Box<[Int]>([])
        let options = infQIntOptions(["inf15"], env.clock, delay: 50, start: 10, calls: calls)
        let host = await env.mount {
            InfiniteProbe(options) { result, observer in
                ref.observer = observer
                log.append(infQLine(result))
            }
        }
        await env.advance(10, host: host)
        let task = ref.run { await $0.fetchNextPage() }
        await env.advance(50, host: host)
        await task.value
        XCTAssertEqual(calls.value, [10])
        XCTAssertEqual(log.distinct { $0 }, [
            "nil fetching=true next=false prev=false success=false hasNext=false",
            "[10] fetching=false next=false prev=false success=true hasNext=true",
        ])
    }

    func test_RQ_useInfiniteQuery_16_stopsFetchingPagesWhenUnmountedMidRefetch() async {
        // Native cancels on unmount only with `cancelOnUnsubscribe: true` (TanStack: a consumed AbortSignal).
        let env = SUIEnv()
        let key: QueryKey = ["inf16"]
        let initial = InfiniteData(pages: [1, 2, 3, 4], pageParams: [0, 1, 2, 3])
        env.client.setQueryData(key, initial)
        let started = Counter()
        let show = Props(true)
        let clock = env.clock
        let options = InfiniteQueryOptions<Int, Int>(
            queryKey: key, initialPageParam: 0,
            getNextPageParam: { _, all, _, _ in all.count == 4 ? nil : all.count },
            cancelOnUnsubscribe: true
        ) { context in
            started.increment()
            try await clock.sleep(milliseconds: 50)
            return context.pageParam * 10
        }
        let host = await env.mount {
            Driven(props: show) { show in
                if show { InfiniteProbe(options) { _, _ in } }
            }
        }
        await env.advance(75, host: host)
        show.value = false
        await host.render()
        await env.advance(50, host: host)
        XCTAssertEqual(started.value, 2, "the second page was cut short and no further page started")
        let state = env.client.getQueryState(key, as: InfiniteData<Int, Int>.self)
        XCTAssertEqual(state?.data?.pages, initial.pages)
        XCTAssertEqual(state?.data?.pageParams, initial.pageParams)
        XCTAssertEqual(state?.status, .success)
        XCTAssertNil(state?.error)
    }

    func test_RQ_useInfiniteQuery_17_setsNewPagesWithTheQueryClient() async {
        let env = SUIEnv()
        let key: QueryKey = ["inf17"]
        let multiplier = Box(1)
        let firstPage = Props(0)
        let ref = InfQObserverRef<Int, Int>()
        let host = await env.mount {
            Driven(props: firstPage) { start in
                InfiniteProbe(infQIntOptions(key, env.clock, start: start, transform: { $0 * multiplier.value })) { _, observer in
                    ref.observer = observer
                }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(ref.observer?.result.data?.pages, [0])
        XCTAssertEqual(ref.observer?.result.data?.pageParams, [0])

        env.client.setQueryData(key, InfiniteData(pages: [7, 8], pageParams: [7, 8]))
        firstPage.value = 7
        await env.advance(11, host: host)
        XCTAssertEqual(ref.observer?.result.data?.pages, [7, 8])
        XCTAssertEqual(ref.observer?.result.data?.pageParams, [7, 8])

        multiplier.value = 2
        let task = ref.run { await $0.refetch() }
        await env.advance(21, host: host)
        await task.value
        XCTAssertEqual(ref.observer?.result.data?.pages, [14, 30])
        XCTAssertEqual(ref.observer?.result.data?.pageParams, [7, 15])
    }

    func test_RQ_useInfiniteQuery_18_onlyRefetchesFirstPageWithInitialData() async {
        // `InfiniteQueryOptions` has no `initialData`; the cache is seeded with the same pages instead.
        let env = SUIEnv()
        let key: QueryKey = ["inf18"]
        env.client.setQueryData(key, InfiniteData(pages: [1], pageParams: [1]))
        let ref = InfQObserverRef<Int, Int>()
        let log = RenderLog<String>()
        let calls = Box<[Int]>([])
        let options = infQIntOptions(key, env.clock, calls: calls)
        let host = await env.mount {
            InfiniteProbe(options) { result, observer in
                ref.observer = observer
                log.append(infQLine(result))
            }
        }
        await env.advance(11, host: host)
        let task = ref.run { await $0.fetchNextPage() }
        await host.render()
        await env.advance(11, host: host)
        await task.value
        XCTAssertEqual(calls.value, [1, 2])
        XCTAssertEqual(log.distinct { $0 }.drop { !$0.contains("fetching=true") }, [
            "[1] fetching=true next=false prev=false success=true hasNext=true",
            "[1] fetching=false next=false prev=false success=true hasNext=true",
            "[1] fetching=true next=true prev=false success=true hasNext=true",
            "[1, 2] fetching=false next=false prev=false success=true hasNext=true",
        ])
    }

    func test_RQ_useInfiniteQuery_19_keepsInitialDataAlongsideRefetchError() async {
        let env = SUIEnv()
        let key: QueryKey = ["inf19"]
        env.client.setQueryData(key, InfiniteData(pages: [1], pageParams: [1]))
        let log = RenderLog<String>()
        let options = infQIntOptions(key, env.clock, transform: { _ in throw TestError("Some error") })
        let host = await env.mount {
            InfiniteProbe(options) { result, _ in
                log.append("\(result.data?.pages ?? []) error=\(result.isError)")
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.distinct { $0 }, ["[1] error=false", "[1] error=true"])
    }

    func test_RQ_useInfiniteQuery_20_hasNextPageFalseWhenNextParamIsNil() async {
        let env = SUIEnv()
        let log = RenderLog<String>()
        let options = infQIntOptions(["inf20"], env.clock, start: 1, next: { _, _, _, _ in nil })
        let host = await env.mount { InfiniteProbe(options) { result, _ in log.append(infQLine(result)) } }
        await env.advance(11, host: host)
        XCTAssertEqual(log.distinct { $0 }, [
            "nil fetching=true next=false prev=false success=false hasNext=false",
            "[1] fetching=false next=false prev=false success=true hasNext=false",
        ])
    }

    func test_RQ_useInfiniteQuery_21_computesHasNextPageFromInitialData() async {
        let env = SUIEnv()
        let key: QueryKey = ["inf21"]
        env.client.setQueryData(key, InfiniteData(pages: [10], pageParams: [10]))
        let log = RenderLog<String>()
        let options = infQIntOptions(key, env.clock, start: 10, next: { last, _, _, _ in last == 10 ? 11 : nil })
        let host = await env.mount { InfiniteProbe(options) { result, _ in log.append(infQLine(result)) } }
        await env.advance(11, host: host)
        XCTAssertEqual(log.distinct { $0 }.drop { !$0.contains("fetching=true") }, [
            "[10] fetching=true next=false prev=false success=true hasNext=true",
            "[10] fetching=false next=false prev=false success=true hasNext=true",
        ])
    }

    func test_RQ_useInfiniteQuery_22_computesHasNextPageFalseFromInitialData() async {
        let env = SUIEnv()
        let key: QueryKey = ["inf22"]
        env.client.setQueryData(key, InfiniteData(pages: [10], pageParams: [10]))
        let log = RenderLog<String>()
        let options = infQIntOptions(key, env.clock, start: 10, next: { _, _, _, _ in nil })
        let host = await env.mount { InfiniteProbe(options) { result, _ in log.append(infQLine(result)) } }
        await env.advance(11, host: host)
        XCTAssertEqual(log.distinct { $0 }.drop { !$0.contains("fetching=true") }, [
            "[10] fetching=true next=false prev=false success=true hasNext=false",
            "[10] fetching=false next=false prev=false success=true hasNext=false",
        ])
    }

    func test_RQ_useInfiniteQuery_24_buildsFreshCursorsOnRefetch() async {
        let env = SUIEnv()
        let key: QueryKey = ["inf24"]
        let items = Box(Array(0..<15))
        let fetchCount = Counter()
        let ref = InfQObserverRef<InfQCursorPage, Int>()
        let clock = env.clock
        let options = InfiniteQueryOptions<InfQCursorPage, Int>(
            queryKey: key, initialPageParam: 0, getNextPageParam: { last, _, _, _ in last.nextId }
        ) { context in
            let ts = fetchCount.increment() - 1
            try await clock.sleep(milliseconds: 10)
            let cursor = context.pageParam
            let all = items.value
            return InfQCursorPage(items: Array(all[min(cursor, all.count)..<min(cursor + 3, all.count)]), nextId: cursor + 3, ts: ts)
        }
        let host = await env.mount { InfiniteProbe(options) { _, observer in ref.observer = observer } }
        func pages() -> [InfQCursorPage] { ref.observer?.result.data?.pages ?? [] }
        func allItems() -> [Int] { pages().flatMap(\.items) }

        XCTAssertTrue(ref.observer?.result.isPending ?? false)
        await env.advance(11, host: host)
        XCTAssertEqual(pages().map(\.ts), [0])
        XCTAssertTrue(allItems().contains(2))

        for expected in [[0, 1], [0, 1, 2]] {
            let task = ref.run { await $0.fetchNextPage() }
            await host.render()
            XCTAssertTrue(ref.observer?.result.isFetchingNextPage ?? false)
            await env.advance(11, host: host)
            await task.value
            XCTAssertEqual(pages().map(\.ts), expected)
        }
        XCTAssertTrue(allItems().contains(8))

        var task = ref.run { await $0.refetch() }
        await host.render()
        XCTAssertFalse(ref.observer?.result.isFetchingNextPage ?? true)
        await env.advance(31, host: host)
        await task.value
        XCTAssertEqual(pages().map(\.ts), [3, 4, 5])
        XCTAssertEqual(allItems().filter { $0 == 4 }.count, 1)

        items.value.remove(at: 4)
        task = Task { await env.client.invalidateQueries(key) }
        await host.render()
        XCTAssertTrue(ref.observer?.result.isFetching ?? false)
        await env.advance(31, host: host)
        await task.value
        XCTAssertEqual(pages().map(\.ts), [6, 7, 8])
        XCTAssertTrue(allItems().contains(9), "cursors were rebuilt from the fresh pages")
        XCTAssertFalse(allItems().contains(4))
    }

    func test_RQ_useInfiniteQuery_25_computesHasNextPageForFalsyValueOnRefetch() async {
        let env = SUIEnv()
        let key: QueryKey = ["inf25"]
        let max = 2
        let removedLastPage = Props(false)
        let fetchCount = Counter()
        let ref = InfQObserverRef<InfQCursorPage, Int>()
        let clock = env.clock
        let host = await env.mount {
            Driven(props: removedLastPage) { removed in
                InfiniteProbe(infQFalsyOptions(key, clock, max: max, removed: removed, fetchCount: fetchCount)) { _, observer in ref.observer = observer }
            }
        }
        func pages() -> [InfQCursorPage] { ref.observer?.result.data?.pages ?? [] }

        await env.advance(11, host: host)
        XCTAssertEqual(pages().map(\.ts), [0])
        for _ in 0..<2 {
            let task = ref.run { await $0.fetchNextPage() }
            await host.render()
            XCTAssertTrue(ref.observer?.result.isFetchingNextPage ?? false)
            await env.advance(11, host: host)
            await task.value
        }
        XCTAssertEqual(pages().map(\.ts), [0, 1, 2])
        XCTAssertTrue(pages().flatMap(\.items).contains(29))
        XCTAssertFalse(ref.observer?.result.hasNextPage ?? true)

        removedLastPage.value = true
        await host.render()
        let task = ref.run { await $0.refetch() }
        await host.render()
        let result = ref.observer?.result
        XCTAssertTrue((result?.isFetching ?? false) && !(result?.isFetchingNextPage ?? true))
        await env.advance(21, host: host)
        await task.value
        XCTAssertEqual(pages().map(\.ts), [3, 4])
        XCTAssertFalse(pages().flatMap(\.items).contains(29))
        XCTAssertFalse(ref.observer?.result.hasNextPage ?? true)
    }

    func test_RQ_useInfiniteQuery_26_cancelsQueryFunctionWithoutSubscriptions() async {
        // Native cancels on the last unsubscribe only with `cancelOnUnsubscribe: true` (D20).
        let env = SUIEnv()
        let visible = Props(true)
        let cancelled = Counter()
        let clock = env.clock
        let options = InfiniteQueryOptions<String, Int>(
            queryKey: ["inf26"], initialPageParam: 0, getNextPageParam: { _, _, _, _ in nil },
            cancelOnUnsubscribe: true
        ) { _ in
            do { try await clock.sleep(milliseconds: 1000) } catch { cancelled.increment(); throw error }
            return "OK"
        }
        let log = RenderLog<QueryStatus>()
        let host = await env.mount {
            Driven(props: visible) { visible in
                if visible { InfiniteProbe(options) { result, _ in log.append(result.status) } }
            }
        }
        XCTAssertEqual(log.last, .pending)
        visible.value = false
        await host.render()
        await waitUntil("query function cancelled", host: host) { cancelled.value == 1 }
    }

    func test_RQ_useInfiniteQuery_28_skipTokenDoesNotFetchUntilReplaced() async {
        let env = SUIEnv()
        let key: QueryKey = ["inf28"]
        let postId = Props<String?>(nil)
        let calls = Counter()
        let clock = env.clock
        let log = RenderLog<String>()
        let host = await env.mount {
            Driven(props: postId) { postId in
                let options: InfiniteQueryOptions<String, Int> = postId != nil
                    ? InfiniteQueryOptions(queryKey: key, initialPageParam: 0, getNextPageParam: { _, _, _, _ in 12 }) {
                        context in
                        calls.increment()
                        try await clock.sleep(milliseconds: 10)
                        return "comments for 1 page \(context.pageParam)"
                    }
                    : InfiniteQueryOptions(
                        queryKey: key, initialPageParam: 0, getNextPageParam: { _, _, _, _ in 12 }, queryFn: .skip
                    )
                InfiniteProbe(options) { result, _ in
                    log.append("fetching=\(result.isFetching) pages=\(result.data?.pages.joined(separator: ", ") ?? "none")")
                }
            }
        }
        XCTAssertEqual(log.last, "fetching=false pages=none")
        await env.advance(11, host: host)
        XCTAssertEqual(calls.value, 0)
        XCTAssertEqual(log.last, "fetching=false pages=none")

        postId.value = "1"
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(log.last, "fetching=false pages=comments for 1 page 0")
    }
}
