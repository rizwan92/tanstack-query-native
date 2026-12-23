import XCTest
@testable import QueryNative

/// A cursor page: its items and the server's cursor for the next page (nil at the end).
private struct CursorPage: Sendable { let items: [Int]; let next: String?; let previous: String? }

/// B27: with an optional cursor (`Param == String?`), returning the page's nil cursor means no page, as TanStack's null does.
@MainActor
final class OptionalCursorTests: XCTestCase {
    func test_B27_nilCursorFromAnOptionalParamEndsThePages() async {
        let env = TestEnv()
        let calls = Box<[String?]>([])
        let options = InfiniteQueryOptions<CursorPage, String?>(
            queryKey: ["cursor"],
            initialPageParam: nil,
            getNextPageParam: { last, _, _, _ in last.next }, // String? promoted to String?? — a nil cursor is .some(nil)
            getPreviousPageParam: { first, _, _, _ in first.previous },
            staleTime: .infinite,
            queryFn: { context in
                calls.update { $0.append(context.pageParam) }
                return context.pageParam == nil
                    ? CursorPage(items: [1, 2], next: "b", previous: nil)
                    : CursorPage(items: [3], next: nil, previous: nil)
            }
        )
        let observer = InfiniteQueryObserver(client: env.client, options: options)
        observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        XCTAssertTrue(observer.result.hasNextPage)
        XCTAssertFalse(observer.result.hasPreviousPage, "a nil previous cursor is no page")

        await observer.result.fetchNextPage()
        XCTAssertEqual(observer.result.data?.pages.flatMap(\.items), [1, 2, 3])
        XCTAssertFalse(observer.result.hasNextPage, "a nil next cursor is no page")

        await observer.result.fetchNextPage()
        XCTAssertEqual(calls.value, [nil, "b"], "no fetch past the end")

        await observer.refetch()
        XCTAssertEqual(calls.value, [nil, "b", nil, "b"], "a refetch stops at the nil cursor too")
    }
}
