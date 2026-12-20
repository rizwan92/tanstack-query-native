import XCTest
@testable import QueryNative

/// The `watch` streams used by UIKit / TCA / plain Swift code.
@MainActor
final class StreamTests: XCTestCase {
    func test_B03_watchStreamDeliversWritesAndUnsubscribesOnEnd() async {
        let env = TestEnv()
        let client = env.client
        let options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in 1 }, staleTime: .infinite)
        let stream = client.watch(options)
        let reader = Task { () -> [Int?] in
            var seen: [Int?] = []
            for await result in stream {
                seen.append(result.data)
                if result.data == 2 { break }
            }
            return seen
        }
        await waitUntil { client.getQueryData(["n"], as: Int.self) == 1 }
        await settle()
        client.setQueryData(["n"], 2)
        let seen = await reader.value
        XCTAssertEqual(seen.first ?? 0, nil)
        XCTAssertEqual(seen.last, 2)
        XCTAssertTrue(seen.contains(1))
        await waitUntil { client.queryCache.find(["n"])?.observerCount == 0 }
    }

    func test_B21_watchWithSelect() async {
        let env = TestEnv()
        let stream = env.client.watch(
            QueryOptions<[String]>(queryKey: ["list"], queryFn: { _ in ["a", "b"] }), select: { $0.count }
        )
        var last: Int?
        for await result in stream where result.isSuccess {
            last = result.data
            break
        }
        XCTAssertEqual(last, 2)
    }

    func test_B34_watchInfiniteQuery() async {
        let env = TestEnv()
        let options = InfiniteQueryOptions<Int, Int>(
            queryKey: ["pages"],
            initialPageParam: 1,
            getNextPageParam: { _, _, last, _ in last < 3 ? last + 1 : nil },
            queryFn: { $0.pageParam * 10 }
        )
        let stream = env.client.watch(options)
        var pages: [Int] = []
        for await result in stream where result.isSuccess {
            pages = result.data?.pages ?? []
            if pages.count == 1 {
                Task { await result.fetchNextPage() }
            } else {
                break
            }
        }
        XCTAssertEqual(pages, [10, 20])
    }

    func test_B12_cancellingTheConsumerUnsubscribes() async {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["poll"], counter: counter, staleTime: .infinite) { $0 }
        options.refetchInterval = .milliseconds(1000)
        let stream = env.client.watch(options)
        let consumer = Task { for await _ in stream {} }
        await waitUntil { env.client.queryCache.find(["poll"])?.observerCount == 1 }
        await waitUntil { counter.value == 1 }
        consumer.cancel()
        await consumer.value
        await waitUntil { env.client.queryCache.find(["poll"])?.observerCount == 0 }
        await env.advance(5000)
        XCTAssertEqual(counter.value, 1, "no polling after the consumer ends")
    }
}
