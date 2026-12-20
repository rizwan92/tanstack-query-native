import XCTest
@testable import QueryNative

private struct PageCall: Equatable, Sendable {
    let pageParam: Int
    let direction: FetchDirection
}

/// Ports of TanStack `infiniteQueryBehavior.test.tsx`.
@MainActor
final class TQInfiniteQueryBehaviorTests: XCTestCase {
    func test_TQ_infiniteQueryBehavior_2_maxPagesLimitsPages() async {
        let env = TestEnv()
        let calls = Box<[PageCall]>([])
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["k"], initialPageParam: 1,
            getNextPageParam: { last, _, _, _ in last + 1 },
            getPreviousPageParam: { first, _, _, _ in first - 1 },
            maxPages: 2,
            queryFn: { context in
                calls.update { $0.append(PageCall(pageParam: context.pageParam, direction: context.direction)) }
                return context.pageParam
            }
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data?.pages == [1] }
        XCTAssertEqual(calls.value, [PageCall(pageParam: 1, direction: .forward)])
        XCTAssertFalse(observer.result.isFetching)

        func step(_ action: () async -> Void, expect call: PageCall, pages: [Int], params: [Int]) async {
            calls.value = []
            await action()
            XCTAssertEqual(calls.value, [call])
            XCTAssertFalse(observer.result.isFetching)
            XCTAssertEqual(observer.result.data?.pages, pages)
            XCTAssertEqual(observer.result.data?.pageParams, params)
        }
        await step({ await observer.fetchNextPage() }, expect: PageCall(pageParam: 2, direction: .forward), pages: [1, 2], params: [1, 2])
        await step({ await observer.fetchPreviousPage() }, expect: PageCall(pageParam: 0, direction: .backward), pages: [0, 1], params: [0, 1])
        await step({ await observer.fetchPreviousPage() }, expect: PageCall(pageParam: -1, direction: .backward), pages: [-1, 0], params: [-1, 0])
        await step({ await observer.fetchNextPage() }, expect: PageCall(pageParam: 1, direction: .forward), pages: [0, 1], params: [0, 1])

