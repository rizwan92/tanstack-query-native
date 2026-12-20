import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Ports of react-query `useIsFetching.test.tsx` (commit 40991b1) to `@IsFetching`.
@MainActor
final class RQUseIsFetchingTests: XCTestCase {
    func test_RQ_useIsFetching_1_readsCountOnceForBurstOfCacheEvents() async {
        let env = SUIEnv()
        let key: QueryKey = ["burst"]
        env.client.setQueryData(key, -1)
        let reads = Counter()
        let filters = QueryFilters(predicate: { _ in reads.increment(); return true })
        let renders = Counter()
        let host = await env.mount { IsFetchingProbe(filters) { _ in renders.increment() } }
        // The first frame's read is tracked by SwiftUI, so the first cache change may redraw once; warm up past it.
        env.client.setQueryData(key, -2)
        await host.render()
        let before = reads.value
        let rendersBefore = renders.value
        for index in 0..<47 { env.client.setQueryData(key, index) }
        await host.render()
        XCTAssertEqual(reads.value - before, 1)
        XCTAssertEqual(renders.value, rendersBefore, "an unchanged count does not redraw")
    }

    func test_RQ_useIsFetching_2_updatesAsQueriesStartAndStopFetching() async {
        let env = SUIEnv()
        let ready = Props(false)
        let log = RenderLog<Int>()
        let host = await env.mount {
            VStack {
                IsFetchingProbe { log.append($0) }
                Driven(props: ready) { ready in
                    QueryProbe(QueryOptions(queryKey: ["ready"], queryFn: { [clock = env.clock] _ in
                        try await clock.sleep(milliseconds: 50); return "test"
                    }, enabled: .value(ready))) { _, _ in }
                }
            }
        }
        XCTAssertEqual(log.last, 0)
        ready.value = true
        await host.render()
        XCTAssertEqual(log.last, 1)
        await env.advance(51, host: host)
        XCTAssertEqual(log.last, 0)
    }

    func test_RQ_useIsFetching_3_countFollowsQueriesMountedLater() async {
        let env = SUIEnv()
        let second = Props(false)
        let log = RenderLog<Int>()
        let clock = env.clock
        let host = await env.mount {
            VStack {
                IsFetchingProbe { log.append($0) }
                QueryProbe(sleepingOptions(["first"], clock, delay: 100) { _ in "data1" }) { _, _ in }
                Driven(props: second) { show in
                    if show { QueryProbe(sleepingOptions(["second"], clock, delay: 100) { _ in "data2" }) { _, _ in } }
                }
            }
        }
        await env.advance(50, host: host)
        second.value = true
        await host.render()
        XCTAssertEqual(log.last, 2)
        await env.advance(50, host: host)
        XCTAssertEqual(log.last, 1)
        await env.advance(50, host: host)
        XCTAssertEqual(log.last, 0)
        XCTAssertEqual(log.distinct { $0 }, [0, 1, 2, 1, 0])
    }

    func test_RQ_useIsFetching_4_filtersByKey() async {
        let env = SUIEnv()
        let started = Props(false)
        let log = RenderLog<Int>()
        let clock = env.clock
        let host = await env.mount {
            VStack {
                IsFetchingProbe(QueryFilters(queryKey: ["one"])) { log.append($0) }
                Driven(props: started) { started in
                    if started {
                        QueryProbe(sleepingOptions(["one"], clock, delay: 10) { _ in "test1" }) { _, _ in }
                        QueryProbe(sleepingOptions(["two"], clock, delay: 20) { _ in "test2" }) { _, _ in }
                    }
                }
            }
        }
        XCTAssertEqual(log.last, 0)
        started.value = true
        await host.render()
        XCTAssertEqual(log.last, 1)
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, 0)
        XCTAssertFalse(log.values.contains(2))
    }

    func test_RQ_useIsFetching_5_correctCountWhenMountedAfterQuery() async {
        let env = SUIEnv()
        let log = RenderLog<Int>()
        let host = await env.mount {
            VStack {
                QueryProbe(sleepingOptions(["after"], env.clock, delay: 10) { _ in "test" }) { _, _ in }
                IsFetchingProbe { log.append($0) }
            }
        }
        XCTAssertEqual(log.last, 1)
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, 0)
    }
}
