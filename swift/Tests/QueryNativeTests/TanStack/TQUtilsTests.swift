import XCTest
@testable import QueryNative

/// Ports of TanStack `utils.test.tsx` (partialMatchKey, matchMutation, addToArray, hashKey).
@MainActor
final class TQUtilsTests: XCTestCase {
    private let nested: QueryKeyPart = ["a": ["b": "b"], "c": "c", "d": [["d": "d "]]]
    private let nestedEmptyList: QueryKeyPart = ["a": ["b": "b"], "c": "c", "d": []]

    func test_TQ_utils_21_partialMatchWhenAIncludesB() {
        XCTAssertTrue(QueryKey([nested]).starts(with: QueryKey([nestedEmptyList])))
    }

    func test_TQ_utils_22_noMatchWhenADoesNotIncludeB() {
        XCTAssertFalse(QueryKey([nestedEmptyList]).starts(with: QueryKey([nested])))
    }

    func test_TQ_utils_24_shorterKeyDoesNotMatchLongerFilter() {
        XCTAssertFalse(QueryKey([1]).starts(with: [1, nil]))
        XCTAssertFalse(QueryKey([1]).starts(with: [1, 2]))
    }

    func test_TQ_utils_25_nullPartDoesNotMatchValue() {
        XCTAssertFalse(QueryKey([nil]).starts(with: QueryKey([nested])))
    }

    func test_TQ_utils_26_nestedNullDoesNotMatchValue() {
        let a: QueryKeyPart = ["a": nil, "c": "c", "d": []]
        XCTAssertFalse(QueryKey([a]).starts(with: QueryKey([nested])))
    }

    func test_TQ_utils_27_valueDoesNotMatchNullFilter() {
        XCTAssertFalse(QueryKey([nestedEmptyList]).starts(with: [nil]))
    }

    func test_TQ_utils_28_nestedValueDoesNotMatchNullFilter() {
        let b: QueryKeyPart = ["a": nil, "c": "c", "d": [["d": "d "]]]
        XCTAssertFalse(QueryKey([nestedEmptyList]).starts(with: QueryKey([b])))
    }

    func test_TQ_utils_30_listDoesNotMatchEmptyMap() {
        XCTAssertFalse(QueryKey(["todos", ["a"]]).starts(with: ["todos", [:]]))
    }

    func test_TQ_utils_56_mutationWithoutKeyNeverMatchesKeyFilter() async {
        let env = TestEnv()
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { value, _ in value }
        ))
        _ = try? await observer.mutateAsync(1)
        let mutation = env.client.mutationCache.mutations[0]
        XCTAssertNil(mutation.mutationKey)
        XCTAssertFalse(MutationFilters(mutationKey: ["any"]).matches(mutation))
        XCTAssertTrue(MutationFilters().matches(mutation))
    }

    private func pagesObserver(
        _ env: TestEnv, maxPages: Int, pages: [Int]
    ) -> InfiniteQueryObserver<Int, Int> {
        env.client.setQueryData(["pages"], InfiniteData(pages: pages, pageParams: pages))
        return InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["pages"], initialPageParam: 1,
            getNextPageParam: { last, _, _, _ in last + 1 },
            getPreviousPageParam: { first, _, _, _ in first - 1 },
            maxPages: maxPages,
            queryFn: { $0.pageParam }
        ))
    }

    private func pages(_ env: TestEnv) -> [Int]? {
        env.client.getQueryData(["pages"], as: InfiniteData<Int, Int>.self)?.pages
    }

    func test_TQ_utils_60_appendKeepsLastMaxWhenAlreadyOverMax() async {
        let env = TestEnv()
        let observer = pagesObserver(env, maxPages: 3, pages: [1, 2, 3, 4, 5])
        await observer.fetchNextPage()
        XCTAssertEqual(pages(env), [4, 5, 6])
    }

    func test_TQ_utils_61_appendWithMaxZeroKeepsAll() async {
        let env = TestEnv()
        let observer = pagesObserver(env, maxPages: 0, pages: [1, 2, 3])
        await observer.fetchNextPage()
        XCTAssertEqual(pages(env), [1, 2, 3, 4])
    }

    func test_TQ_utils_65_prependKeepsFirstMaxWhenAlreadyOverMax() async {
        let env = TestEnv()
        let observer = pagesObserver(env, maxPages: 3, pages: [1, 2, 3, 4, 5])
        await observer.fetchPreviousPage()
        XCTAssertEqual(pages(env), [0, 1, 2])
    }

    func test_TQ_utils_66_prependWithMaxZeroKeepsAll() async {
        let env = TestEnv()
        let observer = pagesObserver(env, maxPages: 0, pages: [1, 2, 3])
        await observer.fetchPreviousPage()
        XCTAssertEqual(pages(env), [0, 1, 2, 3])
    }

    func test_TQ_utils_71_nestedMapKeyOrderDoesNotMatter() {
        let first: QueryKey = [["a": ["d": 4, "c": 3], "b": 2]]
        let second: QueryKey = [["b": 2, "a": ["c": 3, "d": 4]]]
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.hashValue, second.hashValue)
    }
}
