import XCTest
@testable import QueryNative

/// A page for the extension test.
struct ExtensionTestPage: Sendable { let items: [Int] }

// Apps put screen helpers in constrained extensions; `data` must resolve there without `self.` or `base.`.
extension InfiniteQueryResult where Page == ExtensionTestPage, Param == Int {
    var allItems: [Int]? { data?.pages.flatMap(\.items) }
    var loadedOnce: Bool { isSuccess && !isPending }
}

@MainActor
final class InfiniteResultExtensionTests: XCTestCase {
    func test_B26_infiniteResultMembersResolveInsideExtensions() {
        let pages = InfiniteData<ExtensionTestPage, Int>(pages: [ExtensionTestPage(items: [1, 2]), ExtensionTestPage(items: [3])], pageParams: [0, 1])
        let base = QueryResult<InfiniteData<ExtensionTestPage, Int>>(
            data: pages, dataUpdatedAt: 1, error: nil, errorUpdatedAt: 0, failureCount: 0, failureReason: nil,
            status: .success, fetchStatus: .idle, isPlaceholderData: false, isStale: false, isFetched: true,
            isFetchedAfterMount: true, isEnabled: true, isInvalidated: false, fetchDirection: nil, refetchAction: nil
        )
        let result = InfiniteQueryResult(base: base, hasNextPage: false, hasPreviousPage: false, fetchNext: nil, fetchPrevious: nil)
        XCTAssertEqual(result.allItems, [1, 2, 3])
        XCTAssertTrue(result.loadedOnce)
    }
}
