import XCTest
@testable import QueryNative

private struct ParamCall: Hashable, Sendable {
    let kind: String
    let param: Int
    let all: [Int]
}

/// Ports of TanStack `infiniteQueryObserver.test.tsx`.
@MainActor
final class TQInfiniteQueryObserverTests: XCTestCase {
    func test_TQ_infiniteQueryObserver_3_paramFunctionsReceiveCurrentPageParams() async {
        let env = TestEnv()
        let calls = Box<[ParamCall]>([])
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<String, Int>(
            queryKey: ["k"], initialPageParam: 1,
            getNextPageParam: { _, _, last, all in
                calls.update { $0.append(ParamCall(kind: "next", param: last, all: all)) }
                return last + 1
            },
            getPreviousPageParam: { _, _, first, all in
                calls.update { $0.append(ParamCall(kind: "prev", param: first, all: all)) }
                return first - 1
            },
            queryFn: { String($0.pageParam) }
        ))
        await observer.fetchNextPage()
        await observer.fetchPreviousPage()
        let data = env.client.getQueryData(["k"], as: InfiniteData<String, Int>.self)
        XCTAssertEqual(data?.pageParams, [0, 1])
        XCTAssertTrue(calls.value.contains(ParamCall(kind: "prev", param: 1, all: [1])))
        for call in calls.value {
            XCTAssertEqual(call.param, call.kind == "next" ? call.all.last : call.all.first, "\(call)")
        }

        calls.value = []
        await observer.refetch()
        XCTAssertEqual(calls.value.first, ParamCall(kind: "next", param: 0, all: [0]),
                       "the refetch recomputes the next param from the fresh first page")
        XCTAssertEqual(env.client.getQueryData(["k"], as: InfiniteData<String, Int>.self)?.pageParams, [0, 1])
        for call in calls.value {
            XCTAssertEqual(call.param, call.kind == "next" ? call.all.last : call.all.first, "\(call)")
        }
    }

    func test_TQ_infiniteQueryObserver_4_emptyPagesNeverCallParamFunctions() async {
        let env = TestEnv()
        let calls = Counter()
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<String, Int>(
            queryKey: ["k"], initialPageParam: 1,
            getNextPageParam: { _, _, last, _ in
                calls.increment()
                return last + 1
            },
            getPreviousPageParam: { _, _, first, _ in
                calls.increment()
                return first - 1
            },
            queryFn: { context in
                try await Task.sleep(nanoseconds: 0)
                return String(context.pageParam)
            }
        ))
        let subscription = observer.subscribe { _ in }
        await waitUntil { observer.result.data != nil }
        calls.reset()
        env.client.setQueryData(["k"], InfiniteData<String, Int>(pages: [], pageParams: []))
        _ = observer.result
        XCTAssertEqual(calls.value, 0)
        XCTAssertFalse(observer.result.hasNextPage)
        XCTAssertFalse(observer.result.hasPreviousPage)
        subscription.cancel()
    }
}
