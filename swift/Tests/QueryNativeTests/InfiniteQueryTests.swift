import XCTest
@testable import QueryNative

/// B33–B37: infinite queries.
@MainActor
final class InfiniteQueryTests: XCTestCase {
    /// Pages of 10 numbers from a server with `total` items; the param is the page's start offset.
    private func options(
        total: Box<Int> = Box(30),
        version: Box<Int> = Box(1),
        calls: Box<[Int]> = Box([]),
        latch: Box<Latch?> = Box(nil),
        maxPages: Int? = nil
    ) -> InfiniteQueryOptions<[Int], Int> {
        InfiniteQueryOptions<[Int], Int>(
            queryKey: ["feed"],
            initialPageParam: 0,
            getNextPageParam: { last, _, lastParam, _ in
                let next = lastParam + 10
                return last.isEmpty || next >= total.value ? nil : next
            },
            getPreviousPageParam: { _, _, firstParam, _ in firstParam > -20 ? firstParam - 10 : nil },
            maxPages: maxPages,
            staleTime: .infinite,
            queryFn: { context in
                calls.update { $0.append(context.pageParam) }
                if let gate = latch.value { try await gate.wait() }
                let start = context.pageParam
                return (start..<(start + 10)).map { $0 * version.value }
            }
        )
    }

    func test_B33_firstFetchLoadsInitialPage() async {
        let env = TestEnv()
        let calls = Box<[Int]>([])
        let observer = InfiniteQueryObserver(client: env.client, options: options(calls: calls))
        observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(observer.result.data?.pages.count, 1)
        XCTAssertEqual(observer.result.data?.pageParams, [0])
        XCTAssertEqual(observer.result.data?.pages.first?.first, 0)
        XCTAssertEqual(calls.value, [0])
        XCTAssertTrue(observer.result.hasNextPage)
    }

    func test_B34_nextAppendsPreviousPrependsAndHasNextPage() async {
        let env = TestEnv()
        let observer = InfiniteQueryObserver(client: env.client, options: options(total: Box(20)))
        observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        await observer.result.fetchNextPage()
        XCTAssertEqual(observer.result.data?.pageParams, [0, 10])
        XCTAssertEqual(observer.result.data?.pages.last?.first, 10)
        XCTAssertFalse(observer.result.hasNextPage, "getNextPageParam returned nil")

        XCTAssertTrue(observer.result.hasPreviousPage)
        await observer.fetchPreviousPage()
        XCTAssertEqual(observer.result.data?.pageParams, [-10, 0, 10])
        XCTAssertEqual(observer.result.data?.pages.first?.first, -10)
        await observer.fetchPreviousPage()
        XCTAssertFalse(observer.result.hasPreviousPage)
    }

    func test_B35_refetchReloadsEveryPageInOrder() async {
        let env = TestEnv()
        let total = Box(40)
        let version = Box(1)
        let calls = Box<[Int]>([])
        let observer = InfiniteQueryObserver(
            client: env.client, options: options(total: total, version: version, calls: calls)
        )
        observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        await observer.fetchNextPage()
        await observer.fetchNextPage()
        XCTAssertEqual(observer.result.data?.pageParams, [0, 10, 20])

        calls.value = []
        version.value = 2
        await observer.refetch()
        XCTAssertEqual(calls.value, [0, 10, 20], "every loaded page, in order")
        XCTAssertEqual(observer.result.data?.pages.map { $0.first }, [0, 20, 40])

        calls.value = []
        total.value = 20
        await env.client.invalidateQueries(["feed"])
        XCTAssertEqual(calls.value, [0, 10], "stops when the next param becomes nil")
        XCTAssertEqual(observer.result.data?.pageParams, [0, 10])
    }

    func test_B36_maxPagesDropsFromTheOtherEnd() async {
        let env = TestEnv()
        let observer = InfiniteQueryObserver(client: env.client, options: options(total: Box(100), maxPages: 2))
        observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        await observer.fetchNextPage()
        await observer.fetchNextPage()
        XCTAssertEqual(observer.result.data?.pageParams, [10, 20])
        XCTAssertEqual(observer.result.data?.pages.count, 2)
        await observer.fetchPreviousPage()
        XCTAssertEqual(observer.result.data?.pageParams, [0, 10])
    }

    func test_B37_fetchNextPageWhileFetchingIsIgnored() async {
        let env = TestEnv()
        let calls = Box<[Int]>([])
        let latch = Box<Latch?>(nil)
        let observer = InfiniteQueryObserver(client: env.client, options: options(calls: calls, latch: latch))
        observer.subscribe()
        await waitUntil { observer.result.isSuccess }

        let gate = Latch()
        latch.value = gate
        let first = Task { await observer.fetchNextPage() }
        await waitUntil { gate.waiterCount == 1 }
        XCTAssertTrue(observer.result.isFetchingNextPage)
        XCTAssertFalse(observer.result.isFetchingPreviousPage)
        await observer.fetchNextPage()
        await observer.fetchPreviousPage()
        gate.open()
        await first.value
        XCTAssertEqual(calls.value, [0, 10])
        XCTAssertEqual(observer.result.data?.pageParams, [0, 10])
        XCTAssertFalse(observer.result.isFetchingNextPage)
    }
}