        calls.value = []
        await observer.refetch()
        XCTAssertEqual(calls.value, [PageCall(pageParam: 0, direction: .forward), PageCall(pageParam: 1, direction: .forward)],
                       "only the two kept pages are refetched")
        subscription.cancel()
    }

    func test_TQ_infiniteQueryBehavior_4_cancelledRefetchFetchesNoMorePages() async {
        let env = TestEnv()
        let calls = Counter()
        let blocking = Box(false)
        let latch = Latch()
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["k"], initialPageParam: 1,
            getNextPageParam: { last, _, _, _ in last + 1 },
            getPreviousPageParam: { first, _, _, _ in first - 1 },
            queryFn: { context in
                calls.increment()
                if blocking.value { try await latch.wait() }
                return context.pageParam
            }
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data?.pages == [1] }
        await observer.fetchNextPage()
        XCTAssertEqual(observer.result.data?.pages, [1, 2])
        XCTAssertEqual(calls.value, 2)

        blocking.value = true
        let refetch = Task { await observer.refetch() }
        await waitUntil { latch.waiterCount == 1 }
        XCTAssertTrue(observer.result.isFetching)
        XCTAssertFalse(observer.result.isError)
        await env.client.cancelQueries(["k"])
        await refetch.value
        await settle()
        XCTAssertEqual(calls.value, 3, "the second page is not fetched after the cancel")
        XCTAssertFalse(observer.result.isFetching)
        XCTAssertFalse(observer.result.isError, "a plain cancel leaves no error (D30)")
        XCTAssertEqual(observer.result.data?.pages, [1, 2])
        XCTAssertEqual(observer.result.data?.pageParams, [1, 2])
        subscription.cancel()
    }

    private struct Response: Equatable, Sendable {
        let items: [String]
        let nextToken: Int?
    }

    func test_TQ_infiniteQueryBehavior_6_pageErrorWithRetryRetriesOnlyThatPage() async {
        let env = TestEnv()
        let clock = env.clock
        let errorCount = Box(0)
        let fakeData = [
            Response(items: ["item-1"], nextToken: 1), Response(items: ["item-2"], nextToken: 2),
            Response(items: ["item-3"], nextToken: 3), Response(items: ["item-4"], nextToken: nil),
        ]
        let calls = Box<[Int]>([])
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Response, Int>(
            queryKey: ["k"], initialPageParam: 1,
            getNextPageParam: { last, _, _, _ in last.nextToken },
            staleTime: 0, gcTime: .infinite, retry: 5, retryDelay: 10,
            queryFn: { context in
                let token = context.pageParam
                calls.update { $0.append(token) }
                try await clock.sleep(milliseconds: 10)
                let fail: Bool = errorCount.update { count in
                    guard token == 2, count < 3 else { return false }
                    count += 1
                    return true
                }
                if fail { throw TestError("429") }
                return fakeData[token]
            }
        ))
        func fetchNext() async -> [Int]? {
            let done = Box(false)
            let task = Task {
                await observer.fetchNextPage()
                done.value = true
            }
            for _ in 0..<100 {
                await waitUntil { done.value || clock.workSleeperCount > 0 }
                if done.value { break }
                await env.advance(10)
            }
            await task.value
            return env.client.getQueryData(["k"], as: InfiniteData<Response, Int>.self)?.pageParams
        }
        let page1 = await fetchNext()
        XCTAssertEqual(page1, [1])
        let page2 = await fetchNext()
        XCTAssertEqual(page2, [1, 2])
        XCTAssertEqual(calls.value, [1, 2, 2, 2, 2], "only the failing page is retried")
        let page3 = await fetchNext()
        XCTAssertEqual(page3, [1, 2, 3])

        errorCount.value = 0
        calls.value = []
        let again = await fetchNext()
        XCTAssertEqual(again, [1, 2, 3])
        XCTAssertEqual(calls.value, [], "no next page: nothing is fetched, nothing restarts from page one")
    }

    func test_TQ_infiniteQueryBehavior_7_nilInitialPageParamStillFetches() async {
        let env = TestEnv()
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<String, Int?>(
            queryKey: ["k"], initialPageParam: nil,
            getNextPageParam: { _, _, _, _ in nil },
            queryFn: { _ in "data" }
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data != nil }
        XCTAssertFalse(observer.result.isFetching)
        XCTAssertEqual(observer.result.data, InfiniteData(pages: ["data"], pageParams: [nil]))
        subscription.cancel()
    }

    func test_TQ_infiniteQueryBehavior_8_refetchKeepsStoredNilFirstParam() async {
        let env = TestEnv()
        let params = Box<[String?]>([])
        func options(_ initial: String?) -> InfiniteQueryOptions<String, String?> {
            InfiniteQueryOptions(
                queryKey: ["k"], initialPageParam: initial, getNextPageParam: { _, _, _, _ in nil },
                queryFn: { context in
                    params.update { $0.append(context.pageParam) }
                    return String(describing: context.pageParam)
                }
            )
        }
        _ = try? await env.client.fetchQuery(options(nil).queryOptions)
        _ = try? await env.client.fetchQuery(options("replacement").queryOptions)
        XCTAssertEqual(params.value, [nil, nil])
    }

    func test_TQ_infiniteQueryBehavior_9_nilNextParamFetchesNothing() async {
        let env = TestEnv()
        let calls = Counter()
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["k"], initialPageParam: 1,
            getNextPageParam: { last, _, _, _ in last == 1 ? nil : last + 1 },
            queryFn: { context in
                calls.increment()
                return context.pageParam
            }
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data?.pages == [1] }
        await observer.fetchNextPage()
        XCTAssertFalse(observer.result.isFetching)
        XCTAssertEqual(observer.result.data, InfiniteData(pages: [1], pageParams: [1]))
        XCTAssertEqual(calls.value, 1)
        subscription.cancel()
    }
}
